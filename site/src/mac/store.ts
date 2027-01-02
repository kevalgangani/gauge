// The state of the Mac on the page: what Gauge shows, how, and which windows are open. The menu bar, the windows
// and the Dock are drawn from it, so a switch in Settings changes the menu bar as it does on a real Mac.
import { type ReactNode, useSyncExternalStore } from 'react';

export type Id =
  | 'cpu'
  | 'gpu'
  | 'memory'
  | 'disk'
  | 'sensors'
  | 'network'
  | 'battery'
  | 'bluetooth'
  | 'clock'
  | 'sound'
  | 'keepAwake'
  | 'combined';
export type Look =
  | 'value'
  | 'label'
  | 'graph'
  | 'ring'
  | 'bar'
  | 'histogram'
  | 'text'
  | 'stack'
  | 'dots'
  | 'two'
  | 'speed'
  | 'symbol';
/** An item in the menu bar, or a reading in Combined's one: what it shows, in which style, and its options. */
export type Shown = {
  key: number;
  item: string;
  look: Look;
  color: string | null;
  small: boolean;
  weight: 400 | 500 | 600 | null;
  width: 0 | 1 | 2;
  value: boolean;
};
export type Entry = Shown | { key: number; gap: 0 | 1 | 2 } | { key: number; combined: true };
export type Limit = { on: boolean; limit: number; notify: boolean };
export type City = { name: string; place: string; zone: string };
export type Readings = {
  cpu: number;
  gpu: number;
  memory: number;
  sensors: number;
  down: number;
  up: number;
  battery: number;
  read: number;
  write: number;
  load: number;
};
export type Page = Id | 'general' | 'switcher' | 'copyText' | 'clipboard' | 'about';
/** What Clipboard has saved, in items and MB, and what it is told to leave out. */
export type Amount = { items: number; size: number };
export type Collection = Amount & { name: string; color: string };
export type Clips = { loose: Amount; collections: Collection[]; apps: string[]; words: string[] };
type Name = 'settings' | 'install' | 'welcome' | 'history' | 'trash';
export type Mac = {
  on: Record<Id, boolean>;
  entries: Entry[];
  readings: Shown[];
  chosen: Partial<Record<Id, number>>;
  limits: Record<string, Limit>;
  hidden: Partial<Record<Id, string[]>>;
  parts: Partial<Record<Id, string[]>>;
  colors: Record<string, string>;
  apps: Partial<Record<Id, string[]>>;
  past: Readings[];
  now: number;
  seconds: number;
  fahrenheit: boolean;
  paused: boolean;
  quit: boolean;
  open: Id | null;
  at: number | null;
  page: Page;
  tab: number;
  keys: Record<string, string | undefined>;
  options: Record<string, string | number | boolean>;
  windows: Record<Name, { open: boolean; min: boolean; x: number; y: number; z: number }>;
  history: Id;
  sheet: ReactNode;
  panel: { color: string; pick: (color: string) => void } | null;
  volumes: Record<string, number>;
  volume: number;
  output: number;
  microphone: number;
  mic: number;
  muted: boolean;
  awake: number | null;
  display: boolean;
  section: Id | null;
  blocks: Id[];
  cities: City[];
  switcher: boolean;
  copyText: boolean;
  clipboard: boolean;
  clips: Clips;
  layout: number;
  gone: string[];
};

/** What the graphs begin with: two busy moments, by the formulas of the app's own pictures. The same on every visit. */
const COUNT = 150,
  SHARES = [2.4, 1.9, 1.5, 1.2, 1.6, 1.3, 1, 0.8, 0.7, 0.5, 0.4, 0.3, 0.2, 0.2];
