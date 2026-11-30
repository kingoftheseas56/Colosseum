ALTER TABLE accounts
    ADD COLUMN microsoft_subject text,
    ADD CONSTRAINT accounts_microsoft_subject_key UNIQUE (microsoft_subject),
    DROP CONSTRAINT accounts_credential_ck,
    ADD CONSTRAINT accounts_credential_ck
        CHECK (password_hash <> '' OR google_subject IS NOT NULL OR microsoft_subject IS NOT NULL);

CREATE TABLE microsoft_auth_attempts (
    state_hash bytea PRIMARY KEY,
    poll_hash bytea NOT NULL UNIQUE,
    device_install_id uuid NOT NULL,
    device_label text NOT NULL,
    platform text NOT NULL,
    session_id uuid,
    nonce text NOT NULL,
    code_verifier text NOT NULL,
    callback_claimed boolean NOT NULL,
    subject text,
    expires_at timestamptz NOT NULL
);

CREATE INDEX microsoft_auth_attempts_expiry_idx ON microsoft_auth_attempts (expires_at);
