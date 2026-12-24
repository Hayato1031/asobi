-- How many times each step was taken, a day (Japan time), and nothing else:
-- functions/steps.js adds to it, `rake site:steps` reads it. It says nothing
-- about who took a step, and there is no row for one visit.
CREATE TABLE IF NOT EXISTS steps (
  day   TEXT NOT NULL,
  what  TEXT NOT NULL,
  entry TEXT NOT NULL,
  lang  TEXT NOT NULL,
  time  TEXT NOT NULL,
  n     INTEGER NOT NULL,
  PRIMARY KEY (day, what, entry, lang, time)
) WITHOUT ROWID;
