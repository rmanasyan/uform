import { afterEach, expect, test, vi } from 'vitest';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { ttsBeat } from './tts';
import type { Beat } from '../script/cues';

const fakeKey = 'sk_' + '0'.repeat(48);
const beat: Beat = { id: 'hook', label: 'x', zooms: [], cues: [{ id: 'h', anchor: 'a', say: 'Hi.', caption: 'Hi.' }] };

afterEach(() => vi.unstubAllGlobals());

test('a beat whose own text is unchanged comes from the cache, whatever its neighbours say', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'tts-'));
  const fetchMock = vi.fn(async () =>
    new Response(JSON.stringify({ audio_base64: Buffer.from('mp3').toString('base64'), alignment: { characters: [], character_start_times_seconds: [], character_end_times_seconds: [] } }), { status: 200 }),
  );
  vi.stubGlobal('fetch', fetchMock);
  const other = (say: string): Beat => ({ id: 'c1', label: 'x', zooms: [], cues: [{ id: 'o', anchor: 'o', say, caption: say }] });
  const o = { key: fakeKey, voiceId: 'v1', cacheDir: dir, outFile: join(dir, 'out.mp3') };
  const first = await ttsBeat(beat, undefined, other('Next, version one.'), o);
  const second = await ttsBeat(beat, undefined, other('Next, version two.'), o);
  expect(fetchMock).toHaveBeenCalledTimes(1);
  expect([first.cached, second.cached]).toEqual([false, true]);
});

test('an API error names the status and message, never the key', async () => {
  vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({ detail: { message: 'invalid key' } }), { status: 401 })));
  const err = await ttsBeat(beat, undefined, undefined, {
    key: fakeKey, voiceId: 'v1', cacheDir: '/nonexistent-cache', outFile: '/nonexistent/out.mp3',
  }).catch((e: Error) => e);
  expect(err).toBeInstanceOf(Error);
  expect((err as Error).message).toMatch(/401/);
  expect((err as Error).message).toMatch(/invalid key/);
  expect((err as Error).message).not.toContain(fakeKey);
});
