/**
 * Familiegroep: dezelfde server als de web-app (Cloudflare Worker, /api/groups/...).
 * Wie in de web-app of in deze app in dezelfde groep zit, ziet elkaar.
 */
import { WEB_BASE } from "../theme";
import { readJson, removeFile, writeJson } from "../data/storage";

export interface Credentials {
  code: string;
  memberId: string;
  token: string;
  name: string;
}
export interface FamilyMember {
  id: string;
  name: string;
  color: string;
  pos?: { lon: number; lat: number; acc?: number; ts: number };
  hasPush: boolean;
}
export interface FamilyMeet {
  name: string;
  lon: number;
  lat: number;
  time: string;
  area?: string;
  by: string;
  ts: number;
}
export interface FamilyPlanItem {
  id: string;
  label: string;
  kind: string;
  lon: number;
  lat: number;
  area?: string;
  done: boolean;
  by: string;
  ts: number;
}
export interface FamilyState {
  group: { code: string; name: string };
  you: string;
  members: FamilyMember[];
  meet: FamilyMeet | null;
  plan: FamilyPlanItem[];
}

export class FamilyError extends Error {
  constructor(
    public status: number,
    message: string,
  ) {
    super(message);
  }
}

const API = `${WEB_BASE}api/groups`;

async function call<T>(path: string, init: { method?: string; body?: unknown; auth?: Credentials } = {}): Promise<T> {
  const headers: Record<string, string> = {};
  if (init.body !== undefined) headers["content-type"] = "application/json";
  if (init.auth) headers.authorization = `Bearer ${init.auth.memberId}.${init.auth.token}`;
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 10_000);
  let res: Response;
  let data: T & { error?: string };
  try {
    res = await fetch(`${API}${path}`, {
      method: init.method ?? "GET",
      headers,
      body: init.body !== undefined ? JSON.stringify(init.body) : undefined,
      signal: ctrl.signal,
    });
    data = (await res.json().catch(() => ({}))) as T & { error?: string };
  } catch {
    throw new FamilyError(0, "De familieserver is niet bereikbaar. Heb je internet?");
  } finally {
    clearTimeout(timer);
  }
  if (!res.ok) throw new FamilyError(res.status, data.error ?? `Fout ${res.status}`);
  return data;
}

type JoinResult = { code: string; member: { id: string; name: string; color: string }; token: string };
const toCreds = (r: JoinResult): Credentials => ({ code: r.code, memberId: r.member.id, token: r.token, name: r.member.name });

export const createGroup = (groupName: string, memberName: string) => call<JoinResult>("", { method: "POST", body: { groupName, memberName } }).then(toCreds);
export const joinGroup = (code: string, memberName: string) =>
  call<JoinResult>(`/${encodeURIComponent(code)}/members`, { method: "POST", body: { memberName } }).then(toCreds);
export const getState = (c: Credentials) => call<FamilyState>(`/${c.code}/state`, { auth: c });
export const sendPosition = (c: Credentials, p: { lon: number; lat: number; acc?: number }) => call(`/${c.code}/position`, { method: "POST", auth: c, body: p });
export const setMeet = (c: Credentials, m: { name: string; lon: number; lat: number; time: string; area?: string }) =>
  call(`/${c.code}/meet`, { method: "PUT", auth: c, body: m });
export const shareLocation = (c: Credentials, x: { text: string; lon: number; lat: number; area?: string }) => call(`/${c.code}/share`, { method: "POST", auth: c, body: x });
export const clearMeet = (c: Credentials) => call(`/${c.code}/meet`, { method: "DELETE", auth: c });
export const addPlan = (c: Credentials, p: { label: string; kind: string; lon: number; lat: number; area?: string }) =>
  call<FamilyPlanItem>(`/${c.code}/plan`, { method: "POST", auth: c, body: p });
export const setPlanDone = (c: Credentials, id: string, done: boolean) =>
  call(`/${c.code}/plan/${encodeURIComponent(id)}`, { method: "PATCH", auth: c, body: { done } });
export const removePlan = (c: Credentials, id: string) => call(`/${c.code}/plan/${encodeURIComponent(id)}`, { method: "DELETE", auth: c });
export const leaveGroup = (c: Credentials) => call(`/${c.code}/leave`, { method: "POST", auth: c });

export const loadCredentials = () => readJson<Credentials>("family.json");
export const saveCredentials = (c: Credentials | null) => (c ? writeJson("family.json", c) : (removeFile("family.json"), Promise.resolve()));

/** "net", "3 min geleden", "1 uur geleden". */
export function ago(ts: number, now = Date.now()): string {
  const min = Math.round((now - ts) / 60_000);
  if (min < 1) return "net";
  if (min < 60) return `${min} min geleden`;
  const h = Math.round(min / 60);
  return h === 1 ? "1 uur geleden" : `${h} uur geleden`;
}

export function normalizeCode(input: string): string {
  const s = input.toUpperCase().replace(/[^A-Z0-9]/g, "");
  return s.length === 6 ? `${s.slice(0, 3)}-${s.slice(3)}` : input.trim().toUpperCase();
}
