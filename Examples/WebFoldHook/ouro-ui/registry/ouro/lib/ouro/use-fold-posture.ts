"use client";

import { useMemo, useSyncExternalStore } from "react";
import type { OuroFoldHinge, OuroFoldPosture, OuroFoldRegion, OuroFoldRules } from "@/registry/ouro/lib/ouro/fold-posture";
import { resolveFoldPosture } from "@/registry/ouro/lib/ouro/fold-posture";

export type { OuroFoldHostInput };
export { FOLD_INPUT_EVENT, foldInputFromSegments, isFoldHostInput, useFoldHostInput, useFoldPosture, useViewportSegments, useViewportSize };

/** What a native host (Apple's `OuroFoldReader`, Android's WindowManager) reports about the fold. */
type OuroFoldHostInput = { hinge: OuroFoldHinge; regions: OuroFoldRegion[] };

/**
 * The event a native host dispatches on `window` to report the fold: `new CustomEvent(FOLD_INPUT_EVENT, { detail })`,
 * with `detail` an {@link OuroFoldHostInput}. The host redispatches it whenever the hinge or the regions change.
 *
 * Set `window.ouroFoldInput` to the same report, as a new object, before dispatching. A page that starts listening
 * after the first report, such as one still loading, reads the fold from there.
 *
 * @claim "reads the fold from there" registry/ouro/lib/ouro/use-fold-posture.test.tsx verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useFoldHostInput > reads the report a host left on window before the page mounted)
 */
const FOLD_INPUT_EVENT = "ouro-fold-input";

function isFoldHinge(value: unknown): value is OuroFoldHinge {
  if (typeof value !== "object" || value === null) return false;
  const kind = (value as { kind?: unknown }).kind;
  if (kind === "none" || kind === "closed" || kind === "fullyOpen") return true;
  return kind === "partiallyOpen" && typeof (value as { angleDegrees?: unknown }).angleDegrees === "number";
}

function isFoldRegion(value: unknown): value is OuroFoldRegion {
  if (typeof value !== "object" || value === null) return false;
  const { frame, isActive } = value as { frame?: unknown; isActive?: unknown };
  if (typeof isActive !== "boolean" || typeof frame !== "object" || frame === null) return false;
  const { x, y, width, height } = frame as Record<string, unknown>;
  return typeof x === "number" && typeof y === "number" && typeof width === "number" && typeof height === "number";
}

/** Checks an unknown value against the {@link FOLD_INPUT_EVENT} detail shape, so a malformed event changes nothing. */
function isFoldHostInput(value: unknown): value is OuroFoldHostInput {
  if (typeof value !== "object" || value === null) return false;
  const { hinge, regions } = value as { hinge?: unknown; regions?: unknown };
  return isFoldHinge(hinge) && Array.isArray(regions) && regions.every(isFoldRegion);
}

/** A segment from `window.viewport.segments`, read down to the position and size {@link foldInputFromSegments} needs. */
type OuroViewportSegment = { x: number; y: number; width: number; height: number };

/** The Viewport Segments API's `window.viewport`, which the DOM lib types don't carry yet. Its `segments` is `null` in a frame. */
type OuroWindowWithViewport = Window & { viewport?: { readonly segments: readonly DOMRectReadOnly[] | null } };

/**
 * The media features that change with the segments, one for each way a screen folds.
 *
 * @claim "one for each way a screen folds" registry/ouro/lib/ouro/use-fold-posture.test.tsx verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useViewportSegments > reads the segments again when %s changes, with no resize, until it unmounts)
 */
const segmentQueries = ["(horizontal-viewport-segments: 2)", "(vertical-viewport-segments: 2)"];

let lastReadSegments: readonly OuroViewportSegment[] | undefined;

function sameSegment(a: OuroViewportSegment, b: OuroViewportSegment): boolean {
  return a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height;
}

function readViewportSegments(): readonly OuroViewportSegment[] | undefined {
  // Stryker disable next-line ConditionalExpression,StringLiteral: every test runs in a browser-like environment
  // with window defined; only a real server, which has no window to read a viewport from, takes this branch.
  /* istanbul ignore if @preserve -- server only, which has no window to read a viewport from */
  if (typeof window === "undefined") return undefined;
  const read = (window as OuroWindowWithViewport).viewport?.segments?.map(({ x, y, width, height }) => ({ x, y, width, height }));
  // The browser may answer each read with a new array, and useSyncExternalStore takes a new array for a change:
  // keep the last one while it says the same.
  const last = lastReadSegments;
  const same = last !== undefined && last.length === read?.length && last.every((segment, index) => sameSegment(segment, read[index]!));
  if (!same) lastReadSegments = read;
  return lastReadSegments;
}

function subscribeResize(onChange: () => void) {
  window.addEventListener("resize", onChange);
  window.visualViewport?.addEventListener("resize", onChange);
  return () => {
    window.removeEventListener("resize", onChange);
    window.visualViewport?.removeEventListener("resize", onChange);
  };
}

