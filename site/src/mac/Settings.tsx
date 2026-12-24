// Gauge's Settings window, page by page as in the app. What is changed here changes the menu bar above.
import { useState, type CSSProperties, type KeyboardEvent, type ReactNode } from 'react';
import icons from '../data/icons.json';
import Dropdown, { App as AppIcon, apps } from './Dropdown';
import { COLORS as CHARTS, EXTRA, IDS, INFO, TINT, colorKey, parts } from './info';
import { Reading, S, Second, Segments, Switch, Symbol, Tile } from './parts';
import { ALERTS, Card, Line, OPTIONS, Popup, Rows, SWITCHER } from './Pages';
import { go, option, set, setItem, shortcut, turn, type Id, type Look, type Mac, type Page } from './store';

const LOOKS: [Look, string][] = [['value', 'Symbol & Value'], ['label', 'Label & Value'], ['graph', 'Graph'], ['ring', 'Ring'], ['bar', 'Bar'], ['histogram', 'Histogram']];
const COLORS: [string, string][] = [['', 'Automatic'], ['#0088ff', 'Blue'], ['#cb30e0', 'Purple'], ['#ff383c', 'Red'], ['#ff8d28', 'Orange'], ['#34c759', 'Green']];
const sign = (name: 'general' | 'switcher' | 'about') => icons.signs[name] as { w: number; d: string };

const Grip = <svg width="13" height="8" viewBox="0 0 13 8" aria-hidden="true" className="m-grip"><path d="M0 .500h13M0 4h13M0 7.500h13" stroke="currentColor" /></svg>;

/** Rows that are dragged to their place, or moved with the up and down arrow keys. */
function useOrder<T>(list: T[], change: (list: T[]) => void) {
  const [held, setHeld] = useState<number | null>(null);
  const to = (from: number, at: number) => { if (at < 0 || at >= list.length) return; const next = [...list]; next.splice(at, 0, ...next.splice(from, 1)); change(next); };
  return (i: number) => ({
    draggable: true, tabIndex: 0, 'data-held': held === i || undefined, onDragStart: () => setHeld(i), onDragEnd: () => setHeld(null), onDragOver: (e: { preventDefault: () => void }) => e.preventDefault(),
    onDragEnter: () => { if (held !== null && held !== i) { to(held, i); setHeld(i); } },
    onKeyDown: (e: KeyboardEvent<HTMLElement>) => { if (e.target !== e.currentTarget) return; const by = e.key === 'ArrowUp' ? -1 : e.key === 'ArrowDown' ? 1 : 0; if (by) { e.preventDefault(); to(i, i + by); const row = e.currentTarget.parentElement?.children[i + by] as HTMLElement | undefined; row?.focus(); } },
  });
}

function Shortcut({ id, mac }: { id: Id; mac: Mac }) {
  const [recording, setRecording] = useState(false), key = mac.keys[id];
  const change = (k?: string) => set({ keys: { ...mac.keys, [id]: k } });
  return <Line name="Shortcut" detail="Opens this dropdown from any app."><span className="m-record"><button type="button" aria-label="Record a shortcut" onClick={() => setRecording(true)} onBlur={() => setRecording(false)} onKeyDown={(e) => { const k = recording && shortcut(e); if (k) { e.preventDefault(); e.stopPropagation(); change(k); setRecording(false); } }}>{recording ? 'Type Shortcut' : key ?? 'Record Shortcut'}</button>{key && <button type="button" className="m-clear" aria-label="Clear the shortcut" onClick={() => change()}>×</button>}</span></Line>;
}

function Strip({ mac, page }: { mac: Mac; page: Id }) {
  return <div className="m-strip" aria-hidden="true">{mac.order.filter((id) => mac.on[id] || id === page).map((id) => [<span key={id} className={id === page ? 'm-own' : ''}><Reading id={id} mac={mac} /></span>, mac.extra[id] && <span key={`${id}2`} className={id === page ? 'm-own' : ''}><Second id={id} mac={mac} /></span>])}</div>;
}

