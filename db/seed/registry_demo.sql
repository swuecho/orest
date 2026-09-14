-- Registry demo data: prompts, configs, and templates with history and tags.
--
-- Idempotent and additive: existing rows are never modified, so it is safe to
-- re-run and safe to run against a database that already has real entries.
--   * Entries conflict on (kind, name).
--   * Versions conflict on (entry_id, version_number).
--   * Tags conflict on (entry_id, tag).
--
-- Every entry belongs to the shared `default` project. New users join that project
-- through the workspace's default-project provisioning, so the canonical
-- project-scoped routes (/api/projects/:project/entries…) expose the demo data
-- without extra setup. Register a user before seeding: the data is owned by the
-- oldest app_users row and each version's content_hash is computed in Postgres so
-- it always matches the server's SHA-256 of the content.
--
-- Apply with:  sh scripts/seed_demo.sh
--          or  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f db/seed/registry_demo.sql

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM app_users) THEN
    RAISE EXCEPTION 'registry demo seed: no app_users exist; register a user first';
  END IF;
END $$;

-- Ensure the shared demo project exists. A fresh database has no users when the
-- workspace migration runs, so the seed provisions it here; the canonical registry
-- routes read entries from this project.
INSERT INTO teams (slug, name, is_personal, created_by)
SELECT 'default', 'Default', FALSE, (SELECT id FROM app_users ORDER BY id LIMIT 1)
WHERE EXISTS (SELECT 1 FROM app_users)
ON CONFLICT (slug) DO NOTHING;

INSERT INTO team_members (team_id, user_id, role)
SELECT t.id, u.id, 'admin'
FROM teams t
CROSS JOIN app_users u
WHERE t.slug = 'default'
ON CONFLICT DO NOTHING;

INSERT INTO projects (team_id, slug, name, description, created_by)
SELECT t.id, 'default', 'Default',
       'Shared project for demo and pre-existing entries', t.created_by
FROM teams t
WHERE t.slug = 'default'
ON CONFLICT (slug) DO NOTHING;

INSERT INTO project_members (project_id, user_id, role)
SELECT p.id, u.id, 'admin'
FROM projects p
CROSS JOIN app_users u
WHERE p.slug = 'default'
ON CONFLICT DO NOTHING;

INSERT INTO project_tags
  (project_id, name, display_name, color, protected, position, created_by)
SELECT p.id, t.name, t.display_name, t.color, t.protected, t.position,
       (SELECT id FROM app_users ORDER BY id LIMIT 1)
FROM (VALUES
  ('dev', 'Development', '#3b82f6', FALSE, 0),
  ('staging', 'Staging', '#f59e0b', FALSE, 1),
  ('prod', 'Production', '#ef4444', TRUE, 2)
) AS t(name, display_name, color, protected, position)
CROSS JOIN (SELECT id FROM projects WHERE slug = 'default') AS p
ON CONFLICT (project_id, name) DO NOTHING;

INSERT INTO registry_entries
  (project_id, kind, name, description, created_by, created_at, updated_at)
