-- The emailed single-use tokens (email confirmation, password reset) are kept
-- only as their SHA-256 (lowercase hex). Whoever reads the database (a backup,
-- a replica, a leaked dump) can no longer use a pending token.

ALTER TABLE email_verification_tokens ADD COLUMN token_hash VARCHAR(64);
UPDATE email_verification_tokens
   SET token_hash = encode(sha256(convert_to(token, 'UTF8')), 'hex');
ALTER TABLE email_verification_tokens ALTER COLUMN token_hash SET NOT NULL;
DROP INDEX IF EXISTS idx_email_verification_tokens_token;
ALTER TABLE email_verification_tokens DROP COLUMN token;
CREATE UNIQUE INDEX uq_email_verification_tokens_token_hash
    ON email_verification_tokens(token_hash);

ALTER TABLE password_reset_tokens ADD COLUMN token_hash VARCHAR(64);
UPDATE password_reset_tokens
   SET token_hash = encode(sha256(convert_to(token, 'UTF8')), 'hex');
ALTER TABLE password_reset_tokens ALTER COLUMN token_hash SET NOT NULL;
DROP INDEX IF EXISTS idx_password_reset_tokens_token;
ALTER TABLE password_reset_tokens DROP COLUMN token;
CREATE UNIQUE INDEX uq_password_reset_tokens_token_hash
    ON password_reset_tokens(token_hash);

COMMENT ON COLUMN email_verification_tokens.token_hash IS 'SHA-256 (hex) do token enviado por email';
COMMENT ON COLUMN password_reset_tokens.token_hash IS 'SHA-256 (hex) do token enviado por email';
