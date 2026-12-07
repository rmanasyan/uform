import fc from 'fast-check';
import { describe, expect, test } from 'vitest';
import type { Beat } from '../script/cues';
import type { Ev, Timeline } from '../director/timeline';
import type { CueAudio } from '../voice/split';
import { buildEdl, EdlError, GAP, LEAD, SPILL } from './edl';

const box = { x: 100, y: 100, w: 200, h: 50 };
// A take logs events up to its end; the helper marks that end with a last move.
const tl = (endT: number, events: Ev[]): Timeline => ({
  take: 't',
  epoch0: 0,
  dsf: 1,
  endT,
  events: [...events, { kind: 'move', t: endT, x: 0, y: 0 }],
});
const beat = (cues: [id: string, anchor: string][], zooms: Beat['zooms'] = []): Beat => ({
  id: 'c1',
  label: 'C1',
  zooms,
  cues: cues.map(([id, anchor]) => ({ id, anchor, say: id, caption: id })),
});
const audio = (durs: Record<string, number>): CueAudio =>
  Object.fromEntries(Object.entries(durs).map(([id, durS]) => [id, { file: `audio/${id}.wav`, durS, chunks: [{ text: id, startS: 0, endS: durS }] }]));
const segDur = (s: { kind: string; srcFrom?: number; srcTo?: number; dur?: number }) =>
  s.kind === 'clip' ? s.srcTo! - s.srcFrom! : s.dur!;