SELECT p.id, v.kind, v.name, v.description, u.id, v.created_at, v.updated_at
FROM (VALUES
  ('prompt', 'support-reply', 'First-line reply for inbound support email.', CURRENT_TIMESTAMP - INTERVAL '21 days', CURRENT_TIMESTAMP - INTERVAL '3 days'),
  ('prompt', 'code-review', 'System prompt for the pull-request review assistant.', CURRENT_TIMESTAMP - INTERVAL '18 days', CURRENT_TIMESTAMP - INTERVAL '6 days'),
  ('prompt', 'summarize-thread', 'Condense a long discussion into decisions and open questions.', CURRENT_TIMESTAMP - INTERVAL '9 days', CURRENT_TIMESTAMP - INTERVAL '9 days'),
  ('config', 'feature-flags', 'Runtime feature flags for the web application.', CURRENT_TIMESTAMP - INTERVAL '25 days', CURRENT_TIMESTAMP - INTERVAL '7 days'),
  ('config', 'api-rate-limits', 'Requests-per-minute limits per plan tier.', CURRENT_TIMESTAMP - INTERVAL '15 days', CURRENT_TIMESTAMP - INTERVAL '15 days'),
  ('config', 'retry-policy', 'Backoff policy for outbound webhook delivery.', CURRENT_TIMESTAMP - INTERVAL '11 days', CURRENT_TIMESTAMP - INTERVAL '11 days'),
  ('template', 'invoice-email', 'Transactional invoice email sent after billing runs.', CURRENT_TIMESTAMP - INTERVAL '30 days', CURRENT_TIMESTAMP - INTERVAL '5 days'),
  ('template', 'password-reset', 'Password reset email with an expiring link.', CURRENT_TIMESTAMP - INTERVAL '13 days', CURRENT_TIMESTAMP - INTERVAL '13 days'),
  ('template', 'release-notes', 'Markdown skeleton for the release announcements.', CURRENT_TIMESTAMP - INTERVAL '2 days', CURRENT_TIMESTAMP - INTERVAL '2 days')
) AS v(kind, name, description, created_at, updated_at)
CROSS JOIN (SELECT id FROM app_users ORDER BY id LIMIT 1) AS u
CROSS JOIN (SELECT id FROM projects WHERE slug = 'default') AS p
ON CONFLICT (project_id, kind, name) DO NOTHING;

-- The entry creator is its first owner.
INSERT INTO registry_entry_owners (entry_id, user_id, added_by)
SELECT e.id, e.created_by, e.created_by
FROM registry_entries e
WHERE e.project_id = (SELECT id FROM projects WHERE slug = 'default')
ON CONFLICT (entry_id, user_id) DO NOTHING;

INSERT INTO registry_entry_versions
  (entry_id, version_number, content, content_hash, format, message, author_id, created_at)
SELECT e.id, v.number, v.content,
       encode(sha256(convert_to(v.content, 'UTF8')), 'hex'),
       v.format, v.message, e.created_by, v.created_at
