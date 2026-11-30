import { useMemo, useState } from "react";
import { StyleSheet, Text, View, type GestureResponderEvent, type LayoutChangeEvent } from "react-native";
import Svg, { Circle, G, Line, Path, Text as SvgText } from "react-native-svg";
import type { ProfileSeries } from "../../shared/data/elevation";
import { PROFILE, STEEPNESS, niceStep, profileSegments, steepRuns } from "../../shared/ui/profileShape";
import * as fmt from "../../shared/ui/format";
import { C } from "../theme";

/**
 * Hoogteprofiel: hoogte tegen afstand vanaf de top, met de steilheid als vulling.
 * Schuif met je vinger over de grafiek; de stip op de kaart loopt mee (onScrub).
 */
export function ProfileChart({ series, onScrub }: { series: ProfileSeries; onScrub?: (index: number | null) => void }) {
  const { w, h, l, r, t, b } = PROFILE;
  const [width, setWidth] = useState(0);
  const [cursor, setCursor] = useState<number | null>(null);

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
    const fills: { d: string; fill: string }[] = [];
    for (const [i, j] of profileSegments(d.length, series.breaks)) {
      fills.push({ d: area(i, j), fill: STEEPNESS[0].fill });
      for (const run of steepRuns(series, i, j)) if (run.c > 0) fills.push({ d: area(run.i, run.j), fill: STEEPNESS[run.c].fill });
    }
    const breaks = new Set(series.breaks);
    const line = hs.map((v, k) => `${k && !breaks.has(k) ? "L" : "M"}${x(d[k]).toFixed(1)},${y(v).toFixed(1)}`).join("");
    const grid: number[] = [];
    for (let v = lo; v <= hi; v += step) grid.push(v);
    return { total, x, y, base, fills, line, grid, minH, maxH };
  }, [series, w, h, l, r, t, b]);

  const scrub = (e: GestureResponderEvent) => {
    if (!width) return;
    const vx = (e.nativeEvent.locationX / width) * w;
    const dist = Math.max(0, Math.min(geo.total, ((vx - l) / (w - l - r)) * geo.total));
    let i = series.distances.findIndex((v) => v >= dist);
    if (i < 0) i = series.distances.length - 1;
    setCursor(i);
    onScrub?.(i);
  };
  const end = () => {
    setCursor(null);
    onScrub?.(null);
  };

  const ci = cursor;
  return (
    <View style={styles.card}>
      <Text style={styles.caption}>
        Hoogteprofiel <Text style={styles.captionSub}>(schuif over de grafiek)</Text>
      </Text>
      <View
        onLayout={(e: LayoutChangeEvent) => setWidth(e.nativeEvent.layout.width)}
        onStartShouldSetResponder={() => true}
        onMoveShouldSetResponder={() => true}
        onResponderTerminationRequest={() => false}
        onResponderGrant={scrub}
        onResponderMove={scrub}
        onResponderRelease={end}
        onResponderTerminate={end}
      >
        <Svg width="100%" height={(width || w) * (h / w)} viewBox={`0 0 ${w} ${h}`}>
          {geo.grid.map((v) => (
            <G key={v}>
              <Line x1={l} x2={w - r} y1={geo.y(v)} y2={geo.y(v)} stroke={C.line} strokeWidth={0.8} />
              <SvgText x={l - 6} y={geo.y(v) + 3.5} fontSize={10} fill={C.ink3} textAnchor="end">
                {fmt.count(v)}
              </SvgText>
            </G>
          ))}
          {geo.fills.map((f, k) => (
            <Path key={k} d={f.d} fill={f.fill} />
          ))}
          <Path d={geo.line} stroke={C.ink} strokeWidth={2} fill="none" strokeLinejoin="round" />
          <SvgText x={l} y={h - 6} fontSize={10} fill={C.ink3}>
            top
          </SvgText>
          <SvgText x={w - r} y={h - 6} fontSize={10} fill={C.ink3} textAnchor="end">
            {fmt.distance(geo.total)}
          </SvgText>
          {ci !== null ? (
            <G>
              <Line x1={geo.x(series.distances[ci])} x2={geo.x(series.distances[ci])} y1={t} y2={geo.base} stroke={C.ink} strokeWidth={1} strokeDasharray="3 3" />
              <Circle cx={geo.x(series.distances[ci])} cy={geo.y(series.heights[ci])} r={4.5} fill={C.ink} stroke="#fff" strokeWidth={2} />
            </G>
          ) : null}
        </Svg>
        {ci !== null ? (
          <Text style={styles.tip}>
            {fmt.distance(series.distances[ci])} · {fmt.meters(series.heights[ci])} · {Math.round(series.gradients[ci])}%
          </Text>
        ) : null}
      </View>
      <View style={styles.legend}>
        {STEEPNESS.map((c) => (
          <View key={c.label} style={styles.legendItem}>
            <View style={[styles.swatch, { backgroundColor: c.fill }]} />
            <Text style={styles.legendText}>{c.label}</Text>
          </View>
        ))}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: C.surface, borderWidth: 1, borderColor: C.line, borderRadius: 16, padding: 12, marginBottom: 12 },
  caption: { fontSize: 15, fontWeight: "700", color: C.ink, marginBottom: 6 },
  captionSub: { fontWeight: "400", color: C.ink3 },
  tip: { position: "absolute", top: 0, alignSelf: "center", backgroundColor: C.ink, color: "#fff", fontSize: 12, fontWeight: "600", paddingHorizontal: 8, paddingVertical: 3, borderRadius: 8, overflow: "hidden" },
  legend: { flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 6 },
  legendItem: { flexDirection: "row", alignItems: "center", gap: 5 },
  swatch: { width: 12, height: 12, borderRadius: 3 },
  legendText: { fontSize: 12, color: C.ink2 },
});
