import { lstat, mkdir, readFile, realpath } from "node:fs/promises";
import { createRequire } from "node:module";
import { basename, dirname, isAbsolute, join } from "node:path";
import { pathToFileURL } from "node:url";
import { parseArgs } from "node:util";

export async function privateLocalR2Directory(storage, { create = false } = {}) {
  if (typeof storage !== "string" || !isAbsolute(storage)) {
    throw new TypeError("Use an absolute, private R2 directory owned by the current user");
  }
  const parent = await realpath(dirname(storage));
  const directory = join(parent, basename(storage));
  for (let current = directory; ; current = dirname(current)) {
    const git = await lstat(join(current, ".git")).catch(error => {
      if (error.code === "ENOENT") return null;
      throw error;
    });
    if (git) throw new TypeError("Keep the private R2 directory outside all Git worktrees");
    if (current === dirname(current)) break;
  }
  if (create) await mkdir(directory, { mode: 0o700, recursive: true });
  const info = await lstat(directory);
  if (!info.isDirectory() || info.uid !== process.getuid() || (info.mode & 0o077) !== 0) {
    throw new TypeError("Use a private directory owned by the current user for local R2");
  }
  return directory;
}

export async function startLocalLayeredWorker({ storage, apiPort, arabicManifestSHA256, record, outboundService }) {
  if (!Number.isInteger(apiPort) || apiPort < 1024 || apiPort > 65533 || !/^[a-f0-9]{64}$/.test(arabicManifestSHA256)) {
    throw new Error("Expected the local Convex API port and the exact Arabic manifest digest");
  }
  const directory = await privateLocalR2Directory(storage);
  const { Miniflare } = createRequire(import.meta.url)("miniflare");
  const controlPlane = "http://127.0.0.1:" + (apiPort + 1);
  const config = { controlPlane, arabicManifestSHA256 };
  return new Miniflare({
    cf: false, host: "127.0.0.1", port: apiPort + 2, r2Buckets: ["CONTENT"], r2Persist: directory,
    modules: [
      { type: "ESModule", path: "local.mjs", contents: `
        import { withLayeredDelivery } from "./layered-r2-origin.mjs";
        const denied = { fetch() { return new Response(null, { status: 404 }); } };
        const origin = withLayeredDelivery(denied, ${JSON.stringify(config)});
        export default { fetch(request, env, ctx) {
          if (!env.RECORD) return origin.fetch(request, env, ctx);
          const CONTENT = { async get(key) {
            const object = await env.CONTENT.get(key);
            await env.RECORD.fetch("https://local.invalid/" + (object?.size ?? 0));
            return object;
          } };
          return origin.fetch(request, { CONTENT }, ctx);
        } };
      ` },
      { type: "ESModule", path: "layered-r2-origin.mjs",
        contents: await readFile(new URL("./layered-r2-origin.mjs", import.meta.url), "utf8") },
    ],
    serviceBindings: record ? { RECORD: record } : {},
    outboundService: event => {
      if (event.method !== "POST" || !event.url.startsWith(controlPlane + "/content/layered-access/")) {
        throw new Error("Unexpected local grant destination");
      }
      if (outboundService) return outboundService(event);
      return fetch(event.url, {
        method: "POST", headers: { Authorization: event.headers.get("Authorization") },
        redirect: "error", signal: AbortSignal.timeout(3000),
      });
    },
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.umask(0o077);
  const { values } = parseArgs({ options: {
    "local-r2": { type: "string" }, "api-port": { type: "string" }, "arabic-manifest": { type: "string" },
  } });
  const worker = await startLocalLayeredWorker({
    storage: values["local-r2"], apiPort: Number(values["api-port"]), arabicManifestSHA256: values["arabic-manifest"],
  });
  try {
    process.stdout.write("Private layered origin listening on " + (await worker.ready).origin + "\n");
    await new Promise(done => {
      process.once("SIGINT", done);
      process.once("SIGTERM", done);
    });
  } finally {
    await worker.dispose();
  }
}
