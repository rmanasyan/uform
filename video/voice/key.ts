// The ElevenLabs key lives only in the macOS Keychain. It's read here, passed
// to fetch, and never printed, logged or written anywhere.
import { execFileSync } from 'node:child_process';

export function elevenKey(): string {
  try {
    return execFileSync('security', ['find-generic-password', '-s', 'elevenlabs-api-key', '-w'], {
      stdio: ['ignore', 'pipe', 'ignore'],
    })
      .toString()
      .trim();
  } catch {
    throw new Error('ElevenLabs key not in Keychain (service elevenlabs-api-key)');
  }
}
