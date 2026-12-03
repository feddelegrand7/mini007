-- One row per page viewed on the docs site.
-- Like questions, no IP address or full user agent is stored, and
-- session_id is the random id of the visitor's browser tab (the same one
-- the chat uses), so a row cannot be traced back to a person, but a
-- visit's pages and its questions to Robert can be read together.
CREATE TABLE IF NOT EXISTS visits (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  created_at  TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),  -- UTC
  session_id  TEXT,     -- groups the pages viewed in one browser tab
  page        TEXT,     -- e.g. '/react.html'
  referrer    TEXT,     -- the other site the visitor came from, e.g. 'https://www.google.com/'; NULL inside the site
  country     TEXT,     -- ISO code, e.g. 'DE'
  region      TEXT,
  city        TEXT,
  timezone    TEXT,
  language    TEXT,     -- the browser's preferred language, e.g. 'de-DE'
  device      TEXT,     -- 'mobile' or 'desktop'
  browser     TEXT      -- 'Chrome', 'Firefox', 'Safari', 'Edge' or 'Other'
);

CREATE INDEX IF NOT EXISTS idx_visits_created_at ON visits (created_at);
CREATE INDEX IF NOT EXISTS idx_visits_session ON visits (session_id);