const hill = (x: number, middle: number, wide: number) => Math.exp(-(((x - middle) / wide) ** 2));
const PAST: Readings[] = Array.from({ length: COUNT }, (_, i) => {
  const age = (COUNT - 1 - i) / (COUNT - 1);
  const busy =
      age === 0
        ? 0
        : Math.max(
            -0.02,
            0.42 * hill(age, 0.72, 0.08) + 0.5 * hill(age, 0.4, 0.06) + 0.02 * Math.sin(age * 61),
          ),
    more = Math.max(busy, 0);
  const cpu =
    SHARES.reduce(
      (sum, own) =>
        sum + Math.min((0.16 + busy) * own, 0.65) + Math.min((0.08 + busy / 4) * own, 0.3),
      0,
    ) / 14;
  return {
    cpu: cpu * 100,
    gpu: 17 + busy * 50,
    memory: 79 - (busy / 9) * 100,
    sensors: 62 + busy * 20,
    down: 8.4 * (1 + more * 2),
    up: 1.2 * (1 + more),
    battery: 66 + (1 - age) * 14,
    read: 1.8 * (1 + more * 20),
    write: 0.344 * (1 + more * 30),
    load: 2.07 + (age ? 3.4 * hill(age, 0.68, 0.09) + 5 * hill(age, 0.36, 0.09) : 0),
  };
});

let last = 100;
export const fresh = (item: string, look: Look): Shown => ({
  key: ++last,
  item,
  look,
  color: null,
  small: false,
  weight: null,
  width: 1,
  value: false,
});
const place = (x = 0, y = 0, open = false) => ({ open, min: false, x, y, z: open ? 1 : 0 });

let state: Mac = {
  on: {
    cpu: true,
    gpu: false,
    memory: true,
    disk: false,
    sensors: true,
    network: true,
    battery: true,
    bluetooth: false,
    clock: false,
    sound: false,
    keepAwake: false,
    combined: false,
  },
  entries: [
    fresh('cpu', 'value'),
    fresh('memory', 'value'),
    fresh('temperature', 'value'),
    fresh('network', 'speed'),
    fresh('battery', 'value'),
    fresh('clock', 'text'),
  ],
  readings: [],
  chosen: {},
  limits: {
    cpu: { on: false, limit: 90, notify: false },
    'cpu.load': { on: false, limit: 21, notify: false },
    'cpu.gpu': { on: false, limit: 90, notify: false },
    memory: { on: true, limit: 95, notify: false },
    disk: { on: false, limit: 90, notify: false },
    temperature: { on: true, limit: 95, notify: false },
    fans: { on: false, limit: 90, notify: false },
    battery: { on: true, limit: 20, notify: false },
    bluetooth: { on: true, limit: 20, notify: false },
  },
  hidden: { gpu: ['Details'], disk: ['Not mounted'] },
  parts: {},
  colors: {},
  apps: { cpu: ['activity'], gpu: ['activity'], memory: ['activity'], disk: ['disk'] },
  past: PAST,
  now: new Date(2026, 11, 23, 9, 41, 24).getTime(),
  seconds: 2,
  fahrenheit: false,
  paused: false,
  quit: false,
  open: null,
  at: null,
  page: 'cpu',
  tab: 0,
  keys: { 'clipboard.show': '⇧⌘V', 'clipboard.next': '⌃⌥⌘V' },
  options: {},
  windows: {
    settings: place(0, 0, true),
    install: place(120, 60),
    welcome: place(40, 10),
    history: place(60, 40),
    trash: place(-60, 80),
  },
  history: 'cpu',
  sheet: null,
  panel: null,
  volumes: { Music: 35, Safari: 100, Podcasts: 150 },
  volume: 45,
  output: 0,
  microphone: 0,
  mic: 70,
  muted: false,
  awake: null,
  display: false,
  section: 'cpu',
  blocks: ['cpu', 'memory', 'network', 'battery'],
  cities: [
    { name: 'New York', place: 'United States', zone: 'America/New_York' },
    { name: 'London', place: 'United Kingdom', zone: 'Europe/London' },
    { name: 'Tokyo', place: 'Japan', zone: 'Asia/Tokyo' },
  ],
  switcher: true,
  copyText: false,
  clipboard: false,
  clips: {
    loose: { items: 36, size: 22.7 },
    collections: [
      { name: 'Work', color: 'Blue', items: 2, size: 1.3 },
      { name: 'Recipes', color: 'Orange', items: 0, size: 0 },
    ],
    apps: ['1Password', 'Keychain Access', 'Passwords'],
    words: [],
  },
  layout: 0,
  gone: [],
};
const first = state;
const listeners = new Set<() => void>();

