// Controls as macOS draws them, and what an item looks like in the menu bar.
import type { CSSProperties, ReactNode } from 'react';
import Glyph from '../components/Glyph';
import { INFO } from './info';
import { degrees, type Id, type Item, type Look, type Mac } from './store';

export const Tile = ({ tint, icon }: { tint: string; icon: { w: number; d: string } }) => <span className="m-tile" style={{ background: tint }}><Glyph icon={icon} /></span>;
export const Switch = ({ on, set, label, small }: { on: boolean; set: (on: boolean) => void; label: string; small?: boolean }) => (
  <button type="button" role="switch" aria-checked={on} aria-label={label} className={`m-switch ${small ? 'm-small' : ''}`} onClick={(e) => { e.stopPropagation(); set(!on); }} />
);
export function Segments<V extends string | number>({ options, value, set, label }: { options: [V, string][]; value: V; set: (value: V) => void; label: string }) {
  return <span className="m-segments" role="radiogroup" aria-label={label}>{options.map(([v, name]) => <button key={v} type="button" role="radio" aria-checked={v === value} onClick={() => set(v)}>{name}</button>)}</span>;
}
export const Slider = ({ value, max = 100, set, label, color, middle }: { value: number; max?: number; set: (value: number) => void; label: string; color?: string; middle?: boolean }) => (
  <span className={`m-slider ${middle ? 'm-middle' : ''}`}><input type="range" min="0" max={max} value={value} aria-label={label} onChange={(e) => set(+e.target.value)} style={{ '--part': value / max, '--fill': color ?? 'var(--m-accent)' } as CSSProperties} /></span>
);
export const Symbol = ({ d, size = 15, fill }: { d: string; size?: number; fill?: boolean }) => (
  <svg viewBox="0 0 16 16" width={size} height={size} aria-hidden="true" fill={fill ? 'currentColor' : 'none'} stroke={fill ? 'none' : 'currentColor'} strokeWidth="1.25" strokeLinecap="round" strokeLinejoin="round"><path d={d} /></svg>
);
export const S = {
  gear: 'M8 5.6a2.4 2.4 0 1 0 0 4.8 2.4 2.4 0 0 0 0-4.8M8 1.4l.9 1.7 1.9-.5.5 1.9 1.9.6-.6 1.8L14.6 8l-1.9 1.1.6 1.8-1.9.6-.5 1.9-1.9-.5L8 14.6l-.9-1.7-1.9.5-.5-1.9-1.9-.6.6-1.8L1.4 8l1.9-1.1-.6-1.8 1.9-.6.5-1.9 1.9.5Z',
  bars: 'M1.5 9.5h3.2v4H1.5ZM6.4 6h3.2v7.5H6.4ZM11.3 2.5h3.2v11h-3.2Z',
  down: 'M4 6.2 8 10l4-3.8', right: 'M6.2 4 10 8l-3.8 4', plus: 'M8 2.5v11M2.5 8h11', check: 'M3 8.6 6.3 12 13 4.2',
  trash: 'M2.8 4h10.4M6 4V2.5h4V4M4 4l.6 9.5h6.8L12 4M6.5 6.5v4.5M9.5 6.5v4.5', wifi: 'M1.5 6.2a9.3 9.3 0 0 1 13 0M4 8.9a5.7 5.7 0 0 1 8 0M6.5 11.5a2.1 2.1 0 0 1 3 0',
  bolt: 'M9.5 1 3.5 9h4L6.5 15l6-8h-4Z', speaker: 'M2 6v4h2.5L8 13V3L4.5 6ZM10.5 6a3 3 0 0 1 0 4M12.4 4a5.6 5.6 0 0 1 0 8', mic: 'M8 1.5a2 2 0 0 0-2 2v4a2 2 0 0 0 4 0v-4a2 2 0 0 0-2-2M3.8 7.5a4.2 4.2 0 0 0 8.4 0M8 11.7v2.8M5.8 14.5h4.4',
  laptop: 'M3.5 3.5h9v7h-9ZM1.5 12.5h13', display: 'M1.8 3h12.4v8H1.8ZM6 13.5h4M8 11v2.5', eject: 'M8 4 3.5 9h9ZM3.5 11.5h9',
};

function amount(id: Id, mac: Mac): { text: ReactNode; part: number; past: number[] } {
  const r = mac.past[mac.past.length - 1];
  const of = (key: 'cpu' | 'gpu' | 'memory') => ({ text: `${Math.round(r[key])}%`, part: r[key], past: mac.past.map((p) => p[key]) });
  switch (id) {
    case 'cpu': case 'gpu': case 'memory': return of(id);
    case 'disk': return { text: '62%', part: 62, past: mac.past.map((p) => p.read * 4) };
    case 'sensors': return { text: degrees(r.sensors, mac), part: r.sensors, past: mac.past.map((p) => p.sensors) };
    case 'network': return { text: <span className="m-two"><span>{r.down.toFixed(1)} MB/s</span><span>{r.up.toFixed(1)} MB/s</span></span>, part: r.down * 5, past: mac.past.map((p) => p.down * 5) };
    case 'battery': return { text: `${Math.floor(r.battery)}%`, part: r.battery, past: mac.past.map((p) => p.battery) };
    case 'bluetooth': return { text: '67%', part: 67, past: mac.past.map(() => 67) };
    case 'sound': return { text: `${mac.volume}%`, part: mac.volume, past: mac.past.map(() => mac.volume) };
    case 'combined': return { text: '', part: r.cpu, past: mac.past.map((p) => p.cpu) };
    case 'keepAwake': return { text: mac.awake === null ? '' : 'On', part: mac.awake === null ? 0 : 100, past: [] };
    case 'clock': return { text: 'Tokyo 2:41', part: 0, past: [] };
  }
}