function subscribeViewportSegments(onChange: () => void) {
  // Stryker disable next-line ConditionalExpression,StringLiteral: every test runs in a browser-like environment
  // with window defined; only a real server, which has no window to subscribe on, takes this branch.
  /* istanbul ignore if @preserve -- server only, which has no window to subscribe on */
  if (typeof window === "undefined") return () => {};
  if ((window as OuroWindowWithViewport).viewport === undefined) return () => {};
  // Bending a flat screen splits the page without resizing it: the media queries report that. An on-screen keyboard
  // shortens the segments without resizing the window: the visual viewport's resize reports that.
  const lists = segmentQueries.map((query) => window.matchMedia(query));
  for (const list of lists) list.addEventListener("change", onChange);
  const stopResize = subscribeResize(onChange);
  return () => {
    for (const list of lists) list.removeEventListener("change", onChange);
    stopResize();
  };
}

/**
 * Reads `window.viewport.segments`, redrawing as a fold changes the segments the browser reports. `undefined`
 * where the browser reports none: without the Viewport Segments API, or in a frame, where Chrome answers `null`.
 *
 * @claim "where the browser reports none" registry/ouro/lib/ouro/use-fold-posture.test.tsx verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useViewportSegments > reads undefined where the browser reports no segments) verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useViewportSegments > reads undefined where the browser has no window.viewport)
 *
 * @example
 * const segments = useViewportSegments();
 */
function useViewportSegments(): readonly OuroViewportSegment[] | undefined {
  return useSyncExternalStore(
    subscribeViewportSegments,
    readViewportSegments,
    // Stryker disable next-line ArrowFunction: React calls this only on a real server render, which no test
    // performs; every test hydrates or renders in a browser-like environment, never through this snapshot.
    /* istanbul ignore next @preserve -- the server snapshot never runs in a browser test */
    () => undefined,
  );
}

/**
 * Turns a pair of adjacent {@link OuroViewportSegment}s into the fold region between them, side by side (a
 * vertical, book-style fold) or stacked (a horizontal, tabletop-style fold). `null` for anything else: a lone
 * segment, more than a pair, or a pair that shares neither a row nor a column. A fold side by side is at least
 * `leastHeight` tall.
 */
function foldRegionFromSegments(segments: readonly OuroViewportSegment[], leastHeight: number): OuroFoldRegion | null {
  if (segments.length !== 2) return null;
  const [first, second] = [...segments].sort((a, b) => a.x - b.x || a.y - b.y) as [OuroViewportSegment, OuroViewportSegment];
  const sameRow = Math.abs(first.y - second.y) < 1 && Math.abs(first.height - second.height) < 1 && second.x >= first.x + first.width;
  if (sameRow) {
    return {
      frame: { x: first.x + first.width, y: first.y, width: second.x - (first.x + first.width), height: Math.max(first.height, leastHeight) },
      isActive: true,
    };
  }
  const sameColumn = Math.abs(first.x - second.x) < 1 && Math.abs(first.width - second.width) < 1 && second.y >= first.y + first.height;
  if (sameColumn) {
    return {
      frame: { x: first.x, y: first.y + first.height, width: first.width, height: second.y - (first.y + first.height) },
      isActive: true,
    };
  }
  return null;
}

/**
 * Turns `window.viewport.segments` into an {@link OuroFoldHostInput}, the same shape a native host reports:
 * `{ kind: "fullyOpen" }` with the region between the pair of segments. `null` without a pair to fold between
 * (a lone segment, or a browser without the Viewport Segments API), so {@link useFoldPosture} falls back to the
 * native host's report. Pass the container's height as `leastHeight`, so that two panes side by side stay two while an
 * on-screen keyboard shortens the segments.
 *
 * @example
 * foldInputFromSegments([{ x: 0, y: 0, width: 400, height: 800 }, { x: 420, y: 0, width: 400, height: 800 }])
 */
function foldInputFromSegments(segments: readonly OuroViewportSegment[] | undefined, leastHeight = 0): OuroFoldHostInput | null {
  if (segments === undefined) return null;
  const region = foldRegionFromSegments(segments, leastHeight);
  return region === null ? null : { hinge: { kind: "fullyOpen" }, regions: [region] };
}

let hostInput: OuroFoldHostInput | null = null;

function subscribeHostInput(onChange: () => void) {
  // Stryker disable next-line ConditionalExpression,StringLiteral: every test runs in a browser-like environment
  // with window defined; only a real server, which has no window to subscribe on, takes this branch.
  /* istanbul ignore if @preserve -- server only, which has no window to subscribe on */
  if (typeof window === "undefined") return () => {};
  const listener = (event: Event) => {
    const detail = (event as CustomEvent<unknown>).detail;
    if (isFoldHostInput(detail)) {
      hostInput = detail;
      onChange();
    }
  };
  window.addEventListener(FOLD_INPUT_EVENT, listener);
  return () => window.removeEventListener(FOLD_INPUT_EVENT, listener);
}

/** The report the host left on `window`, which holds even when nothing was listening for the event; else the last event's. */
function readHostInput(): OuroFoldHostInput | null {
  const left = (window as Window & { ouroFoldInput?: unknown }).ouroFoldInput;
  return isFoldHostInput(left) ? left : hostInput;
}

