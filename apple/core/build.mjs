import { mkdirSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "esbuild";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const outfile = resolve(root, "apple/Skikaart/Resources/SkiCore.js");

mkdirSync(dirname(outfile), { recursive: true });

await build({
  entryPoints: [resolve(here, "entry.ts")],
  outfile,
  bundle: true,
  format: "iife",
  platform: "neutral",
  mainFields: ["module", "main"],
  target: ["es2020"],
  minify: false,
  sourcemap: false,
  legalComments: "none",
});

console.log(`SkiCore.js geschreven naar ${outfile}`);
