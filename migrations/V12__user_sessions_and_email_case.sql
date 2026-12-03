-- token_version: the session generation of a user. Access tokens carry the
-- version they were issued for; bumping it (password change or reset, logout)
-- ends every session at once.
ALTER TABLE users ADD COLUMN token_version INTEGER NOT NULL DEFAULT 0;

COMMENT ON COLUMN users.token_version IS 'Geracao das sessoes: incrementar invalida todos os access tokens';

-- Emails are stored trimmed and lowercase from now on. Existing rows are
-- normalized unless that would collide with another account; those are left
-- as they are for a manual merge (listed by the query below).
--   SELECT lower(btrim(email)), count(*) FROM users
--    GROUP BY 1 HAVING count(*) > 1;
UPDATE users u
   SET email = lower(btrim(u.email))
 WHERE u.email <> lower(btrim(u.email))
   AND NOT EXISTS (
       SELECT 1 FROM users other
        WHERE other.id <> u.id
          AND lower(btrim(other.email)) = lower(btrim(u.email))
   );