/**
 * Reads the fold input a native host has reported over {@link FOLD_INPUT_EVENT}, or `null` where a host has not
 * reported one yet (a plain browser tab, or a host page before its first report).
 *
 * @example
 * const input = useFoldHostInput();
 */
function useFoldHostInput(): OuroFoldHostInput | null {
  return useSyncExternalStore(
    subscribeHostInput,
    readHostInput,
    // Stryker disable next-line ArrowFunction: React calls this only on a real server render, which no test
    // performs; every test hydrates or renders in a browser-like environment, never through this snapshot.
    /* istanbul ignore next @preserve -- the server snapshot never runs in a browser test */
    () => null,
  );
}

const unzoomed: Partial<Record<string, number>> = {};

/** The page's own side. WebKit shrinks `innerWidth` and `innerHeight` as a person zooms in, so a zoomed page keeps the side it had, until its root element says the page itself changed. */
function readPageSide(side: "Width" | "Height"): number {
  const root = document.documentElement[`client${side}`];
  const key = `${side} ${root}`;
  if ((window.visualViewport?.scale ?? 1) === 1) unzoomed[key] = window[`inner${side}`];
  return unzoomed[key] ?? root;
}

/**
 * The page's own size, for a {@link useFoldPosture} container that fills it. Use it rather than reading the size on
 * `window`'s `resize`: an app's web view can start the page short of the screen's edges and then grow it, and that event
 * can come before the page reads its new size. This listens to the visual viewport's `resize` as well. Zooming in leaves
 * the size alone. Reads 0 by 0 on the server.
 *
 * @claim "that event can come before the page reads its new size" evidence/7739-duo-page-size.json verify:equals(evidence/7739-duo-page-size.json#shutLaunch.atWindowResize)=382x644 verify:equals(evidence/7739-duo-page-size.json#shutLaunch.atEnd)=466x678
 * @claim "listens to the visual viewport's `resize` as well" registry/ouro/lib/ouro/use-fold-posture.test.tsx verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useViewportSize > follows a page that grows with a resize on the %s alone, until it unmounts)
 * @claim "Zooming in leaves the size alone" registry/ouro/lib/ouro/use-fold-posture.test.tsx verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useViewportSize > keeps its size while a person zooms in, and follows a page that changes meanwhile)
 * @claim "Reads 0 by 0 on the server" registry/ouro/lib/ouro/use-fold-posture.test.tsx verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useViewportSize > reads 0 by 0 on the server)
 *
 * @example
 * const posture = useFoldPosture(useViewportSize());
 */
function useViewportSize(): { width: number; height: number } {
  const width = useSyncExternalStore(subscribeResize, () => readPageSide("Width"), () => 0);
  const height = useSyncExternalStore(subscribeResize, () => readPageSide("Height"), () => 0);
  return useMemo(() => ({ width, height }), [width, height]);
}

/**
 * Resolves a container's fold posture from its `size` and whatever fold input is available, calling
 * {@link resolveFoldPosture} again as that input changes. Reads `window.viewport.segments` first, where the
 * browser reports one; otherwise falls back to whatever a native host has reported over {@link FOLD_INPUT_EVENT}.
 * Reads as `{ kind: "single" }` until either reports a fold: a plain browser tab, with no segments and outside a
 * host bridge, stays in that posture. For a container that fills the page, pass {@link useViewportSize}'s size.
 *
 * @claim "a plain browser tab, with no segments and outside a host bridge, stays in that posture" registry/ouro/lib/ouro/use-fold-posture.test.tsx verify:testExists(registry/ouro/lib/ouro/use-fold-posture.test.tsx::useFoldPosture > resolves to single with no host input)
 *
 * @example
 * const posture = useFoldPosture(useViewportSize());
 */
function useFoldPosture(size: { width: number; height: number }, rules?: OuroFoldRules): OuroFoldPosture {
  const segments = useViewportSegments();
  const hostInputValue = useFoldHostInput();
  const input = foldInputFromSegments(segments, size.height) ?? hostInputValue;
  return useMemo(
    () =>
      resolveFoldPosture(
        // Stryker disable next-line ConditionalExpression: resolveFoldPosture destructures rules with a default
        // value (`rules = standardFoldRules`), which falls back for an explicit `rules: undefined` exactly as it
        // does for the key's absence; always taking the branch below changes nothing when rules is undefined.
        rules === undefined
          ? {
              size,
              // Stryker disable next-line ObjectLiteral,StringLiteral: this fallback only ever applies once
              // useFoldHostInput's input is null, at which point its regions fallback below is always empty
              // too, so resolveFoldPosture's hinge.kind checks never see an active region to split on; { kind:
              // "none" } and {} (or "none" and "") always resolve to the same single posture here.
              hinge: input?.hinge ?? { kind: "none" },
              regions: input?.regions ?? [],
            }
          : {
              size,
              // Stryker disable next-line ObjectLiteral,StringLiteral: same as the no-rules branch above.
              hinge: input?.hinge ?? { kind: "none" },
              regions: input?.regions ?? [],
              rules,
            },
      ),
    [size, input, rules],
  );
}
