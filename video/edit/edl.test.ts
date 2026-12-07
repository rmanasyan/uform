import fc from 'fast-check';
import { describe, expect, test } from 'vitest';
import type { Beat } from '../script/cues';
import type { Ev, Timeline } from '../director/timeline';
import type { CueAudio } from '../voice/split';
import { buildEdl, EdlError, SPILL } from './edl';

const box = { x: 100, y: 100, w: 200, h: 50 };
const tl = (endT: number, events: Ev[]): Timeline => ({ take: 't', epoch0: 0, dsf: 1, endT, events });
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
      expect(p.outFrom).toBeGreaterThanOrEqual(prevEnd + 0.15 - 1e-9);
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
    expect(edl.anchors.b).toBeCloseTo(1.55, 6); // cue a (1 s) + 0.15 gap + 0.4 lead: exactly what it needs
  });

  test('freezes the exact shortfall when the footage is too short', () => {
    const edl = buildEdl(
      tl(3, [{ kind: 'anchor', t: 0, id: 'a' }, { kind: 'anchor', t: 0.5, id: 'b' }]),
      [beat([['ka', 'a'], ['kb', 'b']])],
      audio({ ka: 2, kb: 0.5 }),
    );
    const freezes = edl.segments.filter((s) => s.kind === 'freeze');
    expect(freezes).toHaveLength(1);
    expect(segDur(freezes[0]!)).toBeCloseTo(2.05, 6); // 2 + 0.15 + 0.4 − 0.5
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

  test('ends a zoom at the next click or key, before its hold runs out', () => {
    const edl = buildEdl(
      tl(10, [{ kind: 'anchor', t: 2, id: 'a', box }, { kind: 'key', t: 3, key: 'Escape' }]),
      [beat([['k', 'a']], [{ anchor: 'a', scale: 1.4, holdS: 3 }])],
      audio({ k: 0.5 }),
    );
    expect(edl.zooms[0]!.outTo).toBeCloseTo(edl.anchors.a! + 1 - 0.05, 6);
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
            expect(p.outFrom).toBeGreaterThanOrEqual(prevEnd + 0.15 - 1e-6);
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
