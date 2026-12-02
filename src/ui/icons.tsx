import { SymbolView, type AnimationSpec, type SFSymbol, type SymbolWeight } from "expo-symbols";
import type { ReactNode } from "react";
import { Platform } from "react-native";
import Svg, { Circle, Path } from "react-native-svg";
import type { PoiKind } from "../../shared/data/pois";
import { useTheme } from "../theme";

type P = { size?: number; color?: string; weight?: SymbolWeight; animationSpec?: AnimationSpec };

function NativeIcon({
  sf,
  size,
  color,
  weight = "semibold",
  animationSpec,
  fallback,
}: {
  sf: SFSymbol;
  size: number;
  color?: string;
  weight?: SymbolWeight;
  animationSpec?: AnimationSpec;
  fallback: ReactNode;
}) {
  const { c } = useTheme();
  const tint = color ?? c.ink;
  if (Platform.OS !== "ios") return <>{fallback}</>;
  return (
    <SymbolView
      name={sf}
      size={size}
      tintColor={tint}
      weight={weight}
      resizeMode="scaleAspectFit"
      animationSpec={animationSpec}
      fallback={fallback}
    />
  );
}

const svg = (size: number, color: string, d: ReactNode) => (
  <Svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke={color} strokeWidth={2.1} strokeLinecap="round" strokeLinejoin="round">
    {d}
  </Svg>
);

export function IconClose({ size = 16, color, weight = "bold" }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink2;
  return <NativeIcon sf="xmark" size={size} color={col} weight={weight} fallback={svg(size, col, <Path d="M6 6l12 12M18 6 6 18" />)} />;
}