const Charging = ({ part }: { part: number }) => <svg width="24" height="13" viewBox="0 0 24 13" aria-hidden="true"><rect x="0" y="1" width="21" height="11" rx="3.4" fill="currentColor" opacity=".4" /><path d="M22 4.6c1.6.4 1.6 3.4 0 3.8Z" fill="currentColor" opacity=".5" /><clipPath id="m-charge"><rect x="0" y="0" width={part * 0.21} height="13" /></clipPath><rect x="0" y="1" width="21" height="11" rx="3.4" fill="currentColor" clipPath="url(#m-charge)" /><path d="M12.2 1.8 7 7.2h3.2l-1.3 4.3 5.2-5.6h-3.2Z" fill="var(--m-bolt, #fff)" stroke="currentColor" strokeWidth=".7" /></svg>;

/** A module's second item: the load average, the page activity or the microphone. */
export function Second({ id, mac }: { id: Id; mac: Mac }) {
  if (id === 'cpu') return <span className="m-reading"><svg width="16" height="11" viewBox="0 0 16 11" aria-hidden="true"><path d="M1.7 8.6a6.4 6.4 0 0 1 12.6 0" fill="none" stroke="currentColor" strokeWidth="2.8" opacity=".45" /><path d="M1.7 8.6a6.4 6.4 0 0 1 .9-2.3" fill="none" stroke="currentColor" strokeWidth="2.8" /><circle cx="8" cy="8.6" r="2" fill="currentColor" /></svg>{(mac.past[39].cpu / 11.6).toFixed(2)}</span>;
  if (id === 'memory') return <span className="m-reading"><Glyph icon={INFO.memory.icon} />0/s</span>;
  return <span className="m-reading"><Symbol d={S.mic} />{mac.muted ? 'Muted' : `${mac.mic}%`}</span>;
}

export function Reading({ id, mac, look }: { id: Id; mac: Mac; look?: Look }) {
  const set: Item = mac.items[id];
  if (id === 'combined') return <span className="m-reading m-several">{mac.combined.map((one) => <Reading key={one} id={one} mac={mac} look={one === 'cpu' ? 'label' : one === 'memory' ? 'ring' : 'value'} />)}</span>;
  const shape = look ?? set.look;
  const { text, part, past } = amount(id, mac);
  const isRed = set.limit !== null && part > set.limit;
  const points = past.slice(-16).map((v, i) => [2 + i * 1.8, 13 - v * 0.21]);
  const style = look ? undefined : { color: isRed ? 'var(--m-red)' : set.color ?? undefined, fontSize: set.small ? 11 : undefined, fontWeight: set.weight };
  return (
    <span className="m-reading" style={style}>
      {(shape === 'value' || shape === 'histogram') && (id === 'battery' ? <Charging part={part} /> : id === 'network' && shape === 'value' ? <svg width="10" height="22" viewBox="0 0 10 22" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.1" strokeLinecap="round" strokeLinejoin="round"><path d="M5 1.5v8M1.8 6.3 5 9.5l3.2-3.2M5 20.5v-8M1.8 15.7 5 12.5l3.2 3.2" /></svg> : <Glyph icon={INFO[id].icon} />)}
      {shape === 'value' && text}
      {shape === 'label' && <span className="m-two m-label"><span>{INFO[id].name}</span><span>{id === 'network' ? `${mac.past[39].down.toFixed(1)}` : text}</span></span>}
      {shape === 'graph' && <svg width="32" height="14" viewBox="0 0 32 14" aria-hidden="true"><polyline points={points.map((p) => p.join()).join(' ')} fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinejoin="round" /></svg>}
      {shape === 'ring' && <svg width="15" height="15" viewBox="0 0 15 15" aria-hidden="true"><g fill="none" stroke="currentColor" strokeWidth="2.6" transform="rotate(-90 7.5 7.5)"><circle cx="7.5" cy="7.5" r="5.7" opacity=".25" /><circle cx="7.5" cy="7.5" r="5.7" pathLength="100" strokeDasharray={`${part} 100`} /></g></svg>}
      {shape === 'bar' && <svg width="5" height="16" viewBox="0 0 5 16" aria-hidden="true"><rect width="5" height="16" rx="1.5" fill="currentColor" opacity=".25" /><rect y={16 - part * 0.16} width="5" height={part * 0.16} rx="1.5" fill="currentColor" /></svg>}
      {shape === 'histogram' && <svg width="36" height="15" viewBox="0 0 36 15" aria-hidden="true"><rect x=".5" y=".5" width="35" height="14" rx="2.5" fill="none" stroke="currentColor" opacity=".55" />{past.slice(-16).map((v, i) => <rect key={i} x={2 + i * 2} width="1.5" y={13 - v * 0.11} height={v * 0.11} fill="currentColor" />)}</svg>}
    </span>
  );
}
