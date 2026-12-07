// Builds the edit list for a take and the placed voice:
//   npm run edl -- takes/<n>   → public/edl.json, public/footage.mp4, out/uform-demo.srt
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import type { Timeline } from '../director/timeline';
import { beats } from '../script/cues';
import type { CueAudio } from '../voice/split';
import { buildEdl } from './edl';
import { toSrt } from './srt';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const take = process.argv[2];
if (!take) {
  console.error('usage: npm run edl -- takes/<n>');
  process.exit(2);
}
const takeDir = resolve(take);
const footage = join(takeDir, 'footage.mp4');
if (!existsSync(footage)) throw new Error(`no ${footage}: run npm run cfr -- ${take} first`);

const tl: Timeline = JSON.parse(readFileSync(join(takeDir, 'timeline.json'), 'utf8'));
const audio: CueAudio = JSON.parse(readFileSync(join(root, 'audio', 'cues.json'), 'utf8'));
const edl = buildEdl(tl, beats, audio);

mkdirSync(join(root, 'out'), { recursive: true });
copyFileSync(footage, join(root, 'public', 'footage.mp4'));
writeFileSync(join(root, 'public', 'edl.json'), JSON.stringify(edl));
writeFileSync(join(root, 'out', 'uform-demo.srt'), toSrt(edl.captions));

const freezes = edl.segments.filter((s) => s.kind === 'freeze');
console.log(
  edl.labels.map((l, i) => `${l.beat.padEnd(5)} ${((edl.labels[i + 1]?.outFrom ?? edl.total) - l.outFrom).toFixed(1).padStart(5)} s`).join('\n'),
);
console.log(`total ${edl.total.toFixed(1)} s, ${edl.segments.length - freezes.length} clips, ${freezes.length} freezes (${freezes.reduce((s, f) => s + (f.kind === 'freeze' ? f.dur : 0), 0).toFixed(1)} s)`);
