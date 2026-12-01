import { forwardRef, useCallback, useEffect, useImperativeHandle, useMemo, useRef, useState, type ReactNode } from "react";
import { ScrollView, StyleSheet, useWindowDimensions, View, type ScrollViewInstance } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, { runOnJS, useAnimatedStyle, useSharedValue, withSpring } from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { C, shadow } from "../theme";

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

const SPRING = { damping: 26, stiffness: 260, mass: 0.9 };

/**
 * Paneel onderin, zoals in Kaarten: sleep de kop omhoog of omlaag. Drie standen: alleen de kop,
 * half scherm en bijna vol scherm. De inhoud scrolt los van het slepen.
 */
export const Sheet = forwardRef<SheetRef, Props>(function Sheet({ head, children, peekHeight, onSnap }, ref) {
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
    (snap: Snap) => {
      currentSnap.current = snap;
      setHidden(points[snap]);
      onSnap?.(snap, Math.round(sheetHeight - points[snap]));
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
    (snap: Snap) => {
      y.value = withSpring(points[snap], SPRING);
      settle(snap);
    },
    [points, settle, y],
  );

  useImperativeHandle(ref, () => ({ snapTo, scrollToTop: () => scroll.current?.scrollTo({ y: 0, animated: false }) }), [snapTo, scroll]);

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
      y.value = withSpring(points[best], { ...SPRING, velocity: e.velocityY });
      runOnJS(settle)(best);
    });

  const style = useAnimatedStyle(() => ({ transform: [{ translateY: y.value }] }));

  return (
    <Animated.View style={[styles.sheet, shadow, { height: sheetHeight, top: insets.top + 66 }, style]}>
      <GestureDetector gesture={pan}>
        <View style={styles.headWrap}>
          <View style={styles.grip} />
          {head}
        </View>
      </GestureDetector>
      <ScrollView
        ref={(r) => {
          scroll.current = r;
        }}
        style={styles.body}
        contentContainerStyle={{ paddingHorizontal: 18, paddingBottom: hidden + insets.bottom + 28 }}
        keyboardShouldPersistTaps="handled"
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
    backgroundColor: C.paper,
    borderTopLeftRadius: 22,
    borderTopRightRadius: 22,
  },
  headWrap: { paddingTop: 8, paddingHorizontal: 18, paddingBottom: 6 },
  grip: { alignSelf: "center", width: 38, height: 5, borderRadius: 3, backgroundColor: "#cfd8e2", marginBottom: 10 },
  body: { flex: 1 },
});