export function IconClear({ size = 18, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink3;
  return <NativeIcon sf="xmark.circle.fill" size={size} color={col} weight="regular" fallback={svg(size, col, <Path d="M6 6l12 12M18 6 6 18" />)} />;
}

export function IconSearch({ size = 18, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink3;
  return (
    <NativeIcon
      sf="magnifyingglass"
      size={size}
      color={col}
      weight="semibold"
      fallback={svg(size, col, <><Circle cx="10.5" cy="10.5" r="6.5" /><Path d="m15.5 15.5 5 5" /></>)}
    />
  );
}

export function IconLocate({ size = 19, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return (
    <NativeIcon
      sf="location.fill"
      size={size}
      color={col}
      weight="medium"
      fallback={<Svg width={size} height={size} viewBox="0 0 24 24"><Path d="M20 4 3.5 10.8l7 2.7 2.7 7z" fill={col} /></Svg>}
    />
  );
}

export function IconBack({ size = 18, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return <NativeIcon sf="chevron.left" size={size} color={col} fallback={svg(size, col, <Path d="M15 5l-7 7 7 7" />)} />;
}

export function IconChevron({ size = 14, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink3;
  return <NativeIcon sf="chevron.right" size={size} color={col} weight="semibold" fallback={svg(size, col, <Path d="m9 6 6 6-6 6" />)} />;
}

export function IconRoute({ size = 17, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.primaryText;
  return (
    <NativeIcon
      sf="arrow.triangle.turn.up.right.diamond.fill"
      size={size}
      color={col}
      weight="medium"
      fallback={svg(size, col, <Path d="M3 11 22 2 13 21 11 13z" />)}
    />
  );
}

export function IconCube({ size = 18, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return (
    <NativeIcon
      sf="cube.transparent"
      size={size}
      color={col}
      fallback={svg(size, col, <><Path d="m12 3 8.5 4.7v8.6L12 21l-8.5-4.7V7.7z" /><Path d="M12 12 3.5 7.7M12 12l8.5-4.3M12 12v9" /></>)}
    />
  );
}

export function IconFly({ size = 17, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return <NativeIcon sf="airplane" size={size} color={col} fallback={svg(size, col, <Path d="M3 11 22 2 13 21 11 13z" />)} />;
}

export function IconShare({ size = 17, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return <NativeIcon sf="square.and.arrow.up" size={size} color={col} fallback={svg(size, col, <Path d="M12 3v12m0-12-4 4m4-4 4 4M5 14v5h14v-5" />)} />;
}

export function IconMeet({ size = 17, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return <NativeIcon sf="mappin.and.ellipse" size={size} color={col} fallback={svg(size, col, <><Circle cx="12" cy="9" r="3" /><Path d="M12 12v8" /></>)} />;
}

export function IconPlan({ size = 17, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return <NativeIcon sf="calendar.badge.plus" size={size} color={col} fallback={svg(size, col, <Path d="M4 7h16v13H4zM8 3v4M16 3v4" />)} />;
}

export function IconSwap({ size = 17, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return <NativeIcon sf="arrow.up.arrow.down" size={size} color={col} fallback={svg(size, col, <Path d="M7 16V4m0 0-3 3m3-3 3 3M17 8v12m0 0-3-3m3 3 3-3" />)} />;
}

export function IconTrack({ size = 20, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return (
    <NativeIcon
      sf="stopwatch"
      size={size}
      color={col}
      weight="semibold"
      fallback={svg(size, col, <><Circle cx="12" cy="13" r="8" /><Path d="M12 9v4l2.5 2.5M9.5 2.5h5" /></>)}
    />
  );
}

export function IconFamily({ size = 20, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return (
    <NativeIcon
      sf="person.2.fill"
      size={size}
      color={col}
      weight="medium"
      fallback={
        <Svg width={size} height={size} viewBox="0 0 24 24" fill={col}>
          <Circle cx="8.5" cy="8" r="3" />
          <Circle cx="16.5" cy="9.5" r="2.5" />
          <Path d="M3 19c0-3.3 2.5-5.5 5.5-5.5S14 15.7 14 19z" />
          <Path d="M14.6 14.2c.6-.3 1.2-.4 1.9-.4 2.5 0 4.5 1.9 4.5 4.7h-5.3" />
        </Svg>
      }
    />
  );
}

export function IconDownload({ size = 20, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink;
  return <NativeIcon sf="arrow.down.circle.fill" size={size} color={col} weight="medium" fallback={svg(size, col, <Path d="M12 4v12m0 0-4-4m4 4 4-4M5 20h14" />)} />;
}

export function IconCheckCircle({ size = 20, color, animationSpec }: P) {
  const { c } = useTheme();
  const col = color ?? c.ok;
  return (
    <NativeIcon
      sf="checkmark.circle.fill"
      size={size}
      color={col}
      weight="medium"
      animationSpec={animationSpec}
      fallback={svg(size, col, <Path d="M5 13l4 4L19 7" />)}
    />
  );
}

export function IconWarnCircle({ size = 20, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.warn;
  return <NativeIcon sf="exclamationmark.triangle.fill" size={size} color={col} weight="medium" fallback={svg(size, col, <Path d="M12 4 3 20h18zM12 10v4M12 17h.01" />)} />;
}

export function IconCheck({ size = 15, color = "#fff" }: P) {
  return <NativeIcon sf="checkmark" size={size} color={color} weight="bold" fallback={svg(size, color, <Path d="M5 12.5 9.5 17 19 7.5" />)} />;
}

export function IconWalk({ size = 22, color }: P) {
  const { c } = useTheme();
  const col = color ?? c.ink2;
  return (
    <NativeIcon
      sf="figure.walk"
      size={size}
      color={col}
      weight="semibold"
      fallback={svg(size, col, <><Circle cx="13" cy="5" r="2" /><Path d="M11 9.5 9 14l-3 5M11 9.5l3.5 3.5 3.5 1M13 14.5 15 20" /></>)}
    />
  );
}

const POI_SF: Record<PoiKind, SFSymbol> = {
  hut: "house.fill",
  restaurant: "fork.knife",
  cafe: "cup.and.saucer.fill",
  bar: "wineglass.fill",
  viewpoint: "binoculars.fill",
  peak: "mountain.2.fill",
  toilets: "figure.stand",
  medical: "cross.case.fill",
  shop: "bag.fill",
  station: "tram.fill",
  bus: "bus.fill",
  parking: "parkingsign",
  lodging: "bed.double.fill",
  atm: "banknote",
  info: "info.circle.fill",
  shelter: "tent.fill",
};

export function IconPoi({ kind, size = 16, color = "#fff" }: { kind: PoiKind; size?: number; color?: string }) {
  return (
    <NativeIcon
      sf={POI_SF[kind]}
      size={size}
      color={color}
      weight="semibold"
      fallback={svg(size, color, <Circle cx="12" cy="12" r="4" />)}
    />
  );
}
