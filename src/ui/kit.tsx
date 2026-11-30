import type { ReactNode } from "react";
import { ActivityIndicator, Pressable, StyleSheet, Text, View, type StyleProp, type ViewStyle } from "react-native";
import Svg, { Circle, Path, Rect } from "react-native-svg";
import { PISTE_COLORS, difficultyStyle } from "../../shared/difficulty";
import type { Difficulty, RunConvention } from "../../shared/types";
import { C, R } from "../theme";

export function Title({ children, sub }: { children: ReactNode; sub?: ReactNode }) {
  return (
    <View style={{ flexShrink: 1 }}>
      <Text style={styles.title} numberOfLines={2}>
        {children}
      </Text>
      {sub ? (
        <Text style={styles.sub} numberOfLines={2}>
          {sub}
        </Text>
      ) : null}
    </View>
  );
}

export function SectionTitle({ children }: { children: ReactNode }) {
  return <Text style={styles.section}>{children}</Text>;
}

export function Fine({ children }: { children: ReactNode }) {
  return <Text style={styles.fine}>{children}</Text>;
}

export function Button({
  label,
  onPress,
  kind = "primary",
  icon,
  disabled,
  style,
  testID,
}: {
  label: string;
  onPress: () => void;
  kind?: "primary" | "secondary" | "quiet" | "danger";
  icon?: ReactNode;
  disabled?: boolean;
  style?: StyleProp<ViewStyle>;
  testID?: string;
}) {
  return (
    <Pressable
      testID={testID}
      accessibilityRole="button"
      disabled={disabled}
      onPress={onPress}
      style={({ pressed }) => [
        styles.btn,
        kind === "secondary" && styles.btnSecondary,
        kind === "quiet" && styles.btnQuiet,
        kind === "danger" && styles.btnQuiet,
        pressed && { opacity: 0.82, transform: [{ scale: 0.98 }] },
        disabled && { opacity: 0.45 },
        style,
      ]}
    >
      {icon}
      <Text
        style={[
          styles.btnText,
          kind === "secondary" && { color: C.ink },
          kind === "quiet" && { color: C.focus },
          kind === "danger" && { color: C.danger },
        ]}
      >
        {label}
      </Text>
    </Pressable>
  );
}

export function Row({
  left,
  title,
  sub,
  right,
  onPress,
  testID,
}: {
  left?: ReactNode;
  title: string;
  sub?: string;
  right?: ReactNode;
  onPress?: () => void;
  testID?: string;
}) {
  return (
    <Pressable testID={testID} onPress={onPress} style={({ pressed }) => [styles.row, pressed && { backgroundColor: C.track }]}>
      {left}
      <View style={{ flex: 1, minWidth: 0 }}>
        <Text style={styles.rowTitle} numberOfLines={1}>
          {title}
        </Text>
        {sub ? (
          <Text style={styles.rowSub} numberOfLines={1}>
            {sub}
          </Text>
        ) : null}
      </View>
      {right}
    </Pressable>
  );
}

export function Chip({ label, active, onPress, color }: { label: string; active?: boolean; onPress: () => void; color?: string }) {
  return (
    <Pressable onPress={onPress} style={[styles.chip, active && styles.chipActive]}>
      {color ? <View style={[styles.dot, { backgroundColor: color }]} /> : null}
      <Text style={[styles.chipText, active && { color: "#fff" }]}>{label}</Text>
    </Pressable>
  );
}

export function Card({ children, style }: { children: ReactNode; style?: StyleProp<ViewStyle> }) {
  return <View style={[styles.card, style]}>{children}</View>;
}

export function Notice({ children, busy }: { children: ReactNode; busy?: boolean }) {
  return (
    <View style={styles.notice}>
      {busy ? <ActivityIndicator color={C.ink3} /> : null}
      <Text style={styles.noticeText}>{children}</Text>
    </View>
  );
}

