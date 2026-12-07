// Pure helpers: where each cue sits in its beat's audio, and how its caption
// splits into timed lines.
import type { Beat, Cue } from '../script/cues';
import type { Alignment } from './tts';

export type Chunk = { text: string; startS: number; endS: number };
export type CueAudio = Record<string, { file: string; durS: number; chunks: Chunk[] }>;

const r2 = (n: number) => Math.round(n * 100) / 100;

/** Each cue's span in the beat audio; the cut between two cues is the middle of the pause between them. */
export function cueSpans(beat: Beat, a: Alignment): { cueId: string; startS: number; endS: number }[] {
  const bounds: { cue: Cue; first: number; last: number }[] = [];
  let offset = 0;
  for (const cue of beat.cues) {
    bounds.push({ cue, first: offset, last: offset + cue.say.length - 1 });
    offset += cue.say.length + 1; // the joining space
  }
  const start = (i: number) => a.character_start_times_seconds[i] ?? 0;
  const end = (i: number) => a.character_end_times_seconds[i] ?? 0;
  return bounds.map((b, k) => {
    const prev = bounds[k - 1];
    const next = bounds[k + 1];
    const startS = prev ? (end(prev.last) + start(b.first)) / 2 : Math.max(0, start(b.first) - 0.05);
    const endS = next ? (end(b.last) + start(next.first)) / 2 : end(b.last) + 0.15;
    return { cueId: b.cue.id, startS: r2(startS), endS: r2(endS) };
  });
}

/** Caption lines of at most `maxWords` words, sharing [startS, endS] by character count. */
export function captionChunks(caption: string, startS: number, endS: number, maxWords = 7): Chunk[] {
  const words = caption.split(/\s+/).filter(Boolean);
  const lines: string[] = [];
  for (let i = 0; i < words.length; i += maxWords) lines.push(words.slice(i, i + maxWords).join(' '));
  const total = lines.reduce((s, l) => s + l.length, 0) || 1;
  let t = startS;
  return lines.map((text, i) => {
    const end = i === lines.length - 1 ? endS : t + ((endS - startS) * text.length) / total;
    const chunk = { text, startS: r2(t), endS: r2(end) };
    t = end;
    return chunk;
  });
}
