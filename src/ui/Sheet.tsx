import { forwardRef, useCallback, useEffect, useImperativeHandle, useMemo, useRef, useState, type ReactNode } from "react";
import { Pressable, ScrollView, StyleSheet, useWindowDimensions, View, type ScrollViewInstance } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, { runOnJS, useAnimatedStyle, useReducedMotion, useSharedValue, withSpring } from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { curve, MOTION, R, useTheme } from "../theme";
import { haptic } from "./haptics";

export type Snap = "peek" | "half" | "full";

export interface SheetRef {
  snapTo(snap: Snap): void;
  scrollToTop(): void;
}

interface Props {
  head: ReactNode;
  children: ReactNode;
  /** Hoogte van het stuk dat in de stand "peek" zichtbaar is (kop + iets). */
  peekHeight: number;
  onSnap?: (snap: Snap, visible: number) => void;
}

const NEXT_SNAP: Record<Snap, Snap> = { peek: "half", half: "full", full: "half" };

/**
 * Paneel onderin, zoals in Kaarten: sleep de kop omhoog of omlaag (of tik op de greep voor
 * VoiceOver / bediening zonder slepen). Drie standen: alleen de kop, half scherm en bijna vol scherm.
 */
export const Sheet = forwardRef<SheetRef, Props>(function Sheet({ head, children, peekHeight, onSnap }, ref) {
  const { c, isDark, shadow } = useTheme();
  const reduced = useReducedMotion();
  const { height } = useWindowDimensions();
  const insets = useSafeAreaInsets();
  // Vol scherm laat de zoekbalk bovenin vrij.
  const sheetHeight = height - insets.top - 66;
  const points = useMemo(
    () => ({ full: 0, half: Math.max(0, sheetHeight - height * 0.52), peek: Math.max(0, sheetHeight - peekHeight - insets.bottom) }),
    [sheetHeight, height, peekHeight, insets.bottom],
  );
  const y = useSharedValue(points.half);
  const start = useSharedValue(0);
  const currentSnap = useRef<Snap>("half");
  const [hidden, setHidden] = useState(points.half);
  const scroll = useMemo(() => ({ current: null as ScrollViewInstance | null }), []);

  const settle = useCallback(
    (snap: Snap, withHaptic = false) => {
      const changed = currentSnap.current !== snap;
      currentSnap.current = snap;
      setHidden(points[snap]);
      onSnap?.(snap, Math.round(sheetHeight - points[snap]));
      if (withHaptic && changed) haptic.light();
    },
    [points, sheetHeight, onSnap],
  );

  // Werkelijke paneelhoogte meteen melden bij starten en als het scherm of peekHeight wijzigt.
  useEffect(() => {
    const snap = currentSnap.current;
    setHidden(points[snap]);
    onSnap?.(snap, Math.round(sheetHeight - points[snap]));
  }, [points, sheetHeight, onSnap]);

  const snapTo = useCallback(
    (snap: Snap, withHaptic = false) => {
      y.value = reduced ? points[snap] : withSpring(points[snap], MOTION.smooth);
      settle(snap, withHaptic);
    },
    [points, reduced, settle, y],
  );

  useImperativeHandle(ref, () => ({ snapTo: (s) => snapTo(s, false), scrollToTop: () => scroll.current?.scrollTo({ y: 0, animated: false }) }), [snapTo, scroll]);

  const pan = Gesture.Pan()
    .onBegin(() => {
      start.value = y.value;
    })
    .onUpdate((e) => {
      y.value = Math.min(points.peek + 40, Math.max(-20, start.value + e.translationY));
    })
    .onEnd((e) => {
      // Snel vegen telt mee: een korte zwiep gaat naar de volgende stand.
      const projected = y.value + e.velocityY * 0.18;
      const order: Snap[] = ["full", "half", "peek"];
      let best: Snap = "half";
      let bestD = Infinity;
      for (const s of order) {
        const d = Math.abs(points[s] - projected);
        if (d < bestD) {
          bestD = d;
          best = s;
        }
      }
      y.value = reduced ? points[best] : withSpring(points[best], { ...MOTION.smooth, velocity: e.velocityY });
      runOnJS(settle)(best, true);
    });

  const style = useAnimatedStyle(() => ({ transform: [{ translateY: y.value }] }));

  return (
    <Animated.View
      style={[
        curve,
        styles.sheet,
        shadow,
        {
          height: sheetHeight,
          top: insets.top + 66,
          backgroundColor: c.sheet,
          borderTopWidth: isDark ? StyleSheet.hairlineWidth : 0,
          borderColor: c.line,
        },
        style,
      ]}
    >
      <GestureDetector gesture={pan}>
        <View style={styles.headWrap}>
          <Pressable
            onPress={() => snapTo(NEXT_SNAP[currentSnap.current], true)}
            hitSlop={12}
            accessibilityRole="button"
            accessibilityLabel="Paneelhoogte wijzigen"
            accessibilityHint="Tik om te wisselen tussen klein, half en volledig scherm"
            style={styles.gripHit}
          >
            <View style={[styles.grip, { backgroundColor: c.grip }]} />
          </Pressable>
          {head}
        </View>
      </GestureDetector>
      <ScrollView
        ref={(r) => {
          scroll.current = r;
        }}
        style={styles.body}
        contentContainerStyle={{ paddingHorizontal: 16, paddingBottom: hidden + insets.bottom + 28 }}
        keyboardShouldPersistTaps="handled"
        keyboardDismissMode="on-drag"
        showsVerticalScrollIndicator={false}
      >
        {children}
      </ScrollView>
    </Animated.View>
  );
});

const styles = StyleSheet.create({
  sheet: {
    position: "absolute",
    left: 0,
    right: 0,
    borderTopLeftRadius: R.sheet,
    borderTopRightRadius: R.sheet,
  },
  headWrap: { paddingTop: 6, paddingHorizontal: 16, paddingBottom: 8 },
  gripHit: { alignSelf: "center", paddingVertical: 4, paddingHorizontal: 24, marginBottom: 6 },
  grip: { width: 38, height: 5, borderRadius: 3 },
  body: { flex: 1 },
});
