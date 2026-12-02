import json
import os
import sys
import tempfile
from urllib.parse import quote

from google.auth.transport.requests import AuthorizedSession, Request
from google.oauth2.credentials import Credentials
from googleapiclient.discovery import build
from googleapiclient.http import MediaFileUpload

USER_SCOPES = [
    "https://www.googleapis.com/auth/chat.messages.readonly",
    "https://www.googleapis.com/auth/chat.spaces.readonly",
    "https://www.googleapis.com/auth/drive.readonly",
]

BOT_SCOPES = [
    "https://www.googleapis.com/auth/chat.messages.create",
    "https://www.googleapis.com/auth/chat.spaces.readonly",
]


def load_credentials(token_filename, env_var_name, scopes, environ=None, credential_type=Credentials):
    environ = os.environ if environ is None else environ
    env_token = environ.get(env_var_name)
    env_token_error = None
    if env_token:
        try:
            credentials = credential_type.from_authorized_user_info(json.loads(env_token), scopes)
        except (ValueError, TypeError, KeyError) as error:
            env_token_error = error
            credentials = None
        if credentials:
            return ensure_valid_credentials(credentials)

    if os.path.exists(token_filename):
        credentials = credential_type.from_authorized_user_file(token_filename, scopes)
        return ensure_valid_credentials(credentials)

    detail = f" The {env_var_name} value was invalid: {env_token_error}." if env_token_error else ""
    raise ValueError(
        f"Could not load credentials. Neither {env_var_name} environment variable "
        f"nor {token_filename} file was found.{detail}"
    )


def ensure_valid_credentials(credentials, request_factory=Request):
    if credentials and credentials.expired and credentials.refresh_token:
        credentials.refresh(request_factory())
    return credentials


def initialize_clients(environ=None, credential_loader=load_credentials, service_builder=build):
    environ = os.environ if environ is None else environ
    user_credentials = credential_loader("token.json", "GOOGLE_USER_TOKEN_JSON", USER_SCOPES, environ)
    bot_credentials = credential_loader("bot_token.json", "GOOGLE_BOT_TOKEN_JSON", BOT_SCOPES, environ)
    user_service = service_builder("chat", "v1", credentials=user_credentials, cache_discovery=False)
    bot_service = service_builder("chat", "v1", credentials=bot_credentials, cache_discovery=False)
    return user_service, bot_service


