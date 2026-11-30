-- One row per question asked to Robert on the docs site.
-- No IP address or full user agent is stored: the location is Cloudflare's
-- approximate one, and session_id is a random id made in the visitor's
-- browser tab, so a row cannot be traced back to a person.
CREATE TABLE IF NOT EXISTS questions (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  created_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),  -- UTC
  session_id    TEXT,     -- groups the questions of one conversation
  turn          INTEGER,  -- position of the question in its conversation
  page          TEXT,     -- page of the site the question was asked from
  question      TEXT NOT NULL,
  answer        TEXT,
  status        TEXT NOT NULL,  -- 'answered', 'refused' (off-topic) or 'error'
  country       TEXT,     -- ISO code, e.g. 'DE'
  region        TEXT,
  city          TEXT,
  timezone      TEXT,
  language      TEXT,     -- the browser's preferred language, e.g. 'de-DE'
  device        TEXT,     -- 'mobile' or 'desktop'
  browser       TEXT,     -- 'Chrome', 'Firefox', 'Safari', 'Edge' or 'Other'
  input_tokens  INTEGER,
  cached_tokens INTEGER,
  output_tokens INTEGER,
  latency_ms    INTEGER   -- time the OpenAI call took
);

CREATE INDEX IF NOT EXISTS idx_questions_created_at ON questions (created_at);
CREATE INDEX IF NOT EXISTS idx_questions_session ON questions (session_id);
