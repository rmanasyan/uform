import { afterEach, expect, test, vi } from 'vitest';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { ttsText } from './tts';

const fakeKey = 'sk_' + '0'.repeat(48);

afterEach(() => vi.unstubAllGlobals());

test('a line whose own text is unchanged comes from the cache, whatever its neighbours say', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'tts-'));
  const fetchMock = vi.fn(async () =>
    new Response(JSON.stringify({ audio_base64: Buffer.from('mp3').toString('base64'), alignment: { characters: [], character_start_times_seconds: [], character_end_times_seconds: [] } }), { status: 200 }),
  );
  vi.stubGlobal('fetch', fetchMock);
  const o = { key: fakeKey, voiceId: 'v1', cacheDir: dir, outFile: join(dir, 'out.mp3') };
  const first = await ttsText('Hi.', undefined, 'Next, version one.', o);
  const second = await ttsText('Hi.', undefined, 'Next, version two.', o);
  expect(fetchMock).toHaveBeenCalledTimes(1);
  expect([first.cached, second.cached]).toEqual([false, true]);
});

test('an API error names the status and message, never the key', async () => {
  vi.stubGlobal('fetch', vi.fn(async () => new Response(JSON.stringify({ detail: { message: 'invalid key' } }), { status: 401 })));
  const err = await ttsText('Hi.', undefined, undefined, {
    key: fakeKey, voiceId: 'v1', cacheDir: '/nonexistent-cache', outFile: '/nonexistent/out.mp3',
  }).catch((e: Error) => e);
  expect(err).toBeInstanceOf(Error);
  expect((err as Error).message).toMatch(/401/);
  expect((err as Error).message).toMatch(/invalid key/);
  expect((err as Error).message).not.toContain(fakeKey);
});
