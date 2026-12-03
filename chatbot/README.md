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

## Visits

Every page view on the site is stored too, in the table `visits` of the same
database: the page, the other site the visitor came from (without its query
string), the same approximate location, language, device and browser, and
the random id of the browser tab, which is also the `session_id` of that
tab's questions to Robert. No cookie is set and no IP address is kept.
Crawlers and other bots are left out, at most 30 page views a minute are
logged per IP address, and the daily job deletes visits older than 180 days.

To keep your own browser out of the log, run this once in its console on the
site:

```js
localStorage.setItem("mini007-ignore-visits", "1")
```

Some queries, from the `chatbot/` folder:

```sh
# Visitors (browser tabs) and page views per day
npx wrangler d1 execute mini007-chat-logs --remote --command \
  "SELECT substr(created_at, 1, 10) AS day, COUNT(DISTINCT session_id) AS visitors, COUNT(*) AS views
   FROM visits GROUP BY day ORDER BY day DESC LIMIT 30"

# Where visitors come from
npx wrangler d1 execute mini007-chat-logs --remote --command \
  "SELECT country, city, COUNT(DISTINCT session_id) AS visitors FROM visits
   GROUP BY country, city ORDER BY visitors DESC LIMIT 20"

# The most read pages, and the sites that send visitors
npx wrangler d1 execute mini007-chat-logs --remote --command \
  "SELECT page, COUNT(*) AS views FROM visits GROUP BY page ORDER BY views DESC"
npx wrangler d1 execute mini007-chat-logs --remote --command \
  "SELECT referrer, COUNT(*) AS visits FROM visits WHERE referrer IS NOT NULL
   GROUP BY referrer ORDER BY visits DESC LIMIT 20"

# Everything, as JSON
npx wrangler d1 execute mini007-chat-logs --remote --json \
  --command "SELECT * FROM visits" > visits.json
```

and in R, with each visit's questions to Robert:

```r
visits    <- jsonlite::fromJSON("chatbot/visits.json")$results[[1]]
questions <- jsonlite::fromJSON("chatbot/questions.json")$results[[1]]
merge(visits, questions[, c("session_id", "question")], by = "session_id")
```

A new table needs its migration applied once:
`npx wrangler d1 migrations apply mini007-chat-logs --remote`.

## Settings

- `src/index.js`: model, system prompt, answer length, conversation limits.
- `wrangler.toml`: allowed origins and the rate limit.
- Set a monthly spending limit on the OpenAI project that owns the key.
