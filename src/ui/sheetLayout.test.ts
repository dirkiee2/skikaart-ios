import { describe, expect, it } from "vitest";
import {
  computeAttributionBottom,
  computeKeyboardOverlap,
  computeMapPadding,
  computeSheetGeometry,
  computeSheetMorph,
  computeSheetScrollBottom,
} from "./sheetLayout";

describe("sheetLayout", () => {
  it("computes valid full/half/peek detents on standard iPhone without top 66pt search bar margin", () => {
    const g = computeSheetGeometry({ windowHeight: 852, insetTop: 59, insetBottom: 34, peekHeight: 150 });
    expect(g.top).toBe(67);
    expect(g.sheetHeight).toBe(785);
    expect(g.points.full).toBe(0);
    expect(g.points.half).toBeGreaterThan(0);
    expect(g.points.peek).toBeGreaterThan(g.points.half);
    expect(g.points.peek).toBeLessThan(g.sheetHeight);
  });

  it("stays monotonic and non-overlapping on a short iPhone (SE height)", () => {
    const g = computeSheetGeometry({ windowHeight: 667, insetTop: 20, insetBottom: 0, peekHeight: 160 });
    expect(g.points.full).toBe(0);
    expect(g.points.half).toBeGreaterThan(0);
    expect(g.points.peek).toBeGreaterThan(g.points.half);
  });

  it("computes exact keyboard overlap and avoids double-counting insetBottom", () => {
    expect(computeKeyboardOverlap(852, 516)).toBe(336);
    expect(computeKeyboardOverlap(852, 852)).toBe(0);
    expect(computeKeyboardOverlap(852, 900)).toBe(0);

    // Full sheet (hidden=0) with keyboard open: keyboard dominates insetBottom
    expect(computeSheetScrollBottom({ hidden: 0, insetBottom: 34, keyboardOverlap: 336 })).toBe(364);
    // Half sheet (hidden=359) without keyboard: uses insetBottom
    expect(computeSheetScrollBottom({ hidden: 359, insetBottom: 34, keyboardOverlap: 0 })).toBe(421);
  });

  it("keeps at least 160pt free vertical map aperture even when sheet is full", () => {
    const pFull = computeMapPadding({ windowHeight: 852, insetTop: 59, sheetVisible: 785 });
    expect(pFull.top).toBe(75);
    expect(852 - pFull.top - pFull.bottom).toBeGreaterThanOrEqual(160);

    const pHalf = computeMapPadding({ windowHeight: 852, insetTop: 59, sheetVisible: 426 });
    expect(pHalf.bottom).toBe(442);
    expect(pHalf.right).toBe(72);
  });

  it("keeps attribution right above the visible sheet edge", () => {
    expect(computeAttributionBottom({ windowHeight: 852, insetTop: 59, sheetVisible: 184 })).toBe(194);
    expect(computeAttributionBottom({ windowHeight: 852, insetTop: 59, sheetVisible: 785 })).toBe(731);
  });

  it("morphs smoothly from edge-to-edge solid full sheet to detached 36pt concentric floating card", () => {
    const atFull = computeSheetMorph(0, 360);
    expect(atFull).toEqual({ detached: 0, sideInset: 0, topRadius: 28, solidOpacity: 1 });

    const atMid = computeSheetMorph(180, 360);
    expect(atMid).toEqual({ detached: 0.5, sideInset: 4, topRadius: 32, solidOpacity: 0.5 });

    const atHalf = computeSheetMorph(360, 360);
    expect(atHalf).toEqual({ detached: 1, sideInset: 8, topRadius: 36, solidOpacity: 0 });

    // Clamps cleanly at peek and negative overscroll
    expect(computeSheetMorph(600, 360)).toEqual({ detached: 1, sideInset: 8, topRadius: 36, solidOpacity: 0 });
    expect(computeSheetMorph(-20, 360)).toEqual({ detached: 0, sideInset: 0, topRadius: 28, solidOpacity: 1 });
  });
});
