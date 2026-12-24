# Tarkin Gupta (Sonny)

A Google Chat bot for our group chat. It is mostly built to be funny, with unhinged personas, random shitposting, and targeted trolling, while still actually being useful when we need chat summaries, message clips, polls, or quick answers.

Always a work in progress. We are constantly adding new features, personas, and inside jokes to it.

## Features

| Feature | Trigger / Command | What it does |
| :--- | :--- | :--- |
| Useful mode | `Sonny useful <question>` | Normal helpful assistant with web search, chat history search, polls, clips, and summaries |
| Semi useful mode | `Sonny semi-useful <question>` | Answers with total confidence in Shashi Tharoor style English while lying completely |
| Sonny Unuseful mode | `Sonny unuseful` | Persistent, forgetful basic assistant powered by the low-cost `gpt-6-luna` API model; switch modes with commands like `Agy` |
| Newspaper summary | `Sonny summarize` | Summarises the last 30 messages like a 1950s newspaper and posts it to Highlights |
| Clip messages | `Sonny clip that <number>` | Clips the last N messages (and images) to the Highlights space |
| Clip single message | `Sonny clip this` | Reply to any message with this to send just that message and its media to Highlights |
| Fact check | `Sonny fact check` | Checks the recent chat claim and replies with a verdict and a Tenor GIF |
| Emote | `Sonny emote` | Drops a reaction GIF from Tenor based on the recent chat |
| Polls | `Sonny poll: <question> [<opt1>, <opt2>]` | Starts a poll, vote with `Sonny cast <num>` or `Sonny vote <num>`, end with `Sonny close poll` |
| Credit stealing | `Sonny steal @<person>` | 50% chance to steal up to half of their positive credit; getting caught costs a random percentage of half the maximum steal amount |
| Boomer slop | `Sonny boomer quote` / `Sonny shitpost` | Posts a Facebook boomer inspirational quote with a Tenor GIF (also triggers randomly 1 in 20 replies) |
| Lucy mode | `Lucy` | Default persona, an 80 year old Indian Christian retired maths teacher |
| Eshant mode | `Diddy` | Talks like Eshant based on his real group chat messages |
| Arpith mode | `Agy` | Talks like Arpith based on his real group chat messages |
| Trumpglazer mode | `Sonny trumpglazer` / `trump` | Glazes Donald Trump no matter what the conversation is about |
| Ram Altman mode | `Sonny Ram` | Parody tech CEO persona obsessed with RAM and compute (`Sonny no ram` to turn off) |
| Sleep and wake | `Sunny bye bye` / `Sunny gm` | Puts Sonny to sleep or wakes it back up |

## How to set it up

You need Node.js (20+), Perl, and Free Pascal (`fp-compiler`) installed, or you can run the `Dockerfile`.

1. Clone the repo and install dependencies:
   ```bash
   git clone https://github.com/Daksh-Saksena/GoogleChat_bot.git
   cd GoogleChat_bot
   npm ci
   npm run build
   ```

2. Create a `.env` file with your keys and Google Chat space IDs:
   ```env
   OPENAI_API_KEY=your_openai_key
   OPENAI_MODEL=gpt-4.1-mini
   SOURCE_SPACE=spaces/your_source_space
   DESTINATION_SPACE=spaces/your_highlights_space
   BOT_EMAIL=your_bot_email
   BOT_NAME=Tarkin Gupta
   ```

3. Set up Google Chat OAuth tokens with `npm run auth:user` and `npm run auth:bot` (`token.json` for reading messages and `bot_token.json` for posting, or set `GOOGLE_USER_TOKEN_JSON` and `GOOGLE_BOT_TOKEN_JSON` in Render). More details are in [DEPLOYMENT.md](DEPLOYMENT.md).

4. Run the bot:
   ```bash
   npm start
   ```

5. Run tests:
   ```bash
   npm test
   ```
