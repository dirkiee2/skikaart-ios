import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { StyleSheet, Text, View } from "react-native";
import Animated, { useAnimatedStyle, useReducedMotion, useSharedValue, withSpring, withTiming } from "react-native-reanimated";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { MOTION, useTheme } from "../theme";
import { GlassSurface } from "./Glass";
import { IconCheckCircle } from "./icons";

type ToastTone = "ok" | "info";
interface ToastMsg {
  id: number;
  text: string;
  tone: ToastTone;
}

const ToastCtx = createContext<{ show: (text: string, tone?: ToastTone) => void }>({ show: () => {} });

export function useToast() {
  return useContext(ToastCtx);
}

/** Zwevende Liquid Glass bevestigingspil (gebruikt translate/scale i.p.v. opacity op GlassView). */
export function ToastProvider({ children }: { children: ReactNode }) {
  const [msg, setMsg] = useState<ToastMsg | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const seq = useRef(0);

  const show = useCallback((text: string, tone: ToastTone = "ok") => {
    const id = ++seq.current;
    setMsg({ id, text, tone });
    if (timer.current) clearTimeout(timer.current);
    timer.current = setTimeout(() => {
      setMsg((cur) => (cur?.id === id ? null : cur));
    }, 2600);
  }, []);

  useEffect(() => () => {
    if (timer.current) clearTimeout(timer.current);
  }, []);

  return (
    <ToastCtx.Provider value={{ show }}>
      {children}
      {msg ? <ToastPill key={msg.id} msg={msg} /> : null}
    </ToastCtx.Provider>
  );
}

function ToastPill({ msg }: { msg: ToastMsg }) {
  const insets = useSafeAreaInsets();
  const { c, shadow } = useTheme();
  const reduced = useReducedMotion();
  const y = useSharedValue(reduced ? 0 : -18);
  const sc = useSharedValue(reduced ? 1 : 0.94);

  useEffect(() => {
    if (reduced) return;
    y.value = withSpring(0, MOTION.snappy);
    sc.value = withTiming(1, { duration: 180 });
  }, [reduced, y, sc]);

  const anim = useAnimatedStyle(() => ({
    transform: [{ translateY: y.value }, { scale: sc.value }],
  }));

  return (
    <View pointerEvents="none" style={[styles.wrap, { top: insets.top + 66 }]}>
      <Animated.View style={[shadow, anim]}>
        <GlassSurface style={styles.pill}>
          <IconCheckCircle size={18} color={msg.tone === "ok" ? c.ok : c.focus} />
          <Text style={[styles.text, { color: c.ink }]} numberOfLines={2}>
            {msg.text}
          </Text>
        </GlassSurface>
      </Animated.View>
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { position: "absolute", left: 16, right: 16, zIndex: 50, alignItems: "center" },
  pill: { flexDirection: "row", alignItems: "center", gap: 8, paddingHorizontal: 14, paddingVertical: 10, borderRadius: 9999, maxWidth: "100%" },
  text: { fontSize: 14, fontWeight: "600", flexShrink: 1 },
});
