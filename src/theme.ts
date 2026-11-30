/** Kleuren en maten, gelijk aan de web-app (src/styles.css). */
export const C = {
  ink: "#12263c",
  ink2: "#37495e",
  ink3: "#526478",
  paper: "#ffffff",
  surface: "#f4f7fa",
  snow: "#eef3f8",
  line: "#dde5ee",
  track: "#e8eef4",
  focus: "#1a66d1",
  ok: "#147037",
  okBg: "#e6f5ec",
  warn: "#7c4308",
  warnBg: "#fef3e4",
  danger: "#d8283a",
  glass: "rgba(255,255,255,0.94)",
} as const;

export const R = { card: 16, button: 13, chip: 18 } as const;

export const shadow = {
  shadowColor: "#12263c",
  shadowOpacity: 0.14,
  shadowRadius: 14,
  shadowOffset: { width: 0, height: 6 },
  elevation: 6,
} as const;

/** Waar de web-app en haar data (skigebieden, gebiedsbestanden, familieserver) online staan. */
export const WEB_BASE = "https://ski-app.dirkduijvenbode.workers.dev/";
