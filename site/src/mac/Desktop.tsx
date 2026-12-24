// The desktop: windows to move, close, minimise and zoom, and a Dock that makes room for the icon under the pointer.
import { useEffect, useRef, useState, type PointerEvent as Pointer, type ReactNode } from 'react';
import Dropdown from './Dropdown';
import Settings from './Settings';
import { front, move, set, show, useMac } from './store';

type Links = { download: string; page: string; changelog: string; faq: string; source: string };
type Name = 'settings' | 'install';
const FOLDER = <svg viewBox="0 0 100 84" aria-hidden="true"><defs><linearGradient id="m-f" x2="0" y2="1"><stop stopColor="#86d0ff" /><stop offset="1" stopColor="#3a96f2" /></linearGradient></defs><path d="M4 13a8 8 0 0 1 8-8h22c4 0 5 1 8 4l3 3h43a8 8 0 0 1 8 8v50a9 9 0 0 1-9 9H13a9 9 0 0 1-9-9z" fill="#2f86e4" /><path d="M4 26a7 7 0 0 1 7-7h78a7 7 0 0 1 7 7v44a9 9 0 0 1-9 9H13a9 9 0 0 1-9-9z" fill="url(#m-f)" /></svg>;

export default function Desktop({ version, icon, links }: { version: string; icon: string; links: Links }) {
  const mac = useMac();
  const desk = useRef<HTMLDivElement>(null);
  const [zoomed, setZoomed] = useState(false);
  const [away, setAway] = useState<Name | null>(null);

  const drag = (name: Name) => ({
    onPointerDown: (e: Pointer<HTMLElement>) => {
      front(name);
      if ((e.target as Element).closest('button') || e.button) return;
      const { x, y } = mac.windows[name], from = [e.clientX - x, e.clientY - y], target = e.currentTarget;
      target.setPointerCapture(e.pointerId);
      const on = (m: globalThis.PointerEvent) => move(name, { x: m.clientX - from[0], y: Math.max(-300, m.clientY - from[1]) });
      const end = () => { target.removeEventListener('pointermove', on); };
      target.addEventListener('pointermove', on); target.addEventListener('pointerup', end, { once: true }); target.addEventListener('pointercancel', end, { once: true });
    },
  });
  const minimise = (name: Name) => { setAway(name); window.setTimeout(() => { move(name, { min: true }); setAway(null); }, 280); };
  const lights = (name: Name) => <span className="m-lights"><button type="button" aria-label="Close" onClick={() => move(name, { open: false })}><i>×</i></button><button type="button" aria-label="Minimise" onClick={() => minimise(name)}><i>−</i></button><button type="button" aria-label="Zoom" onClick={() => name === 'settings' && setZoomed(!zoomed)}><i>+</i></button></span>;
  const frame = (name: Name, label: string, children: ReactNode) => mac.windows[name].open && !mac.windows[name].min && (
    <div role="dialog" aria-label={label} className={`m-window m-${name} ${zoomed && name === 'settings' ? 'm-zoomed' : ''} ${away === name ? 'm-away' : ''} ${mac.windows[name].z < Math.max(...Object.values(mac.windows).filter((w) => w.open && !w.min).map((w) => w.z)) ? 'm-behind' : ''}`} style={{ translate: `${mac.windows[name].x}px ${mac.windows[name].y}px`, zIndex: mac.windows[name].z }} onPointerDown={() => front(name)}>{children}</div>
  );
  return (
    <div ref={desk} className="m-desk">
      <div className="m-stage">
        {frame('settings', 'Gauge Settings', <Settings mac={mac} version={version} links={links} drag={drag('settings')} lights={lights('settings')} />)}
        {frame('install', 'Install Gauge', <><header className="m-title" {...drag('install')}>{lights('install')}<b>Gauge {version}</b></header>
          <div className="m-install"><figure><img src={icon} width="116" height="116" alt="" draggable={false} /><figcaption>Gauge</figcaption></figure><svg viewBox="0 0 60 24" width="60" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="3.500" strokeLinecap="round" strokeLinejoin="round"><path d="M3 12h52M46 3l9 9-9 9" /></svg><figure><span>{FOLDER}</span><figcaption>Applications</figcaption></figure></div>
          <a className="pill" href={links.download}>Download Gauge {version}</a></>)}
      </div>
      <div className="m-phone"><Dropdown id="cpu" mac={mac} picture /></div>
      <Dock icon={icon} links={links} />
    </div>
  );
}

