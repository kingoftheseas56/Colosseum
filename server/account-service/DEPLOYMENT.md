# Colosseum Account Service operations

This document describes the checked-in release and operations contract. It does
not claim that a provider account, database, bucket, scheduler, or deployed
image exists.

## Current evidence boundary

The desktop source currently falls back to:

```text
https://colosseum-account-service.onrender.com
```

That URL is a client fallback observed in source and during the account review.
The repository contains no provider control-plane configuration, deployed image
SHA, database/backup receipt, secret inventory, or scheduler receipt. Any future
HTTP observation for `/healthz` or `/readyz` must be retained with its timestamp,
URL, image, and schema receipts before it can support an availability claim;
none is treated as a current deployment receipt here. No rollout is performed
by these instructions.

`fly.toml` remains historical reference material. This repository does not name
Cloud Run, Render, Fly, Neon, or another provider as a proven active hosting
target. Use the selected provider's current official documentation for its
container, secret, database, TLS, job, and monitoring setup.

## Release sequence

1. Provision PostgreSQL and, when uploaded avatars are enabled, an S3-compatible
   private bucket. Create a runtime database role without `CREATE`, `ALTER`, or
   `DROP` privileges and a separate migration role with the minimum DDL rights
   required for the forward-only migrations.
2. Store `DATABASE_URL` as the runtime connection string. Use the provider's
   pooled endpoint when the provider supplies one. Store the provider's direct
   endpoint separately as `MIGRATION_DATABASE_URL`; never pass that privileged
   value to the long-running service.
3. Store all service and storage credentials in provider secret storage. Do not
   put them in this repository, image layers, command logs, or diagnostic
   attributes.
4. Run the explicit migration job and wait for it to finish:

   ```text
   MIGRATION_DATABASE_URL=<direct privileged URL> /colosseum-account-migrate
   ```

   The command opens one direct PostgreSQL connection, holds the transactional
   advisory lock, and records canonical SHA-256 checksums. Runtime startup does
   not run DDL. Existing name-only migration rows receive a documented legacy
   baseline only after the physical schema contract passes; that baseline cannot
   prove the old SQL text.
5. Start the service with the runtime role and runtime secrets only:

   ```text
   COLOSSEUM_ACCOUNT_ENV=production
   DATABASE_URL=<pooled runtime URL>
   RECOVERY_HMAC_KEY=<provider secret>
   ABUSE_HMAC_KEY=<provider secret>
   SESSION_WRAP_KEY=<provider secret>
   SYNC_DATA_KEY=<provider secret>
   BUCKET_NAME=<private avatar bucket>
   AWS_ENDPOINT_URL_S3=<provider S3 endpoint>
   AWS_REGION=<provider region>
   /colosseum-account-service
   ```

   Production deployments using only built-in avatars may explicitly set
   `AVATAR_STORAGE=disabled` and omit the avatar bucket and endpoint. Otherwise,
   avatar storage is required; the bucket, endpoint, region, and provider
   credentials belong in secret or managed environment configuration. Missing
   or misspelled `AVATAR_STORAGE` values do not waive the storage requirement.
6. Bake or override the client endpoint only after the selected provider has
   supplied a deployment receipt and the service has passed the acceptance
   journey against that exact URL. The source fallback above remains a separate
   fact until then.

## Render public ingress

Set `TRUST_RENDER_PUBLIC_INGRESS=true` on a Render Free web service to
apply account rate limits to the client address supplied by Render's public
Cloudflare ingress. Free web services receive public ingress only. Disable
this setting before a move to a plan or topology that allows traffic to reach
the service directly or over a private network.

## Google sign-in

Coordinate the Google identity migration with the service rollout. The
previous image rejects the newer migration receipt, so rollback requires an
image that supports the same schema. The public clients use the existing
Colosseum session and recovery APIs.

Set `GOOGLE_DESKTOP_CLIENT_ID` to the Desktop OAuth client ID for Windows,
Linux, and macOS. Set `GOOGLE_ANDROID_WEB_CLIENT_ID` to the Web application
client ID that Android Credential Manager uses as its server audience. The signed Android package
also needs an Android OAuth client registered in the same Google Cloud
project with its package name and signing certificate SHA-1 fingerprint.
If the desktop OAuth client needs a secret for the token exchange, configure
`GOOGLE_DESKTOP_CLIENT_SECRET` in the service's secret storage.

