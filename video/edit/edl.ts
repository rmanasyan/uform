// The edit list: fits the take's footage to the voiceover. Pure: timeline,
// cues and their audio in; segments, audio placements, captions, labels,
// zooms and cursor keys out. See docs/plans/2026-12-07-video.md, Task 7.
import type { Box, BeatId, Ev, Timeline } from '../director/timeline';
import type { Beat, Cue } from '../script/cues';
import type { CueAudio } from '../voice/split';

export type Segment =
  | { kind: 'clip'; srcFrom: number; srcTo: number; outFrom: number }
  | { kind: 'freeze'; srcAt: number; outFrom: number; dur: number };

export type Edl = {
  footage: string;
  total: number;
  segments: Segment[];
  audio: { cueId: string; file: string; outFrom: number; dur: number }[];
  captions: { text: string; outFrom: number; outTo: number }[];
  labels: { beat: BeatId; text: string; outFrom: number }[];
  zooms: { outFrom: number; outTo: number; box: Box; scale: number }[];
  cursor: { out: number; x: number; y: number; click: boolean }[];
  /** each anchor's output time */
  anchors: Record<string, number>;
};

export class EdlError extends Error {}

export const MAX_TOTAL = 178;
export const LEAD = 0.4; // a cue may start this long before its anchor
export const GAP = 0.05; // extra silence between cues (each clip already ends in 120 ms of its own)
const TAIL = 0.6; // footage after the last word
export const MIN_ZOOM = 1.5; // shorter, a zoom reads as a twitch
export const SPILL = 0.7; // a cue may run this far into the next action (the cursor starts moving as a sentence ends)
const EPS = 1e-9;

type Range = [number, number];

/** [s, e) minus the given ranges, as sorted kept intervals. */
function subtract(s: number, e: number, removed: Range[]): Range[] {
  let kept: Range[] = [[s, e]];
  for (const [a, b] of removed) {
    kept = kept.flatMap(([x, y]): Range[] => {
      if (b <= x || a >= y) return [[x, y]];
      const out: Range[] = [];
      if (a > x) out.push([x, a]);
      if (b < y) out.push([b, y]);
      return out;
    });
  }
  return kept.filter(([x, y]) => y - x > EPS);
}

const length = (rs: Range[]) => rs.reduce((n, [a, b]) => n + (b - a), 0);

