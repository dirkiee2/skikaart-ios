// Gekopieerd uit Ski-app/src/difficulty.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { ExpressionSpecification } from "./maplibre-types";
import type { Difficulty, RunConvention } from "./types";

export const PISTE_COLORS = {
  green: "#1f9a4b",
  blue: "#1f6fd6",
  red: "#d8283a",
  black: "#15191e",
  orange: "#ea7a12",
  grey: "#8793a0",
} as const;

export type PisteColor = keyof typeof PISTE_COLORS;
/** Vorm van het bordje langs de piste. */
export type MarkerShape = "disc" | "circle" | "square" | "diamond" | "double-diamond";

interface DifficultyStyle {
  color: PisteColor;
  shape: MarkerShape;
  label: string;
}

const EUROPE: Record<Difficulty, DifficultyStyle> = {
  novice: { color: "green", shape: "disc", label: "Groen" },
  easy: { color: "blue", shape: "disc", label: "Blauw" },
  intermediate: { color: "red", shape: "disc", label: "Rood" },
  advanced: { color: "black", shape: "disc", label: "Zwart" },
  expert: { color: "black", shape: "disc", label: "Zwart, zeer steil" },
  freeride: { color: "orange", shape: "disc", label: "Skiroute" },
  extreme: { color: "orange", shape: "disc", label: "Extreme skiroute" },
  other: { color: "grey", shape: "disc", label: "Overig" },
};

const NORTH_AMERICA: Record<Difficulty, DifficultyStyle> = {
  novice: { color: "green", shape: "circle", label: "Groen, beginners" },
  easy: { color: "green", shape: "circle", label: "Groen" },
  intermediate: { color: "blue", shape: "square", label: "Blauw" },
  advanced: { color: "black", shape: "diamond", label: "Zwart" },
  expert: { color: "black", shape: "double-diamond", label: "Dubbel zwart" },
  freeride: { color: "orange", shape: "diamond", label: "Off-piste" },
  extreme: { color: "orange", shape: "double-diamond", label: "Extreem terrein" },
  other: { color: "grey", shape: "circle", label: "Overig" },
};

const JAPAN: Record<Difficulty, DifficultyStyle> = {
  novice: { color: "green", shape: "disc", label: "Groen, beginners" },
  easy: { color: "green", shape: "disc", label: "Groen" },
  intermediate: { color: "red", shape: "disc", label: "Rood" },
  advanced: { color: "black", shape: "disc", label: "Zwart" },
  expert: { color: "black", shape: "disc", label: "Zwart, zeer steil" },
  freeride: { color: "orange", shape: "disc", label: "Off-piste" },
  extreme: { color: "orange", shape: "disc", label: "Extreem terrein" },
  other: { color: "grey", shape: "disc", label: "Overig" },
};

const UNKNOWN: DifficultyStyle = { color: "grey", shape: "disc", label: "Onbekend" };

export const DIFFICULTY_ORDER: Difficulty[] = [
  "novice",
  "easy",
  "intermediate",
  "advanced",
  "expert",
  "freeride",
  "extreme",
  "other",
];

const TABLES: Record<RunConvention, Record<Difficulty, DifficultyStyle>> = {
  e: EUROPE,
  n: NORTH_AMERICA,
  j: JAPAN,
};

export function difficultyStyle(d: Difficulty | "unknown", convention: RunConvention): DifficultyStyle {
  if (d === "unknown") return UNKNOWN;
  return TABLES[convention][d];
}

export function difficultyHex(d: Difficulty | "unknown", convention: RunConvention): string {
  return PISTE_COLORS[difficultyStyle(d, convention).color];
}

/** MapLibre-expressie die de pistekleur kiest op basis van `difficulty`. */
export function difficultyColorExpression(convention: RunConvention): ExpressionSpecification {
  const expr: unknown[] = ["match", ["get", "difficulty"]];
  for (const d of DIFFICULTY_ORDER) expr.push(d, difficultyHex(d, convention));
  expr.push(PISTE_COLORS.grey);
  return expr as ExpressionSpecification;
}

const KNOWN = new Set<string>(DIFFICULTY_ORDER);

/** Zet een OSM `piste:difficulty`-waarde om naar een bekende moeilijkheid. */
export function normalizeDifficulty(value: string | undefined): Difficulty | "unknown" {
  if (!value) return "unknown";
  const v = value.trim().toLowerCase();
  return KNOWN.has(v) ? (v as Difficulty) : "unknown";
}