Each client exposes Google sign-in only after its service availability check
succeeds. Test each supported platform against a staging database before
enabling the matching production client IDs. The backend stores the stable
Google subject and a digest of each short-lived challenge. Google ID tokens,
OAuth codes and Google client secrets must stay out of the database and logs.

## Microsoft sign-in

Register one Web application in Microsoft Entra that supports personal
Microsoft accounts. Use the HTTPS `/v1/microsoft/callback` URL of the
account service as the Web redirect URI. Configure all three settings
together in the account service environment.

- `MICROSOFT_CLIENT_ID` is the Application (client) ID.
- `MICROSOFT_CLIENT_SECRET` is the client secret Value.
- `MICROSOFT_REDIRECT_URI` is the exact registered Web redirect URI.

Apply migration `0012_microsoft_identity.sql` before deploying the new service
image. Windows and Android expose Microsoft in the provider picker after the
service reports availability. Verify first signup and repeat sign-in with a
personal Microsoft account in staging. The account service requests `openid`
and uses the verified subject to look up the Colosseum account.

## Schema and readiness contract

`/healthz` reports process health and does not query PostgreSQL. `/readyz` uses a
bounded database context and checks both connectivity and the exact supported
schema: every embedded migration must be present, no future migration may be
recorded, every checksum must match, and the required columns, types, validated
keys, foreign-key delete actions, and checks must exist. A missing, future,
drifted, or still-baseline-only schema returns HTTP 503.

Use /healthz for recurring provider probes (Render Health Check Path).
Startup checks the schema before listening. Verify /readyz after deployment
and during diagnostics with a 20-second client timeout. Alert on failure.
Frequent /readyz probes keep an idle database awake. The 20-second monitor timeout is an
operator setting; the service keeps a shorter internal database deadline so a
slow provider cannot tie up request workers.

Schema changes are forward-only and use expand/contract. Run the migration job
before changing the service image. Keep the advisory lock and inspect the job's
exit status. A failed transaction must leave no partial migration receipt.
Rollback means deploying a schema-compatible image or completing a forward
compatibility migration; the service must not perform automatic down-migrations.

## Idle approval and sync reads

Set `SINGLE_INSTANCE_IDLE_POLLS=true` only when one service process owns
all account writes. Disable it before adding replicas or external writers.
An empty long approval poll or sync pull can be reused for the same bearer
and URL until access expiry. The process stores only digests and expiration
times. Mutating requests clear these entries and wake waiting approvals.
A direct database change or another process cannot notify this process.
Restart after emergency out-of-band revocations. Omit the setting to use
database checks on every request. `idle_hit` marks reused empty results.

## Scale-to-zero maintenance

Each minute the service checks local pool statistics. Startup and subsequent
database use allow a bounded cleanup pass. Idle ticks skip SQL, so pending
work can wait until traffic resumes. This best-effort fallback is
not a durable schedule when instances scale to zero. Configure the chosen
provider's external job/scheduler to invoke the bounded maintenance binary:

```text
DATABASE_URL=<runtime URL> /colosseum-account-maintenance \
  --timeout=20s --avatar-limit=25 --batch-size=100
```

`MAINTENANCE_DATABASE_URL` can point at a provider-approved maintenance endpoint
when it should differ from `DATABASE_URL`. The command requires no session,
recovery, abuse, or sync encryption secrets. One invocation attempts due avatar
cleanup, expired authentication-rate event pruning, security challenge/retry
maintenance, up to 100 rows per table of old sync-version pruning, and bounded
export-snapshot item/parent plus deletion-receipt pruning under the supplied
deadline after the same read-only schema compatibility gate used by the service.
The `--batch-size` value bounds each retention pass, including lifecycle child
rows before their snapshot parent. A non-zero exit is an actionable scheduler
failure; this repository does not pretend that a scheduler is already
configured.

Activity retention, compaction, and native Activity scale remain a later
protocol/native slice. The maintenance command does not delete immutable
Activity facts or claim to solve that work.

## Operational diagnostics

Each HTTP response carries a generated `X-Request-ID`. Structured request logs
contain only a fixed operation label, status, latency in milliseconds, request
ID, and a stable error class. They never include bearer tokens, passwords,
account payloads, raw PostgreSQL errors, connection strings, object keys, or
provider credentials. The API error body remains the stable user-safe error
contract.

Keep provider logs, migration-job status, `/healthz` and `/readyz` checks, and
database backup/restore evidence together for the exact image and schema receipt
under review. None of those receipts are present in this source tree today.
