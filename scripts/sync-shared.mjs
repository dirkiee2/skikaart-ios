// Kopieert de gedeelde rekencode van de web-app (repo Ski-app, map src/) naar shared/.
// Gebruik: node scripts/sync-shared.mjs <pad-naar-Ski-app>
import { cpSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";

const FILES = [
  "types.ts",
  "difficulty.ts",
  "lifts.ts",
  "share.ts",
  "ui/format.ts",
  "data/elevation.ts",
  "data/groups.ts",
  "data/routing.ts",
  "data/skiAreas.ts",
  "data/multiArea.ts",
  "data/pois.ts",
  "data/offline.ts",
  "map/style.ts",
  "map/skiLayers.ts",
  "map/flyPath.ts",
  "ui/profileShape.ts",
  "ui/labels.ts",
];
/** Waar de web-app (en haar data) online staat: één plek, in apple/Skikaart/Theme/AppTheme.swift. */
const WEB_BASE = /webBase = URL\(string: "([^"]+)"\)/.exec(
  readFileSync("apple/Skikaart/Theme/AppTheme.swift", "utf8"),
)[1];
const src = join(process.argv[2] ?? "../Ski-app", "src");
for (const f of FILES) {
  const to = join("shared", f);
  mkdirSync(dirname(to), { recursive: true });
  cpSync(join(src, f), to);
  // Typen uit maplibre-gl (web) bestaan hier niet: die komen uit de style-spec.
  let shim = relative(dirname(to), "shared/maplibre-types");
  if (!shim.startsWith(".")) shim = `./${shim}`;
  const text = readFileSync(to, "utf8")
    .replace(/from "maplibre-gl"/g, `from "${shim}"`)
    // Vite-variabelen bestaan niet in React Native.
    .replace(/import\.meta\.env\.BASE_URL/g, JSON.stringify(WEB_BASE))
    .replace(/import\.meta\.env\.DEV/g, "__DEV__");
  writeFileSync(to, `// Gekopieerd uit Ski-app/src/${f} — niet hier aanpassen, maar daar en opnieuw syncen.\n${text}`);
}
console.log(`${FILES.length} bestanden gekopieerd naar shared/`);
