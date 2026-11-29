import { createHash, createPrivateKey, createPublicKey, sign } from "node:crypto";
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(fileURLToPath(import.meta.url));
const [archive, keyPath] = process.argv.slice(2);
if (!archive || !keyPath) throw new Error("Usage: node sign.mjs <package.zip> <private-key.pem>");

const key = createPrivateKey(readFileSync(keyPath));
const trustedKey = "27869716d37b1df1c34f1c34cec06ebf71802aa085359137f35b6b46615c1889";
if (key.asymmetricKeyType !== "ed25519"
    || createPublicKey(key).export({ type: "spki", format: "der" }).subarray(-32).toString("hex") !== trustedKey)
  throw new Error("The key does not match the application trust pin.");

const { version } = JSON.parse(readFileSync(join(root, "release-inputs.json"), "utf8"));
if (!/^20\d{2}\.(?:[1-9]|1[0-2])\.(?:[1-9]|[12]\d|3[01])\.[1-9]\d{0,5}$/.test(version))
  throw new Error("Invalid package version.");
const data = readFileSync(archive);
const size = data.length;
if (!size || size > 25 * 1024 * 1024) throw new Error("Package exceeds the Workers asset limit.");
const id = "colosseum.vinyl.ytdlp";
const sha256 = createHash("sha256").update(data).digest("hex");
const payload = Buffer.from(`${id}/v1\n${version}\n${sha256}\n${size}\n`);
const signature = sign(null, payload, key).toString("base64");

const assets = join(root, "public");
mkdirSync(join(assets, "packages"), { recursive: true });
copyFileSync(archive, join(assets, "packages", `${sha256}.zip`));
writeFileSync(join(assets, "manifest.json"), JSON.stringify({ id, version, sha256, size, signature }) + "\n");
