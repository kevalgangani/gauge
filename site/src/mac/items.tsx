// The menu bar items Gauge offers, module by module, each with its styles, and how one is drawn. From the app's own list.

import type { CSSProperties, ReactNode } from 'react';
import { INFO } from './info';
import {
  change,
  degrees,
  type Entry,
  fresh,
  type Id,
  type Look,
  type Mac,
  type Readings,
  type Shown,
  set,
} from './store';
import { Arrow, Icon, Mouse, Pods } from './symbols';

type Style = [item: string, look: Look, name: string];
export type Item = {
  id: string;
  module: Id;
  title: string;
  label: string;
  icon: string;
  styles: Style[];
  room: string;
  read: (
    m: Mac,
    r: Readings,
  ) => { text: string; part: number; past: number[]; lines?: [string, string] };
};

const NAMES: Partial<Record<Look, string>> = {
  value: 'Symbol & Value',
  label: 'Label & Value',
  graph: 'Graph',
  ring: 'Ring',
  bar: 'Bar',
  histogram: 'Histogram',
  text: 'Text',
  stack: 'Stack',
  speed: 'Speed',
};
const of = (item: string, looks: Look[]): Style[] => looks.map((l) => [item, l, NAMES[l]!]);
const ALL: Look[] = ['value', 'label', 'graph', 'ring', 'bar', 'histogram'];
const memory: Style[] = [
  ...of('memory', ALL),
  ['memory.pages', 'dots', 'Activity Dots'],
  ['memory.usedFree', 'stack', 'Stack'],
  ['memory.usedFree', 'two', 'Two Bars'],
];
const activity: Style[] = [
  ['disk.activity', 'speed', 'Speed'],
  ['disk.activityDots', 'dots', 'Activity Dots'],
];
const item = (
  id: string,
  module: Id,
  title: string,
  label: string,
  icon: string,
  styles: Style[],
  room: string,
  read: Item['read'],
): Item => ({ id, module, title, label, icon, styles, room, read });
const percent =
  (key: 'cpu' | 'gpu' | 'memory' | 'battery'): Item['read'] =>
  (m, r) => ({
    text: `${Math.floor(r[key] + (key === 'battery' ? 0 : 0.5))}%`,
    part: r[key],
    past: m.past.map((p) => p[key]),
  });
const flat =
  (text: string, part: number): Item['read'] =>
  () => ({ text, part, past: Array(30).fill(part) });
const mb = (n: number) => `${n.toFixed(1)} MB/s`;
const rpm = (c: number) => 1994 + Math.max(0, c - 62) * 95;

