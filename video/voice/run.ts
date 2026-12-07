// Voices every cue into public/audio/<cue>.wav and writes audio/cues.json.
//   npm run voice                  ElevenLabs, the cloned voice (key in Keychain, voice ID in .voice-id)
//   npm run voice -- --placeholder macOS `say`, to build and time the edit before the real voice exists
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { beats } from '../script/cues';
import { elevenKey } from './key';
import { edgeLevels, EDGE_DB } from './edges';
import { captionChunks, type CueAudio } from './split';
import { ttsText } from './tts';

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
  const lines = beats.flatMap((beat) => beat.cues.map((cue) => ({ beat, cue })));
  const linesDir = join(audioDir, 'lines');
  mkdirSync(linesDir, { recursive: true });

  // 1. Each line on its own, with its neighbours as context: every clip then
  //    starts and ends in the voice's own silence, with nothing to cut.
  for (const [i, { cue }] of lines.entries()) {
    const { cached } = await ttsText(cue.say, lines[i - 1]?.cue.say, lines[i + 1]?.cue.say, {
      key, voiceId, cacheDir: join(audioDir, 'cache'), outFile: join(linesDir, `${cue.id}.mp3`),
    });
    console.log(`${cue.id.padEnd(14)} ${cached ? 'cached' : 'fetched'}`);
  }

  // 2. One gain for every line, so they sit at one loudness (about -16 LUFS).
  const inputs = lines.flatMap(({ cue }) => ['-i', join(linesDir, `${cue.id}.mp3`)]);
  const concat = `${lines.map((_, i) => `[${i}:a]`).join('')}concat=n=${lines.length}:v=0:a=1,loudnorm=print_format=json`;
  // loudnorm prints its measurement on stderr.
  const measured = spawnSync('ffmpeg', ['-nostdin', '-hide_banner', ...inputs, '-filter_complex', concat, '-f', 'null', '-'], {
    encoding: 'utf8',
  }).stderr;
  const inputI = Number(/"input_i"\s*:\s*"(-?[\d.]+)"/.exec(measured)?.[1]);
  if (!Number.isFinite(inputI)) throw new Error('could not measure the voiceover loudness');
  const gain = (-16 - inputI).toFixed(2);

  // 3. Trim each line to its speech (silence detection, not timings), keep a
  //    little air, apply the gain, limit peaks, and fade the edges.
  const trim = (pad: number) => `silenceremove=start_periods=1:start_threshold=-50dB:start_silence=${pad}`;
  for (const { beat, cue } of lines) {
    const out = join(outDir, `${cue.id}.wav`);
    ff('-i', join(linesDir, `${cue.id}.mp3`), '-af',
      // The voice often starts on its first millisecond and can stop just as
      // quickly, so every clip gets silence of its own: 60 ms before, 120 ms after.
      [trim(0.06), 'areverse', trim(0.18), 'areverse', `volume=${gain}dB`, 'alimiter=limit=0.84:level=false',
        'afade=t=in:d=0.005', 'areverse', 'afade=t=in:d=0.03', 'areverse', 'adelay=delays=60:all=1', 'apad=pad_dur=0.12'].join(','),
      '-ar', '48000', '-ac', '1', out);
    const durS = duration(out);
    cues[cue.id] = { file: `audio/${cue.id}.wav`, durS, chunks: captionChunks(cue.caption, 0.1, Math.max(0.2, durS - 0.25)) };
    perBeat[beat.id] = (perBeat[beat.id] ?? 0) + durS;
  }
}

// No loose sound at any clip's edges: a cut through a word, or another line's start.
const loose: string[] = [];
for (const [id, c] of Object.entries(cues)) {
  const pcm = execFileSync('ffmpeg', ['-nostdin', '-v', 'error', '-i', join(root, 'public', c.file), '-f', 'f32le', '-ac', '1', '-ar', '48000', '-'], {
    maxBuffer: 1 << 28,
  });
  const { headDb, tailDb } = edgeLevels(new Float32Array(pcm.buffer, pcm.byteOffset, pcm.byteLength / 4), 48000);
  if (headDb > EDGE_DB || tailDb > EDGE_DB) loose.push(`${id} (start ${headDb.toFixed(0)} dB, end ${tailDb.toFixed(0)} dB)`);
}
if (loose.length > 0) {
  console.error(`Sound at the edge of: ${loose.join(', ')}`);
  process.exit(1);
}

writeFileSync(join(audioDir, 'cues.json'), JSON.stringify(cues, null, 1));
const total = Object.values(perBeat).reduce((s, d) => s + d, 0);
for (const [id, d] of Object.entries(perBeat)) console.log(`${id.padEnd(5)} ${d.toFixed(1).padStart(6)} s`);
console.log(`total ${total.toFixed(1).padStart(6)} s${placeholder ? ' (placeholder voice)' : ''}`);
if (total > 155) {
  console.error('The voiceover runs over 155 s: cut words in script/cues.ts before editing.');
  process.exit(1);
}
