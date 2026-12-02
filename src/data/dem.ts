import UPNG from "upng-js";
import { DEM_TILE_URL, DEM_ZOOM, DemSampler, rgbaToHeights } from "../../shared/data/elevation";
import { readBytes, writeBytes } from "./storage";

/** Hoogtetegel (Terrarium-PNG) naar hoogtes; tegels blijven op het toestel bewaard. */
async function loadTile(z: number, x: number, y: number): Promise<Float32Array> {
  const name = `dem/${z}-${x}-${y}.png`;
  let bytes = await readBytes(name);
  if (!bytes) {
    const res = await fetch(DEM_TILE_URL.replace("{z}", String(z)).replace("{x}", String(x)).replace("{y}", String(y)));
    if (!res.ok) throw new Error(`Hoogtetegel ${res.status}`);
    bytes = new Uint8Array(await res.arrayBuffer());
    await writeBytes(name, bytes);
  }
  const img = UPNG.decode(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer);
  const rgba = new Uint8Array(UPNG.toRGBA8(img)[0]);
  return rgbaToHeights(rgba);
}

export const elevationSampler = new DemSampler(loadTile, DEM_ZOOM);