const LIST: Item[] = [
  item('cpu', 'cpu', 'CPU', 'CPU', 'cpu', of('cpu', ALL), '100%', percent('cpu')),
  item(
    'cpu.load',
    'cpu',
    'Load Average',
    'Load',
    'load',
    of('cpu.load', ['value', 'label', 'graph', 'histogram']),
    '10.00',
    (m, r) => ({
      text: r.load.toFixed(2),
      part: (r.load / 14) * 100,
      past: m.past.map((p) => (p.load / 14) * 100),
    }),
  ),
  item(
    'cpu.gpu',
    'gpu',
    'GPU',
    'GPU',
    'gpu',
    of('cpu.gpu', ['value', 'label', 'graph', 'histogram', 'ring', 'bar']),
    '100%',
    percent('gpu'),
  ),
  item('memory', 'memory', 'Memory', 'Memory', 'memory', memory, '100%', percent('memory')),
  item(
    'memory.pages',
    'memory',
    'Page Activity',
    'Pages',
    'pages',
    memory,
    '',
    flat('Not paging', 0),
  ),
  item(
    'memory.usedFree',
    'memory',
    'Used and Free',
    'Memory',
    'memory',
    memory,
    '00.0 GB',
    (m, r) => ({
      text: `${(r.memory * 0.36).toFixed(1)} GB`,
      part: r.memory,
      past: m.past.map((p) => p.memory),
      lines: [`${(r.memory * 0.36).toFixed(1)} GB`, `${(36 - r.memory * 0.36).toFixed(1)} GB`],
    }),
  ),
  item('disk', 'disk', 'Disk', 'Disk', 'disk', of('disk', ALL), '100%', (m) =>
    (m.options['disk shows'] === 1 ? flat('382 GB', 38) : flat('62%', 62))(m, m.past[0]),
  ),
  item('disk.activity', 'disk', 'Read and Write', 'Disk', 'activity', activity, '', (_, r) => ({
    text: mb(r.read),
    part: r.read * 5,
    past: [],
    lines: [mb(r.read), mb(r.write)],
  })),
  item('disk.activityDots', 'disk', 'Disk Activity', 'Disk', 'activity', activity, '', (_, r) => ({
    text: 'Reading and writing',
    part: 100,
    past: [],
    lines: [r.read > 0.5 ? 'on' : '', r.write > 0.5 ? 'on' : ''],
  })),
  item(
    'temperature',
    'sensors',
    'Temperature',
    'Temp',
    'sensors',
    of('temperature', ALL),
    '100°C',
    (m, r) => ({
      text: degrees(r.sensors, m),
      part: r.sensors,
      past: m.past.map((p) => p.sensors),
    }),
  ),
  item('fans', 'sensors', 'Fans', 'Fans', 'fans', of('fans', ALL), '0,000 rpm', (m, r) => ({
    text: `${Math.round(rpm(r.sensors)).toLocaleString('en')} rpm`,
    part: rpm(r.sensors) / 57.8,
    past: m.past.map((p) => rpm(p.sensors) / 57.8),
  })),
  item(
    'network',
    'network',
    'Network',
    'Network',
    'network',
    of('network', ['speed', 'graph', 'ring', 'bar', 'histogram']),
    '',
    (m, r) => ({
      text: mb(r.down),
      part: r.down * 5,
      past: m.past.map((p) => p.down * 5),
      lines: [mb(r.down), mb(r.up)],
    }),
  ),
  item(
    'network.vpn',
    'network',
    'VPN',
    'VPN',
    'vpnOff',
    [['network.vpn', 'symbol', 'Symbol']],
    '',
    flat('VPN not connected', 0),
  ),
  item(
    'network.country',
    'network',
    'Country',
    'Country',
    'country',
    [['network.country', 'symbol', 'Flag']],
    '',
    flat('—', 0),
  ),
  item(
    'battery',
    'battery',
    'Battery',
    'Battery',
    'charging',
    of('battery', ALL),
    '100%',
    (m, r) =>
      m.options['battery shows'] === 1
        ? { ...percent('battery')(m, r), text: '0:38' }
        : percent('battery')(m, r),
  ),
  item(
    'airpods',
    'bluetooth',
    'AirPods Pro',
    'AirPods',
    'airpods',
    of('airpods', ['value']),
    '100%',
    flat('67%', 67),
  ),
  item(
    'mouse',
    'bluetooth',
    'Magic Mouse',
    'Mouse',
    'mouse',
    of('mouse', ['value']),
    '100%',
    flat('50%', 50),
  ),
  item(
    'sound.volume',
    'sound',
    'Volume',
    'Volume',
    'sound',
    of('sound.volume', ['value', 'label', 'bar', 'ring']),
    '100%',
    (m) => flat(`${m.volume}%`, m.volume)(m, m.past[0]),
  ),
  item(
    'sound.mic',
    'sound',
    'Microphone',
    'Mic',
    'mic',
    [['sound.mic', 'symbol', 'Symbol']],
    '',
    (m) => flat(m.muted ? 'Muted' : 'On', 0)(m, m.past[0]),
  ),
  item(
    'keepAwake',
    'keepAwake',
    'Keep Awake',
    'Awake',
    'keepAwake',
    of('keepAwake', ['value']),
    '',
    (m) =>
      flat(m.awake === null ? 'Off' : ['30 min', '1 hr', '2 hr', '5 hr', 'On'][m.awake], 0)(
        m,
        m.past[0],
      ),
  ),
  item(
    'clock',
    'clock',
    'Local time',
    'Time',
    'clock',
    of('clock', ['text', 'stack', 'value']),
    '',
    (m) => {
      const o = m.options,
        d = new Date(m.now);
      const day: Intl.DateTimeFormatOptions =
        o['clock format'] === 1
          ? { weekday: 'short' }
          : o['clock format'] === 2
            ? { weekday: 'short', month: 'short', day: 'numeric' }
            : {};
      const text = `${o['clock format'] ? `${d.toLocaleDateString('en-US', day).replace(',', '')} ` : ''}${d.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', second: o['clock seconds'] ? '2-digit' : undefined })}`;
      return { text, part: 0, past: [], lines: ['Local', text] };
    },
  ),
];
const city = (id: string, m: Mac): Item | undefined => {
  const c = m.cities.find((x) => `city.${x.name}` === id);
  if (!c) return;
  const text = timeIn(c.zone, m.now);
  return item(id, 'clock', c.name, c.name, 'clock', of(id, ['stack', 'text', 'value']), '', () => ({
    text,
    part: 0,
    past: [],
    lines: [c.name, text],
  }));
};
export const timeIn = (zone: string, now: number) =>
  new Date(now).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit', timeZone: zone });
