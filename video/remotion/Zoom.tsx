import { Easing, interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import type { Edl } from '../edit/edl';
import { app } from './tokens';

const EASE = Easing.bezier(0.4, 0, 0.2, 1);
const RAMP = 0.5; // seconds in and out

/** Zooms the footage (and the cursor drawn on it) towards each zoom's box, easing in and out. */
export const Zoom: React.FC<{ zooms: Edl['zooms']; children: React.ReactNode }> = ({ zooms, children }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;
  const z = zooms.find((z) => t >= z.outFrom && t <= z.outTo);
  let scale = 1;
  let origin = '50% 50%';
  if (z) {
    const inP = interpolate(t, [z.outFrom, z.outFrom + RAMP], [0, 1], { easing: EASE, extrapolateLeft: 'clamp', extrapolateRight: 'clamp' });
    const outP = interpolate(t, [z.outTo - RAMP, z.outTo], [1, 0], { easing: EASE, extrapolateLeft: 'clamp', extrapolateRight: 'clamp' });
    scale = 1 + (z.scale - 1) * Math.min(inP, outP);
    // Scaling about any point inside the frame keeps the frame covered.
    const ox = Math.min(app.w, Math.max(0, z.box.x + z.box.w / 2));
    const oy = Math.min(app.h, Math.max(0, z.box.y + z.box.h / 2));
    origin = `${ox}px ${oy}px`;
  }
  return (
    <div style={{ position: 'absolute', inset: 0, transform: `scale(${scale})`, transformOrigin: origin }}>{children}</div>
  );
};
