/**
 * Minimale polyfills voor een kale JavaScriptCore-context (`JSContext` op iOS).
 * Moet als allereerste module geïmporteerd worden, nog vóór `pbf` (`TextDecoder`) en `shared/share.ts` (`URLSearchParams`).
 */

const g = globalThis as Record<string, unknown>;

if (typeof g.console === "undefined") {
  g.console = {
    log: () => {},
    warn: () => {},
    error: () => {},
    info: () => {},
    debug: () => {},
  };
}

if (typeof g.TextDecoder === "undefined") {
  class MinimalTextDecoder {
    decode(input?: ArrayBuffer | ArrayBufferView): string {
      if (!input) return "";
      const bytes =
        input instanceof Uint8Array
          ? input
          : ArrayBuffer.isView(input)
            ? new Uint8Array(input.buffer, input.byteOffset, input.byteLength)
            : new Uint8Array(input);
      let out = "";
      let i = 0;
      const len = bytes.length;
      while (i < len) {
        const c = bytes[i++];
        if (c < 0x80) {
          out += String.fromCharCode(c);
        } else if ((c & 0xe0) === 0xc0 && i < len) {
          const c2 = bytes[i++];
          out += String.fromCharCode(((c & 0x1f) << 6) | (c2 & 0x3f));
        } else if ((c & 0xf0) === 0xe0 && i + 1 < len) {
          const c2 = bytes[i++];
          const c3 = bytes[i++];
          out += String.fromCharCode(((c & 0x0f) << 12) | ((c2 & 0x3f) << 6) | (c3 & 0x3f));
        } else if ((c & 0xf8) === 0xf0 && i + 2 < len) {
          const c2 = bytes[i++];
          const c3 = bytes[i++];
          const c4 = bytes[i++];
          const cp = (((c & 0x07) << 18) | ((c2 & 0x3f) << 12) | ((c3 & 0x3f) << 6) | (c4 & 0x3f)) - 0x10000;
          out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
        } else {
          out += "\ufffd";
        }
      }
      return out;
    }
  }
  g.TextDecoder = MinimalTextDecoder;
}

if (typeof g.URLSearchParams === "undefined") {
  const encodeComponent = (s: string) =>
    encodeURIComponent(s)
      .replace(/%20/g, "+")
      .replace(/[!'()*]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);

  const decodeComponent = (s: string) => {
    try {
      return decodeURIComponent(s.replace(/\+/g, " "));
    } catch {
      return s.replace(/\+/g, " ");
    }
  };

  class MinimalURLSearchParams {
    private entriesList: [string, string][] = [];

    constructor(init?: string) {
      if (typeof init === "string" && init.length > 0) {
        const raw = init.startsWith("?") ? init.slice(1) : init;
        for (const part of raw.split("&")) {
          if (!part) continue;
          const eq = part.indexOf("=");
          if (eq === -1) this.entriesList.push([decodeComponent(part), ""]);
          else this.entriesList.push([decodeComponent(part.slice(0, eq)), decodeComponent(part.slice(eq + 1))]);
        }
      }
    }

    get(name: string): string | null {
      for (const [k, v] of this.entriesList) if (k === name) return v;
      return null;
    }

    set(name: string, value: string): void {
      const str = String(value);
      let replaced = false;
      const next: [string, string][] = [];
      for (const [k, v] of this.entriesList) {
        if (k === name) {
          if (!replaced) {
            next.push([k, str]);
            replaced = true;
          }
        } else {
          next.push([k, v]);
        }
      }
      if (!replaced) next.push([name, str]);
      this.entriesList = next;
    }

    toString(): string {
      return this.entriesList.map(([k, v]) => `${encodeComponent(k)}=${encodeComponent(v)}`).join("&");
    }
  }

  g.URLSearchParams = MinimalURLSearchParams;
}

const B64_LOOKUP = new Uint8Array(128).fill(255);
const B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
for (let i = 0; i < B64_CHARS.length; i++) B64_LOOKUP[B64_CHARS.charCodeAt(i)] = i;

/** Pure-JS base64-decoder zodat Swift binaire tegeldata zonder afhankelijkheden kan doorgeven. */
export function base64ToBytes(b64: string): Uint8Array {
  const clean = b64.replace(/[^A-Za-z0-9+/=]/g, "");
  let pad = 0;
  if (clean.endsWith("==")) pad = 2;
  else if (clean.endsWith("=")) pad = 1;
  const out = new Uint8Array((clean.length * 3) / 4 - pad);
  let p = 0;
  for (let i = 0; i < clean.length; i += 4) {
    const a = B64_LOOKUP[clean.charCodeAt(i)] ?? 0;
    const b = B64_LOOKUP[clean.charCodeAt(i + 1)] ?? 0;
    const c = B64_LOOKUP[clean.charCodeAt(i + 2)] ?? 0;
    const d = B64_LOOKUP[clean.charCodeAt(i + 3)] ?? 0;
    const triple = (a << 18) | (b << 12) | (c << 6) | d;
    if (p < out.length) out[p++] = (triple >> 16) & 0xff;
    if (p < out.length) out[p++] = (triple >> 8) & 0xff;
    if (p < out.length) out[p++] = triple & 0xff;
  }
  return out;
}
