// The drawn cursor's path: an eased straight line, sampled at about 60 Hz, so
// the real mouse (and the hover states it triggers) moves like a person's.
export type Point = { x: number; y: number };

export function moveDurationMs(from: Point, to: Point): number {
  const dist = Math.hypot(to.x - from.x, to.y - from.y);
  return Math.round(Math.min(700, Math.max(250, dist / 1.6)));
}

const easeInOutCubic = (t: number) => (t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2);

/** Points after `from`, ending exactly at `to`. */
export function pathPoints(from: Point, to: Point, durationMs: number): Point[] {
  const n = Math.max(1, Math.round(durationMs / (1000 / 60)));
  return Array.from({ length: n }, (_, i) => {
    const e = easeInOutCubic((i + 1) / n);
    return { x: from.x + (to.x - from.x) * e, y: from.y + (to.y - from.y) * e };
  });
}
