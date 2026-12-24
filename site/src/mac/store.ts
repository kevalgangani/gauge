// The state of the Mac on the page: what Gauge shows, how, and which windows are open. The menu bar, the windows
// and the Dock are drawn from it, so a switch in Settings changes the menu bar as it does on a real Mac.
import { useSyncExternalStore } from 'react';

export type Id = 'cpu' | 'gpu' | 'memory' | 'disk' | 'sensors' | 'network' | 'battery' | 'bluetooth' | 'clock' | 'sound' | 'keepAwake' | 'combined';
export type Look = 'value' | 'label' | 'graph' | 'ring' | 'bar' | 'histogram';
export type Item = { look: Look; color: string | null; small: boolean; weight: 400 | 500 | 600; limit: number | null; notify: boolean };
export type Readings = { cpu: number; gpu: number; memory: number; sensors: number; down: number; up: number; battery: number; read: number; write: number };
export type Page = Id | 'general' | 'switcher' | 'about';
export type Mac = {
  on: Record<Id, boolean>; items: Record<Id, Item>; order: Id[]; hidden: Partial<Record<Id, string[]>>;
  past: Readings[]; seconds: number; fahrenheit: boolean; paused: boolean;
  open: Id | null; page: Page; tab: number;
  windows: Record<'settings' | 'install', { open: boolean; min: boolean; x: number; y: number; z: number }>;
  volumes: number[]; volume: number; output: number; mic: number; muted: boolean; awake: number | null; display: boolean; microphone: number;
  extra: Partial<Record<Id, boolean>>; parts: Partial<Record<Id, string[]>>; colors: Record<string, string>; rows: number; keys: Partial<Record<Id, string>>; switcher: boolean; section: Id | null; options: Record<string, string | number | boolean>; combined: Id[]; layout: number;
};

const item = (limit: number | null = null): Item => ({ look: 'value', color: null, small: false, weight: 400, limit, notify: false });
const NOW: Readings = { cpu: 24, gpu: 17, memory: 79, sensors: 62, down: 8.4, up: 1.2, battery: 80, read: 1.8, write: 0.34 };
/** What the graphs begin with: the same on every visit, so the page can be drawn in advance. */
const PAST: Readings[] = Array.from({ length: 39 }, (_, i) => {
  const hill = (at: number, wide: number) => Math.exp(-(((i - at) / wide) ** 2));
  const w = hill(11, 3) + hill(23, 2.6) + 0.07 * Math.sin(i * 1.05);
  return { cpu: 21 + w * 30, gpu: 14 + w * 20, memory: 79 - w * 2.4, sensors: 61 + w * 6, down: 7.6 + w * 7, up: 1.1 + w * 0.6, battery: 66 + i * 0.36, read: 1.6 + w * 16, write: 0.4 + w * 4.6 };
}).concat(NOW);

let state: Mac = {
  on: { cpu: true, gpu: false, memory: true, disk: false, sensors: true, network: true, battery: true, bluetooth: false, clock: false, sound: false, keepAwake: false, combined: false },
  items: { cpu: item(90), gpu: item(90), memory: item(90), disk: item(90), sensors: item(90), network: item(), battery: item(), bluetooth: item(), clock: item(), sound: item(), keepAwake: item(), combined: item() },
  order: ['combined', 'keepAwake', 'sound', 'bluetooth', 'disk', 'gpu', 'cpu', 'memory', 'sensors', 'network', 'battery', 'clock'],
  hidden: {}, past: PAST, seconds: 2, fahrenheit: false, paused: false, open: null, page: 'cpu', tab: 0,
  windows: { settings: { open: true, min: false, x: 0, y: 0, z: 1 }, install: { open: false, min: false, x: 120, y: 60, z: 0 } },
  volumes: [35, 100, 150], volume: 45, output: 0, mic: 70, muted: false, awake: null, display: false, microphone: 0,
  extra: {}, parts: {}, colors: {}, rows: 5, keys: {}, switcher: true, section: 'cpu', options: {}, combined: ['cpu', 'memory'], layout: 0,
};
const first = state;
const listeners = new Set<() => void>();

export function set(change: Partial<Mac> | ((mac: Mac) => Partial<Mac>)) {
  state = { ...state, ...(typeof change === 'function' ? change(state) : change) };
  listeners.forEach((listener) => listener());
}
export const get = () => state;
export function useMac(): Mac {
  return useSyncExternalStore((listener) => { listeners.add(listener); return () => listeners.delete(listener); }, () => state, () => first);
}

export const setItem = (id: Id, change: Partial<Item>) => set((m) => ({ items: { ...m.items, [id]: { ...m.items[id], ...change } } }));
export const option = (key: string, value: string | number | boolean) => set((m) => ({ options: { ...m.options, [key]: value } }));
export const turn = (id: Id, on: boolean) => set((m) => ({ on: { ...m.on, [id]: on }, open: !on && m.open === id ? null : m.open }));
export const go = (page: Page) => set((m) => ({ page, tab: m.page === page ? m.tab : 0 }));
type Name = keyof Mac['windows'];
export const move = (name: Name, change: Partial<Mac['windows'][Name]>) => set((m) => ({ windows: { ...m.windows, [name]: { ...m.windows[name], ...change } } }));
export const front = (name: Name) => { const top = Math.max(...Object.values(state.windows).map((w) => w.z)); if (state.windows[name].z < top || !state.windows[name].open) move(name, { z: top + 1 }); };
export const show = (name: Name) => { move(name, { open: true, min: false }); front(name); };

/** New readings, a little way from the last ones. Only one clock runs, whoever starts it. */
let timer = 0;
export function run() {
  if (timer) return;
  const wander = (value: number, by: number, low: number, high: number) => Math.min(high, Math.max(low, value + (Math.random() - 0.5) * by));
  const tick = () => {
    timer = window.setTimeout(tick, state.seconds * 1000);
    if (document.hidden || state.paused) return;
    const r = state.past[state.past.length - 1];
    set({ past: [...state.past.slice(1), { cpu: wander(r.cpu, 13, 9, 62), gpu: wander(r.gpu, 10, 4, 48), memory: wander(r.memory, 1.6, 75, 84), sensors: wander(r.sensors, 3.4, 53, 72), down: wander(r.down, 5, 0.4, 19), up: wander(r.up, 0.8, 0.1, 3), battery: Math.min(100, r.battery + 0.02), read: wander(r.read, 7, 0.1, 21), write: wander(r.write, 2, 0.1, 6) }] });
  };
  timer = window.setTimeout(tick, state.seconds * 1000);
}

export const degrees = (celsius: number, mac: Mac) => (mac.fahrenheit ? `${Math.round(celsius * 1.8 + 32)}°F` : `${Math.round(celsius)}°C`);

/** A pressed shortcut as macOS writes it, such as ⌃⌥C, or null while only modifiers are held. */
export function shortcut(e: { ctrlKey: boolean; altKey: boolean; shiftKey: boolean; metaKey: boolean; code: string }) {
  const key = /^(?:Key|Digit)(.)$/.exec(e.code)?.[1] ?? /^F\d+$/.exec(e.code)?.[0];
  return key && (e.ctrlKey || e.altKey || e.metaKey) ? `${e.ctrlKey ? '⌃' : ''}${e.altKey ? '⌥' : ''}${e.shiftKey ? '⇧' : ''}${e.metaKey ? '⌘' : ''}${key}` : null;
}
