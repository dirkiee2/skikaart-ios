import type { ReactNode } from "react";
import { ActivityIndicator, Pressable, StyleSheet, Text, View, type StyleProp, type ViewStyle } from "react-native";
import Animated, { useAnimatedStyle, useReducedMotion, useSharedValue, withSpring } from "react-native-reanimated";
import Svg, { Circle, Path, Rect } from "react-native-svg";
import { PISTE_COLORS, difficultyStyle } from "../../shared/difficulty";
import type { Difficulty, RunConvention } from "../../shared/types";
import { curve, MOTION, R, useTheme } from "../theme";
import { IconChevron } from "./icons";

export function Title({ children, sub }: { children: ReactNode; sub?: ReactNode }) {
  const { c } = useTheme();
  return (
    <View style={{ flexShrink: 1 }}>
      <Text style={[styles.title, { color: c.ink }]} numberOfLines={2}>
        {children}
      </Text>
      {sub ? (
        <Text style={[styles.sub, { color: c.ink3 }]} numberOfLines={2}>
          {sub}
        </Text>
      ) : null}
    </View>
  );
}

/** iOS 26 sectiekop in zinsbouw / Title Case (geen ALL-CAPS meer). */
export function SectionTitle({ children }: { children: ReactNode }) {
  const { c } = useTheme();
  return <Text style={[styles.section, { color: c.ink2 }]}>{children}</Text>;
}

export function Fine({ children }: { children: ReactNode }) {
  const { c } = useTheme();
  return <Text style={[styles.fine, { color: c.ink3 }]}>{children}</Text>;
}

export function Button({
  label,
  onPress,
  kind = "primary",
  icon,
  disabled,
  pill = true,
  style,
  testID,
}: {
  label: string;
  onPress: () => void;
  kind?: "primary" | "secondary" | "quiet" | "danger";
  icon?: ReactNode;
  disabled?: boolean;
  pill?: boolean;
  style?: StyleProp<ViewStyle>;
  testID?: string;
}) {
  const { c } = useTheme();
  const reduced = useReducedMotion();
  const sc = useSharedValue(1);
  const anim = useAnimatedStyle(() => ({ transform: [{ scale: sc.value }] }));

  const bg =
    kind === "primary"
      ? c.primaryBg
      : kind === "secondary"
        ? c.track
        : kind === "danger"
          ? c.dangerBg
          : "transparent";
  const fg =
    kind === "primary"
      ? c.primaryText
      : kind === "secondary"
        ? c.ink
        : kind === "danger"
          ? c.danger
          : c.focus;

  return (
    <Animated.View style={[anim, style]}>
      <Pressable
        testID={testID}
        accessibilityRole="button"
        disabled={disabled}
        onPress={onPress}
        onPressIn={() => {
          if (!reduced) sc.value = withSpring(0.97, MOTION.snappy);
        }}
        onPressOut={() => {
          if (!reduced) sc.value = withSpring(1, MOTION.snappy);
        }}
        style={[
          curve,
          styles.btn,
          { backgroundColor: bg, borderRadius: pill ? R.pill : R.button },
          kind === "quiet" && styles.btnQuiet,
          disabled && { opacity: 0.45 },
        ]}
      >
        {icon}
        <Text style={[styles.btnText, { color: fg }]} numberOfLines={1}>
          {label}
        </Text>
      </Pressable>
    </Animated.View>
  );
}

/** Apple Inset Grouped container voor lijstregels. */
export function Group({ children, style }: { children: ReactNode; style?: StyleProp<ViewStyle> }) {
  const { c } = useTheme();
  return <View style={[curve, styles.group, { backgroundColor: c.paper, borderColor: c.line }, style]}>{children}</View>;
}

export function Row({
  left,
  title,
  sub,
  below,
  right,
  chevron,
  last,
  onPress,
  testID,
}: {
  left?: ReactNode;
  title: string;
  sub?: string;
  below?: ReactNode;
  right?: ReactNode;
  chevron?: boolean;
  last?: boolean;
  onPress?: () => void;
  testID?: string;
}) {
  const { c } = useTheme();
  return (
    <Pressable
      testID={testID}
      accessibilityRole={onPress ? "button" : undefined}
      onPress={onPress}
      style={({ pressed }) => [styles.row, pressed && { backgroundColor: c.track }]}
    >
      {left}
      <View style={styles.rowText}>
        <Text style={[styles.rowTitle, { color: c.ink }]} numberOfLines={1}>
          {title}
        </Text>
        {sub ? (
          <Text style={[styles.rowSub, { color: c.ink3 }]} numberOfLines={1}>
            {sub}
          </Text>
        ) : null}
        {below ? <View style={{ marginTop: 6 }}>{below}</View> : null}
      </View>
      {right}
      {chevron ? <IconChevron size={13} color={c.ink3} /> : null}
      {!last ? (
        <View
          pointerEvents="none"
          style={[styles.rowDivider, { backgroundColor: c.line, left: left ? 60 : 14 }]}
        />
      ) : null}
    </Pressable>
  );
}

export function Chip({ label, active, onPress, color }: { label: string; active?: boolean; onPress: () => void; color?: string }) {
  const { c } = useTheme();
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityState={{ selected: !!active }}
      hitSlop={{ top: 4, bottom: 4, left: 2, right: 2 }}
      style={({ pressed }) => [
        curve,
        styles.chip,
        { backgroundColor: active ? c.primaryBg : c.track },
        pressed && { opacity: 0.85 },
      ]}
    >
      {color ? <View style={[styles.dot, { backgroundColor: color, borderColor: c.badgeRing }]} /> : null}
      <Text style={[styles.chipText, { color: active ? c.primaryText : c.ink }]}>{label}</Text>
    </Pressable>
  );
}

