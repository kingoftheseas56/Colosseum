ALTER TABLE accounts
    ADD COLUMN google_subject text,
    ADD CONSTRAINT accounts_google_subject_key UNIQUE (google_subject),
    ADD CONSTRAINT accounts_credential_ck
        CHECK (password_hash <> '' OR google_subject IS NOT NULL);

CREATE TABLE google_auth_challenges (
    nonce_hash bytea PRIMARY KEY,
    device_install_id uuid NOT NULL,
    purpose text NOT NULL,
    platform text NOT NULL,
    expires_at timestamptz NOT NULL
);

CREATE INDEX google_auth_challenges_expiry_idx ON google_auth_challenges (expires_at);