export function buildEdl(tl: Timeline, beats: Beat[], audio: CueAudio, footage = 'footage.mp4'): Edl {
  const anchorEv = new Map<string, Extract<Ev, { kind: 'anchor' }>>();
  for (const e of tl.events) if (e.kind === 'anchor') anchorEv.set(e.id, e);
  const cuts: Range[] = tl.events.flatMap((e): Range[] => (e.kind === 'cut' ? [[e.t0, e.t1]] : []));
  const holds = tl.events.flatMap((e) => (e.kind === 'hold' ? [e] : []));

  for (const [id, a] of anchorEv) {
    if (cuts.some(([c0, c1]) => a.t > c0 + EPS && a.t < c1 - EPS)) throw new EdlError(`anchor ${id} is inside a cut`);
  }

  const cues: { cue: Cue; t: number; dur: number }[] = [];
  for (const cue of beats.flatMap((b) => b.cues)) {
    const a = anchorEv.get(cue.anchor);
    if (!a) throw new EdlError(`no anchor ${cue.anchor} for cue ${cue.id}`);
    const au = audio[cue.id];
    if (!au) throw new EdlError(`no audio for cue ${cue.id}`);
    const prev = cues.at(-1);
    if (prev && a.t < prev.t - EPS) throw new EdlError(`cue ${cue.id} is out of order (its anchor comes before ${prev.cue.id}'s)`);
    cues.push({ cue, t: a.t, dur: au.durS });
  }

  // The footage ends with the last thing the director logged; anything after
  // it is the take's cleanup (the trip back to /today), never part of the cut.
  const lastLogged = tl.events.reduce((m, e) => Math.max(m, 't1' in e ? e.t1 : e.t), 0);
  const endT = Math.min(tl.endT, Math.max(lastLogged, cues.at(-1)?.t ?? 0));

  // Stretches: [0, first anchor) without a cue, then one per cue up to the next anchor.
  const starts = [0, ...cues.map((c) => c.t)];
  const stretches = starts.map((s, i) => ({ s, e: starts[i + 1] ?? endT, cue: i === 0 ? undefined : cues[i - 1] }));

  const segments: Segment[] = [];
  const placements: Edl['audio'] = [];
  const map: { srcFrom: number; srcTo: number; outFrom: number }[] = [];
  const freezeAt: { out: number; dur: number }[] = [];
  let out = 0;
  let prevEnd = Number.NEGATIVE_INFINITY;

  /**
   * Plays source [s, e) minus its cuts, trimming the holds that start in it
   * (from their tails, proportionally) down to `need` seconds of output, and
   * freezes `freezeSrc` for any shortfall. Returns the output length.
   */
  const emitRange = (s: number, e: number, need: number, freezeSrc: number): number => {
    const start = out;
    const rangeCuts = cuts.filter(([a, b]) => b > s && a < e);
    const footageLen = length(subtract(s, e, rangeCuts));
    const mine = holds
      .filter((h) => h.t0 >= s - EPS && h.t0 < e - EPS)
      .map((h) => ({ t0: h.t0, t1: Math.min(h.t1, e), minS: h.minS }))
      .map((h) => ({ ...h, room: Math.max(0, h.t1 - h.t0 - h.minS) }));
    const room = mine.reduce((n, h) => n + h.room, 0);
    const trim = Math.min(room, Math.max(0, footageLen - need));
    const trimmed: Range[] = room > EPS ? mine.filter((h) => h.room > EPS).map((h): Range => [h.t1 - (h.room * trim) / room, h.t1]) : [];
    for (const [a, b] of subtract(s, e, [...rangeCuts, ...trimmed])) {
      segments.push({ kind: 'clip', srcFrom: a, srcTo: b, outFrom: out });
      map.push({ srcFrom: a, srcTo: b, outFrom: out });
      out += b - a;
    }
    const shortfall = need - (out - start);
    if (shortfall > EPS) {
      segments.push({ kind: 'freeze', srcAt: freezeSrc, outFrom: out, dur: shortfall });
      freezeAt.push({ out, dur: shortfall });
      out += shortfall;
    }
    return out - start;
  };
  const frame = 1 / 30;
  const settledAt = (e: number) => Math.max(0, Math.min(e, endT - frame));
  const actions = tl.events.flatMap((ev) => (ev.kind === 'click' || ev.kind === 'key' ? [ev.t] : []));

  stretches.forEach(({ s, e, cue }, i) => {
    const anchorOut = out;
    if (!cue) {
      emitRange(s, e, 0, settledAt(e));
      return;
    }
    const start = Math.max(anchorOut - LEAD, prevEnd + GAP, 0);
    const end = start + cue.dur;
    prevEnd = end;
    placements.push({ cueId: cue.cue.id, file: audio[cue.cue.id]!.file, outFrom: start, dur: cue.dur });
    const last = i === stretches.length - 1;
    // A zoom on this anchor asks for its hold on screen, so people can read it.
    const zoomHold = Math.max(0, ...beats.flatMap((b) => b.zooms.filter((z) => z.anchor === cue.cue.anchor).map((z) => z.holdS - 0.3)));
    // The next anchor lands GAP + LEAD after this cue ends, so the next cue can lead it by LEAD.
    const need = Math.max(zoomHold, last ? end + TAIL - anchorOut : end + GAP + LEAD - anchorOut);
    // The anchor's state stays on screen while its cue plays: up to the next
    // click or key, the footage may freeze (on the frame before that action)
    // but not move on; trims come from the holds after it first.
    const act = actions.find((t) => t > s + 0.05 && t < e - EPS);
    if (act === undefined) {
      emitRange(s, e, need, settledAt(e));
    } else {
      const dwell = emitRange(s, act, Math.min(need, Math.max(zoomHold, end - SPILL - anchorOut)), Math.max(s, act - frame));
      emitRange(act, e, Math.max(0, need - dwell), settledAt(e));
    }
  });

  const total = out;
  // Half-open: a time on a boundary belongs to the clip that starts there
  // (after any freeze), and only the very end falls back to a clip's end.
  const toOut = (t: number): number | null => {
    for (const m of map) if (t >= m.srcFrom - EPS && t < m.srcTo - EPS) return m.outFrom + t - m.srcFrom;
    for (const m of map) if (Math.abs(t - m.srcTo) <= EPS) return m.outFrom + m.srcTo - m.srcFrom;
    return null;
  };
  const toOutOrNext = (t: number): number => {
    const direct = toOut(t);
    if (direct !== null) return direct;
    const next = map.find((m) => m.srcFrom >= t);
    return next ? next.outFrom : total;
  };

  const anchors: Record<string, number> = {};
  for (const [id, a] of anchorEv) anchors[id] = toOutOrNext(a.t);

  // A label shows with its beat's first cue: the beat event itself is the
  // click that leads to the beat's page, still showing the last one.
  const labels: Edl['labels'] = tl.events.flatMap((e) => {
    if (e.kind !== 'beat') return [];
    const b = beats.find((b) => b.id === e.beat);
    const first = b?.cues[0];
    const outFrom = first ? Math.max(0, anchors[first.anchor]! - 0.15) : toOutOrNext(e.t);
    const changes = (b?.cues ?? []).flatMap((c) => (c.label ? [{ beat: e.beat, text: c.label, outFrom: Math.max(0, anchors[c.anchor]! - 0.15) }] : []));
    return [{ beat: e.beat, text: b?.label ?? e.beat, outFrom }, ...changes];
  });
  labels.sort((a, b) => a.outFrom - b.outFrom);

  if (total > MAX_TOTAL + EPS) {
    const per = labels.map((l, i) => `${l.beat} ${((labels[i + 1]?.outFrom ?? total) - l.outFrom).toFixed(1)} s`).join(', ');
    throw new EdlError(`the cut runs over 2:58: ${total.toFixed(1)} s (${per || 'no beats'})`);
  }

  const captions: Edl['captions'] = placements.flatMap((p) =>
    (audio[p.cueId]?.chunks ?? []).map((c) => ({ text: c.text, outFrom: p.outFrom + c.startS, outTo: p.outFrom + c.endS })),
  );

  const zooms: Edl['zooms'] = beats.flatMap((b) =>
    b.zooms.map((z) => {
      const a = anchorEv.get(z.anchor);
      if (!a) throw new EdlError(`no anchor ${z.anchor} for a zoom`);
      const box = z.box ?? a.box;
      if (!box) throw new EdlError(`anchor ${z.anchor} has no box to zoom on`);
      const at = anchors[z.anchor]!;
      // End before the next visible action, a click or a key; a zoom that
      // would be cut under MIN_ZOOM is dropped rather than shown as a pulse.
      const next = tl.events.find((e) => (e.kind === 'click' || e.kind === 'key') && e.t > a.t + 0.05);
      const stop = next && 't' in next ? toOutOrNext(next.t) - 0.05 : total;
      return { outFrom: Math.max(0, at - 0.3), outTo: Math.min(total, at - 0.3 + z.holdS, stop), box, scale: z.scale };
    }),
  ).filter((z) => z.outTo - z.outFrom >= MIN_ZOOM - EPS);

  const cursor: Edl['cursor'] = [];
  for (const e of tl.events) {
    if (e.kind !== 'move' && e.kind !== 'click') continue;
    const o = toOut(e.t);
    if (o !== null) cursor.push({ out: o, x: e.x, y: e.y, click: e.kind === 'click' });
  }
  cursor.sort((a, b) => a.out - b.out);
  // Hold the cursor still through each freeze, where the real path left it.
  const real = [...cursor];
  for (const f of freezeAt) {
    const before = real.findLast((k) => k.out <= f.out + EPS);
    if (before) cursor.push({ out: f.out + f.dur, x: before.x, y: before.y, click: false });
  }
  cursor.sort((a, b) => a.out - b.out);

  return { footage, total, segments, audio: placements, captions, labels, zooms, cursor, anchors };
}
