import { interpolate, useCurrentFrame, useVideoConfig } from 'remotion';
import type { Edl } from '../edit/edl';
import { brand, sans } from './fonts';
import { app, color } from './tokens';

/** The beat's label in the top margin ("C2 · Gap analysis"), with the wordmark on the right. */
export const ChapterLabel: React.FC<{ labels: Edl['labels'] }> = ({ labels }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();
  const t = frame / fps;
  const current = [...labels].reverse().find((l) => l.outFrom <= t);
  const opacity = current ? interpolate(t, [current.outFrom, current.outFrom + 0.3], [0, 1], { extrapolateRight: 'clamp' }) : 0;
  const [code, ...rest] = (current?.text ?? '').split(' · ');
  return (
    <div style={{ position: 'absolute', left: app.x, top: 0, width: app.w, height: app.y, display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
      <div style={{ fontFamily: sans, fontWeight: 500, fontSize: 26, color: color.inkMuted, opacity, letterSpacing: '-0.005em' }}>
        {rest.length > 0 ? (
          <>
            <span style={{ color: color.primary }}>{code}</span>
            <span style={{ color: color.line, margin: '0 12px' }}>·</span>
            <span>{rest.join(' · ')}</span>
          </>
        ) : (
          <span>{code}</span>
        )}
      </div>
      <div style={{ fontFamily: brand, fontWeight: 500, fontSize: 30, color: color.ink }}>
        <span style={{ color: color.primary }}>u</span>form.
      </div>
    </div>
  );
};
