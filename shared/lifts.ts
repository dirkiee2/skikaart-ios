// Gekopieerd uit Ski-app/src/lifts.ts — niet hier aanpassen, maar daar en opnieuw syncen.
const LIFT_TYPE_LABELS: Record<string, string> = {
  cable_car: "Kabelbaan",
  gondola: "Gondelbaan",
  mixed_lift: "Combibaan",
  chair_lift: "Stoeltjeslift",
  drag_lift: "Sleeplift",
  "t-bar": "Ankerlift",
  "j-bar": "Sleeplift",
  platter: "Schotellift",
  rope_tow: "Touwlift",
  magic_carpet: "Lopende band",
  funicular: "Kabeltrein",
};

/** Lifttypes die we tonen; goederenliften, ziplines e.d. laten we weg. */
export const SHOWN_LIFT_TYPES = new Set(Object.keys(LIFT_TYPE_LABELS));

export function liftTypeLabel(type: string, occupancy?: number | null): string {
  const base = LIFT_TYPE_LABELS[type] ?? "Lift";
  if (occupancy && (type === "chair_lift" || type === "gondola" || type === "mixed_lift")) {
    return `${base}, ${occupancy} personen`;
  }
  return base;
}

/** Lifttypes die je zittend of staand in een cabine/stoel neemt (dikkere lijn op de kaart). */
export const MAJOR_LIFT_TYPES = ["cable_car", "gondola", "mixed_lift", "chair_lift", "funicular"];