function MenuBarTab({ id, mac }: { id: Id; mac: Mac }) {
  const item = mac.items[id];
  return <>
    <Strip mac={mac} page={id} />
    <Card title="Shown in the menu bar" note={mac.on[id] ? undefined : 'This module is off. Turn it on in the sidebar to show its items.'}>
      <div className="m-item m-chosen-item">{Grip}<Reading id={id} mac={mac} /><span>{INFO[id].name} <em>{LOOKS.find(([l]) => l === item.look)![1]}</em></span><button type="button" className="m-delete" aria-label={`Remove ${INFO[id].name} from the menu bar`} onClick={() => turn(id, false)}><Symbol d={S.trash} size={16} /></button></div>
      {EXTRA[id] && mac.extra[id] && <div className="m-item">{Grip}<Second id={id} mac={mac} /><span>{EXTRA[id]} <em>Symbol & Value</em></span><button type="button" className="m-delete" aria-label={`Remove ${EXTRA[id]}`} onClick={() => set({ extra: { ...mac.extra, [id]: false } })}><Symbol d={S.trash} size={16} /></button></div>}
      {EXTRA[id] && !mac.extra[id] && <button type="button" className="m-add" onClick={() => { turn(id, true); set({ extra: { ...mac.extra, [id]: true } }); }}><Symbol d={S.plus} size={13} />Add Item</button>}
    </Card>
    <Card title="Style"><div className="m-looks" role="radiogroup" aria-label="Style">{LOOKS.map(([look, name]) => <button key={look} type="button" role="radio" aria-checked={item.look === look} onClick={() => { setItem(id, { look }); if (!mac.on[id]) turn(id, true); }}><span><Reading id={id} mac={mac} look={look} /></span>{name}</button>)}</div></Card>
    <section className="m-group"><h3 className="m-with">Options for {INFO[id].name}<button type="button" className="m-button" disabled={!item.color && !item.small && item.weight === 400} onClick={() => setItem(id, { color: null, small: false, weight: 400 })}>Reset</button></h3><div className="m-card">
      <Line name="Colour"><Popup label="Colour" value={item.color ?? ''} set={(v) => setItem(id, { color: v || null })} options={COLORS} /></Line>
      <Line name="Text size"><Segments label="Text size" value={item.small ? 1 : 0} set={(v) => setItem(id, { small: v === 1 })} options={[[1, 'Small'], [0, 'Regular']]} /></Line>
      <Line name="Weight"><Segments label="Weight" value={item.weight} set={(weight) => setItem(id, { weight })} options={[[400, 'Regular'], [500, 'Medium'], [600, 'Semibold']]} /></Line>
    </div></section>
  </>;
}

function DropdownTab({ id, mac }: { id: Id; mac: Mac }) {
  const off = mac.hidden[id] ?? [];
  const change = (part: string, on: boolean) => set({ hidden: { ...mac.hidden, [id]: on ? off.filter((p) => p !== part) : [...off, part] } });
  const list = parts(id, mac), order = useOrder(list, (next) => set({ parts: { ...mac.parts, [id]: next } })), charts = [...(CHARTS[id] ?? []), ['Section titles', '#808085']] as [string, string][];
  return <div className="m-two-columns">
    <div>
      <Card title="Sections" note={<>Drag to reorder. The preview follows.<button type="button" className="m-button" disabled={!off.length && !mac.parts[id]} onClick={() => set({ hidden: { ...mac.hidden, [id]: [] }, parts: { ...mac.parts, [id]: undefined } })}>Reset to Standard</button></>}>{list.map((p, i) => <div key={p} className="m-form" {...order(i)}><span>{Grip}{p}</span><Switch small label={p} on={!off.includes(p)} set={(on) => change(p, on)} /></div>)}</Card>
      <Card title="Contents">
        {list.includes('Top processes') && <Line name="Top processes"><Popup label="Top processes" value={`${mac.rows}`} set={(v) => set({ rows: +v })} options={['1', '2', '3', '5'].map((n) => [n, n])} /></Line>}
        {list.includes('Top processes') && <Line name="Group by app"><Switch small label="Group by app" on={mac.options.grouped !== false} set={(on) => option('grouped', on)} /></Line>}
        {id === 'cpu' && <Line name="Group cores by type"><Switch small label="Group cores by type" on={mac.options.cores === true} set={(on) => option('cores', on)} /></Line>}
        <div className="m-form m-colors"><span>Colours</span><div>{charts.map(([name, usual]) => { const key = name === 'Section titles' ? '--c-titles' : colorKey(id, name); return <label key={name}><input type="color" value={mac.colors[key] ?? usual} onChange={(e) => set({ colors: { ...mac.colors, [key]: e.target.value } })} />{name}</label>; })}</div></div>
        {list.includes('App shortcuts') && <Line name="App shortcuts"><span className="m-apps">{apps(id, mac).map((a) => <AppIcon key={a} name={a} size={24} />)}<button type="button" className="m-button" disabled={apps(id, mac).length > 4} onClick={() => option(`${id} apps`, apps(id, mac).length)}>Add App</button></span></Line>}
      </Card>
      <Card><Shortcut id={id} mac={mac} /></Card>
    </div>
    <div className="m-preview"><div><Dropdown id={id} mac={mac} picture /></div></div>
  </div>;
}

const icon = `${import.meta.env.BASE_URL.replace(/\/?$/, '/')}assets/gauge-icon-macos-256.png`;