function Dock({ icon, links }: { icon: string; links: Links }) {
  const mac = useMac();
  const row = useRef<HTMLUListElement>(null);
  const [sizes, setSizes] = useState<number[] | null>(null);
  const SIZE = 54, MORE = 34, REACH = 150;
  const apps: { name: string; art: ReactNode; running?: boolean; href?: string; act?: () => void; apart?: boolean }[] = [
    { name: 'Gauge', running: mac.windows.settings.open, act: () => show('settings'), art: <img src={icon} alt="" draggable={false} className="m-own-icon" /> },
    { name: "What's New", href: links.changelog, art: <svg viewBox="0 0 54 54"><rect width="54" height="54" rx="12.500" fill="#fff" /><rect width="54" height="15" rx="0" fill="#ffd429" clipPath="inset(0 round 12.5px 12.5px 0 0)" /><path d="M10 24h34M10 32h34M10 40h22" stroke="#c4c4c8" strokeWidth="2.600" strokeLinecap="round" /></svg> },
    { name: 'Questions', href: links.faq, art: <svg viewBox="0 0 54 54"><rect width="54" height="54" rx="12.500" fill="url(#m-q)" /><defs><linearGradient id="m-q" x2="0" y2="1"><stop stopColor="#6be36f" /><stop offset="1" stopColor="#1fb536" /></linearGradient></defs><path d="M27 12c-9.500 0-17 6-17 13.500 0 4.600 2.800 8.600 7.200 11-.4 2.200-1.600 4-3 5.300 3.400-.2 6.300-1.300 8.400-3 1.400.2 2.900.3 4.400.3 9.500 0 17-6 17-13.600S36.500 12 27 12Z" fill="#fff" /></svg> },
    { name: 'Source Code', href: links.source, art: <svg viewBox="0 0 54 54"><rect width="54" height="54" rx="12.500" fill="#23252b" /><path d="m12 17 9 9-9 9M25 37h16" stroke="#fff" strokeWidth="3.600" fill="none" strokeLinecap="round" strokeLinejoin="round" /></svg> },
    { name: 'Downloads', apart: true, act: () => show('install'), running: mac.windows.install.open, art: <span className="m-folder">{FOLDER}</span> },
  ];
  // As in macOS: every icon's size follows its distance from the pointer, and the others move aside.
  const over = (x: number) => {
    const list = row.current; if (!list) return;
    const box = list.getBoundingClientRect(), wide = list.children.length * (SIZE + 8), start = box.left + box.width / 2 - wide / 2;
    setSizes([...list.children].map((_, i) => { const far = Math.abs(x - (start + (i + 0.5) * (SIZE + 8))); return SIZE + (far < REACH ? MORE * Math.cos((far / REACH) * (Math.PI / 2)) ** 2 : 0); }));
  };
  useEffect(() => () => setSizes(null), []);
  return (
    <nav className="m-dock" aria-label="Dock"><ul ref={row} onPointerMove={(e) => e.pointerType === 'mouse' && over(e.clientX)} onPointerLeave={() => setSizes(null)}>
      {apps.map((a, i) => {
        const inside = <><span className="m-art" style={{ width: sizes?.[i] ?? SIZE, height: sizes?.[i] ?? SIZE }}>{a.art}</span><span className="m-name">{a.name}</span>{a.running && <i className="m-running" />}</>;
        return <li key={a.name} className={a.apart ? 'm-apart-icon' : ''}>{a.href ? <a href={a.href} aria-label={a.name}>{inside}</a> : <button type="button" aria-label={a.name} onClick={(e) => { e.stopPropagation(); set({ open: null }); a.act?.(); }}>{inside}</button>}</li>;
      })}
    </ul></nav>
  );
}
