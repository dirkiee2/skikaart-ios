// Gekopieerd uit Ski-app/src/ui/format.ts — niet hier aanpassen, maar daar en opnieuw syncen.
const nf0 = new Intl.NumberFormat("nl-NL", { maximumFractionDigits: 0 });
const nf1 = new Intl.NumberFormat("nl-NL", { maximumFractionDigits: 1 });

export function meters(m: number): string {
  return `${nf0.format(Math.round(m))} m`;
}

export function distance(m: number): string {
  if (m < 1000) return `${nf0.format(Math.round(m / 10) * 10)} m`;
  return `${nf1.format(m / 1000)} km`;
}

export function km(value: number): string {
  return value < 10 ? `${nf1.format(value)} km` : `${nf0.format(Math.round(value))} km`;
}

export function percent(p: number): string {
  return `${nf0.format(Math.round(p))}%`;
}

export function count(n: number): string {
  return nf0.format(n);
}

export function minutes(min: number): string {
  if (min < 1) return `${Math.round(min * 60)} sec`;
  const whole = Math.floor(min);
  const sec = Math.round((min - whole) * 60);
  return sec ? `${whole} min ${sec} s` : `${whole} min`;
}

export function relativeDays(ts: number, now = Date.now()): string {
  const days = Math.floor((now - ts) / 86_400_000);
  if (days <= 0) return "vandaag";
  if (days === 1) return "gisteren";
  return `${days} dagen geleden`;
}

export function escapeHtml(s: string): string {
  return s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);
}