class GoogleChatAdapter:
    def __init__(
        self,
        user_service,
        bot_service,
        media_upload_factory=MediaFileUpload,
        file_exists=os.path.isfile,
        media_session_factory=AuthorizedSession,
    ):
        self.services = {"user": user_service, "bot": bot_service}
        self.media_upload_factory = media_upload_factory
        self.file_exists = file_exists
        self.media_session_factory = media_session_factory

    def dispatch(self, request):
        if not isinstance(request, dict):
            raise ValueError("Each request must be a JSON object.")

        operation = request.get("operation")
        if operation == "list_messages":
            params = _allowed_params(request, {"parent", "pageSize", "pageToken", "orderBy", "filter", "showDeleted"})
            _require(params, "parent")
            return self.services["user"].spaces().messages().list(**params).execute()

        if operation == "get_message":
            params = _allowed_params(request, {"name"})
            _require(params, "name")
            return self.services["user"].spaces().messages().get(**params).execute()

        if operation == "create_message":
            params = _allowed_params(request, {"parent", "body", "messageReplyOption", "requestId"})
            _require(params, "parent", "body")
            body = params.pop("body")
            return self.services["bot"].spaces().messages().create(parent=params.pop("parent"), body=body, **params).execute()

        if operation == "upload_media":
            params = _allowed_params(request, {"parent", "file_path", "filename", "content_type"})
            _require(params, "parent", "file_path", "filename")
            content_type = params.get("content_type", "image/jpeg")
            if not content_type.lower().startswith("image/"):
                raise ValueError("Only image files can be uploaded.")
            if not self.file_exists(params["file_path"]):
                raise FileNotFoundError(f"Image file does not exist: {params['file_path']}")
            result = self.services["bot"].media().upload(
                parent=params["parent"],
                body={"filename": params["filename"]},
                media_body=self.media_upload_factory(
                    params["file_path"],
                    mimetype=content_type,
                    resumable=True,
                ),
            ).execute(num_retries=5)
            if not result.get("attachmentDataRef"):
                raise RuntimeError("Google Chat did not return an uploaded image reference.")
            return result

        if operation == "download_media":
            params = _allowed_params(request, {"resource_name", "drive_file_id", "file_path"})
            _require(params, "file_path")
            has_chat_resource = bool(params.get("resource_name"))
            has_drive_file = bool(params.get("drive_file_id"))
            if has_chat_resource == has_drive_file:
                raise ValueError("Provide exactly one Chat resource name or Drive file ID.")

            file_path = os.path.abspath(params["file_path"])
            temp_root = os.path.abspath(tempfile.gettempdir())
            if os.path.commonpath((temp_root, file_path)) != temp_root:
                raise ValueError("Downloaded media must be stored in the system temp directory.")

            if has_chat_resource:
                url = (
                    "https://chat.googleapis.com/v1/media/"
                    f"{quote(params['resource_name'], safe='/')}?alt=media"
                )
            else:
                url = (
                    "https://www.googleapis.com/drive/v3/files/"
                    f"{quote(params['drive_file_id'], safe='')}?alt=media&supportsAllDrives=true"
                )
            return self._download_image(url, file_path)

        raise ValueError("Unsupported operation.")

    def _download_image(self, url, file_path):
        http_client = getattr(self.services["user"], "_http", None)
        credentials = getattr(http_client, "credentials", None)
        if not credentials:
            raise RuntimeError("The Google Chat read service has no authorized credentials.")

        session = self.media_session_factory(credentials)
        total_bytes = 0
        try:
            with session.get(url, stream=True, timeout=60) as response:
                response.raise_for_status()
                content_type = response.headers.get("Content-Type", "").split(";", 1)[0].strip().lower()
                if not content_type.startswith("image/"):
                    raise ValueError("Google returned a non-image attachment.")

                with open(file_path, "wb") as output:
                    for chunk in response.iter_content(chunk_size=64 * 1024):
                        if not chunk:
                            continue
                        total_bytes += len(chunk)
                        if total_bytes > 200_000_000:
                            raise ValueError("An image attachment exceeds Google Chat's 200 MB limit.")
                        output.write(chunk)
                if total_bytes == 0:
                    raise ValueError("Google returned an empty image attachment.")
                expected_bytes = response.headers.get("Content-Length")
                content_encoding = response.headers.get("Content-Encoding", "identity").lower()
                if expected_bytes and content_encoding == "identity" and total_bytes != int(expected_bytes):
                    raise RuntimeError(f"Downloaded {total_bytes} of {expected_bytes} image bytes.")
            return {"file_path": file_path, "content_type": content_type, "size": total_bytes}
        finally:
            session.close()

    def handle_line(self, line):
        try:
            response = {"ok": True, "result": self.dispatch(json.loads(line))}
        except Exception as error:
            response = {"ok": False, "error": str(error)}
        return json.dumps(response, default=str)


def _allowed_params(request, allowed):
    unknown = set(request) - allowed - {"operation"}
    if unknown:
        raise ValueError(f"Unsupported parameters: {', '.join(sorted(unknown))}")
    return {key: request[key] for key in allowed if key in request}


def _require(params, *required):
    missing = [key for key in required if key not in params]
    if missing:
        raise ValueError(f"Missing required parameters: {', '.join(missing)}")


def main():
    user_service, bot_service = initialize_clients()
    adapter = GoogleChatAdapter(user_service, bot_service)
    for line in sys.stdin:
        sys.stdout.write(adapter.handle_line(line) + "\n")
        sys.stdout.flush()


if __name__ == "__main__":
    main()
