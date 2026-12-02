import { createContext, createElement, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { AccessibilityInfo, Platform, useColorScheme, type ViewStyle } from "react-native";

/** Kleurenpalet voor lichte en donkere modus (Alpine Apple: neutrale iOS-chrome + alpenblauw accent). */
export interface Palette {
  ink: string;
  ink2: string;
  ink3: string;
  /** Achtergrond van het paneel (Inset Grouped contrast met kaarten). */
  sheet: string;
  /** Kaart- en lijstvlakken binnen het paneel. */
  paper: string;
  /** Subtiele invoer- en secundaire vlakken. */
  surface: string;
  /** Kaart- en modale achtergrond. */
  snow: string;
  line: string;
  track: string;
  segActive: string;
  grip: string;
  focus: string;
  primaryBg: string;
  primaryText: string;
  ok: string;
  okBg: string;
  okBorder: string;
  warn: string;
  warnBg: string;
  warnBorder: string;
  danger: string;
  dangerBg: string;
  dangerBorder: string;
  hardBg: string;
  glass: string;
  glassBorder: string;
  badgeRing: string;
  skeleton: string;
  steepness: readonly [string, string, string, string];
}

export const LIGHT: Palette = {
  ink: "#12263c",
  ink2: "#37495e",
  ink3: "#5c6f84",
  sheet: "#f2f5f9",
  paper: "#ffffff",
  surface: "#eaf0f6",
  snow: "#eef3f8",
  line: "rgba(18, 38, 60, 0.10)",
  track: "rgba(18, 38, 60, 0.075)",
  segActive: "#ffffff",
  grip: "rgba(18, 38, 60, 0.22)",
  focus: "#1a66d1",
  primaryBg: "#12263c",
  primaryText: "#ffffff",
  ok: "#147037",
  okBg: "#e4f5eb",
  okBorder: "#bfe3cb",
  warn: "#8a4a08",
  warnBg: "#fef2e2",
  warnBorder: "#f2cfa0",
  danger: "#d8283a",
  dangerBg: "#fdebec",
  dangerBorder: "#f3c9ce",
  hardBg: "#fff3f4",
  glass: "rgba(255, 255, 255, 0.96)",
  glassBorder: "rgba(255, 255, 255, 0.80)",
  badgeRing: "#ffffff",
  skeleton: "#dde5ef",
  steepness: ["#dfe7f0", "#a7bbd3", "#6a88ad", "#2c4a70"],
};

export const DARK: Palette = {
  ink: "#f1f5fa",
  ink2: "#b8c6d6",
  ink3: "#8597ad",
  sheet: "#0f161f",
  paper: "#18222f",
  surface: "#212e3e",
  snow: "#0f161f",
  line: "rgba(255, 255, 255, 0.10)",
  track: "rgba(255, 255, 255, 0.10)",
  segActive: "#2b3b4f",
  grip: "rgba(255, 255, 255, 0.28)",
  focus: "#4da3ff",
  primaryBg: "#4da3ff",
  primaryText: "#08111c",
  ok: "#3dd67c",
  okBg: "rgba(45, 190, 105, 0.16)",
  okBorder: "rgba(61, 214, 124, 0.32)",
  warn: "#f5b041",
  warnBg: "rgba(245, 176, 65, 0.16)",
  warnBorder: "rgba(245, 176, 65, 0.34)",
  danger: "#ff5c6c",
  dangerBg: "rgba(255, 92, 108, 0.16)",
  dangerBorder: "rgba(255, 92, 108, 0.34)",
  hardBg: "rgba(255, 92, 108, 0.12)",
  glass: "rgba(24, 34, 47, 0.96)",
  glassBorder: "rgba(255, 255, 255, 0.18)",
  badgeRing: "rgba(255, 255, 255, 0.28)",
  skeleton: "#243244",
  steepness: ["#1f3045", "#2c496b", "#3f6a9c", "#6396d1"],
};

/** Standaard lichte kleuren voor directe imports. Gebruik in UI-componenten `useTheme()`. */
export const C = LIGHT;

/** Concentrische radii passend bij iOS 26/27 (met continue superellips-hoeken op iOS). */
export const R = { sheet: 28, card: 20, button: 14, chip: 20, pill: 9999, control: 24 } as const;

/** Apple superellips-afronding (squircle) op iOS. */
export const curve: ViewStyle = Platform.OS === "ios" ? { borderCurve: "continuous" } : {};

/** Gestandaardiseerde veer-instellingen voor Reanimated (WWDC Animate with Springs). */
export const MOTION = {
  snappy: { damping: 24, stiffness: 360, mass: 0.75 },
  smooth: { damping: 26, stiffness: 260, mass: 0.9 },
  gentle: { damping: 28, stiffness: 180, mass: 1 },
} as const;

export const shadow: ViewStyle = {
  shadowColor: "#12263c",
  shadowOpacity: 0.14,
  shadowRadius: 16,
  shadowOffset: { width: 0, height: 6 },
  elevation: 6,
};

export const shadowDark: ViewStyle = {
  shadowColor: "#000000",
  shadowOpacity: 0.42,
  shadowRadius: 18,
  shadowOffset: { width: 0, height: 8 },
  elevation: 8,
};

export interface ThemeValue {
  c: Palette;
  isDark: boolean;
  reduceTransparency: boolean;
  shadow: ViewStyle;
}

const ThemeCtx = createContext<ThemeValue>({
  c: LIGHT,
  isDark: false,
  reduceTransparency: false,
  shadow,
});

export function ThemeProvider({ children }: { children: ReactNode }) {
  const scheme = useColorScheme();
  const [reduceTransparency, setReduceTransparency] = useState(false);

  useEffect(() => {
    let alive = true;
    AccessibilityInfo.isReduceTransparencyEnabled()
      .then((v) => alive && setReduceTransparency(v))
      .catch(() => {});
    const sub = AccessibilityInfo.addEventListener("reduceTransparencyChanged", setReduceTransparency);
    return () => {
      alive = false;
      sub.remove();
    };
  }, []);

  const isDark = scheme === "dark";
  const value = useMemo<ThemeValue>(
    () => ({
      c: isDark ? DARK : LIGHT,
      isDark,
      reduceTransparency,
      shadow: isDark ? shadowDark : shadow,
    }),
    [isDark, reduceTransparency],
  );

  return createElement(ThemeCtx.Provider, { value }, children);
}

export function useTheme(): ThemeValue {
  return useContext(ThemeCtx);
}

/** Waar de web-app en haar data (skigebieden, gebiedsbestanden, familieserver) online staan. */
export const WEB_BASE = "https://ski-app.skikaart.workers.dev/";
