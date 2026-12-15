// Only the app's read key is accepted here. The bucket stays private.
const headers = {
  "Cache-Control": "private, no-store",
  "X-Content-Type-Options": "nosniff",
};
const empty = status => new Response(null, { status, headers });
const sha256 = text => crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));

async function authorized(request, expected) {
  const match = /^Bearer ([a-f0-9]{64})$/.exec(request.headers.get("Authorization") ?? "");
  if (!match || !expected) return false;
  const digest = await sha256(match[1]);
  return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("") === expected;
}

async function query(request) {
  if (request.headers.get("Content-Type")?.split(";")[0] !== "application/json") return null;
  const size = Number(request.headers.get("Content-Length"));
  if (!size || size > 16384) return null;
  const value = await request.json().catch(() => null);
  if (!value) return null;
  const { language, word, reading, sources } = value;
  if (!["th", "ja", "en"].includes(language) || typeof word !== "string" || !word.trim() ||
      (reading != null && typeof reading !== "string") ||
      !Array.isArray(sources) || !sources.length ||
      !sources.every(id => typeof id === "string" && /^[a-z0-9][a-z0-9_-]*$/.test(id))) return null;
  const term = language === "en" ? word.toLowerCase() : word;
  return {
    key: language + ":" + term.normalize("NFC"),
    reading: language === "en" ? "" : (reading ?? "").normalize("NFC"),
    sources,
  };
}

async function lookup(bucket, catalog, { key, reading, sources }) {
  // Same two-byte hash prefix as lookup.py. Always match the complete key.
  const number = new DataView(await sha256(key)).getUint16(0) % catalog.pages.length;
  const page = catalog.pages[number];
  if (!page) return empty(204);
  const [file, offset, length] = page;
  const object = await bucket.get("v1/" + catalog.files[file], { range: { offset, length } });
  if (!object) return empty(503);
  const rows = (await object.json())[key];
  if (!rows) return empty(204);
  for (const source of sources) {
    const row = rows.find(([id, kana]) => id === source && (!reading || kana == null || kana === reading));
    if (!row) continue;
    const [, , pack, start, size, digest] = row;
    const clip = await bucket.get("v1/" + catalog.packs[pack], { range: { offset: start, length: size } });
    if (!clip || start + size > clip.size) return empty(503);
    return new Response(clip.body, {
      headers: { ...headers, "Content-Type": "audio/mpeg", "Content-Length": String(size),
        "X-Audio-SHA256": digest, "X-Audio-Source": source },
    });
  }
  return empty(204);
}

export default {
  async fetch(request, env) {
    if (!(await authorized(request, env.KEY_HASH))) return empty(401);
    const { pathname } = new URL(request.url);
    if (!["/v1/sources", "/v1/audio"].includes(pathname)) return empty(404);
    const audio = pathname === "/v1/audio";
    if (request.method !== (audio ? "POST" : "GET")) return empty(405);
    const input = audio ? await query(request) : null;
    if (audio && !input) return empty(400);
    try {
      const manifest = await env.AUDIO.get("v1/lookup.json");
      if (!manifest) return empty(503);
      const catalog = await manifest.json();
      if (!audio) return Response.json(catalog.sources, { headers });
      return await lookup(env.AUDIO, catalog, input);
    } catch {
      // Treat storage failures as retryable. Never log the submitted word.
      return empty(503);
    }
  },
};
