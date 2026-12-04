# Tarkin Gupta (SummaryBot) - Cloud Deployment Guide (Render)

This repository runs as a **Docker Web Service** on [Render](https://render.com), with `/health` as its health-check endpoint.

---

## 1. Local Files & Safety

The following files contain private tokens and credentials and **are excluded from Git** via `.gitignore`:
- `token.json` (User OAuth credentials for reading Google Chat)
- `bot_token.json` (Tarkin Gupta bot OAuth credentials for posting)
- `credentials.json`
- `.env`

---

## 2. Push to GitHub / GitLab

1. Initialize a git repository if you haven't already:
   ```bash
   git init
   git add .
   git commit -m "Configure Tarkin Gupta bot for Render background worker"
   ```
2. Create a **Private** repository on GitHub or GitLab and push your code:
   ```bash
   git remote add origin https://github.com/Daksh-Saksena/GoogleChat_bot
   git branch -M main
   git push -u origin main
   ```

---

## 3. Deploy the Docker Web Service on Render

The bot requires Node.js, npm dependencies, Perl, and Free Pascal. Deploy it with the repository's `Dockerfile`; a native runtime does not install the full toolchain.

1. Use the existing Render service or create a Blueprint from this repository and deploy `render.yaml`.
2. Set `OPENAI_API_KEY`, `GOOGLE_USER_TOKEN_JSON`, and `GOOGLE_BOT_TOKEN_JSON`. Keep these values private.
3. Configure the service runtime as Docker, using `./Dockerfile` and `.` as the Docker context. A Git push alone does not change a service's runtime.

The Dockerfile installs the runtime dependencies and locked npm packages, builds the Pascal helper, and starts the bot with `npm start`.

---

## 4. Environment Variables on Render

In the **Environment** tab of your Render service, add the following variables:

| Variable Name | Value | Description |
|---|---|---|
| `OPENAI_API_KEY` | Your OpenAI API key | Responses API access |
| `OPENAI_MODEL` | `gpt-4.1-mini` | The OpenAI model to use |
| `GOOGLE_USER_TOKEN_JSON` | `{"token": ...}` | Complete JSON contents of your local `token.json` |
| `GOOGLE_BOT_TOKEN_JSON` | `{"token": ...}` | Complete JSON contents of your local `bot_token.json` |

*(Optional)* You can also configure:
- `SOURCE_SPACE`: `spaces/AAQAwjqNQNY` (defaults to this if omitted)
- `DESTINATION_SPACE`: `spaces/AAQAZRUbksc` (defaults to this if omitted)
- `POLL_INTERVAL`: `5` (seconds between polls)

---

## 5. Alternative: Render Secret Files

Instead of setting `GOOGLE_USER_TOKEN_JSON` and `GOOGLE_BOT_TOKEN_JSON` environment variables, Render also supports **Secret Files**:
1. In your Render service, navigate to **Environment** > **Secret Files**.
2. Add filename `token.json` and paste the contents of your local `token.json`.
3. Add filename `bot_token.json` and paste the contents of your local `bot_token.json`.
The bot automatically loads these files when the corresponding environment variables are not set.

## 6. Google Drive image clipping

The user token needs the `https://www.googleapis.com/auth/drive.readonly` scope to copy images attached as Google Drive files. Run `npm run auth:user`, approve the requested permissions, and replace `GOOGLE_USER_TOKEN_JSON` (or the `token.json` Secret File) with the generated token. The bot can then copy both Drive-backed images and images uploaded directly to Google Chat, including supported GIF attachments. The Google account used for this token must also have access to each attached Drive image.

Clip requests run on a dedicated background worker so normal Chat polling and replies continue while a clip is prepared. Large clips are split into ordered Highlights messages below Chat's message-size limit, and image attachments are distributed across those messages. Google Chat's 200 MB per-file upload limit still applies.

An explicit count in a clip request is no longer capped; without a count, the bot clips the most recent eligible message. To clip one specific message, reply to it with `Sonny clip this`; its text and attached images/GIFs are copied to Highlights. Large counts are limited by the history available in the source space.

## 7. Conversation Context

When replying to a mention or a direct reply to one of its messages, the bot uses up to the 20 most recent messages in the source space as working context. Direct replies in a bot-authored thread or quoted replies to a bot message trigger a response without requiring a name or keyword. The bot quotes the message it is answering and does not start or reply in a thread. It prioritizes messages from the same explicit Google Chat thread for context, and can infer a likely follow-up from the recent conversation even when the new message is not a formal reply. Each sender is labeled by their Google Chat account identity so people with the same display name are kept distinct.

For an unthreaded message that appears to continue an earlier exchange, the bot uses that exchange as context and quotes the new message in its response. Conversation context is fetched from Google Chat when needed; no separate conversation-history file is stored.

AI persona replies are kept short by default, usually one or two sentences. The bot uses a paragraph of up to 60 words only when the conversation needs more explanation, and may occasionally send a few separate short chat messages when that feels natural.

Start a message with `Sonny useful` to use the general-assistant mode instead of a persona. It can search the web with the OpenAI Responses web-search tool, search locally through the latest 1,000 messages returned by the Google Chat API, and perform supported actions when explicitly requested (post a quoted message, create a poll, clip recent messages to highlights, or summarize recent chat). Chat history is ranked locally because the Google Chat messages API does not provide full-text search. This mode requires a model and OpenAI account that support the Responses API web-search tool.

Say `Sonny Ram` to activate a high-intensity satirical tech-CEO persona. Activation posts the bundled `a6Dr0X9_460s.jpg` image with the single reply `GIMME THE RAM`; keep the image in the repository root when deploying. While active, Sonny mentions and messages mentioning the whole word `Ram` receive replies in that persona. Say `Sonny no ram` to restore the default Lucy persona; Sonny replies `ram altman disabled`. `Sonny clip that` still clips recent messages, copying both images uploaded directly to Google Chat and image attachments stored in Google Drive into Highlights.
