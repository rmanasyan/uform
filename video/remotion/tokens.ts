// Colours and sizes from assets/css/app.css and the plan's Global Constraints.
export const color = {
  canvas: '#faf8f4',
  surface: '#fefdfb',
  sunk: '#f3f0ea',
  line: '#e0dcd5',
  ink: '#17130f',
  inkMuted: '#453e39',
  primary: '#a15c00',
  sun: '#f7b83d',
  shade: '#17130f',
} as const;

export const canvas = { w: 1920, h: 1080, fps: 30 } as const;
export const app = { x: 160, y: 90, w: 1600, h: 900, radius: 10 } as const;
