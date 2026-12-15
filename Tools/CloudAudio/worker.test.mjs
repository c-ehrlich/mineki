import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import worker from "./worker.mjs";

const key = "e".repeat(64);
const pack = "4".repeat(64);
const hash = createHash("sha256").update(key).digest("hex");
function fetchAudio(path, get, token = key, method = "GET") {
  return worker.fetch(new Request("https://example.com/v1/" + path, {
    method, headers: { Authorization: "Bearer " + token },
  }), { KEY_HASH: hash, AUDIO: { get } });
}

test("authorization and path checks run before storage", async () => {
  assert.equal((await fetchAudio("index", assert.fail, "a".repeat(64))).status, 401);
  assert.equal((await fetchAudio("index", assert.fail, "", "PUT")).status, 401);
  assert.equal((await fetchAudio("index", assert.fail, key, "POST")).status, 405);
  assert.equal((await fetchAudio("clips/other/0/1", assert.fail)).status, 404);
  assert.equal((await fetchAudio("clips/" + pack + "/0/4194305", assert.fail)).status, 400);
});

test("fixed index and bounded range reads only", async () => {
  const index = await fetchAudio("index", name => {
    assert.equal(name, "v1/index.sqlite");
    return { body: "db", size: 2 };
  });
  assert.equal(await index.text(), "db");
  const audio = await fetchAudio("clips/" + pack + "/23/3", (name, options) => {
    assert.equal(name, "v1/" + pack);
    assert.deepEqual(options, { range: { offset: 23, length: 3 } });
    return { body: "mp3", size: 100 };
  });
  assert.equal(await audio.text(), "mp3");
  assert.equal(audio.headers.get("content-type"), "audio/mpeg");
  assert.equal((await fetchAudio("clips/" + pack + "/0/1", () => null)).status, 404);
  assert.equal((await fetchAudio("index", () => null)).status, 503);
});