export const find = (id: string, m: Mac) => LIST.find((i) => i.id === id) ?? city(id, m);
export const itemsOf = (module: Id, m: Mac): Item[] => [
  ...LIST.filter((i) => i.module === module),
  ...(module === 'clock' ? m.cities.map((c) => city(`city.${c.name}`, m)!) : []),
];
export const styleName = (s: Shown, m: Mac) =>
  find(s.item, m)?.styles.find(([i, l]) => i === s.item && l === s.look)?.[2] ??
  NAMES[s.look] ??
  '';
export const moduleOf = (e: Entry, m: Mac): Id | null =>
  'item' in e ? (find(e.item, m)?.module ?? null) : 'combined' in e ? 'combined' : null;
export const isShown = (e: Entry): e is Shown => 'item' in e;

/** The next style in which `item` isn't there yet, as "Add Item" picks it. */
export function nextStyle(it: Item, among: Shown[]): Style | undefined {
  const taken = (s: Style) => among.some((a) => a.item === s[0] && a.look === s[1]);
  return it.styles.find((s) => s[0] === it.id && !taken(s)) ?? it.styles.find((s) => !taken(s));
}
export function add(it: Item, toReadings = false) {
  set((m) => {
    const style = nextStyle(it, toReadings ? m.readings : m.entries.filter(isShown));
    if (!style) return {};
    const made = fresh(style[0], style[1]);
    if (toReadings) return { readings: [...m.readings, made] };
    // Beside the module's other items, and at the left if it has none yet.
    const after = m.entries.findLastIndex((e) => moduleOf(e, m) === it.module) + 1;
    return {
      entries: [...m.entries.slice(0, after), made, ...m.entries.slice(after)],
      chosen: { ...m.chosen, [it.module]: made.key },
    };
  });
}
/** Switches a module. One without items gets its first, and Combined three readings to start with. */
export function turn(id: Id, on: boolean) {
  set((m) => {
    const next: Partial<Mac> = {
      on: { ...m.on, [id]: on },
      open: !on && m.open === id ? null : m.open,
    };
    if (on && id === 'combined') {
      if (!m.entries.some((e) => 'combined' in e))
        next.entries = [...m.entries, { key: 1, combined: true }];
      if (!m.readings.length)
        next.readings = [
          fresh('cpu', 'value'),
          fresh('memory', 'value'),
          fresh('temperature', 'value'),
        ];
    } else if (on && !m.entries.some((e) => moduleOf(e, m) === id)) {
      const s = itemsOf(id, m)[0].styles[0];
      next.entries = [fresh(s[0], s[1]), ...m.entries];
    }
    return next;
  });
}
export const setStyle = (key: number, style: Style) =>
  change(key, { item: style[0], look: style[1] });

const Steady = ({ room, children }: { room: string; children: ReactNode }) => (
  <span className="m-steady">
    <span>{children}</span>
    {room && <i aria-hidden="true">{room}</i>}
  </span>
);
const Picture = ({ it, part, off }: { it: Item; part: number; off?: boolean }) =>
  it.icon === 'airpods' ? (
    <Pods />
  ) : it.icon === 'mouse' ? (
    <Mouse />
  ) : (
    <span className={off ? 'm-faded' : undefined}>
      <Icon
        name={it.icon}
        level={['sound', 'mic', 'keepAwake', 'clock'].includes(it.icon) ? undefined : part / 100}
      />
    </span>
  );

