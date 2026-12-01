import * as Haptics from "expo-haptics";
import { Platform } from "react-native";

const run = (fn: () => Promise<void>) => {
  if (Platform.OS === "web") return;
  void fn().catch(() => {});
};

/**
 * Spaarzame Taptic Engine feedback volgens Apple HIG (Playing Haptics):
 * alleen bij betekenisvolle overgangen (detent-snap, segment/filterwissel,
 * start/stop opname, steilheidsovergang, offline klaar/fout) — niet op elke knop.
 */
export const haptic = {
  selection: () => run(() => Haptics.selectionAsync()),
  light: () => run(() => Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light)),
  medium: () => run(() => Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium)),
  success: () => run(() => Haptics.notificationAsync(Haptics.NotificationFeedbackType.Success)),
  error: () => run(() => Haptics.notificationAsync(Haptics.NotificationFeedbackType.Error)),
};
