import json
import os
import tempfile
import unittest
from unittest.mock import patch

from api_adapter import (
    BOT_SCOPES,
    USER_SCOPES,
    GoogleChatAdapter,
    initialize_clients,
    load_credentials,
)


class FakeRequest:
    def __init__(self, response, calls, retries=None):
        self.response = response
        self.calls = calls
        self.retries = retries

    def execute(self, num_retries=None):
        if num_retries is not None:
            self.retries = num_retries
        self.calls[-1]["retries"] = self.retries
        return self.response


class FakeService:
    def __init__(self, calls, response=None):
        self.calls = calls
        self.response = response or {}
        self._http = type("FakeHttp", (), {"credentials": object()})()

    def spaces(self):
        return self

    def messages(self):
        return self

    def media(self):
        return self

    def list(self, **params):
        self.calls.append({"operation": "list", **params})
        return FakeRequest(self.response, self.calls)

    def get(self, **params):
        self.calls.append({"operation": "get", **params})
        return FakeRequest(self.response, self.calls)

    def create(self, **params):
        self.calls.append({"operation": "create", **params})
        return FakeRequest(self.response, self.calls)

    def upload(self, **params):
        self.calls.append({"operation": "upload", **params})
        return FakeRequest(self.response, self.calls)


class FakeCredentials:
    expired = True
    refresh_token = "refresh-token"
    refreshed = False

    @classmethod
    def from_authorized_user_info(cls, info, scopes):
        instance = cls()
        instance.info = info
        instance.scopes = scopes
        instance.refreshed = False
        return instance

    @classmethod
    def from_authorized_user_file(cls, filename, scopes):
        instance = cls()
        instance.info = {"filename": filename}
        instance.scopes = scopes
        instance.refreshed = False
        return instance

    def refresh(self, request):
        self.refreshed = True


class FakeMediaResponse:
    headers = {"Content-Type": "image/png", "Content-Length": "6"}

    def __init__(self, chunks):
        self.chunks = chunks

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def raise_for_status(self):
        return None

    def iter_content(self, chunk_size):
        return iter(self.chunks)


class FakeMediaSession:
    def __init__(self, response, calls):
        self.response = response
        self.calls = calls

    def get(self, url, **kwargs):
        self.calls.append((url, kwargs))
        return self.response

    def close(self):
        return None


class GoogleChatAdapterTests(unittest.TestCase):
    def setUp(self):
        self.user_calls = []
        self.bot_calls = []
        self.user_service = FakeService(
            self.user_calls,
            {"messages": [{"name": "spaces/a/messages/1"}]},
        )
        self.bot_service = FakeService(
            self.bot_calls,
            {
                "name": "spaces/a/messages/created",
                "attachmentDataRef": {"resourceName": "upload/ref"},
            },
        )
        self.adapter = GoogleChatAdapter(
            self.user_service,
            self.bot_service,
            media_upload_factory=lambda *args, **kwargs: (args, kwargs),
            file_exists=lambda path: path == "image.jpg",
        )

    def test_list_and_get_use_the_read_service(self):
        listed = self.adapter.dispatch(
            {"operation": "list_messages", "parent": "spaces/a", "pageSize": 10}
        )
        fetched = self.adapter.dispatch(
            {"operation": "get_message", "name": "spaces/a/messages/1"}
        )

        self.assertIn("messages", listed)
        self.assertEqual(fetched["messages"][0]["name"], "spaces/a/messages/1")
        self.assertEqual(self.user_calls[0]["operation"], "list")
        self.assertEqual(self.user_calls[0]["parent"], "spaces/a")
        self.assertEqual(self.user_calls[1]["operation"], "get")
        self.assertEqual(self.user_calls[1]["name"], "spaces/a/messages/1")
        self.assertEqual(self.bot_calls, [])

    def test_create_and_media_use_the_write_service(self):
        created = self.adapter.dispatch(
            {
                "operation": "create_message",
                "parent": "spaces/a",
                "body": {"text": "hello"},
            }
        )
        uploaded = self.adapter.dispatch(
            {
                "operation": "upload_media",
                "parent": "spaces/a",
                "file_path": "image.jpg",
                "filename": "image.jpg",
            }
        )

        self.assertEqual(created["name"], "spaces/a/messages/created")
        self.assertEqual(uploaded["attachmentDataRef"]["resourceName"], "upload/ref")
        self.assertEqual(self.bot_calls[0]["operation"], "create")
        self.assertEqual(self.bot_calls[0]["body"], {"text": "hello"})
        self.assertEqual(self.bot_calls[1]["operation"], "upload")
        self.assertEqual(self.bot_calls[1]["body"], {"filename": "image.jpg"})
        self.assertEqual(self.bot_calls[1]["media_body"][1]["mimetype"], "image/jpeg")
        self.assertEqual(self.bot_calls[1]["retries"], 5)

    def test_download_media_authenticates_google_image_urls_and_writes_temp_file(self):
        calls = []
        response = FakeMediaResponse([b"im", b"ag", b"e!"])
        self.adapter.media_session_factory = lambda credentials: FakeMediaSession(response, calls)

        with tempfile.TemporaryDirectory() as directory:
            file_path = os.path.join(directory, "image.png")
            result = self.adapter.dispatch(
                {
                    "operation": "download_media",
                    "resource_name": "spaces/a/attachments/image",
                    "file_path": file_path,
                }
            )

            self.assertEqual(result, {"file_path": file_path, "content_type": "image/png", "size": 6})
            with open(file_path, "rb") as downloaded:
                self.assertEqual(downloaded.read(), b"image!")
            self.assertEqual(
                calls[0][0],
                "https://chat.googleapis.com/v1/media/spaces/a/attachments/image?alt=media",
            )
            self.assertTrue(calls[0][1]["stream"])

    def test_download_media_rejects_bad_sources_and_non_image_content(self):
        with tempfile.TemporaryDirectory() as directory:
            file_path = os.path.join(directory, "image.png")
            with self.assertRaisesRegex(ValueError, "exactly one"):
                self.adapter.dispatch({"operation": "download_media", "file_path": file_path})
            with self.assertRaisesRegex(ValueError, "temp directory"):
                self.adapter.dispatch(
                    {
                        "operation": "download_media",
                        "drive_file_id": "drive-id",
                        "file_path": os.path.abspath(
                            os.path.join(tempfile.gettempdir(), "..", "outside.png")
                        ),
                    }
                )

            response = FakeMediaResponse([b"not an image"])
            response.headers = {"Content-Type": "text/plain"}
            self.adapter.media_session_factory = lambda credentials: FakeMediaSession(response, [])
            with self.assertRaisesRegex(ValueError, "non-image"):
                self.adapter.dispatch(
                    {
                        "operation": "download_media",
                        "drive_file_id": "drive-id",
                        "file_path": file_path,
                    }
                )

    def test_rejects_unknown_operations_parameters_and_invalid_media(self):
        with self.assertRaisesRegex(ValueError, "Unsupported operation"):
            self.adapter.dispatch({"operation": "run_bot"})
        with self.assertRaisesRegex(ValueError, "Unsupported parameters"):
            self.adapter.dispatch(
                {"operation": "get_message", "name": "spaces/a/messages/1", "text": "x"}
            )
        with self.assertRaisesRegex(ValueError, "Only image"):
            self.adapter.dispatch(
                {
                    "operation": "upload_media",
                    "parent": "spaces/a",
                    "file_path": "image.jpg",
                    "filename": "x.txt",
                    "content_type": "text/plain",
                }
            )
        with self.assertRaisesRegex(FileNotFoundError, "does not exist"):
            self.adapter.dispatch(
                {
                    "operation": "upload_media",
                    "parent": "spaces/a",
                    "file_path": "missing.jpg",
                    "filename": "missing.jpg",
                }
            )

    def test_json_lines_return_success_and_error_envelopes(self):
        success = json.loads(
            self.adapter.handle_line(
                '{"operation":"list_messages","parent":"spaces/a"}'
            )
        )
        failure = json.loads(self.adapter.handle_line('{"operation":"unknown"}'))

        self.assertTrue(success["ok"])
        self.assertIn("result", success)
        self.assertFalse(failure["ok"])
        self.assertIn("error", failure)


