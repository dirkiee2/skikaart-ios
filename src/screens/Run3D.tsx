import { useRef, useState } from "react";
import { ActivityIndicator, Modal, Pressable, StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { WebView } from "react-native-webview";
import { C, WEB_BASE } from "../theme";
import { IconClose } from "../ui/icons";

/**
 * 3D-terrein en de vlucht over de piste. De kaartbibliotheek voor iOS tekent nog geen 3D-terrein;
 * daarom toont dit scherm de 3D-weergave van de web-app (ingebed, zonder zoekbalk en paneel).
 * Werkt alleen met internet.
 */
const FORWARD_ERRORS = `
  (function () {
    var send = function (m) { try { window.ReactNativeWebView.postMessage(String(m).slice(0, 500)); } catch (e) {} };
    window.addEventListener("error", function (e) { send("fout: " + e.message); });
    window.addEventListener("unhandledrejection", function (e) { send("promise: " + (e.reason && e.reason.message || e.reason)); });
    var ce = console.error; console.error = function () { send("console: " + Array.prototype.join.call(arguments, " ")); ce.apply(console, arguments); };
    var cw = console.warn; console.warn = function () { send("warn: " + Array.prototype.join.call(arguments, " ")); cw.apply(console, arguments); };
    send("geladen: " + location.href + " webgl=" + !!document.createElement("canvas").getContext("webgl2"));
  })();
  true;
`;

export function Run3D({ areaId, group, title, fly, onClose }: { areaId: string; group: string; title: string; fly: boolean; onClose: () => void }) {
  const insets = useSafeAreaInsets();
  const [loading, setLoading] = useState(true);
  const [failed, setFailed] = useState<string | null>(null);
  const [crashed, setCrashed] = useState(false);
  const web = useRef<{ reload(): void } | null>(null);
  const retried = useRef(false);
  const url = `${WEB_BASE}#embed3d=${encodeURIComponent(`${areaId}|${group}`)}${fly ? "&vlieg=1" : ""}`;
  return (
    <Modal visible animationType="slide" presentationStyle="fullScreen" onRequestClose={onClose}>
      <View style={{ flex: 1, backgroundColor: C.snow }}>
        <WebView
          ref={(r) => {
            web.current = r as unknown as { reload(): void } | null;
          }}
          source={{ uri: url }}
          style={{ flex: 1 }}
          onLoadEnd={() => setLoading(false)}
          onLoad={() => setFailed(null)}
          onError={(e) => {
            const { code, description } = e.nativeEvent;
            // -999: een eerdere laadactie is afgebroken (bijv. door een hash-wijziging); geen echte fout.
            if (code === -999) return;
            setFailed(`${description} (${code})`);
          }}
          bounces={false}
          javaScriptEnabled
          domStorageEnabled
          allowsInlineMediaPlayback
          webviewDebuggingEnabled
          // Fouten uit de webweergave in de app-log (voor het opsporen van problemen).
          injectedJavaScriptBeforeContentLoaded={FORWARD_ERRORS}
          onMessage={(e) => console.log("[3D]", e.nativeEvent.data)}
          onContentProcessDidTerminate={() => {
            // iOS stopte de webweergave (meestal te weinig geheugen): één keer vanzelf opnieuw.
            if (!retried.current) {
              retried.current = true;
              web.current?.reload();
              return;
            }
            setCrashed(true);
          }}
        />
        <View style={[styles.top, { top: insets.top + 8 }]}>
          <Text style={styles.title} numberOfLines={1}>
            {fly ? "Vlucht" : "3D"} · {title}
          </Text>
          <Pressable onPress={onClose} style={styles.close} accessibilityLabel="Sluiten" hitSlop={10}>
            <IconClose />
          </Pressable>
        </View>
        {loading && !failed && !crashed ? (
          <View style={styles.center} pointerEvents="none">
            <ActivityIndicator color={C.ink} />
            <Text style={styles.note}>3D-terrein laden…</Text>
          </View>
        ) : null}
        {failed || crashed ? (
          <View style={[styles.center, { backgroundColor: C.snow }]}>
            <Text style={styles.note}>
              {crashed ? "De 3D-weergave is gestopt, waarschijnlijk door te weinig geheugen. Sluit andere apps en probeer het opnieuw." : "3D werkt alleen met internet. Probeer het opnieuw met bereik."}
            </Text>
            {failed ? <Text style={styles.detail}>{failed}</Text> : null}
            <Pressable
              style={styles.retry}
              onPress={() => {
                setFailed(null);
                setCrashed(false);
                setLoading(true);
                retried.current = false;
                web.current?.reload();
              }}
            >
              <Text style={styles.retryText}>Opnieuw</Text>
            </Pressable>
          </View>
        ) : null}
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  top: { position: "absolute", left: 12, right: 12, flexDirection: "row", alignItems: "center", gap: 10, backgroundColor: C.glass, borderRadius: 22, paddingLeft: 16, paddingRight: 6, height: 44 },
  title: { flex: 1, fontSize: 15, fontWeight: "700", color: C.ink },
  close: { width: 34, height: 34, borderRadius: 17, backgroundColor: C.track, alignItems: "center", justifyContent: "center" },
  center: { position: "absolute", top: 0, left: 0, right: 0, bottom: 0, alignItems: "center", justifyContent: "center", gap: 10, padding: 24 },
  note: { fontSize: 15, color: C.ink2, textAlign: "center" },
  detail: { fontSize: 12, color: C.ink3, textAlign: "center" },
  retry: { marginTop: 8, backgroundColor: C.ink, borderRadius: 13, paddingHorizontal: 20, paddingVertical: 12 },
  retryText: { color: "#fff", fontSize: 16, fontWeight: "600" },
});
