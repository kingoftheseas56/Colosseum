import assert from "node:assert/strict";
import { createHash, createPublicKey, verify } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";
import worker from "./worker.mjs";

const origin = "https://colosseum-ytdlp.example";
const manifest = JSON.parse(readFileSync(new URL("./public/manifest.json", import.meta.url)));

test("manifest revalidates and unsupported requests fail", async () => {
  const env = { ASSETS: { fetch: async () => Response.json(manifest) } };
  const response = await worker.fetch(new Request(origin + "/manifest.json"), env);
  assert.equal(response.headers.get("Cache-Control"), "no-store");
  assert.deepEqual(await response.json(), manifest);
  assert.equal((await worker.fetch(new Request(origin + "/manifest.json", { method: "POST" }), env)).status, 405);
  assert.equal((await worker.fetch(new Request(origin + "/resolve"), env)).status, 404);
});

test("release bytes match the signed manifest and app trust pin", () => {
  const data = readFileSync(new URL(`./public/packages/${manifest.sha256}.zip`, import.meta.url));
  assert.equal(data.length, manifest.size);
  assert.equal(createHash("sha256").update(data).digest("hex"), manifest.sha256);
  const source = readFileSync(new URL("../../native/vinyl/VinylResolverAddon.cpp", import.meta.url), "utf8");
  const pin = source.match(/QByteArray::fromHex\("([a-f0-9]{64})"\)/)[1];
  const key = createPublicKey({
    key: Buffer.from("302a300506032b6570032100" + pin, "hex"), type: "spki", format: "der",
  });
  const message = Buffer.from(`${manifest.id}/v1\n${manifest.version}\n${manifest.sha256}\n${manifest.size}\n`);
  const signature = Buffer.from(manifest.signature, "base64");
  assert.ok(verify(null, message, key, signature));
  assert.equal(verify(null, Buffer.concat([message, Buffer.from("tampered")]), key, signature), false);
});
