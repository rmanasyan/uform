// Voices every cue into public/audio/<cue>.wav and writes audio/cues.json.
//   npm run voice                  ElevenLabs, the cloned voice (key in Keychain, voice ID in .voice-id)
//   npm run voice -- --placeholder macOS `say`, to build and time the edit before the real voice exists
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { beats } from '../script/cues';
import { elevenKey } from './key';
import { captionChunks, cueSpans, type CueAudio } from './split';
import { ttsBeat } from './tts';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const placeholder = process.argv.includes('--placeholder');
const audioDir = join(root, 'audio');
const outDir = join(root, 'public', 'audio');
mkdirSync(audioDir, { recursive: true });
mkdirSync(outDir, { recursive: true });

const ff = (...args: string[]) => execFileSync('ffmpeg', ['-nostdin', '-v', 'error', '-y', ...args]);
const duration = (file: string) =>
  Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', file]).toString().trim());
const LOUDNORM = 'loudnorm=I=-16:TP=-1.5:LRA=11';

const cues: CueAudio = {};
const perBeat: Record<string, number> = {};

if (placeholder) {
  for (const beat of beats) {
    for (const cue of beat.cues) {
      const aiff = join(audioDir, 'placeholder', `${cue.id}.aiff`);
      mkdirSync(dirname(aiff), { recursive: true });
      execFileSync('say', ['-r', '175', '-o', aiff, cue.say]);
      const wav = join(outDir, `${cue.id}.wav`);
      ff('-i', aiff, '-af', LOUDNORM, '-ar', '48000', '-ac', '1', wav);
      const durS = duration(wav);
      cues[cue.id] = { file: `audio/${cue.id}.wav`, durS, chunks: captionChunks(cue.caption, 0, durS) };
      perBeat[beat.id] = (perBeat[beat.id] ?? 0) + durS;
    }
  }
} else {
  const voiceFile = join(root, '.voice-id');
  if (!existsSync(voiceFile)) throw new Error('No voice ID: put the ElevenLabs voice ID in video/.voice-id');
  const voiceId = readFileSync(voiceFile, 'utf8').trim();
  const key = elevenKey();
  for (const [i, beat] of beats.entries()) {
    const mp3 = join(audioDir, `${beat.id}.mp3`);
    const { alignment, cached } = await ttsBeat(beat, beats[i - 1], beats[i + 1], {
      key, voiceId, cacheDir: join(audioDir, 'cache'), outFile: mp3,
    });
    console.log(`${beat.id.padEnd(5)} ${cached ? 'cached' : 'fetched'}`);
    const wav = join(audioDir, `${beat.id}.wav`);
    ff('-i', mp3, '-af', LOUDNORM, '-ar', '48000', '-ac', '1', wav);
    const firstChar = (startS: number, text: string, from: number) => {
      // where the cue's speech starts and ends inside its span, for the captions
      const offset = beat.cues.slice(0, from).reduce((s, c) => s + c.say.length + 1, 0);
      return {
        speechStart: (alignment.character_start_times_seconds[offset] ?? startS) - startS,
        speechEnd: (alignment.character_end_times_seconds[offset + text.length - 1] ?? startS) - startS,
      };
    };
    for (const [k, span] of cueSpans(beat, alignment).entries()) {
      const cue = beat.cues[k]!;
      const out = join(outDir, `${cue.id}.wav`);
      ff('-i', wav, '-ss', String(span.startS), '-to', String(span.endS), out);
      const durS = duration(out);
      const { speechStart, speechEnd } = firstChar(span.startS, cue.say, k);
      cues[cue.id] = {
        file: `audio/${cue.id}.wav`,
        durS,
        chunks: captionChunks(cue.caption, Math.max(0, speechStart), Math.min(durS, speechEnd)),
      };
      perBeat[beat.id] = (perBeat[beat.id] ?? 0) + durS;
    }
  }
}

writeFileSync(join(audioDir, 'cues.json'), JSON.stringify(cues, null, 1));
const total = Object.values(perBeat).reduce((s, d) => s + d, 0);
for (const [id, d] of Object.entries(perBeat)) console.log(`${id.padEnd(5)} ${d.toFixed(1).padStart(6)} s`);
console.log(`total ${total.toFixed(1).padStart(6)} s${placeholder ? ' (placeholder voice)' : ''}`);
if (total > 155) {
  console.error('The voiceover runs over 155 s: cut words in script/cues.ts before editing.');
  process.exit(1);
}
