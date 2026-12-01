import { BlurView } from "expo-blur";
import { GlassContainer, GlassView, isGlassEffectAPIAvailable, isLiquidGlassAvailable, type GlassStyle } from "expo-glass-effect";
import type { ReactNode } from "react";
import { Platform, StyleSheet, View, type ColorValue, type StyleProp, type ViewStyle } from "react-native";
import { curve, useTheme } from "../theme";

/**
 * Centrale schakelaar voor iOS 26 Liquid Glass. Zet op `false` als het contrast in
 * winterzon op een echte iPhone beter bevalt met dekkende knoppen.
 */
export const LIQUID_GLASS_ENABLED = true;

function canUseLiquidGlass(reduceTransparency: boolean): boolean {
  if (Platform.OS !== "ios" || !LIQUID_GLASS_ENABLED || reduceTransparency) return false;
  try {
    return isLiquidGlassAvailable() && isGlassEffectAPIAvailable();
  } catch {
    return false;
  }
}

interface GlassSurfaceProps {
  children?: ReactNode;
  style?: StyleProp<ViewStyle>;
  /** Standaard `regular` voor leesbare knoppen op lichte sneeuw; `clear` alleen over rijke media. */
  glassStyle?: GlassStyle;
  /** Geeft op iOS 26 de interactieve speculaire aanraakreactie van Liquid Glass. */
  interactive?: boolean;
  tintColor?: ColorValue;
  /** Forceer lichte of donkere glasweergave (bijv. voor knoppen over een altijd-lichte sneeuwkaart). */
  colorScheme?: "auto" | "light" | "dark";
}

/**
 * Functionele glaslaag voor zwevende besturingselementen (Control Layer).
 * - iOS 26+: native Liquid Glass (`GlassView`)
 * - iOS 16–18: native systeem-blur (`BlurView`)
 * - Verminder transparantie / Android / web: scherp dekkend oppervlak
 * Let op: zet nooit `opacity: 0` op deze component of een voorouder (breekt GlassView-rendering).
 */
export function GlassSurface({
  children,
  style,
  glassStyle = "regular",
  interactive = false,
  tintColor,
  colorScheme,
}: GlassSurfaceProps) {
  const { c, isDark, reduceTransparency } = useTheme();
  const scheme = colorScheme ?? (isDark ? "dark" : "light");
  // Op iOS 26 past UIGlassEffect zonder tint zich aan de lichte sneeuwkaart aan; een donkere rooktint houdt witte iconen scherp in donkere modus.
  const effectiveTint = tintColor ?? (scheme === "dark" ? "rgba(15, 22, 31, 0.78)" : undefined);

  if (canUseLiquidGlass(reduceTransparency)) {
    return (
      <GlassView
        glassEffectStyle={glassStyle}
        isInteractive={interactive}
        tintColor={effectiveTint}
        colorScheme={scheme}
        style={[curve, style]}
      >
        {children}
      </GlassView>
    );
  }

  if (Platform.OS === "ios" && !reduceTransparency) {
    return (
      <View style={[curve, styles.blurClip, { borderColor: c.glassBorder }, style]}>
        <BlurView
          intensity={isDark ? 65 : 78}
          tint={isDark ? "systemChromeMaterialDark" : "systemChromeMaterialLight"}
          style={StyleSheet.absoluteFill}
        />
        {children}
      </View>
    );
  }

  return (
    <View style={[curve, { backgroundColor: c.glass, borderWidth: StyleSheet.hairlineWidth, borderColor: c.line }, style]}>
      {children}
    </View>
  );
}

/** Groepeert aangrenzende glasknoppen in één GPU-renderpass met vloeiend samenvloeien op iOS 26+. */
export function GlassGroup({
  children,
  spacing = 8,
  style,
}: {
  children: ReactNode;
  spacing?: number;
  style?: StyleProp<ViewStyle>;
}) {
  const { reduceTransparency } = useTheme();
  if (canUseLiquidGlass(reduceTransparency)) {
    return (
      <GlassContainer spacing={spacing} style={style}>
        {children}
      </GlassContainer>
    );
  }
  return <View style={style}>{children}</View>;
}

const styles = StyleSheet.create({
  blurClip: { overflow: "hidden", borderWidth: StyleSheet.hairlineWidth },
});
