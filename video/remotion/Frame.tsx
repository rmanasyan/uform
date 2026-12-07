import { AbsoluteFill } from 'remotion';
import { app, color } from './tokens';

/** The app's 1600×900 footage, inset on the canvas like a window, clipped to its radius. */
export const Frame: React.FC<{ children: React.ReactNode }> = ({ children }) => (
  <AbsoluteFill style={{ background: color.sunk }}>
    <div
      style={{
        position: 'absolute',
        left: app.x,
        top: app.y,
        width: app.w,
        height: app.h,
        borderRadius: app.radius,
        overflow: 'hidden',
        background: color.canvas,
        boxShadow: `0 0 0 1px ${color.line}, 0 2px 6px rgba(23, 19, 15, 0.06), 0 28px 64px -24px rgba(23, 19, 15, 0.28)`,
      }}
    >
      {children}
    </div>
  </AbsoluteFill>
);
