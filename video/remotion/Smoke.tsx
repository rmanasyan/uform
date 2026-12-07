import { AbsoluteFill, useCurrentFrame, interpolate } from 'remotion';
import { brand } from './fonts';
import { color } from './tokens';

// A 2 s render check: proves Remotion, the fonts and h264 output work here.
export const Smoke: React.FC = () => {
  const frame = useCurrentFrame();
  const opacity = interpolate(frame, [0, 15], [0, 1], { extrapolateRight: 'clamp' });
  return (
    <AbsoluteFill style={{ background: color.canvas, alignItems: 'center', justifyContent: 'center' }}>
      <div style={{ fontFamily: brand, fontSize: 160, color: color.ink, opacity }}>
        <span style={{ color: color.primary }}>u</span>form.
      </div>
    </AbsoluteFill>
  );
};
