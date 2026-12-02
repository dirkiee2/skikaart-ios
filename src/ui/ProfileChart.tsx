import { useCallback, useMemo, useRef, useState } from "react";
import { StyleSheet, Text, View, type LayoutChangeEvent } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import { runOnJS } from "react-native-reanimated";
import Svg, { Circle, G, Line, Path, Text as SvgText } from "react-native-svg";
import type { ProfileSeries } from "../../shared/data/elevation";
import * as fmt from "../../shared/ui/format";
import { PROFILE, STEEPNESS, niceStep, profileSegments, steepClass, steepRuns } from "../../shared/ui/profileShape";
import { curve, R, useTheme } from "../theme";
import { haptic } from "./haptics";
import { useSheetGesture } from "./Sheet";

/**
 * Hoogteprofiel: hoogte tegen afstand vanaf de top, met de steilheid als vulling.
 * Schuif met je vinger over de grafiek; de stip op de kaart loopt mee (onScrub).
 * Gebruikt een native Pan-gebaar dat harde voorrang krijgt op paneel-slepen en verticaal scrollen.
 */
export function ProfileChart({ series, onScrub }: { series: ProfileSeries; onScrub?: (index: number | null) => void }) {
  const { c } = useTheme();
  const { bodyDragBlocked, bodyPan } = useSheetGesture();
  const { w, h, l, r, t, b } = PROFILE;
  const [width, setWidth] = useState(0);
  const [cursor, setCursor] = useState<number | null>(null);
  const lastClass = useRef<number | null>(null);

  const geo = useMemo(() => {
    const d = series.distances;
    const hs = series.heights;
    const total = d[d.length - 1] || 1;
    const minH = Math.min(...hs);
    const maxH = Math.max(...hs);
    const step = niceStep(Math.max(maxH - minH, 50));
    const lo = Math.floor(minH / step) * step;
    const hi = Math.ceil(maxH / step) * step;
    const x = (v: number) => l + (v / total) * (w - l - r);
    const y = (v: number) => t + (1 - (v - lo) / Math.max(hi - lo, 1)) * (h - t - b);
    const base = h - b;
    const area = (i: number, j: number) => {
      let p = `M${x(d[i]).toFixed(1)},${base}`;
      for (let k = i; k <= j; k++) p += `L${x(d[k]).toFixed(1)},${y(hs[k]).toFixed(1)}`;
      return `${p}L${x(d[j]).toFixed(1)},${base}Z`;
    };
    const fills: { d: string; c: number }[] = [];
    for (const [i, j] of profileSegments(d.length, series.breaks)) {
      fills.push({ d: area(i, j), c: 0 });
      for (const run of steepRuns(series, i, j)) if (run.c > 0) fills.push({ d: area(run.i, run.j), c: run.c });
    }
    const breaks = new Set(series.breaks);
    const line = hs.map((v, k) => `${k && !breaks.has(k) ? "L" : "M"}${x(d[k]).toFixed(1)},${y(v).toFixed(1)}`).join("");
    const grid: number[] = [];
    for (let v = lo; v <= hi; v += step) grid.push(v);
    return { total, x, y, base, fills, line, grid, minH, maxH };
  }, [series, w, h, l, r, t, b]);

  const scrubX = useCallback(
    (localX: number) => {
      if (!width) return;
      const vx = (localX / width) * w;
      const dist = Math.max(0, Math.min(geo.total, ((vx - l) / (w - l - r)) * geo.total));
      let i = series.distances.findIndex((v) => v >= dist);
      if (i < 0) i = series.distances.length - 1;
      const sc = steepClass(series.gradients[i]);
      // Alleen subtiele haptiek bij overgang naar een andere steilheidsklasse (niet per pixel).
      if (lastClass.current !== null && lastClass.current !== sc) haptic.selection();
      lastClass.current = sc;
      setCursor(i);
      onScrub?.(i);
    },
    [width, w, l, r, geo.total, series, onScrub],
  );

  const end = useCallback(() => {
    lastClass.current = null;
    setCursor(null);
    onScrub?.(null);
  }, [onScrub]);

  const scrubGesture = useMemo(() => {
    const g = Gesture.Pan()
      .minDistance(0)
      .onBegin((e) => {
        if (bodyDragBlocked) bodyDragBlocked.value = true;
        runOnJS(scrubX)(e.x);
      })
      .onUpdate((e) => {
        runOnJS(scrubX)(e.x);
      })
      .onFinalize(() => {
        if (bodyDragBlocked) bodyDragBlocked.value = false;
        runOnJS(end)();
      });
    return bodyPan ? g.blocksExternalGesture(bodyPan) : g;
  }, [bodyDragBlocked, bodyPan, scrubX, end]);

  const ci = cursor;
  const cursorRatio = ci !== null ? geo.x(series.distances[ci]) / w : 0.5;
  const tipLeft = width ? Math.max(4, Math.min(width - 176, cursorRatio * width - 86)) : undefined;

  return (
    <View style={[curve, styles.card, { backgroundColor: c.paper, borderColor: c.line }]}>
      <View style={styles.header}>
        <Text style={[styles.caption, { color: c.ink }]}>Hoogteprofiel</Text>
        <Text style={[styles.captionSub, { color: c.ink3 }]}>Schuif over de grafiek</Text>
      </View>
      <GestureDetector gesture={scrubGesture}>
        <View style={styles.plotWrap} onLayout={(e: LayoutChangeEvent) => setWidth(e.nativeEvent.layout.width)}>
          <Svg width="100%" height={(width || w) * (h / w)} viewBox={`0 0 ${w} ${h}`}>
            {geo.grid.map((v) => (
              <G key={v}>
                <Line x1={l} x2={w - r} y1={geo.y(v)} y2={geo.y(v)} stroke={c.line} strokeWidth={0.9} />
                <SvgText x={l - 6} y={geo.y(v) + 3.5} fontSize={10} fill={c.ink3} textAnchor="end">
                  {fmt.count(v)}
                </SvgText>
              </G>
            ))}
            {geo.fills.map((f, k) => (
              <Path key={k} d={f.d} fill={c.steepness[f.c] ?? c.steepness[0]} />
            ))}
            <Path d={geo.line} stroke={c.ink} strokeWidth={2.2} fill="none" strokeLinejoin="round" />
            <SvgText x={l} y={h - 6} fontSize={10} fill={c.ink3}>
              top
            </SvgText>
            <SvgText x={w - r} y={h - 6} fontSize={10} fill={c.ink3} textAnchor="end">
              {fmt.distance(geo.total)}
            </SvgText>
            {ci !== null ? (
              <G>
                <Line x1={geo.x(series.distances[ci])} x2={geo.x(series.distances[ci])} y1={t} y2={geo.base} stroke={c.focus} strokeWidth={1.4} strokeDasharray="3 3" />
                <Circle cx={geo.x(series.distances[ci])} cy={geo.y(series.heights[ci])} r={5} fill={c.focus} stroke={c.paper} strokeWidth={2.2} />
              </G>
            ) : null}
          </Svg>
          {ci !== null ? (
            <View
              pointerEvents="none"
              style={[
                curve,
                styles.tip,
                { backgroundColor: c.primaryBg },
                tipLeft !== undefined ? { left: tipLeft } : { alignSelf: "center" },
              ]}
            >
              <Text style={[styles.tipText, { color: c.primaryText }]}>
                {fmt.distance(series.distances[ci])} · {fmt.meters(series.heights[ci])} · {Math.round(series.gradients[ci])}%
              </Text>
            </View>
          ) : null}
        </View>
      </GestureDetector>
      <View style={styles.legend}>
        {STEEPNESS.map((st, idx) => (
          <View key={st.label} style={styles.legendItem}>
            <View style={[styles.swatch, { backgroundColor: c.steepness[idx] ?? st.fill }]} />
            <Text style={[styles.legendText, { color: c.ink3 }]}>{st.label}</Text>
          </View>
        ))}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  card: { borderWidth: StyleSheet.hairlineWidth, borderRadius: R.card, padding: 14, marginBottom: 12 },
  header: { flexDirection: "row", alignItems: "baseline", justifyContent: "space-between", marginBottom: 4 },
  caption: { fontSize: 15, fontWeight: "700" },
  captionSub: { fontSize: 12 },
  plotWrap: { paddingTop: 22 },
  tip: { position: "absolute", top: 0, paddingHorizontal: 10, paddingVertical: 4, borderRadius: R.pill },
  tipText: { fontSize: 12, fontWeight: "700", fontVariant: ["tabular-nums"] },
  legend: { flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 8 },
  legendItem: { flexDirection: "row", alignItems: "center", gap: 5 },
  swatch: { width: 12, height: 12, borderRadius: 3 },
  legendText: { fontSize: 12 },
});