/** An item as it is in the menu bar. */
export function Reading({ shown, mac }: { shown: Shown; mac: Mac }) {
  const it = find(shown.item, mac);
  if (!it) return null;
  const { text, part, past, lines } = it.read(mac, mac.past[mac.past.length - 1]),
    { look } = shown;
  const limit = mac.limits[it.module === 'bluetooth' ? 'bluetooth' : it.id],
    below = it.module === 'battery' || it.module === 'bluetooth';
  const isRed =
    limit?.on &&
    (below ? part < limit.limit : (it.id === 'cpu.load' ? (part * 14) / 100 : part) > limit.limit);
  const style: CSSProperties = {
    color: isRed ? 'var(--m-red)' : (shown.color ?? undefined),
    fontSize: shown.small ? 11 : undefined,
    fontWeight: shown.weight ?? (look === 'label' || look === 'stack' ? 600 : undefined),
  };
  const wide = [24, 36, 54][shown.width],
    every = past.filter((_, i) => i % Math.max(1, Math.floor(past.length / 30)) === 0);
  const value = shown.value && <Steady room={it.room}>{text}</Steady>;
  const two = (a: ReactNode, b: ReactNode, c: ReactNode, d: ReactNode) => (
    <span className="m-pairs">
      <i>{a}</i>
      <span>{c}</span>
      <i>{b}</i>
      <span>{d}</span>
    </span>
  );
  return (
    <span className="m-reading" style={style}>
      {look === 'value' && (
        <>
          <Picture it={it} part={part} off={it.id === 'keepAwake' && mac.awake === null} />
          {(it.id !== 'keepAwake' || mac.awake !== null) && <Steady room={it.room}>{text}</Steady>}
        </>
      )}
      {look === 'symbol' && <Picture it={it} part={100} off={it.id === 'sound.mic' && mac.muted} />}
      {look === 'text' && text}
      {look === 'label' && (
        <span className="m-two m-label">
          <span>{it.label}</span>
          <Steady room={it.room}>{text}</Steady>
        </span>
      )}
      {look === 'stack' &&
        (it.module === 'clock' ? (
          <span className="m-two m-label">
            <span>{lines![0]}</span>
            <span>{lines![1]}</span>
          </span>
        ) : (
          two(<b className="m-full" />, <b />, lines![0], lines![1])
        ))}
      {look === 'speed' && two(<Arrow />, <Arrow up />, lines![0], lines![1])}
      {look === 'dots' && (
        <span className="m-activity">
          <i className={lines?.[0] ? 'm-lit' : ''} />
          <i className={lines?.[1] ? 'm-lit' : ''} />
        </span>
      )}
      {look === 'two' && [part, 100 - part].map((p, i) => <Bar key={i} part={p} />)}
      {look === 'bar' &&
        (it.id === 'network' ? (
          [part, 12].map((p, i) => <Bar key={i} part={p} />)
        ) : (
          <Bar part={part} />
        ))}
      {look === 'graph' && (
        <svg width={wide} height="15" viewBox={`0 0 ${wide} 15`} aria-hidden="true">
          <polyline
            points={every
              .map(
                (v, i) =>
                  `${(1 + (i * (wide - 2)) / (every.length - 1)).toFixed(1)},${(14 - v * (it.id === 'memory' || it.id === 'battery' ? 0.13 : 0.18)).toFixed(1)}`,
              )
              .join(' ')}
            fill="none"
            stroke="currentColor"
            strokeWidth="2"
            strokeLinejoin="round"
          />
        </svg>
      )}
      {look === 'ring' && (
        <svg width="15" height="15" viewBox="0 0 15 15" aria-hidden="true">
          <g fill="none" stroke="currentColor" strokeWidth="2.6" transform="rotate(-90 7.5 7.5)">
            <circle cx="7.5" cy="7.5" r="5.7" opacity=".25" />
            <circle cx="7.5" cy="7.5" r="5.7" pathLength="100" strokeDasharray={`${part} 100`} />
          </g>
        </svg>
      )}
      {look === 'histogram' && (
        <>
          <Picture it={it} part={part} />
          <svg width={wide} height="15" viewBox={`0 0 ${wide} 15`} aria-hidden="true">
            <rect
              x=".5"
              y=".5"
              width={wide - 1}
              height="14"
              rx="2.5"
              fill="none"
              stroke="currentColor"
              opacity=".55"
            />
            {past.slice(-Math.floor((wide - 4) / 2)).map((v, i) => (
              <rect
                key={i}
                x={2 + i * 2}
                width="1.5"
                y={13 - v * 0.11}
                height={v * 0.11}
                fill="currentColor"
              />
            ))}
          </svg>
        </>
      )}
      {value}
    </span>
  );
}
const Bar = ({ part }: { part: number }) => (
  <svg width="5" height="16" viewBox="0 0 5 16" aria-hidden="true">
    <rect width="5" height="16" rx="1.5" fill="currentColor" opacity=".25" />
    <rect y={16 - part * 0.16} width="5" height={part * 0.16} rx="1.5" fill="currentColor" />
  </svg>
);

/** An entry of the menu bar: an item, Combined with its readings, or a gap. */
export function EntryView({ entry, mac }: { entry: Entry; mac: Mac }) {
  if ('gap' in entry)
    return <span style={{ display: 'inline-block', width: [4, 12, 24][entry.gap] }} />;
  if ('combined' in entry) {
    const shown = mac.readings.filter((r) => mac.on[find(r.item, mac)?.module ?? 'cpu']);
    return (
      <span className="m-reading m-several">
        {shown.map((r) => (
          <Reading key={r.key} shown={r} mac={mac} />
        ))}
      </span>
    );
  }
  return <Reading shown={entry} mac={mac} />;
}
export const isVisible = (e: Entry, m: Mac) => {
  const module = moduleOf(e, m);
  return module === null ? true : m.on[module] && (module !== 'combined' || m.readings.length > 0);
};
export const titleOf = (e: Entry, m: Mac) =>
  'gap' in e ? 'Gap' : 'combined' in e ? 'Combined' : (find(e.item, m)?.title ?? '');
export const tintOf = (e: Entry, m: Mac) => INFO[moduleOf(e, m) ?? 'disk'].tint;