export function Card({ children, style }: { children: ReactNode; style?: StyleProp<ViewStyle> }) {
  const { c } = useTheme();
  return <View style={[curve, styles.card, { backgroundColor: c.paper, borderColor: c.line }, style]}>{children}</View>;
}

export function Notice({ children, busy }: { children: ReactNode; busy?: boolean }) {
  const { c } = useTheme();
  return (
    <View style={styles.notice}>
      {busy ? <ActivityIndicator color={c.ink3} /> : null}
      <Text style={[styles.noticeText, { color: c.ink2 }]}>{children}</Text>
    </View>
  );
}

/** Pistebordje: gekleurde schijf met nummer (Europa), of vorm volgens de Noord-Amerikaanse borden. */
export function PisteBadge({ difficulty, rc, label, size = 34 }: { difficulty: Difficulty | "unknown"; rc: RunConvention; label?: string; size?: number }) {
  const { c, isDark } = useTheme();
  const st = difficultyStyle(difficulty, rc);
  const color = PISTE_COLORS[st.color];
  const text = label && label.length <= 3 ? label : "";
  const s = size;
  const ring = isDark && st.color === "black" ? c.badgeRing : "none";
  return (
    <View style={{ width: s, height: s, alignItems: "center", justifyContent: "center" }}>
      <Svg width={s} height={s} viewBox="0 0 40 40">
        {st.shape === "square" ? (
          <Rect x="5" y="5" width="30" height="30" rx="5" fill={color} stroke={ring} strokeWidth={1.5} />
        ) : st.shape === "diamond" || st.shape === "double-diamond" ? (
          <Path d="M20 3 37 20 20 37 3 20z" fill={color} stroke={ring} strokeWidth={1.5} />
        ) : (
          <Circle cx="20" cy="20" r={st.shape === "circle" ? 17 : 18} fill={color} stroke={ring} strokeWidth={1.5} />
        )}
      </Svg>
      {text ? <Text style={[styles.badgeText, { fontSize: text.length > 2 ? 11 : size >= 40 ? 16 : 13.5 }]}>{text}</Text> : null}
    </View>
  );
}

export function LiftBadge({ size = 34 }: { size?: number }) {
  const { c, isDark } = useTheme();
  return (
    <Svg width={size} height={size} viewBox="0 0 40 40">
      <Circle cx="20" cy="20" r="18" fill="#232a33" stroke={isDark ? c.badgeRing : "none"} strokeWidth={1.5} />
      <Path d="M9 13 31 9M20 11v6" stroke="#fff" strokeWidth={2.4} strokeLinecap="round" />
      <Rect x="13" y="17" width="14" height="13" rx="3.5" fill="none" stroke="#fff" strokeWidth={2.4} />
      <Path d="M13 23.5h14" stroke="#fff" strokeWidth={2.4} />
    </Svg>
  );
}

export function Metric({ label, value }: { label: string; value: string | null }) {
  const { c } = useTheme();
  return (
    <View style={{ flex: 1 }}>
      <Text style={[styles.metricValue, { color: c.ink }]}>{value ?? "–"}</Text>
      <Text style={[styles.metricLabel, { color: c.ink3 }]}>{label}</Text>
    </View>
  );
}

export const styles = StyleSheet.create({
  title: { fontSize: 23, fontWeight: "700", letterSpacing: -0.35 },
  sub: { marginTop: 2, fontSize: 14, fontVariant: ["tabular-nums"] },
  section: { marginTop: 20, marginBottom: 8, paddingHorizontal: 4, fontSize: 15, fontWeight: "600", letterSpacing: -0.1 },
  fine: { marginTop: 10, paddingHorizontal: 4, fontSize: 13, lineHeight: 18 },
  btn: {
    minHeight: 48,
    paddingHorizontal: 16,
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "center",
    gap: 8,
  },
  btnQuiet: { minHeight: 44 },
  btnText: { fontSize: 16, fontWeight: "600" },
  group: { borderRadius: R.card, borderWidth: StyleSheet.hairlineWidth, overflow: "hidden", marginBottom: 12 },
  row: { flexDirection: "row", alignItems: "center", gap: 12, minHeight: 56, paddingHorizontal: 14, paddingVertical: 10 },
  rowText: { flex: 1, minWidth: 0 },
  rowTitle: { fontSize: 16, fontWeight: "600" },
  rowSub: { marginTop: 1.5, fontSize: 13, fontVariant: ["tabular-nums"] },
  rowDivider: { position: "absolute", bottom: 0, right: 0, height: StyleSheet.hairlineWidth },
  chip: { flexDirection: "row", alignItems: "center", gap: 6, minHeight: 40, paddingHorizontal: 14, borderRadius: R.pill },
  chipText: { fontSize: 14, fontWeight: "600" },
  dot: { width: 10, height: 10, borderRadius: 5, borderWidth: 1 },
  card: { borderWidth: StyleSheet.hairlineWidth, borderRadius: R.card, padding: 14, marginBottom: 12 },
  notice: { flexDirection: "row", alignItems: "center", gap: 10, paddingVertical: 14, paddingHorizontal: 4 },
  noticeText: { flex: 1, fontSize: 15 },
  badgeText: { position: "absolute", color: "#fff", fontWeight: "800", fontVariant: ["tabular-nums"] },
  metricValue: { fontSize: 21, fontWeight: "800", letterSpacing: -0.3, fontVariant: ["tabular-nums"] },
  metricLabel: { marginTop: 2, fontSize: 12, fontWeight: "500" },
});
