# mini007 docs chatbot

The chat button on the documentation site sends questions to a small
Cloudflare Worker (`src/index.js`). The Worker holds the OpenAI key as a
secret, adds the system prompt and the whole documentation, and enforces the
rules: mini007 questions only, at most 3 sentences, short conversations, and
8 questions per minute per visitor. It also logs each question (see below). The key never reaches the website.

Answers stream: when the widget sends `"stream": true`, the Worker passes
OpenAI's text on as it is written, one JSON object per line (`{"delta"}`
pieces, then the final `{"answer"}`, cut to the sentence limit, or an
`{"error"}`). Without it, the Worker returns the whole `{"answer"}` as JSON,
for copies of the widget still cached in browsers.

The website side is `chatbot.js` and `chatbot.css` at the root of the
repository. Quarto copies them into `docs/` and adds the script to every page
(see `_quarto.yml`).

## Deploy

```sh
cd chatbot
npx wrangler login                       # once
npx wrangler secret put OPENAI_API_KEY   # once, or to change the key
npx wrangler deploy
```

`npx wrangler deploy` prints the Worker's URL; `ENDPOINT` in `chatbot.js`
must point to it, followed by `/chat`.

## When the documentation changes

The bot only knows what is in `src/knowledge.js`. Rebuild it from the site's
pages and redeploy:

```sh
node chatbot/build-knowledge.mjs
cd chatbot && npx wrangler deploy
```

## Logged questions

Every question is stored in the Cloudflare D1 database `mini007-chat-logs`
(table `questions`, schema in `migrations/`), with its answer, its outcome
(`answered`, `refused` or `error`), the page it was asked from, an approximate
location (country, region, city, timezone), the browser language, device and
browser name, a random conversation id, the tokens used and the response
time. No IP address or full user agent is kept, and a daily job deletes
questions older than 180 days (`LOG_RETENTION_DAYS` in `src/index.js`). The
chat window tells visitors that questions are stored.

Read them from the `chatbot/` folder:

```sh
# The 20 most recent questions
npx wrangler d1 execute mini007-chat-logs --remote \
  --command "SELECT created_at, country, city, status, question FROM questions ORDER BY id DESC LIMIT 20"

# Everything, as JSON
npx wrangler d1 execute mini007-chat-logs --remote --json \
  --command "SELECT * FROM questions" > questions.json
```

and in R:

```r
questions <- jsonlite::fromJSON("chatbot/questions.json")$results[[1]]
```

## Settings

- `src/index.js`: model, system prompt, answer length, conversation limits.
- `wrangler.toml`: allowed origins and the rate limit.
- Set a monthly spending limit on the OpenAI project that owns the key.
