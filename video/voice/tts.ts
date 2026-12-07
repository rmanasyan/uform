// One ElevenLabs request per beat, with character timings, cached by content.
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import type { Beat } from '../script/cues';

export type Alignment = {
  characters: string[];
  character_start_times_seconds: number[];
  character_end_times_seconds: number[];
};

export type TtsOptions = {
  key: string;
  voiceId: string;
  model?: string;
  cacheDir: string;
  outFile: string;
  settings?: { stability: number; similarity_boost: number; style: number; use_speaker_boost: boolean };
};

export const DEFAULT_SETTINGS = { stability: 0.5, similarity_boost: 0.8, style: 0, use_speaker_boost: true };
export const beatText = (beat: Beat) => beat.cues.map((c) => c.say).join(' ');

export async function ttsBeat(
  beat: Beat,
  prev: Beat | undefined,
  next: Beat | undefined,
  o: TtsOptions,
): Promise<{ mp3: string; alignment: Alignment; cached: boolean }> {
  const model = o.model ?? process.env.VOICE_MODEL ?? 'eleven_v4';
  const settings = o.settings ?? DEFAULT_SETTINGS;
  const body = {
    text: beatText(beat),
    model_id: model,
    voice_settings: settings,
    ...(prev ? { previous_text: beatText(prev) } : {}),
    ...(next ? { next_text: beatText(next) } : {}),
  };
  // Keyed on the beat's own text, not its neighbours': context changes alone don't re-voice (or re-bill) a beat.
  const hash = createHash('sha256')
    .update(JSON.stringify({ text: body.text, model, settings, voice: o.voiceId }))
    .digest('hex')
    .slice(0, 16);
  const cached = join(o.cacheDir, `${beat.id}-${hash}.json`);

  let data: { audio_base64: string; alignment: Alignment };
  const hit = existsSync(cached);
  if (hit) {
    data = JSON.parse(readFileSync(cached, 'utf8'));
  } else {
    const res = await fetch(
      `https://api.elevenlabs.io/v1/text-to-speech/${encodeURIComponent(o.voiceId)}/with-timestamps?output_format=mp3_44100_128`,
      { method: 'POST', headers: { 'xi-api-key': o.key, 'content-type': 'application/json' }, body: JSON.stringify(body) },
    );
    if (!res.ok) {
      // Report what the API said, never the request (its headers carry the key).
      const text = await res.text().catch(() => '');
      let message = text.slice(0, 300);
      try {
        const j = JSON.parse(text) as { detail?: { message?: string } | string };
        message = typeof j.detail === 'string' ? j.detail : (j.detail?.message ?? message);
      } catch {}
      throw new Error(`ElevenLabs ${res.status} for beat ${beat.id}: ${message.replaceAll(o.key, '[key]')}`);
    }
    data = (await res.json()) as typeof data;
    mkdirSync(o.cacheDir, { recursive: true });
    writeFileSync(cached, JSON.stringify(data));
  }
  mkdirSync(dirname(o.outFile), { recursive: true });
  writeFileSync(o.outFile, Buffer.from(data.audio_base64, 'base64'));
  return { mp3: o.outFile, alignment: data.alignment, cached: hit };
}
