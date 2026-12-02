import { createContext, forwardRef, useCallback, useContext, useEffect, useImperativeHandle, useMemo, useRef, useState, type ComponentRef, type ReactNode } from "react";
import { Keyboard, Platform, Pressable, ScrollView, StyleSheet, useWindowDimensions, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";
import Animated, {
  Extrapolation,
  interpolate,
  runOnJS,
  useAnimatedScrollHandler,
  useAnimatedStyle,
  useReducedMotion,
  useSharedValue,
  withSpring,
  withTiming,
  type SharedValue,
} from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { curve, MOTION, useTheme } from "../theme";
import { GlassSurface } from "./Glass";
import { haptic } from "./haptics";
import { computeKeyboardOverlap, computeSheetGeometry, computeSheetScrollBottom } from "./sheetLayout";

export type Snap = "peek" | "half" | "full";
export type SheetPanGesture = ReturnType<typeof Gesture.Pan>;

/**
 * Centrale schakelaar voor de veilige body-drag proef (Stap 4):
 * zet op `false` als kop-drag op de eigen iPhone prettiger voelt met lange lijsten.
 */
export const BODY_DRAG_ENABLED = true;

export interface SheetRef {
  snapTo(snap: Snap): void;
  scrollToTop(): void;
}

interface SheetGestureCtx {
  /** Wordt door interactieve kindcomponenten (zoals ProfileChart) op true gezet om body-drag te blokkeren. */
  bodyDragBlocked: SharedValue<boolean> | null;
  /** Referentie naar het body-drag gebaar zodat ProfileChart dit op UIKit-niveau kan blokkeren. */
  bodyPan: SheetPanGesture | null;
}

const SheetGestureContext = createContext<SheetGestureCtx>({ bodyDragBlocked: null, bodyPan: null });

export function useSheetGesture(): SheetGestureCtx {
  return useContext(SheetGestureContext);
}

interface Props {
  head: ReactNode;
  children: ReactNode;
  /** Hoogte van het stuk dat in de stand "peek" zichtbaar is (kop + zoekbalk). */
  peekHeight: number;
  /** Unieke sleutel van het huidige scherm voor een subtiele enter-transitie (respecteert Verminder beweging). */
  viewKey?: string;
  onSnap?: (snap: Snap, visible: number) => void;
}

const NEXT_SNAP: Record<Snap, Snap> = { peek: "half", half: "full", full: "half" };

/**
 * Paneel onderin, zoals in Apple Kaarten (iOS 26/27):
 * - Continue concentrische morfing op `translateY`: loszwevend met 36 pt hoeken en getint Liquid Glass
 *   op `peek`/`half` → rand-tot-rand ondoorzichtig (28 pt) op `full`.
 * - Kop-drag werkt altijd omhoog en omlaag; body-drag neemt uitsluitend neerwaarts bovenaan een lijst over
 *   en faalt direct bij omhoog scrollen of horizontaal vegen (ProfileChart heeft harde voorrang).
 * - Toegankelijke 1-tik greep voor VoiceOver / bediening zonder slepen.
 */
export const Sheet = forwardRef<SheetRef, Props>(function Sheet({ head, children, peekHeight, viewKey, onSnap }, ref) {
  const { c, isDark, shadow } = useTheme();
  const reduced = useReducedMotion();
  const { height } = useWindowDimensions();
  const insets = useSafeAreaInsets();
  const geom = useMemo(
    () => computeSheetGeometry({ windowHeight: height, insetTop: insets.top, insetBottom: insets.bottom, peekHeight }),
    [height, insets.top, insets.bottom, peekHeight],
  );
  const { top, sheetHeight, points } = geom;

  const y = useSharedValue(points.half);
  const headStart = useSharedValue(0);
  const scrollY = useSharedValue(0);
  const bodyDragBlocked = useSharedValue(false);
  const bodyDragging = useSharedValue(false);
  const bodyDragStartY = useSharedValue(0);
  const bodyDragOriginT = useSharedValue(0);

  const currentSnap = useRef<Snap>("half");
  const [hidden, setHidden] = useState(points.half);
  const [kbOverlap, setKbOverlap] = useState(0);
  const scroll = useRef<ComponentRef<typeof ScrollView>>(null);

  // Subtiele enter-transitie bij schermwissel (uitgeschakeld bij Verminder beweging).
  const enterOpacity = useSharedValue(1);
  const enterY = useSharedValue(0);
  const prevViewKey = useRef(viewKey);
  useEffect(() => {
    if (viewKey === prevViewKey.current) return;
    prevViewKey.current = viewKey;
    if (reduced) {
      enterOpacity.value = 1;
      enterY.value = 0;
      return;
    }
    enterOpacity.value = 0.88;
    enterY.value = 6;
    enterOpacity.value = withTiming(1, { duration: 160 });
    enterY.value = withTiming(0, { duration: 180 });
  }, [viewKey, reduced, enterOpacity, enterY]);

  // Werkelijke toetsenbord-overlap als enige bron van waarheid (voorkomt dubbele insets bij verschoven sheet).
  useEffect(() => {
    if (Platform.OS === "ios") {
      const s1 = Keyboard.addListener("keyboardWillChangeFrame", (e) => {
        setKbOverlap(computeKeyboardOverlap(height, e.endCoordinates.screenY));
      });
      const s2 = Keyboard.addListener("keyboardDidHide", () => setKbOverlap(0));
      return () => {
        s1.remove();
        s2.remove();
      };
    }
    const s1 = Keyboard.addListener("keyboardDidShow", (e) => setKbOverlap(Math.round(e.endCoordinates.height)));
    const s2 = Keyboard.addListener("keyboardDidHide", () => setKbOverlap(0));
    return () => {
      s1.remove();
      s2.remove();
    };
  }, [height]);

  const settle = useCallback(
    (snap: Snap, withHaptic = false) => {
      const changed = currentSnap.current !== snap;
      currentSnap.current = snap;
      setHidden(points[snap]);
      onSnap?.(snap, Math.round(sheetHeight - points[snap]));
      if (snap !== "full") Keyboard.dismiss();
      if (withHaptic && changed) haptic.light();
    },
    [points, sheetHeight, onSnap],
  );

  // Werkelijke paneelhoogte en y-positie bijwerken als schermhoogte of peekHeight wijzigt.
  useEffect(() => {
    const snap = currentSnap.current;
    y.value = reduced ? points[snap] : withSpring(points[snap], MOTION.smooth);
    setHidden(points[snap]);
    onSnap?.(snap, Math.round(sheetHeight - points[snap]));
  }, [points, sheetHeight, onSnap, reduced, y]);

  const snapTo = useCallback(
    (snap: Snap, withHaptic = false) => {
      y.value = reduced ? points[snap] : withSpring(points[snap], MOTION.smooth);
      settle(snap, withHaptic);
    },
    [points, reduced, settle, y],
  );

  useImperativeHandle(
    ref,
    () => ({
      snapTo: (s) => snapTo(s, false),
      scrollToTop: () => {
        scrollY.value = 0;
        scroll.current?.scrollTo({ y: 0, animated: false });
      },
    }),
    [snapTo, scrollY],
  );

  const headPan = useMemo(
    () =>
      Gesture.Pan()
        .onBegin(() => {
          headStart.value = y.value;
        })
        .onUpdate((e) => {
          y.value = Math.min(points.peek + 40, Math.max(-20, headStart.value + e.translationY));
        })
        .onEnd((e) => {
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
        }),
    [points, reduced, settle, y, headStart],
  );

  // Veilige neerwaartse body-drag bovenaan de lijst: faalt direct bij omhoog scrollen of horizontaal vegen.
  const bodyPan = useMemo(
    () =>
      Gesture.Pan()
        .enabled(BODY_DRAG_ENABLED)
        .activeOffsetY(14)
        .failOffsetY(-10)
        .failOffsetX([-10, 10])
        .onBegin(() => {
          bodyDragging.value = false;
        })
        .onUpdate((e) => {
          if (bodyDragBlocked.value) return;
          if (!bodyDragging.value) {
            if (scrollY.value <= 1 && e.translationY > 0) {
              bodyDragging.value = true;
              bodyDragStartY.value = y.value;
              bodyDragOriginT.value = e.translationY;
            } else {
              return;
            }
          }
          const delta = e.translationY - bodyDragOriginT.value;
          y.value = Math.min(points.peek + 40, Math.max(0, bodyDragStartY.value + delta));
        })
        .onEnd((e) => {
          if (!bodyDragging.value) return;
          bodyDragging.value = false;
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
        })
        .onFinalize(() => {
          bodyDragging.value = false;
        }),
    [points, reduced, settle, y, scrollY, bodyDragBlocked, bodyDragging, bodyDragStartY, bodyDragOriginT],
  );

  const nativeScroll = useMemo(() => Gesture.Native(), []);
  const bodyGesture = useMemo(() => Gesture.Simultaneous(bodyPan, nativeScroll), [bodyPan, nativeScroll]);
  const gestureCtx = useMemo<SheetGestureCtx>(() => ({ bodyDragBlocked, bodyPan }), [bodyDragBlocked, bodyPan]);

  const onScroll = useAnimatedScrollHandler({
    onScroll: (e) => {
      scrollY.value = e.contentOffset.y;
    },
  });

  const halfSpan = Math.max(1, points.half);

  const outerStyle = useAnimatedStyle(() => {
    const sideInset = interpolate(y.value, [0, halfSpan], [0, 8], Extrapolation.CLAMP);
    const radius = interpolate(y.value, [0, halfSpan], [28, 36], Extrapolation.CLAMP);
    return {
      left: sideInset,
      right: sideInset,
      borderTopLeftRadius: radius,
      borderTopRightRadius: radius,
      transform: [{ translateY: y.value }],
    };
  }, [halfSpan]);

  const clipStyle = useAnimatedStyle(() => {
    const radius = interpolate(y.value, [0, halfSpan], [28, 36], Extrapolation.CLAMP);
    return {
      borderTopLeftRadius: radius,
      borderTopRightRadius: radius,
    };
  }, [halfSpan]);

  const solidBackdropStyle = useAnimatedStyle(() => ({
    opacity: interpolate(y.value, [0, halfSpan], [1, 0], Extrapolation.CLAMP),
  }), [halfSpan]);

  const contentEnterStyle = useAnimatedStyle(() => ({
    opacity: enterOpacity.value,
    transform: [{ translateY: enterY.value }],
  }));

  const contentBottom = computeSheetScrollBottom({ hidden, insetBottom: insets.bottom, keyboardOverlap: kbOverlap });

  return (
    <Animated.View style={[curve, styles.sheetOuter, shadow, { height: sheetHeight, top }, outerStyle]}>
      <Animated.View style={[curve, styles.sheetClip, { borderColor: c.line }, clipStyle]}>
        {/* Liquid Glass basislaag op permanente opacity 1 (nooit opacity: 0 op GlassView). */}
        <GlassSurface
          glassStyle="regular"
          colorScheme={isDark ? "dark" : "light"}
          tintColor={isDark ? "rgba(15, 22, 31, 0.86)" : "rgba(242, 245, 249, 0.84)"}
          style={[StyleSheet.absoluteFill, styles.glassRadius]}
        />
        {/* Dekkende paneellaag die op `full` vloeiend naar opacity 1 gaat voor rustig lezen. */}
        <Animated.View pointerEvents="none" style={[StyleSheet.absoluteFill, { backgroundColor: c.sheet }, solidBackdropStyle]} />
        <GestureDetector gesture={headPan}>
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
        <GestureDetector gesture={bodyGesture}>
          <Animated.ScrollView
            ref={scroll}
            style={styles.body}
            contentContainerStyle={{ paddingHorizontal: 16, paddingBottom: contentBottom }}
            scrollIndicatorInsets={{ bottom: hidden + kbOverlap }}
            onScroll={onScroll}
            scrollEventThrottle={16}
            bounces={false}
            keyboardShouldPersistTaps="handled"
            keyboardDismissMode={Platform.OS === "ios" ? "interactive" : "on-drag"}
            showsVerticalScrollIndicator={false}
          >
            <SheetGestureContext.Provider value={gestureCtx}>
              <Animated.View style={contentEnterStyle}>{children}</Animated.View>
            </SheetGestureContext.Provider>
          </Animated.ScrollView>
        </GestureDetector>
      </Animated.View>
    </Animated.View>
  );
});

const styles = StyleSheet.create({
  sheetOuter: { position: "absolute" },
  sheetClip: { flex: 1, overflow: "hidden", borderWidth: StyleSheet.hairlineWidth, borderBottomWidth: 0 },
  glassRadius: { borderTopLeftRadius: 36, borderTopRightRadius: 36 },
  headWrap: { paddingTop: 6, paddingHorizontal: 16, paddingBottom: 10 },
  gripHit: { alignSelf: "center", paddingVertical: 4, paddingHorizontal: 24, marginBottom: 6 },
  grip: { width: 38, height: 5, borderRadius: 3 },
  body: { flex: 1 },
});
