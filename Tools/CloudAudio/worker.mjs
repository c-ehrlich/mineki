// Only the app's read key is accepted here. The bucket stays private.
const headers = {
  "Cache-Control": "private, no-store",
  "X-Content-Type-Options": "nosniff",
};

async function authorized(request, expected) {
  const match = /^Bearer ([a-f0-9]{64})$/.exec(request.headers.get("Authorization") ?? "");
  if (!match || !expected) return false;
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(match[1]));
  return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, "0")).join("") === expected;
}

export default {
  async fetch(request, env) {
    const error = status => new Response(null, { status, headers });
    if (!(await authorized(request, env.KEY_HASH))) return error(401);
    if (request.method !== "GET") return error(405);
    const { pathname } = new URL(request.url);
    if (pathname === "/v1/index") {
      const index = await env.AUDIO.get("v1/index.sqlite");
      if (!index) return error(503);
      return new Response(index.body, {
        headers: { ...headers, "Content-Type": "application/vnd.sqlite3", "Content-Length": String(index.size) },
      });
    }

    const parts = /^\/v1\/clips\/([a-f0-9]{64})\/(\d{1,9})\/(\d{1,7})$/.exec(pathname);
    if (!parts) return error(404);
    const [, pack, start, size] = parts;
    const offset = Number(start), length = Number(size);
    if (!length || length > 4 * 1024 * 1024) return error(400);
    const clip = await env.AUDIO.get("v1/" + pack, { range: { offset, length } });
    if (!clip || offset + length > clip.size) return error(404);
    return new Response(clip.body, {
      headers: { ...headers, "Content-Type": "audio/mpeg", "Content-Length": String(length) },
    });
  },
};
