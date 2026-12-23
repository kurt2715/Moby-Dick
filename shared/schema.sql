CREATE TABLE IF NOT EXISTS books(
 id INTEGER PRIMARY KEY, title TEXT NOT NULL, author TEXT NOT NULL,
 isbn TEXT NOT NULL, platform TEXT, acquired INTEGER, unread INTEGER DEFAULT 1,
 aliases TEXT DEFAULT '', entered_at INTEGER NOT NULL DEFAULT (strftime('%s','now'))
);
CREATE INDEX IF NOT EXISTS title_idx ON books(title);
CREATE INDEX IF NOT EXISTS author_idx ON books(author);
CREATE INDEX IF NOT EXISTS isbn_idx ON books(isbn);
