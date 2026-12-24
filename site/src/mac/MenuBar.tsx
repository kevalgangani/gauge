// The menu bar on every page: the site's pages where a Mac has an app's menus, and Gauge's items at the right.
import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import Dropdown from './Dropdown';
import { INFO } from './info';
import { Reading, Second, Symbol } from './parts';
import { get, run, set, shortcut, useMac, type Id } from './store';

type Props = { pages: { label: string; href: string; current: boolean }[]; home: string };

export default function MenuBar({ pages, home }: Props) {
  const mac = useMac();
  const bar = useRef<HTMLElement>(null), panel = useRef<HTMLDivElement>(null);
  const [left, setLeft] = useState(0);
  const [menu, setMenu] = useState(false);
  const [clock, setClock] = useState('');
  const [scrolled, setScrolled] = useState(false);
  const { open } = mac;
  const items = mac.order.filter((id) => mac.on[id]);

  useEffect(() => {
    run();
    const time = () => setClock(new Date().toLocaleString('en', { weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }).replace(/,| at/g, ''));
    time(); const timer = window.setInterval(time, 5000);
    const away = (e: PointerEvent) => { const t = e.target as Element; if (!bar.current?.contains(t) && !panel.current?.contains(t)) { set({ open: null }); setMenu(false); } };
    const key = (e: KeyboardEvent) => { if (e.key === 'Escape') { set({ open: null }); setMenu(false); } const id = Object.entries(get().keys).find(([, k]) => k === shortcut(e))?.[0] as Id | undefined; if (id && !(e.target as Element).closest('.m-record')) { e.preventDefault(); set({ on: { ...get().on, [id]: true }, open: get().open === id ? null : id }); } };
    const scroll = () => setScrolled(window.scrollY > 8); scroll();
    document.addEventListener('pointerdown', away); document.addEventListener('keydown', key); window.addEventListener('scroll', scroll, { passive: true });
    return () => { window.clearInterval(timer); document.removeEventListener('pointerdown', away); document.removeEventListener('keydown', key); window.removeEventListener('scroll', scroll); };
  }, []);
  useLayoutEffect(() => {
    const place = () => {
      const item = bar.current?.querySelector(`[data-item="${open}"]`)?.getBoundingClientRect(), width = panel.current?.offsetWidth ?? 0;
      if (item) setLeft(Math.max(6, Math.min(item.left + item.width / 2 - width / 2, document.documentElement.clientWidth - width - 6)));
    };
    place(); window.addEventListener('resize', place); return () => window.removeEventListener('resize', place);
  }, [open, items.length, mac.items]);

  return (
    <>
      <header ref={bar} className={`m-menubar ${scrolled ? 'm-scrolled' : ''}`}>
        <nav aria-label="Main">
          <a href={home} className="m-logo" aria-label="Gauge, home"><svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2.100" strokeLinecap="round" aria-hidden="true"><path d="M3.200 12.200a6 6 0 1 1 9.600 0M8 9l2.600-3.600" /></svg></a>
          <a href={home} className="m-bold">Gauge</a>
          {pages.map((p) => <a key={p.href} href={p.href} aria-current={p.current ? 'page' : undefined} className="m-wide-only">{p.label}</a>)}
          <button type="button" className="m-narrow-only" aria-expanded={menu} onClick={() => setMenu(!menu)}>Menu</button>
        </nav>
        <div role="group" aria-label="Gauge in the menu bar, with example readings">
          {items.map((id: Id, i) => <button key={id} type="button" data-item={id} className={i < items.length - 2 ? 'm-roomy' : ''} aria-label={`${INFO[id].name}: show its dropdown`} aria-expanded={open === id} onClick={() => set({ open: open === id ? null : id })} onPointerEnter={() => open && open !== id && set({ open: id })}><Reading id={id} mac={mac} />{mac.extra[id] && <Second id={id} mac={mac} />}</button>)}
          <span className="m-status m-wide-only" aria-hidden="true"><Symbol d="M1.500 6.200a9.300 9.300 0 0 1 13 0M4 8.900a5.700 5.700 0 0 1 8 0M6.500 11.500a2.100 2.100 0 0 1 3 0" size={17} /></span>
          <span className="m-status m-wide-only" aria-hidden="true"><svg viewBox="0 0 17 14" width="17" height="14"><rect x=".6" y=".6" width="15.800" height="5.600" rx="2.800" fill="none" stroke="currentColor" strokeWidth="1.200" /><circle cx="4" cy="3.400" r="1.600" fill="currentColor" /><rect x="0" y="7.800" width="17" height="6.200" rx="3.100" fill="currentColor" /><circle cx="13" cy="10.900" r="1.700" fill="var(--m-knob)" /></svg></span>
          <span className="m-status m-clock">{clock}</span>
        </div>
      </header>
      {menu && <div className="m-popup m-pages">{pages.map((p) => <a key={p.href} href={p.href}>{p.label}</a>)}</div>}
      {open && <div ref={panel} key={open} className="m-panel" style={{ left }} role="region" aria-label={`Gauge's ${INFO[open].name} dropdown, with example readings`}><Dropdown id={open} mac={mac} /></div>}
    </>
  );
}
