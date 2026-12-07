import { interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import type { Edl } from '../edit/edl';
import { sans } from './fonts';
import { app, canvas, color } from './tokens';

/** One caption line, centred in the bottom margin, never over the app. */
export const Captions: React.FC<{ captions: Edl['captions'] }> = ({ captions }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;
  const c = captions.find((c) => t >= c.outFrom && t < c.outTo);
  if (!c) return null;
  const opacity = interpolate(t, [c.outFrom, c.outFrom + 0.12, c.outTo - 0.12, c.outTo], [0, 1, 1, 0], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const top = app.y + app.h;
  return (
    <div style={{ position: 'absolute', left: 0, top, width: canvas.w, height: canvas.h - top, display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
      <div style={{ fontFamily: sans, fontWeight: 500, fontSize: 30, color: color.ink, opacity, letterSpacing: '-0.005em' }}>{c.text}</div>
    </div>
  );
};
