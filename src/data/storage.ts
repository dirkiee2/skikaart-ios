import { Directory, File, Paths } from "expo-file-system";

/**
 * Bestanden op het toestel: zo werkt een eerder geopend gebied ook zonder bereik op de berg.
 * Alles staat in de documentenmap van de app (blijft bewaard, iOS ruimt het niet op).
 */
const root = new Directory(Paths.document, "skikaart");

function ensureDir(dir: Directory): void {
  if (!dir.exists) dir.create({ intermediates: true, idempotent: true });
}

function fileFor(name: string): File {
  ensureDir(root);
  const parts = name.split("/");
  let dir = root;
  for (const p of parts.slice(0, -1)) {
    dir = new Directory(dir, p);
    ensureDir(dir);
  }
  return new File(dir, parts[parts.length - 1]);
}

export async function readJson<T>(name: string): Promise<T | null> {
  try {
    const f = fileFor(name);
    if (!f.exists) return null;
    return JSON.parse(await f.text()) as T;
  } catch {
    return null;
  }
}

export async function writeJson(name: string, value: unknown): Promise<void> {
  try {
    const f = fileFor(name);
    if (!f.exists) f.create({ overwrite: true });
    await f.write(JSON.stringify(value));
  } catch {
    /* vol of geen toegang: dan alleen in het geheugen */
  }
}

export async function readBytes(name: string): Promise<Uint8Array | null> {
  try {
    const f = fileFor(name);
    return f.exists ? await f.bytes() : null;
  } catch {
    return null;
  }
}

export async function writeBytes(name: string, bytes: Uint8Array): Promise<void> {
  try {
    const f = fileFor(name);
    if (!f.exists) f.create({ overwrite: true });
    await f.write(bytes);
  } catch {
    /* geen opslag: niet erg */
  }
}

export function removeFile(name: string): void {
  try {
    const f = fileFor(name);
    if (f.exists) f.delete();
  } catch {
    /* al weg */
  }
}

/**
 * JSON van internet, met een kopie op het toestel. Online: altijd vers (en de kopie bijwerken);
 * offline of bij een fout: de bewaarde kopie.
 */
export async function cachedJson<T>(url: string, name: string, timeoutMs = 12000): Promise<T> {
  try {
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), timeoutMs);
    const res = await fetch(url, { signal: ctrl.signal });
    clearTimeout(timer);
    if (!res.ok) throw new Error(`Status ${res.status}`);
    const data = (await res.json()) as T;
    await writeJson(name, data);
    return data;
  } catch (err) {
    const saved = await readJson<T>(name);
    if (saved) return saved;
    throw err;
  }
}
