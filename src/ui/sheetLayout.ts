import type { Snap } from "./Sheet";

/** Vrije ruimte tussen statusbalk/Dynamic Island en de bovenrand van het uitgeschoven paneel. */
export const SHEET_TOP_GAP = 8;

export interface SheetGeometry {
  top: number;
  sheetHeight: number;
  points: Record<Snap, number>;
}

/**
 * Berekent de paneelhoogte en de drie standen (full, half, peek) zonder vaste 66 pt zoekbalk-marge.
 * Werkt ook veilig op korte telefoons (bijv. iPhone SE / 16e).
 */
export function computeSheetGeometry({
  windowHeight,
  insetTop,
  insetBottom,
  peekHeight,
}: {
  windowHeight: number;
  insetTop: number;
  insetBottom: number;
  peekHeight: number;
}): SheetGeometry {
  const top = insetTop + SHEET_TOP_GAP;
  const sheetHeight = Math.max(240, Math.round(windowHeight - top));
  const halfVisible = Math.max(180, Math.min(sheetHeight - 56, Math.round(windowHeight * 0.5)));
  const peekVisible = Math.max(96, Math.min(halfVisible - 24, Math.round(peekHeight + insetBottom)));
  return {
    top,
    sheetHeight,
    points: {
      full: 0,
      half: Math.max(0, sheetHeight - halfVisible),
      peek: Math.max(0, sheetHeight - peekVisible),
    },
  };
}

/** Werkelijke verticale overlap van het iOS-toetsenbord met het scherm. */
export function computeKeyboardOverlap(windowHeight: number, keyboardEndScreenY: number): number {
  if (!Number.isFinite(keyboardEndScreenY)) return 0;
  return Math.max(0, Math.round(windowHeight - keyboardEndScreenY));
}

/**
 * Eén eigenaar voor de ondermarge van de scrollbare paneelinhoud:
 * combineert het verborgen onderste deel van de verschoven sheet met het toetsenbord of de home-indicator.
 */
export function computeSheetScrollBottom({
  hidden,
  insetBottom,
  keyboardOverlap,
}: {
  hidden: number;
  insetBottom: number;
  keyboardOverlap: number;
}): number {
  return Math.round(Math.max(0, hidden) + Math.max(insetBottom, keyboardOverlap) + 28);
}

/**
 * Werkelijke vrije kaartrechthoek voor fitBounds en flyTo:
 * houdt bovenin alleen de veilige marge vrij (geen oude 120 pt zoekbalk-marge),
 * rechts ruimte voor de zwevende kaartknoppen en onderin de gemeten zichtbare paneelhoogte
 * begrensd zodat er altijd een geldige kaartopening (>= 160 pt) overblijft.
 */
export function computeMapPadding({
  windowHeight,
  insetTop,
  sheetVisible,
}: {
  windowHeight: number;
  insetTop: number;
  sheetVisible: number;
}): { top: number; bottom: number; left: number; right: number } {
  const top = Math.round(insetTop + 16);
  const maxBottom = Math.max(24, windowHeight - top - 160);
  const bottom = Math.round(Math.min(Math.max(20, sheetVisible + 16), maxBottom));
  return { top, bottom, left: 20, right: 72 };
}

/** Houdt de kaartattributie direct boven de paneelrand zichtbaar zolang de kaart in beeld is. */
export function computeAttributionBottom({
  windowHeight,
  insetTop,
  sheetVisible,
}: {
  windowHeight: number;
  insetTop: number;
  sheetVisible: number;
}): number {
  const maxBottom = Math.max(120, windowHeight - insetTop - 72);
  return Math.round(Math.max(10, Math.min(sheetVisible, maxBottom) + 10));
}

export interface SheetMorph {
  /** 0 op volledig scherm (rand-tot-rand), 1 loszwevend op half/peek. */
  detached: number;
  /** Horizontale inspringing in punten: 0 pt op full, 8 pt op half/peek. */
  sideInset: number;
  /** Concentrische bovenhoekradius: 28 pt op full, 36 pt op half/peek. */
  topRadius: number;
  /** Dekking van de ondoorzichtige paneellaag boven Liquid Glass: 1 op full, 0 op half/peek. */
  solidOpacity: number;
}

/** Continue concentrische morfing tussen loszwevend paneel (peek/half) en rand-tot-rand (full). */
export function computeSheetMorph(y: number, halfY: number): SheetMorph {
  const span = Math.max(1, halfY);
  const detached = Math.min(1, Math.max(0, y / span));
  return {
    detached,
    sideInset: 8 * detached,
    topRadius: 28 + 8 * detached,
    solidOpacity: 1 - detached,
  };
}
