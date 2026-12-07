import { afterEach, expect, test, vi } from 'vitest';
import { ttsBeat } from './tts';
import type { Beat } from '../script/cues';

const fakeKey = 'sk_' + '0'.repeat(48);
const beat: Beat = { id: 'hook', label: 'x', zooms: [], cues: [{ id: 'h', anchor: 'a', say: 'Hi.', caption: 'Hi.' }] };

afterEach(() => vi.unstubAllGlobals());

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
