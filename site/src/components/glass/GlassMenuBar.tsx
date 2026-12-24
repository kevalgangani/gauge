// The hero's menu bar: the library's GlassCard as a Mac menu bar, with Gauge's readings at the
// right as the app shows them in its default Symbol & Value style. A picture, not a demo.
import { GlassCard } from '../liquid-glass/glass-card';

// The app's own icons (`GaugeIcon.drawings`) at these readings: solid up to the value, faded beyond it.
const GLYPH: Record<string, { width: number; solid: string; faded: string }> = {
  cpu: {
    width: 13,
    solid: 'M4 0.4L4 1L6 1L6 0.4C6 0.18 6.18 0 6.4 0L6.6 0C6.82 0 7 0.18 7 0.4L7 1L9 1L9 0.4C9 0.18 9.18 0 9.4 0L9.6 0C9.82 0 10 0.18 10 0.4L10 1.07C10.95 1.3 11.7 2.05 11.93 3L12.6 3C12.82 3 13 3.18 13 3.4L13 3.6C13 3.82 12.82 4 12.6 4L12 4L12 6L12.6 6C12.82 6 13 6.18 13 6.4L13 6.6C13 6.82 12.82 7 12.6 7L12 7L12 9L12.6 9C12.82 9 13 9.18 13 9.4L13 9.6C13 9.82 12.82 10 12.6 10L11.93 10C11.7 10.95 10.95 11.7 10 11.93L10 12.6C10 12.82 9.82 13 9.6 13L9.4 13C9.18 13 9 12.82 9 12.6L9 12L7 12L7 12.6C7 12.82 6.82 13 6.6 13L6.4 13C6.18 13 6 12.82 6 12.6L6 12L4 12L4 12.6C4 12.82 3.82 13 3.6 13L3.4 13C3.18 13 3 12.82 3 12.6L3 11.93C2.05 11.7 1.3 10.95 1.07 10L0.4 10C0.18 10 0 9.82 0 9.6L0 9.4C0 9.18 0.18 9 0.4 9L1 9L1 7L0.4 7C0.18 7 0 6.82 0 6.6L0 6.4C0 6.18 0.18 6 0.4 6L1 6L1 4L0.4 4C0.18 4 0 3.82 0 3.6L0 3.4C0 3.18 0.18 3 0.4 3L1.07 3C1.3 2.05 2.05 1.3 3 1.07L3 0.4C3 0.18 3.18 0 3.4 0L3.6 0C3.82 0 4 0.18 4 0.4ZM4.4 3C3.63 3 3 3.63 3 4.4L3 8.6C3 9.37 3.63 10 4.4 10L8.6 10C9.37 10 10 9.37 10 8.6L10 4.4C10 3.63 9.37 3 8.6 3ZM9 8.3C9 8.69 8.69 9 8.3 9L4.7 9C4.31 9 4 8.69 4 8.3L4 8L9 8Z',
    faded: 'M9 4.7L9 8L4 8L4 4.7C4 4.31 4.31 4 4.7 4L8.3 4C8.69 4 9 4.31 9 4.7Z',
  },
  memory: {
    width: 17,
    solid: 'M13 3L12.5 3C12.22 3 12 3.22 12 3.5L12 6.5C12 6.78 12.22 7 12.5 7L13 7L13 11.4C13 11.73 12.73 12 12.4 12L11.6 12C11.27 12 11 11.73 11 11.4L11 10L10 10L10 11.4C10 11.73 9.73 12 9.4 12L7.6 12C7.27 12 7 11.73 7 11.4L7 10L6 10L6 11.4C6 11.73 5.73 12 5.4 12L4.6 12C4.27 12 4 11.73 4 11.4L4 10L3 10L3 11.4C3 11.73 2.73 12 2.4 12L1.6 12C1.27 12 1 11.73 1 11.4L1 9.64C0.4 9.25 0 8.57 0 7.8L0 3.2C0 1.98 0.98 1 2.2 1L13 1ZM3.5 3C3.22 3 3 3.22 3 3.5L3 6.5C3 6.78 3.22 7 3.5 7L4.5 7C4.78 7 5 6.78 5 6.5L5 3.5C5 3.22 4.78 3 4.5 3ZM6.5 3C6.22 3 6 3.22 6 3.5L6 6.5C6 6.78 6.22 7 6.5 7L7.5 7C7.78 7 8 6.78 8 6.5L8 3.5C8 3.22 7.78 3 7.5 3ZM9.5 3C9.22 3 9 3.22 9 3.5L9 6.5C9 6.78 9.22 7 9.5 7L10.5 7C10.78 7 11 6.78 11 6.5L11 3.5C11 3.22 10.78 3 10.5 3Z',
    faded: 'M17 3.2L17 7.8C17 8.57 16.6 9.25 16 9.64L16 11.4C16 11.73 15.73 12 15.4 12L14.6 12C14.27 12 14 11.73 14 11.4L14 10L13 10L13 7L13.5 7C13.78 7 14 6.78 14 6.5L14 3.5C14 3.22 13.78 3 13.5 3L13 3L13 1L14.8 1C16.02 1 17 1.98 17 3.2Z',
  },
  temperature: {
    width: 11,
    solid: 'M6 7.05C6.62 7.68 7 8.55 7 9.5C7 11.43 5.43 13 3.5 13C1.57 13 0 11.43 0 9.5C0 8.55 0.38 7.68 1 7.05L1 4L6 4ZM3.44 5.3C3.14 5.33 2.9 5.59 2.9 5.9L2.9 8.13C2.37 8.36 2 8.89 2 9.5C2 10.33 2.67 11 3.5 11C4.33 11 5 10.33 5 9.5C5 8.89 4.63 8.36 4.1 8.13L4.1 5.9C4.1 5.57 3.83 5.3 3.5 5.3ZM1.23 6.84L1.25 6.82C1.24 6.83 1.23 6.83 1.23 6.84ZM5.77 6.84C5.77 6.83 5.76 6.83 5.75 6.82ZM1.47 6.65L1.53 6.61C1.51 6.62 1.49 6.64 1.47 6.65ZM5.53 6.65C5.51 6.64 5.49 6.62 5.47 6.61ZM1.74 6.48L1.82 6.43C1.79 6.45 1.76 6.46 1.74 6.48ZM5.26 6.48C5.24 6.46 5.21 6.45 5.18 6.43ZM2.03 6.33L2.13 6.28C2.09 6.29 2.06 6.31 2.03 6.33ZM4.97 6.33C4.94 6.31 4.91 6.29 4.87 6.28ZM2.33 6.2L2.45 6.16C2.41 6.17 2.37 6.19 2.33 6.2ZM4.67 6.2C4.63 6.19 4.59 6.17 4.55 6.16ZM2.66 6.1L2.79 6.07C2.75 6.08 2.71 6.09 2.66 6.1ZM4.34 6.1C4.29 6.09 4.25 6.08 4.21 6.07ZM11 5.4L11 5.6C11 5.82 10.82 6 10.6 6L8.4 6C8.18 6 8 5.82 8 5.6L8 5.4C8 5.18 8.18 5 8.4 5L10.6 5C10.82 5 11 5.18 11 5.4Z',
    faded: 'M6 2.5L6 4L1 4L1 2.5C1 1.21 1.98 0.14 3.24 0.01L3.5 0C4.88 0 6 1.12 6 2.5ZM11 3.4L11 3.6C11 3.82 10.82 4 10.6 4L8.4 4C8.18 4 8 3.82 8 3.6L8 3.4C8 3.18 8.18 3 8.4 3L10.6 3C10.82 3 11 3.18 11 3.4ZM11 1.4L11 1.6C11 1.82 10.82 2 10.6 2L8.4 2C8.18 2 8 1.82 8 1.6L8 1.4C8 1.18 8.18 1 8.4 1L10.6 1C10.82 1 11 1.18 11 1.4Z',
  },
  battery: {
    width: 25,
    solid: 'M18 12L3.5 12C1.57 12 0 10.43 0 8.5L0 4.5C0 2.57 1.57 1 3.5 1L18 1Z',
    faded: 'M22 4.5L22 8.5C22 10.43 20.43 12 18.5 12L18 12L18 1L18.5 1C20.43 1 22 2.57 22 4.5ZM23 4.5L23 4.5C25.5 5.2 25.5 7.8 23 8.5Z',
  },
};

