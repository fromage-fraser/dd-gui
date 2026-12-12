import { lstat, readdir, realpath } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const ASSET_ROOTS = Object.freeze([
  "audio", "avatars", "compass", "custom_rooms", "environments", "items", "mobs", "maps",
]);
const ASSET_BASE = fileURLToPath(new URL("../../", import.meta.url));
const DEFAULT_LIMITS = Object.freeze({
  entries: 100000, files: 75000, bytes: 8 * 1024 * 1024, durationMs: 15000,
});
const ignoredReadErrors = new Set(["ENOENT", "ENOTDIR", "EACCES", "EPERM"]);
const byteOrder = (a, b) => Buffer.compare(a.name, b.name);

export async function buildAssetManifest(baseDirectory = ASSET_BASE, limits = DEFAULT_LIMITS) {
  const base = await realpath(path.resolve(baseDirectory));
  const deadline = performance.now() + limits.durationMs;
  let entriesSeen = 0;
  let filesSeen = 0;
  let byteLength = 0;
  const rows = [];
  const checkTime = () => {
    if (performance.now() > deadline) throw new Error("manifest time limit exceeded");
  };
  async function walk(relativeDirectory) {
    relativeDirectory = relativeDirectory.replaceAll("\\", "/");
    checkTime();
    const directory = path.join(base, relativeDirectory);
    let entries;
    try {
      const info = await lstat(directory, { bigint: true });
      if (info.isSymbolicLink() || !info.isDirectory()) return;
      if (await realpath(directory) !== directory) throw new Error("unexpected asset directory link");
      entries = await readdir(directory, { withFileTypes: true, encoding: "buffer" });
    } catch (error) {
      if (ignoredReadErrors.has(error.code)) return;
      throw error;
    }
    entriesSeen += entries.length;
    if (entriesSeen > limits.entries) throw new Error("manifest entry limit exceeded");
    entries.sort(byteOrder);
    for (let offset = 0; offset < entries.length; offset += 8) {
      checkTime();
      const batch = await Promise.all(entries.slice(offset, offset + 8).map(async (entry) => {
        const name = entry.name.toString("utf8");
        if (!Buffer.from(name, "utf8").equals(entry.name)) throw new Error("invalid UTF-8 asset filename");
        if (/[|\r\n\0]/u.test(name)) throw new Error("ambiguous manifest filename");
        const relative = relativeDirectory + "/" + name;
        try {
          return { relative, info: await lstat(path.join(base, relative), { bigint: true }) };
        } catch (error) {
          if (ignoredReadErrors.has(error.code)) return null;
          throw error;
        }
      }));
      for (const item of batch) {
        if (!item || item.info.isSymbolicLink()) continue;
        if (item.info.isDirectory()) {
          await walk(item.relative);
        } else if (item.info.isFile()) {
          if (++filesSeen > limits.files) throw new Error("manifest file limit exceeded");
          // Keep PHP's relative names and all regular-file membership, including ancillary files.
          const row = String(item.info.size) + "|" + item.relative.replaceAll("\\", "/") + "\n";
          byteLength += Buffer.byteLength(row, "utf8");
          if (byteLength > limits.bytes) throw new Error("manifest byte limit exceeded");
          rows.push(row);
        }
      }
    }
  }
  for (const root of ASSET_ROOTS) await walk(root);
  return Buffer.from(rows.join(""), "utf8");
}

export function createManifestCache({
  build = () => buildAssetManifest(),
  now = () => Date.now(),
  ttlMs = 30000,
} = {}) {
  let cached;
  let expiresAt = 0;
  let pending;
  return function getManifest() {
    if (cached && now() < expiresAt) return Promise.resolve(cached);
    if (!pending) {
      pending = Promise.resolve().then(build).then((body) => {
        cached = body;
        expiresAt = now() + ttlMs;
        return body;
      }).finally(() => { pending = undefined; });
    }
    return pending;
  };
}

export function createAssetManifestHandler(getManifest = createManifestCache()) {
  return async function assetManifest(req, res) {
    if (req.path !== "/asset-manifest") {
      res.statusCode = 404;
      res.end();
      return;
    }
    try {
      const body = await getManifest();
      res.statusCode = 200;
      res.setHeader("Content-Type", "text/plain; charset=UTF-8");
      res.setHeader("Cache-Control", "no-store");
      res.setHeader("X-Content-Type-Options", "nosniff");
      res.setHeader("Content-Length", String(body.length));
      res.end(req.method === "HEAD" ? undefined : body);
    } catch {
      const body = "Asset manifest temporarily unavailable.\n";
      res.statusCode = 503;
      res.setHeader("Content-Type", "text/plain; charset=UTF-8");
      res.setHeader("Cache-Control", "no-store");
      res.setHeader("Retry-After", "30");
      res.end(req.method === "HEAD" ? undefined : body);
    }
  };
}