FROM (VALUES
  ('prompt', 'support-reply', 1, 'Hi {name},

Thanks for reaching out. We''ll get back to you within one business day.

— Support', 'text', 'initial draft', CURRENT_TIMESTAMP - INTERVAL '21 days'),
  ('prompt', 'support-reply', 2, 'Hi {name},

Thanks for reaching out! A teammate will reply within one business day.

— The Support team', 'text', 'warmer tone', CURRENT_TIMESTAMP - INTERVAL '12 days'),
  ('prompt', 'support-reply', 3, 'Hi {name},

Thanks for reaching out! A teammate will reply within one business day. If this is urgent, reply with "URGENT" and we''ll escalate right away.

— The Support team', 'text', 'add escalation path', CURRENT_TIMESTAMP - INTERVAL '3 days'),
  ('prompt', 'code-review', 1, 'You are a meticulous code reviewer. Review the diff and report correctness, security, and clarity issues. Be concise and cite line numbers.', 'text', 'initial', CURRENT_TIMESTAMP - INTERVAL '18 days'),
  ('prompt', 'code-review', 2, 'You are a meticulous senior engineer reviewing a pull request.

For the diff provided, report issues in this order:
1. Correctness and edge cases
2. Security
3. Performance
4. Readability

Be concise, cite line numbers, and suggest a concrete fix for each finding.', 'text', 'structured findings', CURRENT_TIMESTAMP - INTERVAL '6 days'),
  ('prompt', 'summarize-thread', 1, 'Summarize the following discussion in five bullet points, then list any open questions and any decisions that were made.', 'text', 'initial', CURRENT_TIMESTAMP - INTERVAL '9 days'),
  ('config', 'feature-flags', 1, '{
  "newCheckout": true,
  "betaSearch": false,
  "maxUploadMb": 25
}', 'json', 'initial flags', CURRENT_TIMESTAMP - INTERVAL '25 days'),
  ('config', 'feature-flags', 2, '{
  "newCheckout": true,
  "betaSearch": true,
  "maxUploadMb": 50,
  "auditLog": true
}', 'json', 'enable beta search, raise upload limit', CURRENT_TIMESTAMP - INTERVAL '7 days'),
  ('config', 'api-rate-limits', 1, '{
  "free": { "rpm": 60, "burst": 10 },
  "pro": { "rpm": 600, "burst": 100 },
  "enterprise": { "rpm": 6000, "burst": 1000 }
}', 'json', 'initial limits', CURRENT_TIMESTAMP - INTERVAL '15 days'),
  ('config', 'retry-policy', 1, 'maxAttempts: 5
baseDelayMs: 200
maxDelayMs: 10000
jitter: true
retryOn:
  - 429
  - 500
  - 502
  - 503
  - 504', 'yaml', 'initial policy', CURRENT_TIMESTAMP - INTERVAL '11 days'),
  ('template', 'invoice-email', 1, 'Subject: Invoice {{number}} from Acme

Hi {{customer}},

Your invoice of {{amount}} is attached. Payment is due on {{dueDate}}.

Thanks,
Acme Billing', 'text', 'initial template', CURRENT_TIMESTAMP - INTERVAL '30 days'),
  ('template', 'invoice-email', 2, 'Subject: Invoice {{number}} from Acme

Hi {{customer}},

Your invoice of {{amount}} is attached and due on {{dueDate}}.

You can view or pay it any time at {{portalUrl}}.

Thanks,
Acme Billing', 'text', 'add self-service portal link', CURRENT_TIMESTAMP - INTERVAL '5 days'),
  ('template', 'password-reset', 1, 'Subject: Reset your password

Hi {{name}},

Use the link below to choose a new password. It expires in 30 minutes.

{{resetUrl}}

If you didn''t request this, you can safely ignore this email.', 'text', 'initial template', CURRENT_TIMESTAMP - INTERVAL '13 days'),
  ('template', 'release-notes', 1, '# Release {{version}}

## Highlights

- {{highlight1}}
- {{highlight2}}

## Fixes

- {{fix1}}

_Full changelog: {{changelogUrl}}_', 'markdown', 'initial skeleton', CURRENT_TIMESTAMP - INTERVAL '2 days')
) AS v(kind, name, number, content, format, message, created_at)
JOIN registry_entries e
  ON e.kind = v.kind AND e.name = v.name
 AND e.project_id = (SELECT id FROM projects WHERE slug = 'default')
ON CONFLICT (entry_id, version_number) DO NOTHING;

INSERT INTO registry_entry_tags (entry_id, tag, version_id, assigned_by, assigned_at)
SELECT e.id, t.tag, ve.id, e.created_by, t.assigned_at
FROM (VALUES
  ('prompt', 'support-reply', 'prod', 3, CURRENT_TIMESTAMP - INTERVAL '3 days'),
  ('prompt', 'support-reply', 'staging', 2, CURRENT_TIMESTAMP - INTERVAL '12 days'),
  ('prompt', 'code-review', 'prod', 2, CURRENT_TIMESTAMP - INTERVAL '6 days'),
  ('config', 'feature-flags', 'prod', 2, CURRENT_TIMESTAMP - INTERVAL '7 days'),
  ('config', 'feature-flags', 'dev', 1, CURRENT_TIMESTAMP - INTERVAL '25 days'),
  ('config', 'api-rate-limits', 'prod', 1, CURRENT_TIMESTAMP - INTERVAL '15 days'),
  ('template', 'invoice-email', 'prod', 2, CURRENT_TIMESTAMP - INTERVAL '5 days')
) AS t(kind, name, tag, number, assigned_at)
JOIN registry_entries e
  ON e.kind = t.kind AND e.name = t.name
 AND e.project_id = (SELECT id FROM projects WHERE slug = 'default')
JOIN registry_entry_versions ve ON ve.entry_id = e.id AND ve.version_number = t.number
ON CONFLICT (entry_id, tag) DO NOTHING;

COMMIT;

-- Verify:  SELECT kind, name FROM registry_entries ORDER BY kind, name;
