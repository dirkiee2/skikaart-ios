import * as Location from "expo-location";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { AppState as RNAppState, Share } from "react-native";
import { distanceMeters } from "../../shared/data/elevation";
import { readJson, writeJson } from "../data/storage";
import { WEB_BASE } from "../theme";
import * as api from "./api";

export interface FamilyCtx {
  creds: api.Credentials | null;
  state: api.FamilyState | null;
  status: "none" | "loading" | "ready";
  error: string | null;
  shareLocation: boolean;
  /** Paneel open (vanuit de familieknop op de kaart)? */
  open: boolean;
  /** Code uit een uitnodigingslink (skikaart://familie/ABC-123). */
  inviteCode: string | null;
  setOpen(open: boolean, invite?: string | null): void;
  create(memberName: string): Promise<void>;
  join(code: string, memberName: string): Promise<void>;
  leave(): Promise<void>;
  refresh(): Promise<void>;
  invite(): Promise<void>;
  setShareLocation(on: boolean): void;
  setMeet(m: { name: string; lon: number; lat: number; time: string; area?: string }): Promise<boolean>;
  clearMeet(): Promise<void>;
  addPlan(p: { label: string; kind: string; lon: number; lat: number; area?: string }): Promise<boolean>;
  togglePlan(id: string): Promise<void>;
  removePlan(id: string): Promise<void>;
}

const Ctx = createContext<FamilyCtx | null>(null);
export const useFamily = () => {
  const v = useContext(Ctx);
  if (!v) throw new Error("useFamily buiten FamilyProvider");
  return v;
};

