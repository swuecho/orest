-- Remove the Todo and RealWorld demo tables. Those applications now live in a
-- separate repository; the account table stays because the registry and workspace
-- features share it.
DROP TABLE IF EXISTS comments;
DROP TABLE IF EXISTS favorites;
DROP TABLE IF EXISTS article_tags;
DROP TABLE IF EXISTS articles;
DROP TABLE IF EXISTS follows;
DROP TABLE IF EXISTS todos;