describe('buildEdl', () => {
  test('removes cut ranges', () => {
    const edl = buildEdl(
      tl(10, [{ kind: 'beat', t: 0, beat: 'c1' }, { kind: 'anchor', t: 1, id: 'a' }, { kind: 'cut', t0: 3, t1: 7, why: 'ai' }]),
      [beat([['c.a', 'a']])],
      audio({ 'c.a': 1 }),
    );
    expect(edl.total).toBeCloseTo(6, 6);
    for (const s of edl.segments) if (s.kind === 'clip') expect(s.srcTo <= 3 + 1e-9 || s.srcFrom >= 7 - 1e-9).toBe(true);
  });

  test('rejects an anchor inside a cut', () => {
    expect(() =>
      buildEdl(tl(10, [{ kind: 'anchor', t: 5, id: 'c.x' }, { kind: 'cut', t0: 3, t1: 7, why: 'ai' }]), [beat([['k', 'c.x']])], audio({ k: 1 })),
    ).toThrow(/anchor c\.x is inside a cut/);
  });

  test('rejects a missing anchor', () => {
    expect(() => buildEdl(tl(10, []), [beat([['k', 'c.y']])], audio({ k: 1 }))).toThrow(/no anchor c\.y for cue k/);
  });

  test('starts a cue no earlier than 0.4 s before its anchor and after the previous cue', () => {
    const edl = buildEdl(
      tl(20, [{ kind: 'anchor', t: 1, id: 'a' }, { kind: 'anchor', t: 2, id: 'b' }, { kind: 'anchor', t: 9, id: 'c' }]),
      [beat([['ka', 'a'], ['kb', 'b'], ['kc', 'c']])],
      audio({ ka: 3, kb: 2, kc: 1 }),
    );
    let prevEnd = -Infinity;
    for (const p of edl.audio) {
      expect(p.outFrom).toBeGreaterThanOrEqual(edl.anchors[p.cueId === 'ka' ? 'a' : p.cueId === 'kb' ? 'b' : 'c']! - 0.4 - 1e-9);
      expect(p.outFrom).toBeGreaterThanOrEqual(prevEnd + GAP - 1e-9);
      prevEnd = p.outFrom + p.dur;
    }
  });

  test('trims holds before freezing', () => {
    const edl = buildEdl(
      tl(5, [
        { kind: 'anchor', t: 0, id: 'a' },
        { kind: 'hold', t0: 0.1, t1: 3.1, minS: 0.4 },
        { kind: 'anchor', t: 3.2, id: 'b' },
      ]),
      [beat([['ka', 'a'], ['kb', 'b']])],
      audio({ ka: 1, kb: 1 }),
    );
    expect(edl.segments.filter((s) => s.kind === 'freeze')).toHaveLength(0);
    expect(edl.anchors.b).toBeCloseTo(1 + GAP + LEAD, 6); // cue a (1 s) + gap + lead: exactly what it needs
  });

  test('freezes the exact shortfall when the footage is too short', () => {
    const edl = buildEdl(
      tl(3, [{ kind: 'anchor', t: 0, id: 'a' }, { kind: 'anchor', t: 0.5, id: 'b' }]),
      [beat([['ka', 'a'], ['kb', 'b']])],
      audio({ ka: 2, kb: 0.5 }),
    );
    const freezes = edl.segments.filter((s) => s.kind === 'freeze');
    expect(freezes).toHaveLength(1);
    expect(segDur(freezes[0]!)).toBeCloseTo(2 + GAP + LEAD - 0.5, 6);
  });

  test('keeps the anchor on screen while its cue plays: it freezes before the next click, not after it', () => {
    const edl = buildEdl(
      tl(8, [
        { kind: 'anchor', t: 0, id: 'a', box },
        { kind: 'hold', t0: 0.05, t1: 1.05, minS: 0.4 },
        { kind: 'click', t: 1.1, x: 10, y: 10, target: 'next', box },
        { kind: 'hold', t0: 1.1, t1: 3.1, minS: 0.2 },
        { kind: 'anchor', t: 6, id: 'b' },
      ]),
      [beat([['ka', 'a'], ['kb', 'b']])],
      audio({ ka: 3, kb: 1 }),
    );
    const a = edl.audio[0]!;
    const click = edl.cursor.find((k) => k.click)!;
    expect(click.out).toBeGreaterThanOrEqual(a.outFrom + a.dur - SPILL - 1e-6);
    const freeze = edl.segments.find((s) => s.kind === 'freeze');
    expect(freeze && freeze.kind === 'freeze' && freeze.srcAt < 1.1).toBe(true);
  });

  test('freezes the settled frame at the next anchor, not the last frame before a cut', () => {
    const edl = buildEdl(
      tl(6, [
        { kind: 'anchor', t: 0, id: 'a' },
        { kind: 'cut', t0: 0.4, t1: 1.9, why: 'page load' },
        { kind: 'anchor', t: 2, id: 'b' },
      ]),
      [beat([['ka', 'a'], ['kb', 'b']])],
      audio({ ka: 2, kb: 1 }),
    );
    const freeze = edl.segments.find((s) => s.kind === 'freeze');
    expect(freeze && freeze.kind === 'freeze' ? freeze.srcAt : -1).toBeGreaterThanOrEqual(1.9);
  });

  test('holds the cursor where it was before each freeze, not before the first one', () => {
    const edl = buildEdl(
      tl(10, [
        { kind: 'move', t: 0.1, x: 100, y: 100 },
        { kind: 'anchor', t: 0.2, id: 'a' },
        { kind: 'move', t: 0.5, x: 900, y: 700 },
        { kind: 'anchor', t: 0.6, id: 'b' },
        { kind: 'move', t: 0.9, x: 400, y: 300 },
        { kind: 'anchor', t: 1.0, id: 'c' },
      ]),
      [beat([['ka', 'a'], ['kb', 'b'], ['kc', 'c']])],
      audio({ ka: 2, kb: 2, kc: 1 }),
    );
    const freezes = edl.segments.flatMap((s) => (s.kind === 'freeze' ? [s] : []));
    expect(freezes.length).toBeGreaterThanOrEqual(2);
    const second = freezes[1]!;
    const hold = edl.cursor.find((k) => Math.abs(k.out - (second.outFrom + second.dur)) < 1e-6)!;
    expect([hold.x, hold.y]).toEqual([400, 300]); // the move just before it, not the first freeze's spot
  });

  test('ends the footage at the last logged event, not at the cleanup after it', () => {
    // Raw: nothing logged after 4 s, though the capture ran on to 20 s.
    const raw: Timeline = { take: 't', epoch0: 0, dsf: 1, endT: 20, events: [{ kind: 'anchor', t: 1, id: 'a' }, { kind: 'hold', t0: 1.1, t1: 4, minS: 2.9 }] };
    const edl = buildEdl(
      raw,
      [beat([['k', 'a']])],
      audio({ k: 1 }),
    );
    for (const s of edl.segments) {
      if (s.kind === 'clip') expect(s.srcTo).toBeLessThanOrEqual(4 + 1e-9);
      else expect(s.srcAt).toBeLessThanOrEqual(4 + 1e-9);
    }
  });

  test('rejects cues whose anchors come out of order', () => {
    expect(() =>
      buildEdl(tl(10, [{ kind: 'anchor', t: 5, id: 'a' }, { kind: 'anchor', t: 2, id: 'b' }]), [beat([['ka', 'a'], ['kb', 'b']])], audio({ ka: 1, kb: 1 })),
    ).toThrow(/cue kb is out of order/);
  });

  test('a zoom keeps its anchor on screen for its hold, freezing before the next key if it must', () => {
    const edl = buildEdl(
      tl(10, [{ kind: 'anchor', t: 2, id: 'a', box }, { kind: 'key', t: 2.8, key: 'Escape' }]),
      [beat([['k', 'a']], [{ anchor: 'a', scale: 1.3, holdS: 3 }])],
      audio({ k: 0.5 }),
    );
    expect(edl.zooms).toHaveLength(1);
    expect(edl.zooms[0]!.outTo - edl.zooms[0]!.outFrom).toBeGreaterThanOrEqual(2.9);
  });

  test('a later anchor or beat event does not end a zoom: only clicks and keys do', () => {
    const edl = buildEdl(
      tl(10, [{ kind: 'anchor', t: 2, id: 'a', box }, { kind: 'beat', t: 2.5, beat: 'c2' }, { kind: 'anchor', t: 3, id: 'b' }]),
      [beat([['ka', 'a'], ['kb', 'b']], [{ anchor: 'a', scale: 1.3, holdS: 3 }])],
      audio({ ka: 0.5, kb: 0.5 }),
    );
    expect(edl.zooms[0]!.outTo - edl.zooms[0]!.outFrom).toBeCloseTo(3, 6);
  });

  test('fails over 2:58 and lists the beats', () => {
    expect(() =>
      buildEdl(tl(200, [{ kind: 'beat', t: 0, beat: 'c1' }, { kind: 'anchor', t: 1, id: 'a' }]), [beat([['k', 'a']])], audio({ k: 1 })),
    ).toThrow(/over 2:58.*c1/s);
  });

  test('shows a beat label from its first cue, not from the click that leads there', () => {
    const edl = buildEdl(
      tl(10, [{ kind: 'beat', t: 1, beat: 'c1' }, { kind: 'click', t: 1.5, x: 1, y: 1, target: 'nav', box }, { kind: 'anchor', t: 3, id: 'a' }]),
      [beat([['k', 'a']])],
      audio({ k: 1 }),
    );
    expect(edl.labels).toEqual([{ beat: 'c1', text: 'C1', outFrom: edl.anchors.a! - 0.15 }]);
  });

  test('a cue can change the label from its anchor on', () => {
    const b = beat([['ka', 'a'], ['kb', 'b']]);
    b.cues[1]!.label = 'uform.mnsn.pro';
    const edl = buildEdl(tl(10, [{ kind: 'beat', t: 0.5, beat: 'c1' }, { kind: 'anchor', t: 1, id: 'a' }, { kind: 'anchor', t: 5, id: 'b' }]), [b], audio({ ka: 1, kb: 1 }));
    expect(edl.labels.map((l) => l.text)).toEqual(['C1', 'uform.mnsn.pro']);
    expect(edl.labels[1]!.outFrom).toBeCloseTo(edl.anchors.b! - 0.15, 6);
  });

  test('a zoom lasts its hold: the key that ends it waits for it', () => {
    const edl = buildEdl(
      tl(10, [{ kind: 'anchor', t: 2, id: 'a', box }, { kind: 'key', t: 3.5, key: 'Escape' }]),
      [beat([['k', 'a']], [{ anchor: 'a', scale: 1.4, holdS: 3 }])],
      audio({ k: 0.5 }),
    );
    expect(edl.zooms[0]!.outTo - edl.zooms[0]!.outFrom).toBeCloseTo(2.95, 6); // ends 0.05 s before the key
  });

  test('zooms on a box of its own when the anchor has none', () => {
    const own = { x: 300, y: 200, w: 500, h: 400 };
    const edl = buildEdl(
      tl(10, [{ kind: 'anchor', t: 2, id: 'a' }]),
      [beat([['k', 'a']], [{ anchor: 'a', scale: 1.1, holdS: 4, box: own }])],
      audio({ k: 1 }),
    );
    expect(edl.zooms[0]!.box).toEqual(own);
  });

  test('zooms on the anchor box from 0.3 s before it', () => {
    const edl = buildEdl(
      tl(10, [{ kind: 'anchor', t: 2, id: 'a', box }]),
      [beat([['k', 'a']], [{ anchor: 'a', scale: 1.4, holdS: 3 }])],
      audio({ k: 1 }),
    );
    expect(edl.zooms).toEqual([{ outFrom: edl.anchors.a! - 0.3, outTo: edl.anchors.a! + 2.7, box, scale: 1.4 }]);
  });

  test('keeps cues apart, after their anchors, and segments summing to the total (property)', () => {
    fc.assert(
      fc.property(
        fc.array(fc.record({ gap: fc.double({ min: 0, max: 8, noNaN: true }), dur: fc.double({ min: 0.3, max: 5, noNaN: true }), hold: fc.double({ min: 0, max: 4, noNaN: true }) }), { minLength: 1, maxLength: 12 }),
        (rows) => {
          const events: Ev[] = [];
          const cues: [string, string][] = [];
          const durs: Record<string, number> = {};
          let t = 0.5;
          rows.forEach((r, i) => {
            events.push({ kind: 'anchor', t, id: `a${i}` });
            if (r.hold > 0.1) events.push({ kind: 'hold', t0: t + 0.01, t1: t + 0.01 + r.hold, minS: 0.2 });
            cues.push([`k${i}`, `a${i}`]);
            durs[`k${i}`] = r.dur;
            t += 0.02 + r.hold + r.gap;
          });
          const edl = buildEdl(tl(t + 1, events), [beat(cues)], audio(durs));
          let prevEnd = -Infinity;
          edl.audio.forEach((p, i) => {
            expect(p.outFrom).toBeGreaterThanOrEqual(edl.anchors[`a${i}`]! - 0.4 - 1e-6);
            expect(p.outFrom).toBeGreaterThanOrEqual(prevEnd + GAP - 1e-6);
            prevEnd = p.outFrom + p.dur;
          });
          expect(edl.segments.reduce((s, seg) => s + segDur(seg), 0)).toBeCloseTo(edl.total, 6);
          expect(edl.total).toBeGreaterThanOrEqual(prevEnd - 1e-6);
        },
      ),
      { numRuns: 200 },
    );
  });
});
