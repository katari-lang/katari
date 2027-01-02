import { parse } from "smol-toml";
import type { Snapshot } from "../../packages/registry";

const base = "https://raw.githubusercontent.com/katari-lang/katari-registry/main/package-sets/";

async function read(path: string, signal: AbortSignal) {
  const response = await fetch(base + path, { signal, cache: "no-store" });
  if (!response.ok) throw Error("Registry unavailable");
  return parse(await response.text());
}

async function latestSnapshot(): Promise<Snapshot> {
  const signal = AbortSignal.timeout(6000);
  const { snapshots } = await read("index.toml", signal);
  const latest = Array.isArray(snapshots) ? snapshots.at(-1) : undefined;
  const name = typeof latest === "object" && "name" in latest ? latest.name : undefined;
  if (typeof name !== "string" || !/^snapshot-\d{4}-\d{2}-\d{2}-[a-f0-9]+$/.test(name))
    throw Error("Invalid registry index");
  const { katari_compiler: compiler, packages } = await read(`snapshots/${name}.toml`, signal);
  if (typeof compiler !== "string" || typeof packages !== "object" || Array.isArray(packages))
    throw Error("Invalid snapshot");
  const entries = Object.entries(packages).map(([id, entry]) => {
    if (
      typeof entry !== "object" ||
      !("version" in entry) ||
      !("repo" in entry) ||
      typeof entry.version !== "string" ||
      typeof entry.repo !== "string" ||
      !/^https:\/\/github\.com\/[a-z0-9-]+\/[\w.-]+$/i.test(entry.repo)
    )
      throw Error("Invalid registry entry");
    return { id, version: entry.version, repository: entry.repo };
  });
  return { name, compiler, entries };
}

export async function GET() {
  try {
    return Response.json(await latestSnapshot(), {
      headers: { "Cache-Control": "public, max-age=300, s-maxage=900" },
    });
  } catch {
    return Response.json({ error: "Registry unavailable" }, { status: 503 });
  }
}