export function set(change: Partial<Mac> | ((mac: Mac) => Partial<Mac>)) {
  state = { ...state, ...(typeof change === 'function' ? change(state) : change) };
  for (const listener of listeners) listener();
}
export const get = () => state;
export function useMac(): Mac {
  return useSyncExternalStore(
    (listener) => {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
    () => state,
    () => first,
  );
}

export const option = (key: string, value: string | number | boolean) =>
  set((m) => ({ options: { ...m.options, [key]: value } }));
/** Changes an item, in the menu bar or among Combined's readings. */
export const change = (key: number, by: Partial<Shown>) =>
  set((m) => ({
    entries: m.entries.map((e) => (e.key === key ? ({ ...e, ...by } as Entry) : e)),
    readings: m.readings.map((r) => (r.key === key ? { ...r, ...by } : r)),
  }));
export const remove = (key: number) =>
  set((m) => ({
    entries: m.entries.filter((e) => e.key !== key),
    readings: m.readings.filter((r) => r.key !== key),
    open: m.at === key ? null : m.open,
  }));
export const go = (page: Page) => set((m) => ({ page, tab: m.page === page ? m.tab : 0 }));
export const move = (name: Name, change: Partial<Mac['windows'][Name]>) =>
  set((m) => ({ windows: { ...m.windows, [name]: { ...m.windows[name], ...change } } }));
export const front = (name: Name) => {
  const top = Math.max(...Object.values(state.windows).map((w) => w.z));
  if (state.windows[name].z < top || !state.windows[name].open) move(name, { z: top + 1 });
};
export const show = (name: Name) => {
  move(name, { open: true, min: false });
  front(name);
};

/** New readings, a little way from the last ones. Only one clock runs, whoever starts it. */
let timer = 0;
export function run() {
  if (timer) return;
  const wander = (value: number, by: number, low: number, high: number) =>
    Math.min(high, Math.max(low, value + (Math.random() - 0.5) * by));
  const tick = () => {
    timer = window.setTimeout(tick, state.seconds * 1000);
    if (document.hidden || state.paused || state.quit) return;
    const r = state.past[state.past.length - 1];
    set({
      past: [
        ...state.past.slice(1),
        {
          cpu: wander(r.cpu, 7, 9, 62),
          gpu: wander(r.gpu, 6, 4, 48),
          memory: wander(r.memory, 1.6, 75, 84),
          sensors: wander(r.sensors, 3.4, 53, 72),
          down: wander(r.down, 2.4, 0.4, 16),
          up: wander(r.up, 0.8, 0.1, 3),
          battery: Math.min(100, r.battery + 0.02),
          read: wander(r.read, 3, 0.1, 19),
          write: wander(r.write, 2, 0.1, 6),
          load: r.load + (r.cpu / 11.6 - r.load) / 6,
        },
      ],
    });
  };
  timer = window.setTimeout(tick, state.seconds * 1000);
  const second = () => {
    window.setTimeout(second, 1000);
    if (!document.hidden) set({ now: Date.now() });
  };
  window.setTimeout(second, 1000);
}

export const degrees = (celsius: number, mac: Mac) =>
  mac.fahrenheit ? `${Math.round(celsius * 1.8 + 32)}°F` : `${Math.round(celsius)}°C`;

/** A pressed shortcut as macOS writes it, such as ⌃⌥C, or null while only modifiers are held. */
export function shortcut(e: {
  ctrlKey: boolean;
  altKey: boolean;
  shiftKey: boolean;
  metaKey: boolean;
  code: string;
}) {
  const key = /^(?:Key|Digit)(.)$/.exec(e.code)?.[1] ?? /^F\d+$/.exec(e.code)?.[0];
  return key && (e.ctrlKey || e.altKey || e.metaKey)
    ? `${e.ctrlKey ? '⌃' : ''}${e.altKey ? '⌥' : ''}${e.shiftKey ? '⇧' : ''}${e.metaKey ? '⌘' : ''}${key}`
    : null;
}
