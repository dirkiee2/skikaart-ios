import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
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

// Vaste kaartsoftware in de app, zonder externe scripts in de WebView met groepsgegevens.
const read = file => readFileSync(resolve(root, file), 'utf8');
const lib = 'node_modules/maplibre-gl/';
const js = read(lib+'dist/maplibre-gl.js').replace(/^\/\/# sourceMappingURL=.*$/gm,'');
const css = read(lib+'dist/maplibre-gl.css');
if (/<\/script/i.test(js) || /<\/style/i.test(css)) throw Error('Ongeldig kaartbestand');
writeFileSync(resolve(dirname(outfile),'MapEngine.txt'), '<style>'+css+'</style>\n<script>\n'+js+'\n</script>');
const licenses = ['maplibre-gl','@mapbox/vector-tile','pbf'].map(name=>{
  const dir='node_modules/'+name+'/';
  const file=['LICENSE.txt','LICENSE','LICENSE.md'].find(f=>existsSync(resolve(root,dir+f)));
  return name+'\n'+read(dir+file);
});
writeFileSync(resolve(dirname(outfile),'SourceNotices.txt'), [read('apple/core/attribution.txt'),...licenses].join('\n\n'));
