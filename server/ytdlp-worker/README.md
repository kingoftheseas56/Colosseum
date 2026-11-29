# Vinyl yt-dlp delivery

The Worker publishes a signed manifest at `/manifest.json` and an immutable package at
`/packages/<sha256>.zip`. Keep earlier package assets in the deployment directory so
clients that fetched a previous manifest can finish downloading it. The Worker serves
release files only. Vinyl runs the resolver with its local Python runtime.

The archive contains the yt-dlp and matching EJS pure-Python wheels and the approved
QuickJS-NG executables for Windows x64, Linux x64/arm64 and macOS x64/arm64. The package
builder checks the pinned upstream SHA-256 values and preserves the upstream notices.
The app's embedded Ed25519 public key pins the dedicated add-on signing identity.

Update the versions and hashes in `release-inputs.json`. Increase the fourth version
component for a packaging-only update. Build and sign in a maintainer environment
with the private key stored outside this repository and outside Cloudflare.

```sh
python package.py /path/to/yt-dlp.zip
node sign.mjs /path/to/yt-dlp.zip /private/path/ed25519.pem
node --test worker.test.mjs
npx --yes wrangler@4.150.0 deploy --dry-run
npx --yes wrangler@4.150.0 deploy
```

The signature covers the UTF-8 string `colosseum.vinyl.ytdlp/v1\n<version>\n<sha256>\n<size>\n`.
The package uses relative, digest-addressed URLs on the same origin. Installation uses
an atomic local index that references the verified current and prior artifacts.
Colosseum checks for updates after startup and every six hours when the add-on is
already installed. An update can also be requested from the Essentials card.
The client recovers the verified previous package if the active package is damaged.
To publish a rollback to all clients, sign the previous archive under a newer
package version and deploy it as usual.