function Alerts({ id, mac }: { id: Id; mac: Mac }) {
  const texts: Partial<Record<Id, [string, string]>> = { cpu: ['CPU is at 94%', 'Xcode is using the most, 812%.'], battery: ['Battery is at 19%', 'Plug in your Mac.'] };
  const text = texts[id];
  return <>{text && <div className="m-strip m-alert" aria-hidden="true"><div><img src={icon} width="32" height="32" alt="" /><p><b>{text[0]}</b><span>{text[1]}</span></p><small>now</small></div></div>}<Rows groups={ALERTS[id]!} at={`${id} alerts`} mac={mac} /></>;
}

const Options = ({ id, mac }: { id: Id; mac: Mac }) => <><Rows groups={OPTIONS[id]!} at={`${id} options`} mac={mac} /><Card><Shortcut id={id} mac={mac} /></Card></>;

function Combined({ mac }: { mac: Mac }) {
  const names: [Id, string, string][] = [['cpu', 'CPU load', 'Label & Value'], ['memory', 'Memory used', 'Ring'], ['sensors', 'Hottest sensor', 'Symbol & Value'], ['network', 'Download and upload', 'Speed']];
  const next = names.find(([id]) => !mac.combined.includes(id)), order = useOrder(mac.combined, (combined) => set({ combined }));
  return <>
    <Strip mac={mac} page="combined" />
    <Card title="Readings in the menu bar item">
      {mac.combined.map((id, i) => { const [, name, look] = names.find(([n]) => n === id)!; return <div key={id} className="m-form" {...order(i)}><span>{Grip}<Tile tint={INFO[id].tint} icon={INFO[id].icon} />{name} <em>{look}</em></span><button type="button" className="m-delete" aria-label={`Remove ${name}`} disabled={mac.combined.length < 2} onClick={() => set({ combined: mac.combined.filter((c) => c !== id) })}><Symbol d={S.trash} size={16} /></button></div>; })}
      {next && <button type="button" className="m-add" onClick={() => set({ combined: [...mac.combined, next[0]] })}><Symbol d={S.plus} size={13} />Add Reading</button>}
    </Card>
    <Card title="Modules in the dropdown"><div className="m-modules">{(['cpu', 'memory', 'network', 'battery'] as Id[]).map((id) => <span key={id}><Tile tint={INFO[id].tint} icon={INFO[id].icon} />{INFO[id].name}<Switch small label={`${INFO[id].name} in the dropdown`} on={mac.options[`combined ${id}`] !== false} set={(on) => option(`combined ${id}`, on)} /></span>)}</div></Card>
  </>;
}

function General({ mac }: { mac: Mac }) {
  const order = useOrder(mac.order, (next) => set({ order: next }));
  return <>
    <Card>
      <Line name="Launch at login"><Switch small label="Launch at login" on={mac.options.login !== false} set={(on) => option('login', on)} /></Line>
      <Line name="Update frequency" detail="Every 5, 3 or 2 seconds, or every second."><Segments label="Update frequency" value={mac.seconds} set={(seconds) => set({ seconds })} options={[[5, 'Very Slow'], [3, 'Slow'], [2, 'Medium'], [1, 'Fast']]} /></Line>
      <Line name="Temperature unit"><Segments label="Temperature unit" value={mac.fahrenheit ? 1 : 0} set={(v) => set({ fahrenheit: v === 1 })} options={[[0, 'Celsius'], [1, 'Fahrenheit']]} /></Line>
      <Line name="Pause monitoring" detail="Items keep their last values, dimmed."><button type="button" className="m-button" onClick={() => set({ paused: !mac.paused })}>{mac.paused ? 'Resume' : 'Pause'}</button></Line>
    </Card>
    <Card title="Menu bar order" note="Drag an item to move it. Items of a module that is off are dimmed and keep their place."><div className="m-chips">{mac.order.map((id, i) => <span key={id} className={mac.on[id] ? '' : 'm-dim'} title={INFO[id].name} {...order(i)}><Reading id={id} mac={mac} /></span>)}</div></Card>
    <Card title="History"><Line name="Keep history" detail="Stored only on this Mac, for up to 30 days."><Switch small label="Keep history" on={mac.options.history !== false} set={(on) => option('history', on)} /></Line></Card>
  </>;
}

const Picture = ({ kind }: { kind: number }) => <svg width="96" height="34" viewBox="0 0 96 34" fill="currentColor" aria-hidden="true" className="m-picture">
  {kind === 0 && [2, 34, 66].map((x) => <g key={x}><rect x={x} y="2" width="28" height="20" rx="4" /><rect x={x} y="26" width="18" height="2.6" rx="1" /></g>)}
  {kind === 1 && [3, 27, 51, 75].map((x) => <rect key={x} x={x} y="3" width="18" height="18" rx="4" />)}{kind === 1 && <rect x="27" y="25" width="18" height="2.6" rx="1" />}
  {kind === 2 && [2, 14, 26].map((y) => <g key={y}><rect x="12" y={y} width="7" height="7" rx="1.5" /><rect x="25" y={y + 2} width="58" height="3" rx="1" /></g>)}
