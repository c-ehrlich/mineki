import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import test from "node:test";
import worker from "./worker.mjs";

const key = "e".repeat(64);
const hash = value => createHash("sha256").update(value).digest("hex");
const thai = { language: "th", word: "แมว", sources: ["paiboon"] };

function call(get, value, path = "audio", token = key) {
  const body = value && JSON.stringify(value);
  return worker.fetch(new Request("https://example.com/v1/" + path, {
    method: body ? "POST" : "GET", body,
    headers: { Authorization: "Bearer " + token, "Content-Type": "application/json",
      "Content-Length": String(body ? Buffer.byteLength(body) : 0) },
  }), { KEY_HASH: hash(key), AUDIO: { get } });
}

test("authentication and validation run before storage", async () => {
  const get = () => assert.fail("unexpected storage read");
  assert.equal((await call(get, thai, "audio", "0".repeat(64))).status, 401);
  assert.equal((await call(get, null, "sources", "")).status, 401);
  assert.equal((await call(get, null, "index")).status, 404);
  assert.equal((await call(get, null, "clips/" + key + "/0/3")).status, 404);
  assert.equal((await call(get, null)).status, 405);
  for (const invalid of [{ word: "" }, { language: "de" }, { sources: [] }, { reading: 42 }]) {
    assert.equal((await call(get, { ...thai, ...invalid })).status, 400);
  }
});

test("read real compiler output, respect ordering and distinguish misses from failures", async t => {
  const dir = mkdtempSync(tmpdir() + "/mineki-test-");
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const args = [];
  for (const [language, id, word, reading] of [
    ["th", "paiboon", "แมว", ""], ["th", "second", "แมว", ""],
    ["ja", "nhk16", "が", "が"], ["ja", "jpod", "が", ""], ["en", "us", "hello", ""],
  ]) {
    writeFileSync(dir + "/" + id + ".mp3", id);
    const path = dir + "/" + id + ".tsv";
    writeFileSync(path, "word\treading\tfile\n" + [word, reading, id + ".mp3"].join("\t"));
    args.push("--source", language, id, path);
  }
  const script = name => fileURLToPath(new URL(name + ".py", import.meta.url));
  execFileSync("python3", ["-B", script("pack"), dir, ...args]);
  execFileSync("python3", ["-B", script("lookup"), dir + "/index.sqlite", dir]);
  const get = (name, options) => {
    const bytes = readFileSync(dir + "/" + name.slice(3));
    const range = options?.range;
    const body = range ? bytes.subarray(range.offset, range.offset + range.length) : bytes;
    return { body, size: bytes.length, json: () => JSON.parse(body) };
  };
  const list = await call(get, null, "sources");
  assert.deepEqual(await list.json(), { th: ["paiboon", "second"], ja: ["nhk16", "jpod"], en: ["us"] });
  for (const [input, expected] of [
    [thai, "paiboon"],
    [{ ...thai, sources: ["second", "paiboon"] }, "second"],
    [{ ...thai, sources: ["missing", "paiboon"] }, "paiboon"],
    [{ language: "ja", word: "か\u3099", reading: "が", sources: ["nhk16", "jpod"] }, "nhk16"],
    [{ language: "ja", word: "が", reading: "other", sources: ["nhk16", "jpod"] }, "jpod"],
    [{ language: "en", word: "Hello", reading: "ignored", sources: ["us"] }, "us"],
  ]) {
    const response = await call(get, input);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get("Content-Type"), "audio/mpeg");
    assert.equal(response.headers.get("X-Audio-SHA256"), hash(expected));
    assert.equal(await response.text(), expected);
  }
  assert.equal((await call(get, { ...thai, word: "missing" })).status, 204);
  assert.equal((await call(get, { ...thai, sources: ["us"] })).status, 204);
  assert.equal((await call(() => null, thai)).status, 503);
  const packs = Object.values(get("v1/lookup.json").json().packs);
  assert.equal((await call((name, opts) => packs.includes(name.slice(3)) ? null : get(name, opts), thai)).status, 503);
});
