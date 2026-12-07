// The take's timeline: what the director did and when, in seconds from the
// first captured frame. The edit list (edit/edl.ts) reads it to cut, fit and
// zoom the footage, and to draw the cursor.

export type BeatId = 'hook' | 'c1' | 'c2' | 'c3' | 'c4' | 'c5' | 'ext';

/** CSS pixels in the 1600×900 viewport. */
export type Box = { x: number; y: number; w: number; h: number };

export type Ev =
  | { kind: 'beat'; t: number; beat: BeatId }
  | { kind: 'move'; t: number; x: number; y: number }
  | { kind: 'click'; t: number; x: number; y: number; target: string; box: Box }
  | { kind: 'key'; t: number; key: string }
  | { kind: 'type'; t0: number; t1: number; target: string; box: Box }
  | { kind: 'anchor'; t: number; id: string; box?: Box }
  | { kind: 'hold'; t0: number; t1: number; minS: number }
  | { kind: 'cut'; t0: number; t1: number; why: string };

export type Timeline = {
  take: string;
  /** ms since the epoch of the first frame; every `t` is relative to it */
  epoch0: number;
  dsf: number;
  endT: number;
  events: Ev[];
};

export const VIEWPORT = { width: 1600, height: 900 } as const;