</svg>;
const Switcher = ({ mac }: { mac: Mac }) => <>
  {mac.tab === 1 && <Card title="Layout"><div className="m-looks m-three" role="radiogroup" aria-label="Layout">{['Pictures of Windows', 'App Icons and Pictures', 'App Icons and Titles'].map((n, i) => <button key={n} type="button" role="radio" aria-checked={mac.layout === i} onClick={() => set({ layout: i })}><span><Picture kind={i} /></span>{n}</button>)}</div></Card>}
  <Rows groups={SWITCHER[mac.tab][1]} at={`switcher ${mac.tab}`} mac={mac} />
</>;

const About = ({ mac, version, links }: { mac: Mac; version: string; links: Links }) => <><div className="m-about"><img src={icon} width="104" height="104" alt="" /><b>Gauge</b><span>Version {version}</span></div>
  <Card title="Updates"><Line name="Check for updates automatically"><Switch small label="Check for updates automatically" on={mac.options.check !== false} set={(on) => option('check', on)} /></Line><Line name="Install updates automatically"><Switch small label="Install updates automatically" on={mac.options.install === true} set={(on) => option('install', on)} /></Line></Card>
  <Card><Line name="What's new"><a className="m-button" href={links.changelog}>Open</a></Line><Line name="Source code"><a className="m-button" href={links.source}>Open GitHub</a></Line><Line name="Licence"><em>MIT</em></Line></Card></>;

type Links = { changelog: string; source: string };
export default function Settings({ mac, version, links, drag, lights }: { mac: Mac; version: string; links: Links; drag: object; lights: ReactNode }) {
  const row = (page: Page, name: string, tint: string, icon: { w: number; d: string }, id?: Id, end?: ReactNode) => (
    <li key={page} className={mac.page === page ? 'm-selected' : ''}><button type="button" aria-current={mac.page === page ? 'page' : undefined} onClick={() => go(page)}><Tile tint={tint} icon={icon} />{name}</button>{id && <Switch small label={`${name} on or off`} on={mac.on[id]} set={(on) => turn(id, on)} />}{end}</li>
  );
  const id = IDS.find((i) => i === mac.page);
  const tabs = id === 'combined' ? [] : id ? ['Menu Bar', ...(id === 'keepAwake' ? [] : ['Dropdown']), ...(ALERTS[id] ? ['Alerts'] : []), ...(OPTIONS[id] ? ['Options'] : [])] : mac.page === 'switcher' ? SWITCHER.map(([n]) => n) : [];
  const tab = tabs[mac.tab];
  return (
    <div className="m-settings">
      <aside><div className="m-lights-row" {...drag}>{lights}</div>
        <ul>{row('general', 'General', TINT.gray, sign('general'))}<h4>Modules</h4>{IDS.map((i) => row(i, INFO[i].name, INFO[i].tint, INFO[i].icon, i))}<h4>Tools</h4>{row('switcher', 'App Switcher', TINT.purple, sign('switcher'), undefined, <Switch small label="App Switcher on or off" on={mac.switcher} set={(switcher) => set({ switcher })} />)}<h4>Gauge</h4>{row('about', 'About', TINT.gray, sign('about'))}</ul>
      </aside>
      <div className="m-page"><header {...drag}><b>{id ? INFO[id].name : { general: 'General', switcher: 'App Switcher', about: 'About' }[mac.page as 'general']}</b>
        {tabs.length > 0 && <div className="m-tabs" role="tablist">{tabs.map((t, i) => <button key={t} type="button" role="tab" aria-selected={mac.tab === i} onClick={() => set({ tab: i })}>{t}</button>)}<i style={{ '--at': mac.tab, '--tabs': tabs.length } as CSSProperties} /></div>}</header>
        <div className="m-scroll" key={`${mac.page}${mac.tab}`}>{id === 'combined' ? <Combined mac={mac} /> : tab === 'Menu Bar' ? <MenuBarTab id={id!} mac={mac} /> : tab === 'Dropdown' ? <DropdownTab id={id!} mac={mac} /> : id && tab === 'Alerts' ? <Alerts id={id} mac={mac} /> : id ? <Options id={id} mac={mac} /> : mac.page === 'general' ? <General mac={mac} /> : mac.page === 'switcher' ? <Switcher mac={mac} /> : <About mac={mac} version={version} links={links} />}</div>
      </div>
    </div>
  );
}
