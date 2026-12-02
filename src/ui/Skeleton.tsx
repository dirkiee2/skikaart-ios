import { useEffect } from "react";
import { StyleSheet, View, type DimensionValue, type StyleProp, type ViewStyle } from "react-native";
import Animated, { useAnimatedStyle, useReducedMotion, useSharedValue, withRepeat, withTiming } from "react-native-reanimated";
import { curve, R, useTheme } from "../theme";

/** Zachte shimmer-placeholder die de vorm van de inhoud bewaart (zero layout shift). */
export function SkeletonBox({
  width,
  height,
  radius = 8,
  style,
}: {
  width: DimensionValue;
  height: number;
  radius?: number;
  style?: StyleProp<ViewStyle>;
}) {
  const { c } = useTheme();
  const reduced = useReducedMotion();
  const pulse = useSharedValue(reduced ? 0.78 : 0.55);

  useEffect(() => {
    if (reduced) {
      pulse.value = 0.78;
      return;
    }
    pulse.value = withRepeat(withTiming(1, { duration: 900 }), -1, true);
  }, [reduced, pulse]);

  const anim = useAnimatedStyle(() => ({ opacity: pulse.value }));

  return <Animated.View style={[curve, { width, height, borderRadius: radius, backgroundColor: c.skeleton }, anim, style]} />;
}

export function SkeletonList({ rows = 4 }: { rows?: number }) {
  const { c } = useTheme();
  return (
    <View style={[curve, styles.card, { backgroundColor: c.paper, borderColor: c.line }]}>
      {Array.from({ length: rows }, (_, i) => (
        <View key={i} style={[styles.row, i > 0 && { borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: c.line }]}>
          <SkeletonBox width={34} height={34} radius={17} />
          <View style={styles.rowText}>
            <SkeletonBox width={i % 2 === 0 ? "62%" : "48%"} height={15} radius={6} />
            <SkeletonBox width={i % 2 === 0 ? "40%" : "54%"} height={12} radius={6} />
          </View>
        </View>
      ))}
    </View>
  );
}

export function SkeletonMetrics({ count = 3 }: { count?: number }) {
  const { c } = useTheme();
  return (
    <View style={[curve, styles.metrics, { backgroundColor: c.paper, borderColor: c.line }]}>
      {Array.from({ length: count }, (_, i) => (
        <View key={i} style={{ flex: 1, gap: 6 }}>
          <SkeletonBox width="68%" height={22} radius={7} />
          <SkeletonBox width="52%" height={12} radius={5} />
        </View>
      ))}
    </View>
  );
}

export function SkeletonProfile() {
  const { c } = useTheme();
  return (
    <View style={[curve, styles.profileCard, { backgroundColor: c.paper, borderColor: c.line }]}>
      <SkeletonBox width={132} height={15} radius={6} style={{ marginBottom: 12 }} />
      <SkeletonBox width="100%" height={116} radius={12} />
      <View style={styles.legend}>
        <SkeletonBox width={54} height={11} radius={4} />
        <SkeletonBox width={54} height={11} radius={4} />
        <SkeletonBox width={54} height={11} radius={4} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  card: { borderRadius: R.card, borderWidth: StyleSheet.hairlineWidth, overflow: "hidden", marginBottom: 12 },
  row: { flexDirection: "row", alignItems: "center", gap: 12, paddingHorizontal: 14, paddingVertical: 12 },
  rowText: { flex: 1, gap: 7 },
  metrics: { flexDirection: "row", gap: 10, borderRadius: R.card, borderWidth: StyleSheet.hairlineWidth, padding: 14, marginBottom: 12 },
  profileCard: { borderRadius: R.card, borderWidth: StyleSheet.hairlineWidth, padding: 14, marginBottom: 12 },
  legend: { flexDirection: "row", gap: 12, marginTop: 10 },
});
