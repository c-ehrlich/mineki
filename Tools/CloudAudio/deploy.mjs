// Node 22+. Credentials are provided by the caller and never go into the Worker.
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { createHash } from "node:crypto";
import { mkdtemp, readFile, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";

const { CLOUDFLARE_ACCOUNT_ID: account, CLOUDFLARE_API_TOKEN: token } = process.env;
const bucket = "mineki-word-audio";
const script = "/workers/scripts/" + bucket;
const base = "https://api.cloudflare.com/client/v4/accounts/" + account;
const digest = value => createHash("sha256").update(value).digest("hex");

async function api(path, method = "GET", body) {
  if (!account || !token) throw Error("Set CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN");
  const headers = { Authorization: "Bearer " + token };
  if (typeof body === "string") headers["Content-Type"] = "application/json";
  const response = await fetch(base + path, { method, headers, body, redirect: "error" });
  const result = await response.json();
  if (!response.ok || !result.success) {
    throw Error(path + " HTTP " + response.status + " " + JSON.stringify(result.errors));
  }
  return result.result;
}

async function deploy(keyFile) {
  const key = (await readFile(keyFile, "utf8")).trim();
  if (!/^[0-9a-f]{64}$/.test(key)) throw Error("Expected a 32-byte hex app key");
  const form = new FormData();
  form.set("metadata", JSON.stringify({
    main_module: "worker.mjs", compatibility_date: "2025-06-01",
    bindings: [
      { type: "r2_bucket", name: "AUDIO", bucket_name: bucket },
      { type: "plain_text", name: "KEY_HASH", text: digest(key) },
    ],
  }));
  const source = await readFile(new URL("worker.mjs", import.meta.url));
  form.set("worker.mjs", new Blob([source], { type: "application/javascript+module" }), "worker.mjs");
  await api(script, "PUT", form);
  console.log("Worker deployed");
  await api(script + "/subdomain", "POST", JSON.stringify({ enabled: true, previews_enabled: false }));
  const { subdomain } = await api("/workers/subdomain");
  console.log("https://" + bucket + "." + subdomain + ".workers.dev");
}

async function upload(dir, name) {
  const data = await readFile(dir + "/" + name);
  if (name !== "lookup.json" && digest(data) !== name) throw Error("Corrupt pack " + name);
  for (let attempt = 0; ; attempt++) {
    try {
      await api("/r2/buckets/" + bucket + "/objects/v1/" + name, "PUT", data);
      console.log("Uploaded", name, data.length);
      return;
    } catch (error) {
      if (attempt === 4 || /HTTP 4(?!29)/.test(error.message)) throw error;
      await new Promise(resolve => setTimeout(resolve, 2000 * 2 ** attempt));
    }
  }
}

const [, , action, path] = process.argv;
switch (action) {
  case "create":
    await api("/r2/buckets", "POST", JSON.stringify({ name: bucket, storageClass: "Standard" }));
    break;
  case "worker": await deploy(path); break;
  case "packs": {
    const names = (await readdir(path)).filter(name => /^[a-f0-9]{64}$/.test(name));
    await Promise.all(Array.from({ length: 3 }, async () => {
      while (names.length) await upload(path, names.pop());
    }));
    break;
  }
  case "publish": {
    const compiler = fileURLToPath(new URL("lookup.py", import.meta.url));
    const dir = await mkdtemp(tmpdir() + "/mineki-lookup-");
    try {
      const inventory = execFileSync("python3", ["-B", compiler, path + "/index.sqlite", dir]);
      const { packs, languages, files } = JSON.parse(inventory);
      const objects = await api("/r2/buckets/" + bucket + "/objects?per_page=1000&prefix=v1%2F");
      const sizes = new Map(objects.map(object => [object.key, Number(object.size)]));
      for (const [name, size] of Object.entries(packs)) {
        if (sizes.get("v1/" + name) !== size) throw Error("Missing or incomplete pack " + name);
      }
      console.log("Verified all referenced packs", languages);
      await Promise.all(files.map(name => upload(dir, name)));
      // Switch all reads at once, only after every immutable object is available.
      await upload(dir, "lookup.json");
    } finally {
      await rm(dir, { recursive: true, force: true });
    }
    break;
  }
  default: throw Error("Expected create | worker KEY_FILE | packs DIRECTORY | publish DIRECTORY");
}