const READINGS: [string, string, string][] = [
  ['cpu', 'CPU', '24%'],
  ['memory', 'Memory', '79%'],
  ['temperature', 'Temperature', '62°C'],
  ['battery', 'Battery', '80%'],
];

function Glyph({ name }: { name: string }) {
  const { width, solid, faded } = GLYPH[name];
  return (
    <svg aria-hidden="true" viewBox={`0 0 ${width} 13`} width={width} height="13" fill="currentColor">
      <path d={solid} />
      <path d={faded} opacity={0.38} />
    </svg>
  );
}

export default function GlassMenuBar() {
  return (
    <GlassCard tint={0.55} blur={14} className="flex h-9 items-center justify-between rounded-none px-5 text-[13px] text-neutral-900">
      <span className="flex gap-5" aria-hidden="true">
        <span className="font-semibold">Finder</span><span>File</span><span className="hidden sm:inline">Edit</span><span className="hidden sm:inline">View</span><span className="hidden sm:inline">Window</span>
      </span>
      <span className="flex items-center gap-3.5 tabular-nums" role="img" aria-label="Gauge in the menu bar: CPU 24%, memory 79%, temperature 62°C, network 8.4 MB/s down and 1.2 MB/s up, battery 80%">
        {READINGS.slice(0, 3).map(([glyph, , value]) => (
          <span key={glyph} className="flex items-center gap-1" aria-hidden="true"><Glyph name={glyph} />{value}</span>
        ))}
        <span className="hidden items-center md:flex" aria-hidden="true">
          <span className="flex flex-col text-[9.5px] leading-[1.05]"><span>↓ 8.4 MB/s</span><span>↑ 1.2 MB/s</span></span>
        </span>
        <span className="hidden items-center gap-1 sm:flex" aria-hidden="true"><Glyph name="battery" />{READINGS[3][2]}</span>
      </span>
    </GlassCard>
  );
}