/** Pistebordje: gekleurde schijf met nummer (Europa), of vorm volgens de Noord-Amerikaanse borden. */
export function PisteBadge({ difficulty, rc, label, size = 34 }: { difficulty: Difficulty | "unknown"; rc: RunConvention; label?: string; size?: number }) {
  const st = difficultyStyle(difficulty, rc);
  const color = PISTE_COLORS[st.color];
  const text = label && label.length <= 3 ? label : "";
  const s = size;
  return (
    <View style={{ width: s, height: s, alignItems: "center", justifyContent: "center" }}>
      <Svg width={s} height={s} viewBox="0 0 40 40">
        {st.shape === "square" ? (
          <Rect x="5" y="5" width="30" height="30" rx="4" fill={color} />
        ) : st.shape === "diamond" || st.shape === "double-diamond" ? (
          <Path d="M20 3 37 20 20 37 3 20z" fill={color} />
        ) : (
          <Circle cx="20" cy="20" r={st.shape === "circle" ? 17 : 18} fill={color} />
        )}
      </Svg>
      {text ? <Text style={[styles.badgeText, { fontSize: text.length > 2 ? 11 : 14 }]}>{text}</Text> : null}
    </View>
  );
}

export function LiftBadge({ size = 34 }: { size?: number }) {
  return (
    <Svg width={size} height={size} viewBox="0 0 40 40">
      <Circle cx="20" cy="20" r="18" fill="#232a33" />
      <Path d="M9 13 31 9M20 11v6" stroke="#fff" strokeWidth={2.4} strokeLinecap="round" />
      <Rect x="13" y="17" width="14" height="13" rx="3.5" fill="none" stroke="#fff" strokeWidth={2.4} />
      <Path d="M13 23.5h14" stroke="#fff" strokeWidth={2.4} />
    </Svg>
  );
}

export function Metric({ label, value }: { label: string; value: string | null }) {
  return (
    <View style={{ flex: 1 }}>
      <Text style={styles.metricValue}>{value ?? "…"}</Text>
      <Text style={styles.metricLabel}>{label}</Text>
    </View>
  );
}

export const styles = StyleSheet.create({
  title: { fontSize: 24, fontWeight: "800", color: C.ink, letterSpacing: -0.3 },
  sub: { marginTop: 2, fontSize: 14, color: C.ink3 },
  section: { marginTop: 18, marginBottom: 4, fontSize: 13, fontWeight: "700", letterSpacing: 0.5, color: C.ink3, textTransform: "uppercase" },
  fine: { marginTop: 10, fontSize: 13, lineHeight: 18, color: C.ink3 },
  btn: {
    minHeight: 48,
    borderRadius: R.button,
    paddingHorizontal: 16,
    backgroundColor: C.ink,
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "center",
    gap: 8,
  },
  btnSecondary: { backgroundColor: C.track },
  btnQuiet: { backgroundColor: "transparent", minHeight: 40 },
  btnText: { color: "#fff", fontSize: 16, fontWeight: "600" },
  row: { flexDirection: "row", alignItems: "center", gap: 12, minHeight: 58, paddingVertical: 8, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: C.line },
  rowTitle: { fontSize: 16, fontWeight: "600", color: C.ink },
  rowSub: { marginTop: 1, fontSize: 13, color: C.ink3 },
  chip: { flexDirection: "row", alignItems: "center", gap: 6, height: 36, paddingHorizontal: 13, borderRadius: R.chip, backgroundColor: C.track },
  chipActive: { backgroundColor: C.ink },
  chipText: { fontSize: 14, fontWeight: "600", color: C.ink },
  dot: { width: 10, height: 10, borderRadius: 5 },
  card: { backgroundColor: C.surface, borderWidth: 1, borderColor: C.line, borderRadius: 16, padding: 14, marginBottom: 12 },
  notice: { flexDirection: "row", alignItems: "center", gap: 10, paddingVertical: 14 },
  noticeText: { flex: 1, fontSize: 15, color: C.ink2 },
  badgeText: { position: "absolute", color: "#fff", fontWeight: "800" },
  metricValue: { fontSize: 22, fontWeight: "800", color: C.ink, fontVariant: ["tabular-nums"] },
  metricLabel: { marginTop: 1, fontSize: 12, color: C.ink3 },
});
