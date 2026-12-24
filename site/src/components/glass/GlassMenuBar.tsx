// The hero's menu bar: the library's GlassCard as a Mac menu bar, with Gauge's readings at the
// right as the app shows them in its default Symbol & Value style. A picture, not a demo.
import { GlassCard } from '../liquid-glass/glass-card';

const GLYPH: Record<string, string> = {
  cpu: 'M9 2v3M15 2v3M9 19v3M15 19v3M2 9h3M2 15h3M19 9h3M19 15h3M6 6h12v12H6zM10 10h4v4h-4z',
  memory: 'M3 7h18v9H3zM6 16v3M10 16v3M14 16v3M18 16v3M7 10v3M11 10v3M15 10v3',
  temperature: 'M14 14.8V4a2 2 0 0 0-4 0v10.8a4 4 0 1 0 4 0zM12 9v8',
  network: 'M8 4v15M4 15l4 4 4-4M16 20V5M12 9l4-4 4 4',
  battery: 'M2 8h17v8H2zM22 11v2M5 11h8v2H5z',
};

const READINGS: [string, string, string][] = [
  ['cpu', 'CPU', '24%'],
  ['memory', 'Memory', '79%'],
  ['temperature', 'Temperature', '62°C'],
  ['battery', 'Battery', '80%'],
];

function Glyph({ name }: { name: string }) {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round">
      <path d={GLYPH[name]} />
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
        <span className="hidden items-center gap-1 md:flex" aria-hidden="true">
          <Glyph name="network" />
          <span className="flex flex-col text-[9.5px] leading-[1.05]"><span>↓ 8.4 MB/s</span><span>↑ 1.2 MB/s</span></span>
        </span>
        <span className="hidden items-center gap-1 sm:flex" aria-hidden="true"><Glyph name="battery" />{READINGS[3][2]}</span>
      </span>
    </GlassCard>
  );
}
