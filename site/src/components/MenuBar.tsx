// The site's header is a Mac's menu bar: the pages on the left, Gauge on the right. A click on a reading drops
// that module's real dropdown from it, as in the app. The Dock opens the others through `gauge:open`.
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { Module } from '../lib/modules';
import Glyph from './Glyph';

type Props = { modules: Module[]; pages: { label: string; href: string; current: boolean }[]; home: string; logo: string; startOpen?: boolean };

/** The modules that always have an item, with the reading each starts at and how it wanders. */
const SHOWN = ['cpu', 'memory', 'sensors', 'network', 'battery'];
const START = { cpu: 24, memory: 79, sensors: 62, down: 8.4, up: 1.2, battery: 80 };
type Readings = typeof START;
const wander = (value: number, by: number, low: number, high: number) => Math.min(high, Math.max(low, value + (Math.random() - 0.5) * by));

function Value({ id, r }: { id: string; r: Readings }) {
  if (id === 'network') return <span className="flex flex-col text-[9px] leading-[1.08]"><span>↓ {r.down.toFixed(1)} MB/s</span><span>↑ {r.up.toFixed(1)} MB/s</span></span>;
  if (id === 'sensors') return <>{Math.round(r.sensors)}°C</>;
  if (id === 'cpu' || id === 'memory' || id === 'battery') return <>{Math.round(r[id])}%</>;
  return id === 'clock' ? <>9:41</> : null;
}

export default function MenuBar({ modules, pages, home, logo, startOpen = false }: Props) {
  const [open, setOpen] = useState<string | null>(startOpen ? 'cpu' : null);
  const [extra, setExtra] = useState<string | null>(null);
  const [menu, setMenu] = useState(false);
  const [readings, setReadings] = useState(START);
  const [left, setLeft] = useState<number | null>(null);
  const bar = useRef<HTMLElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const [isFirst, setIsFirst] = useState(startOpen);
  const shown = modules.find((m) => m.id === open);

  const place = useCallback(() => {
    const item = bar.current?.querySelector<HTMLElement>(`[data-item="${open}"]`);
    const width = panel.current?.offsetWidth ?? 0;
    if (!item || !width) return;
    const box = item.getBoundingClientRect();
    setLeft(Math.max(8, Math.min(box.left + box.width / 2 - width / 2, document.documentElement.clientWidth - width - 8)));
  }, [open]);
  useLayoutEffect(place, [place, extra]);

  // Opened by the page and not by a click, it must not hide the headline or the Dock; see `.dropdown[data-first]`.
  useEffect(() => {
    if (startOpen && !window.matchMedia('(min-width: 1100px) and (min-height: 860px)').matches) setOpen(null);
    setIsFirst(false);
  }, [startOpen]);

  useEffect(() => {
    const pick = (event: Event) => {
      const id = (event as CustomEvent<string>).detail;
      if (!SHOWN.includes(id)) setExtra(id);
      setOpen(id);
    };
    const away = (event: PointerEvent) => {
      const target = event.target as Element;
      if (!bar.current?.contains(target) && !panel.current?.contains(target) && !target.closest('[data-dock]')) { setOpen(null); setMenu(false); }
    };
    const key = (event: KeyboardEvent) => { if (event.key === 'Escape') { setOpen(null); setMenu(false); } };
    window.addEventListener('gauge:open', pick);
    window.addEventListener('resize', place);
    document.addEventListener('pointerdown', away);
    document.addEventListener('keydown', key);
    return () => {
      window.removeEventListener('gauge:open', pick);
      window.removeEventListener('resize', place);
      document.removeEventListener('pointerdown', away);
      document.removeEventListener('keydown', key);
    };
  }, [place]);

  // The dropdown belongs to the desktop at the top of the page, and closes as one scrolls on from where it opened.
  useEffect(() => {
    if (!open) return;
    const from = window.scrollY;
    const scroll = () => { if (Math.abs(window.scrollY - from) > window.innerHeight * 0.35) setOpen(null); };
    window.addEventListener('scroll', scroll, { passive: true });
    return () => window.removeEventListener('scroll', scroll);
  }, [open]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      if (document.hidden) return;
      setReadings((r) => ({ ...r, cpu: wander(r.cpu, 14, 8, 62), memory: wander(r.memory, 2, 74, 84), sensors: wander(r.sensors, 4, 54, 71), down: wander(r.down, 4, 0.4, 18), up: wander(r.up, 0.8, 0.1, 3) }));
    }, 2000);
    return () => window.clearInterval(timer);
  }, []);

  const items = [...(extra ? [extra] : []), ...SHOWN].map((id) => modules.find((m) => m.id === id)!);
  return (
    <>
      <header ref={bar} className="menubar">
        <nav aria-label="Main" className="flex min-w-0 items-center">
          <a href={home} className="menubar-item gap-1.5 font-semibold"><img src={logo} width="18" height="18" alt="" />Gauge</a>
          {pages.map((page) => <a key={page.href} href={page.href} aria-current={page.current ? 'page' : undefined} className="menubar-item max-md:hidden">{page.label}</a>)}
          <button type="button" className="menubar-item md:hidden" aria-expanded={menu} onClick={() => setMenu(!menu)}>Menu</button>
        </nav>
        <div className="flex items-center" role="group" aria-label="Gauge in the menu bar, with example readings">
          {items.map((m) => (
            <button key={m.id} type="button" data-item={m.id} aria-expanded={open === m.id} aria-label={`${m.name}: show its dropdown`}
              onClick={() => setOpen(open === m.id ? null : m.id)}
              className={`menubar-item gap-1.5 tabular-nums ${m.id === 'network' || m.id === 'battery' ? 'max-lg:hidden' : m.id === 'sensors' ? 'max-sm:hidden' : ''}`}>
              <Glyph icon={m.icon} /><Value id={m.id} r={readings} />
            </button>
          ))}
        </div>
      </header>
      {menu && (
        <div className="menu md:hidden">{pages.map((page) => <a key={page.href} href={page.href}>{page.label}</a>)}</div>
      )}
      {shown && (
        <div ref={panel} key={shown.id} className="dropdown" data-first={isFirst || undefined} style={left === null ? { right: 'max(8px, 12vw)' } : { left }}>
          <picture>
            <source srcSet={shown.shot.dark} media="(prefers-color-scheme: dark)" />
            <img src={shown.shot.light} width={shown.shot.width} height={shown.shot.height} alt={`Gauge's ${shown.name} dropdown. ${shown.text}`} />
          </picture>
        </div>
      )}
    </>
  );
}