export function FamilyProvider({ children, onPosition }: { children: ReactNode; onPosition: (p: [number, number]) => void }) {
  const [creds, setCreds] = useState<api.Credentials | null>(null);
  const [state, setState] = useState<api.FamilyState | null>(null);
  const [status, setStatus] = useState<FamilyCtx["status"]>("none");
  const [error, setError] = useState<string | null>(null);
  const [shareLocation, setShareLocationState] = useState(true);
  const [open, setOpenState] = useState(false);
  const [inviteCode, setInviteCode] = useState<string | null>(null);
  const lastSent = useRef<{ ts: number; lon: number; lat: number } | null>(null);
  const credsRef = useRef(creds);
  credsRef.current = creds;

  const fail = useCallback((err: unknown) => {
    const e = err instanceof api.FamilyError ? err : null;
    if (e && (e.status === 401 || e.status === 404)) {
      // Groep weg of niet meer lid: opnieuw beginnen.
      setCreds(null);
      setState(null);
      setStatus("none");
      void api.saveCredentials(null);
    }
    setError(e?.message ?? "Er ging iets mis met de familiegroep.");
  }, []);

  const refresh = useCallback(async () => {
    const c = credsRef.current;
    if (!c) return;
    try {
      const s = await api.getState(c);
      setState(s);
      setStatus("ready");
      setError(null);
      void writeJson("family-state.json", s);
    } catch (err) {
      fail(err);
    }
  }, [fail]);

  // Opstarten: bewaarde groep en laatst bekende stand (ook offline zichtbaar).
  useEffect(() => {
    (async () => {
      const prefs = await readJson<{ share: boolean }>("family-prefs.json");
      if (prefs) setShareLocationState(prefs.share);
      const c = await api.loadCredentials();
      if (!c) return;
      setCreds(c);
      setStatus("loading");
      const saved = await readJson<api.FamilyState>("family-state.json");
      if (saved?.group.code === c.code) {
        setState(saved);
        setStatus("ready");
      }
    })();
  }, []);

  // Elke 20 s verversen zolang de app open is.
  useEffect(() => {
    if (!creds) return;
    void refresh();
    let timer = setInterval(refresh, 20_000);
    const sub = RNAppState.addEventListener("change", (st) => {
      clearInterval(timer);
      if (st === "active") {
        void refresh();
        timer = setInterval(refresh, 20_000);
      }
    });
    return () => {
      clearInterval(timer);
      sub.remove();
    };
  }, [creds, refresh]);

  // Je positie naar de groep: na 25 m of 30 s, nooit vaker dan eens per 10 s.
  useEffect(() => {
    if (!creds || !shareLocation) return;
    let sub: Location.LocationSubscription | null = null;
    let alive = true;
    (async () => {
      const perm = await Location.requestForegroundPermissionsAsync();
      if (!alive || perm.status !== "granted") return;
      sub = await Location.watchPositionAsync({ accuracy: Location.Accuracy.High, distanceInterval: 15, timeInterval: 15_000 }, (p) => {
        const lon = p.coords.longitude;
        const lat = p.coords.latitude;
        onPosition([lon, lat]);
        const now = Date.now();
        const last = lastSent.current;
        const moved = last ? distanceMeters([last.lon, last.lat], [lon, lat]) : Infinity;
        if (last && (now - last.ts < 10_000 || (moved < 25 && now - last.ts < 30_000))) return;
        lastSent.current = { ts: now, lon, lat };
        const c = credsRef.current;
        if (c) api.sendPosition(c, { lon, lat, acc: p.coords.accuracy ? Math.round(p.coords.accuracy) : undefined }).catch(() => {});
      });
      if (!alive) sub.remove();
    })();
    return () => {
      alive = false;
      sub?.remove();
    };
  }, [creds, shareLocation, onPosition]);

  const start = useCallback(
    async (c: api.Credentials) => {
      await api.saveCredentials(c);
      setCreds(c);
      setStatus("loading");
      setInviteCode(null);
      setError(null);
    },
    [],
  );

  const value = useMemo<FamilyCtx>(
    () => ({
      creds,
      state,
      status,
      error,
      shareLocation,
      open,
      inviteCode,
      setOpen(o, invite) {
        setOpenState(o);
        if (invite !== undefined) setInviteCode(invite);
        if (o) {
          setError(null);
          void refresh();
        }
      },
      async create(name) {
        try {
          await start(await api.createGroup(`Skivakantie van ${name}`, name));
        } catch (err) {
          fail(err);
        }
      },
      async join(code, name) {
        try {
          await start(await api.joinGroup(api.normalizeCode(code), name));
        } catch (err) {
          fail(err);
        }
      },
      async leave() {
        if (creds) await api.leaveGroup(creds).catch(() => {});
        await api.saveCredentials(null);
        setCreds(null);
        setState(null);
        setStatus("none");
      },
      refresh,
      async invite() {
        if (!creds) return;
        await Share.share({
          message: `Doe mee met onze familiegroep in de Skikaart (code ${creds.code}). Met de iPhone-app: tik op Familie en vul de code in. Of open: ${WEB_BASE}#familie=${creds.code}`,
        });
      },
      setShareLocation(on) {
        setShareLocationState(on);
        void writeJson("family-prefs.json", { share: on });
      },
      async setMeet(m) {
        if (!creds) return false;
        try {
          await api.setMeet(creds, m);
          await refresh();
          return true;
        } catch (err) {
          fail(err);
          return false;
        }
      },
      async clearMeet() {
        if (!creds) return;
        await api.clearMeet(creds).then(refresh, fail);
      },
      async addPlan(p) {
        if (!creds) return false;
        try {
          await api.addPlan(creds, p);
          await refresh();
          return true;
        } catch (err) {
          fail(err);
          return false;
        }
      },
      async togglePlan(id) {
        const item = state?.plan.find((x) => x.id === id);
        if (!creds || !item || !state) return;
        setState({ ...state, plan: state.plan.map((x) => (x.id === id ? { ...x, done: !x.done } : x)) });
        await api.setPlanDone(creds, id, !item.done).then(refresh, fail);
      },
      async removePlan(id) {
        if (!creds) return;
        await api.removePlan(creds, id).then(refresh, fail);
      },
    }),
    [creds, state, status, error, shareLocation, open, inviteCode, refresh, start, fail],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}