class InitializationTests(unittest.TestCase):
    def test_environment_token_is_loaded_and_refreshed(self):
        token = {"type": "authorized_user", "refresh_token": "refresh-token"}
        credentials = load_credentials(
            "absent-token.json",
            "TEST_TOKEN",
            USER_SCOPES,
            environ={"TEST_TOKEN": json.dumps(token)},
            credential_type=FakeCredentials,
        )

        self.assertTrue(credentials.refreshed)
        self.assertEqual(credentials.info, token)
        self.assertEqual(credentials.scopes, USER_SCOPES)

    def test_file_token_is_used_when_environment_token_is_invalid(self):
        with patch("api_adapter.os.path.exists", return_value=True):
            credentials = load_credentials(
                "token.json",
                "TEST_TOKEN",
                BOT_SCOPES,
                environ={"TEST_TOKEN": "invalid"},
                credential_type=FakeCredentials,
            )

        self.assertEqual(credentials.info, {"filename": "token.json"})
        self.assertEqual(credentials.scopes, BOT_SCOPES)
        self.assertTrue(credentials.refreshed)

    def test_invalid_environment_token_is_reported_when_no_file_exists(self):
        with patch("api_adapter.os.path.exists", return_value=False):
            with self.assertRaisesRegex(ValueError, "TEST_TOKEN value was invalid"):
                load_credentials(
                    "missing-token.json",
                    "TEST_TOKEN",
                    USER_SCOPES,
                    environ={"TEST_TOKEN": "invalid"},
                    credential_type=FakeCredentials,
                )

    def test_initializes_google_services(self):
        token = object()
        loaded = []
        built = []

        def credential_loader(filename, env_name, scopes, environ):
            loaded.append((filename, env_name, scopes))
            return token

        def service_builder(api, version, **kwargs):
            built.append((api, version, kwargs))
            return object()

        clients = initialize_clients(
            environ={"OPENAI_API_KEY": "test-key"},
            credential_loader=credential_loader,
            service_builder=service_builder,
        )

        self.assertEqual(len(clients), 2)
        self.assertEqual([entry[2] for entry in loaded], [USER_SCOPES, BOT_SCOPES])
        self.assertEqual(len(built), 2)
        self.assertTrue(all(entry[2]["cache_discovery"] is False for entry in built))


if __name__ == "__main__":
    unittest.main()
