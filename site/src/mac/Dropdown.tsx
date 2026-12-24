// Gauge's dropdowns, section by section as in the app: its spacings, text sizes, colours and words, with live readings.
import type { CSSProperties, ReactNode } from 'react';
import { COLORS, INFO, colorKey, parts } from './info';
import { Slider, Switch } from './parts';
import { degrees, go, set, show, turn, type Id, type Mac, type Readings } from './store';
import { Arrow, Bars, Bolt, Check, Cube, Display, Down, Eject, Gear, Globe, Grid, Icon, Laptop, Lock, Mic, Mouse, Pods, Rack, Right, Ring, Round, Speaker, Up, Wifi } from './symbols';

const C = { blue: 'var(--m-blue)', red: 'var(--m-red)', orange: 'var(--m-orange)', purple: 'var(--m-purple)', green: 'var(--m-green)', cyan: 'var(--m-cyan)' };
/** A chart colour: the one chosen in Settings, or its usual one. */
const k = (id: Id, name: string) => `var(${colorKey(id, name)}, ${COLORS[id]!.find(([n]) => n === name)![1]})`;
const asset = `${import.meta.env.BASE_URL.replace(/\/?$/, '/')}assets/apps/`;
const gb = (n: number) => `${n.toFixed(2)} GB`;
const speed = (n: number) => (n < 1 ? `${Math.round(n * 1000)} kB/s` : `${n.toFixed(1)} MB/s`);
const past = (m: Mac, key: keyof Readings, by = 1, plus = 0) => m.past.map((p) => p[key] * by + plus);

export const App = ({ name, size = 20 }: { name: string; size?: number }) => <span className="m-icon"><img src={`${asset}${name.toLowerCase()}.png`} width={size} height={size} alt="" /></span>;
const Title = ({ children, right }: { children: ReactNode; right?: ReactNode }) => <p className="m-head"><b>{children}</b>{right && <span>{right}</span>}</p>;
const Last = <>Last 10 min <Down /></>;
const Row = ({ name, value, soft, tall }: { name: ReactNode; value: ReactNode; soft?: boolean; tall?: number }) => <p className="m-row" style={tall ? { height: tall } : undefined}><span>{name}</span><span className={soft ? 'm-soft' : 'm-strong'}>{value}</span></p>;
const Legend = ({ of }: { of: [string | null, string, string][] }) => <p className="m-legend">{of.map(([c, name, value]) => <span key={name}>{c && <i className="m-dot" style={{ background: c }} />}<span className={c ? '' : 'm-soft'}>{name}</span><span className="m-soft">{value}</span></span>)}</p>;
const Bar = ({ part, c = C.blue }: { part: number; c?: string }) => <span className="m-bar"><i style={{ width: `${part}%`, background: c }} /></span>;
const Overview = ({ lead, facts }: { lead: ReactNode; facts: [ReactNode, string, string][] }) => (
  <div className="m-top"><div>{lead}</div><ul className="m-facts">{facts.map(([icon, value, name]) => <li key={name}><i>{icon}</i><span><b>{value}</b><small>{name}</small></span></li>)}</ul></div>
);

type Curve = { v: number[]; c: string; fill?: boolean };
/** A graph of 292 by 60 points. A mirrored one has its zero in the middle, any other two dashed lines above it. */
function Plot({ lines, top, mirrored }: { lines: Curve[]; top: number; mirrored?: boolean }) {
  const zero = mirrored ? 30 : 60;
  const curve = (v: number[]) => v.map((n, i) => `${i ? 'L' : 'M'}${((i / (v.length - 1)) * 292).toFixed(1)} ${(zero - Math.min(1, Math.max(-1, n / top)) * zero).toFixed(1)}`).join('');
  return (
    <svg className="m-plot" viewBox="0 0 292 60" width="292" height="60" aria-hidden="true">
      {lines.map((l, i) => { const d = curve(l.v); return <g key={i}>{l.fill !== false && <path d={`${d}L292 ${zero}L0 ${zero}Z`} fill={`color-mix(in srgb, ${l.c} 30%, var(--m-back))`} />}<path d={d} fill="none" stroke={l.c} strokeWidth="1.5" strokeLinejoin="round" /></g>; })}
      {!mirrored && [0.5, 30].map((y) => <line key={y} x2="292" y1={y} y2={y} stroke="var(--m-line)" strokeDasharray="2 3" />)}
      <line x2="292" y1={mirrored ? 30 : 59.5} y2={mirrored ? 30 : 59.5} stroke="var(--m-line)" />
    </svg>
  );
}

const Processes = ({ columns, rows, note }: { columns: string[]; rows: [string, ...string[]][]; note?: string }) => <>
  <div className={`m-processes ${columns.length > 1 ? 'm-both' : ''}`}><p><span>Process</span>{columns.map((c) => <span key={c}>{c}</span>)}</p>
    {rows.map(([name, ...values]) => <p key={name}><span>{name === 'Mail' ? <span className="m-icon"><i className="m-mail" /></span> : <App name={name} />}{name}{columns.length < 2 && <Down />}</span>{values.map((v) => <b key={v}>{v}</b>)}</p>)}</div>
  {note && <p className="m-note">{note}</p>}
</>;
const OTHERS = "Processes of other users and the system aren't shown.";
/** The apps of a dropdown's last section: its usual one, and those added in Settings. */
export const apps = (id: Id, m: Mac) => [id === 'disk' ? 'disk' : 'activity', 'safari', 'xcode', 'photos', 'music'].slice(0, 1 + ((m.options[`${id} apps`] as number) ?? 0));
const shortcuts = (id: Id, m: Mac) => <><Title>App shortcuts</Title><div className="m-shortcuts">{apps(id, m).map((a) => <App key={a} name={a} size={28} />)}</div></>;
const Related = ({ icon, name, value }: { icon: string; name: string; value: string }) => <p className="m-row m-related"><span><i><Icon name={icon} /></i>{name}<Right /></span><span className="m-strong">{value}</span></p>;

const cpuRing = (r: Readings, size?: number) => <Ring size={size} parts={[{ share: 0.286, c: C.cyan, fill: Math.min(1, r.cpu * 0.0175) }, { share: 0.714, c: C.blue, fill: Math.min(1, r.cpu * 0.007) }]}>{Math.round(r.cpu)}%</Ring>;
const memoryRing = (r: Readings, size?: number) => <Ring size={size} parts={[{ share: r.memory / 100 - 0.35, c: k('memory', 'App') }, { share: 0.11, c: k('memory', 'Wired') }, { share: 0.24, c: k('memory', 'Compressed') }]}>{Math.round(r.memory)}%</Ring>;
const simple = (part: number, c: string, text: ReactNode, size?: number) => <Ring size={size} parts={[{ share: part / 100, c }]} rest={c}>{text}</Ring>;
const Devices = ({ of, chosen, choose }: { of: [string, ReactNode][]; chosen: number; choose: (i: number) => void }) => <div className="m-devices">{of.map(([n, icon], i) => <button key={n} type="button" onClick={() => choose(i)}><span className={`m-round ${chosen === i ? 'm-chosen' : ''}`}>{icon}</span>{n}{chosen === i && <Check />}</button>)}</div>;

type Part = (m: Mac, r: Readings) => ReactNode;
const VIEWS: Record<Id, Record<string, Part>> = {
  cpu: {
    Overview: (_, r) => <Overview lead={cpuRing(r)} facts={[[<Icon name="load" />, r.load.toFixed(2), '1 min load'], [<Round kind="clock" />, '4 days, 18 hr', 'Uptime'], [<Icon name="cpu" />, '14 cores', 'Apple M4 Max']]} />,
    'Usage history': (m, r) => <><Title right={Last}>Usage history</Title><Plot top={100} lines={[{ v: past(m, 'cpu'), c: k('cpu', 'System') }, { v: past(m, 'cpu', 0.69), c: k('cpu', 'User') }]} /><Legend of={[[k('cpu', 'System'), 'System', `${Math.round(r.cpu / 3)}%`], [k('cpu', 'User'), 'User', `${Math.round((r.cpu * 2) / 3)}%`], [null, 'Idle', `${100 - Math.round(r.cpu)}%`]]} /></>,
    GPU: (_, r) => <Related icon="gpu" name="GPU" value={`${Math.round(r.gpu)}%`} />,
    Cores: (m, r) => <><Title>Cores</Title><div className={`m-cores ${m.options.cores ? 'm-grouped' : ''}`}>{[2.4, 1.9, 1.5, 1.2, 1.6, 1.3, 1, 0.8, 0.7, 0.5, 0.4, 0.3, 0.2, 0.2].map((own, i) => <span key={i} className={i === 4 ? 'm-apart' : ''}><i style={{ height: `${Math.min(100, r.cpu * own)}%`, background: i < 4 ? C.cyan : C.blue }} /></span>)}</div><Legend of={[[C.cyan, '4 Efficiency', `${Math.round(r.cpu * 1.75)}%`], [C.blue, '10 Performance', `${Math.round(r.cpu * 0.7)}%`]]} /></>,
    'Load average': (m, r) => <><Title right={Last}>Load average</Title><Plot top={14} lines={[{ v: past(m, 'load'), c: k('cpu', '1 min'), fill: false }, { v: m.past.map((_, i) => 2.56 + 1.9 * Math.exp(-(((1 - i / 149 - 0.36) / 0.14) ** 2))), c: k('cpu', '5 min'), fill: false }, { v: m.past.map((_, i) => 2.81 + 0.5 * Math.exp(-(((1 - i / 149 - 0.4) / 0.16) ** 2))), c: k('cpu', '15 min'), fill: false }]} /><Legend of={[[k('cpu', '1 min'), '1 min', r.load.toFixed(2)], [k('cpu', '5 min'), '5 min', '2.56'], [k('cpu', '15 min'), '15 min', '2.81']]} /></>,
    'Top processes': (m, r) => <><Title>Top processes</Title><Processes columns={['CPU']} rows={([['Xcode', `${(r.cpu * 5.917).toFixed(1)}%`], ['Safari', `${(r.cpu * 1.608).toFixed(1)}%`], ['Photos', `${(r.cpu * 0.8875).toFixed(1)}%`], ['Music', `${(r.cpu * 0.2667).toFixed(1)}%`]] as [string, string][]).slice(0, m.rows)} note={OTHERS} /></>,
    'App shortcuts': (m) => shortcuts('cpu', m),
  },
  gpu: {
    Overview: (_, r) => <Overview lead={simple(r.gpu, C.purple, `${Math.round(r.gpu)}%`)} facts={[[<Cube />, `${Math.round(r.gpu * 0.94)}%`, 'Renderer'], [<Grid />, `${Math.round(r.gpu * 0.53)}%`, 'Tiler'], [<Icon name="gpu" />, '32 cores', 'Apple M4 Max']]} />,
    'Usage history': (m) => <><Title right={Last}>Usage history</Title><Plot top={100} lines={[{ v: past(m, 'gpu'), c: k('gpu', 'Usage') }]} /></>,
    'App shortcuts': (m) => shortcuts('gpu', m),
  },
  memory: {
    Overview: (_, r) => <Overview lead={memoryRing(r)} facts={[[<Icon name="memory" />, gb(r.memory * 0.36), 'Used of 36 GB'], [<Icon name="load" />, 'Normal', 'Pressure'], [<Round kind="swap" />, '0 bytes', 'Swap used']]} />,
    'Usage history': (m) => <><Title right={Last}>Usage history</Title><Plot top={100} lines={[{ v: past(m, 'memory'), c: k('memory', 'Compressed') }, { v: past(m, 'memory', 1, -24), c: k('memory', 'Wired') }, { v: past(m, 'memory', 1, -35), c: k('memory', 'App') }]} /></>,
    Breakdown: (_, r) => { const all = [['App', k('memory', 'App'), r.memory - 35], ['Wired', k('memory', 'Wired'), 11], ['Compressed', k('memory', 'Compressed'), 24], ['Free', '#808080', 100 - r.memory]] as const; return <><Title>Breakdown</Title><span className="m-parts">{all.slice(0, 3).map(([n, c, v]) => <i key={n} style={{ width: `${v}%`, background: c }} />)}</span>{all.map(([n, c, v]) => <Row key={n} name={<><i className="m-dot" style={{ background: c, marginRight: 3 }} />{n}</>} value={gb(v * 0.36)} />)}</>; },
    Pages: () => <><Title>Pages</Title><p className="m-row m-pair"><span>Page-ins</span><b>0/s</b><span>Page-outs</span><b>0/s</b></p></>,
    'Top processes': (m) => <><Title>Top processes</Title><Processes columns={['Memory']} rows={([['Xcode', '6.42 GB'], ['Safari', '3.18 GB'], ['Photos', '1.94 GB'], ['Music', '419.8 MB']] as [string, string][]).slice(0, m.rows)} note={OTHERS} /></>,
    'App shortcuts': (m) => shortcuts('memory', m),
  },
  disk: {
    Overview: (_, r) => <Overview lead={simple(62, C.blue, '62%')} facts={[[<Icon name="disk" />, '382 GB', 'Free of 995 GB'], [<Round kind="down" />, speed(r.read), 'Read'], [<Round kind="up" />, speed(r.write), 'Write']]} />,
    Activity: (m) => <><Title right={Last}>Activity</Title><Plot mirrored top={19.4} lines={[{ v: past(m, 'read'), c: k('disk', 'Read') }, { v: past(m, 'write', -1), c: k('disk', 'Write') }]} /><Legend of={[[k('disk', 'Read'), 'Read', 'peak 19.4 MB/s'], [k('disk', 'Write'), 'Write', 'peak 5.4 MB/s']]} /></>,
    Disks: () => <><Title>Disks</Title><div className="m-disks">{([['Macintosh HD', '382 GB free', 61.6, 'Internal', '613 GB of 995 GB used', C.blue], ['Backup', '140 GB free', 93, 'External', '1.86 TB of 2 TB used', C.red], ['Studio NAS', '2.9 TB free', 63.8, 'Network', '5.1 TB of 8 TB used', C.blue]] as const).map(([n, free, p, kind, used, c], i) => <div key={n}><p className="m-row"><span><i>{i === 2 ? <Rack /> : <Icon name="disk" />}</i>{n}{i > 0 && <Eject />}</span><span className="m-strong">{free}</span></p><Bar part={p} c={c} /><p className="m-ends"><span>{kind}</span><span>{used}</span></p></div>)}</div></>,
    'App shortcuts': (m) => shortcuts('disk', m),
  },
  sensors: {
    Overview: (m, r) => <Overview lead={simple(r.sensors - 12, C.orange, degrees(r.sensors, m).slice(0, -1))} facts={[[<Icon name="sensors" />, 'CPU die', 'Hottest sensor'], [<Icon name="fans" />, `${Math.round(1994 + Math.max(0, r.sensors - 62) * 95).toLocaleString('en')} rpm`, 'Fastest fan'], [<Icon name="gpu" />, degrees(r.sensors - 10, m), 'GPU average']]} />,
    'Temperature history': (m, r) => <><Title right={Last}>Temperature history</Title><Plot top={86} lines={[{ v: past(m, 'sensors', 1, -20), c: k('sensors', 'Hottest'), fill: false }, { v: past(m, 'sensors', 1, -23), c: k('sensors', 'CPU'), fill: false }, { v: past(m, 'sensors', 1, -30), c: k('sensors', 'GPU'), fill: false }]} /><Legend of={[[k('sensors', 'Hottest'), 'Hottest', degrees(r.sensors, m)], [k('sensors', 'CPU'), 'CPU', degrees(r.sensors - 3, m)], [k('sensors', 'GPU'), 'GPU', degrees(r.sensors - 10, m)]]} /></>,
    'Fan history': (m) => { const rpm = (base: number) => m.past.map((p) => base + Math.max(0, p.sensors - 62) * 95); return <><Title right={Last}>Fan history</Title><Plot top={5777} lines={[{ v: rpm(1860), c: C.blue, fill: false }, { v: rpm(1994), c: C.orange, fill: false }]} /><Legend of={[[C.blue, 'Fan 1', '1,860 rpm'], [C.orange, 'Fan 2', '1,994 rpm']]} /></>; },
    Fans: () => <><Title right="1,350 to 5,777 rpm">Fans</Title>{([['Fan 1', 12, '1,860 rpm'], ['Fan 2', 15, '1,994 rpm']] as const).map(([n, p, v]) => <p key={n} className="m-row m-fan"><span>{n}</span><Bar part={p} /><span className="m-strong">{v}</span></p>)}</>,
    Temperatures: (m, r) => <><Title>Temperatures</Title><Row name={<><span style={{ letterSpacing: '-.28px' }}>CPU, average of 3 sensors</span><Down /></>} value={degrees(r.sensors - 3, m)} /><Row name={<><span style={{ letterSpacing: '-.28px' }}>GPU, average of 2 sensors</span><Down /></>} value={degrees(r.sensors - 10, m)} /><Row name="Memory" value={degrees(47, m)} /><Row name="Storage" value={degrees(38, m)} /><Row name="Battery" value={degrees(31, m)} /></>,
  },
  network: {
    Overview: (_, r) => <Overview lead={<div className="m-net">{([[r.down, 'Download', C.blue], [r.up, 'Upload', C.red]] as const).map(([v, n, c], i) => <p key={n}><i style={{ color: c }}><Arrow up={i === 1} /></i><span><b>{speed(v)}</b><small>{n}</small></span></p>)}</div>} facts={[[<Wifi />, 'Wi-Fi (en0)', 'Connection'], [<Lock />, 'Not connected', 'VPN'], [<Globe />, '192.168.1.42', 'Local IP']]} />,
    'Usage history': (m) => <><Title right={Last}>Usage history</Title><Plot mirrored top={16.8} lines={[{ v: past(m, 'down'), c: k('network', 'Down') }, { v: past(m, 'up', -1), c: k('network', 'Up') }]} /><Legend of={[[k('network', 'Down'), 'Down', 'peak 16.6 MB/s'], [k('network', 'Up'), 'Up', 'peak 1.8 MB/s']]} /></>,
    Interfaces: (_, r) => <><Title>Interfaces</Title><Row name={<>Wi-Fi <span className="m-soft">(en0)</span><Down /></>} value={<span style={{ letterSpacing: '-.45px' }}>{speed(r.down)} down, {speed(r.up)} up</span>} /><Row name="VPN" value="Not connected" soft /></>,
    Addresses: () => <><Title>Addresses</Title><Row name={<>Local IP<Down /></>} value={<span style={{ fontVariantNumeric: 'normal' }}>192.168.1.42</span>} /></>,
    'This session': () => <><Title>This session</Title><p className="m-row m-pair"><span>Downloaded</span><b>6.18 GB</b><span>Uploaded</span><b>800.4 MB</b></p></>,
    'Top processes': (m, r) => <><Title>Top processes</Title><Processes columns={['Down', 'Up']} rows={([['Safari', speed(r.down * 0.8214), '310 kB/s'], ['Photos', speed(r.down * 0.131), '840 kB/s'], ['Mail', '380 kB/s', '50 kB/s'], ['Music', '90 kB/s', '0 kB/s']] as [string, string, string][]).slice(0, m.rows)} /></>,
  },
  battery: {
    Overview: (_, r) => <div className="m-batt"><svg width="104" height="48" viewBox="0 0 104 48" aria-hidden="true"><rect x="1.5" y="1.5" width="94" height="45" rx="10.500" fill="none" stroke="var(--m-soft)" strokeWidth="3" /><path d="M99 16.500H100.200A3.300 3.300 0 0 1 103.500 19.800V28.200A3.300 3.300 0 0 1 100.200 31.500H99Z" fill="var(--m-soft)" /><rect x="5.500" y="5.500" width={r.battery * 0.86} height="37" rx="7" fill={C.green} /><path d="M53.500 10.500 37.500 26.500H46.800L43.200 38.500 58.500 22H49.500Z" fill="currentColor" stroke="var(--m-back)" strokeWidth="3" strokeLinejoin="round" paintOrder="stroke" /></svg><p><b>{Math.floor(r.battery)}%</b><span>Charging</span><small>Full in 38 min</small></p></div>,
    'Charge history': (m, r) => <><Title right={Last}>Charge history</Title><Plot top={100} lines={[{ v: past(m, 'battery'), c: k('battery', 'Charge') }]} /><Legend of={[[k('battery', 'Charge'), 'Charge', `${Math.floor(r.battery)}%`]]} /></>,
    Health: (m) => <><Title>Health</Title><Row name="Condition" value="Normal" /><Row name="Maximum capacity" value="91%" /><Row name="Cycle count" value="175" /><Row name="Temperature" value={degrees(31, m)} /></>,
    Power: (_, r) => <><Title>Power</Title><Row name="Source" value="140 W adapter" /><Row name="Charging at" value="24.6 W" /><Row name="Whole Mac" value={`${(22.06 + r.cpu * 0.31).toFixed(1)} W`} /></>,
    'Energy use': (_, r) => <><Title>Energy use</Title><Processes columns={['Power']} rows={[['Xcode', `${(r.cpu * 0.3921).toFixed(2)} W`], ['Safari', '2.26 W'], ['Photos', '0.84 W'], ['Music', '0.31 W']]} note="Processor energy of your own processes. The display, graphics and system processes aren't counted, so this doesn't add up to what the whole Mac uses." /></>,
    Bluetooth: () => <Related icon="bluetooth" name="Bluetooth" value="2 devices" />,
  },
  bluetooth: { Devices: () => <>{([['AirPods Pro', <Pods />, [['Left', 68], ['Right', 67]]], ['Magic Mouse', <Mouse />, [['Battery', 50]]]] as [string, ReactNode, [string, number][]][]).map(([n, icon, rows]) => <div key={n} className="m-device"><p><span className="m-round">{icon}</span><b>{n}</b><span className="m-soft">Connected</span></p>{rows.map(([name, v]) => <p key={name}><span>{name}</span><Bar part={v} c={C.green} /><b>{v}%</b></p>)}</div>)}</> },
  clock: {
    Overview: () => <div className="m-now-time"><Face h={9} m={41} s={24} /><p><b>9:41<small>AM</small></b><strong>Wednesday</strong><span>December 23, week 52</span></p></div>,
    Calendar: () => <><p className="m-month"><b>December 2026</b><span><Right big left /><i>Today</i><Right big /></span></p><div className="m-calendar">{[...'SMTWTFS'].map((d, i) => <small key={i} className={i === 3 ? 'm-now' : ''}>{d}</small>)}{Array.from({ length: 35 }, (_, i) => i - 1).map((d, i) => <span key={d}><i className={d === 23 ? 'm-today' : d < 1 || d > 31 ? 'm-other' : i % 7 === 0 || i % 7 === 6 ? 'm-weekend' : ''}>{d < 1 ? 30 + d : d > 31 ? d - 31 : d}</i></span>)}</div></>,
    'World clocks': () => <><Title>World clocks</Title><div className="m-cities">{([['New York', '+3 hr', '12:41\u202fPM', [[17, 66.3]]], ['London', '+8 hr', '5:41\u202fPM', [[0, 45.5], [96.2, 100]]], ['Tokyo', '+17 hr, tomorrow', '2:41\u202fAM', [[0, 8], [58.7, 100]]]] as [string, string, string, [number, number][]][]).map(([c, o, t, days]) => <div key={c}><p><b>{c}</b><small>{o}</small><b>{t}</b></p><span className="m-day">{days.map(([a, b]) => <i key={a} style={{ left: `${a}%`, width: `${b - a}%` }} />)}<em /></span></div>)}</div></>,
  },
  sound: {
    Outputs: (m) => <div className="m-sound"><p className="m-vol"><i><Speaker solid /></i><Slider label="Volume" value={m.volume} set={(volume) => set({ volume })} /><b>{m.volume}%</b></p><Devices of={[['AirPods Pro', <Icon name="headphones" />], ['MacBook Pro Speakers', <Laptop />], ['Studio Display', <Display />]]} chosen={m.output} choose={(output) => set({ output })} /></div>,
    'App volume': (m) => <><Title right="0 to 200%">App volume</Title><div className="m-mix">{['Music', 'Safari', 'Podcasts'].map((n, i) => <p key={n}><span>{n === 'Podcasts' ? <span className="m-icon"><i className="m-podcasts" /></span> : <span className="m-live"><App name={n} /></span>}{n}<Down /></span><Slider label={`Volume of ${n}`} max={200} middle value={m.volumes[i]} color={m.volumes[i] > 100 ? C.orange : undefined} set={(v) => set({ volumes: m.volumes.map((o, at) => (at === i ? v : o)) })} /><b>{m.volumes[i]}%</b></p>)}</div></>,
    Microphone: (m) => <><Title>Microphone</Title><div className="m-sound"><p className="m-vol"><i><Mic /></i><Slider label="Microphone level" value={m.muted ? 0 : m.mic} set={(mic) => set({ mic, muted: false })} /><b>{m.muted ? 0 : m.mic}%</b></p><Devices of={[['MacBook Pro Microphone', <Icon name="mic" />], ['AirPods Pro', <Icon name="headphones" />]]} chosen={m.microphone} choose={(microphone) => set({ microphone })} /><p className="m-toggle"><span>Mute every microphone</span><Switch label="Mute every microphone" on={m.muted} set={(muted) => set({ muted })} /></p></div></>,
  },
  keepAwake: {
    Overview: (m) => <div className="m-one"><Ring parts={m.awake === null ? [] : [{ share: 1, c: C.orange }]}>{m.awake === null ? 'Off' : 'On'}</Ring></div>,
    Durations: (m) => <div className="m-menu">{['30 Minutes', '1 Hour', '2 Hours', '5 Hours', 'Until I Turn It Off'].map((n, i) => <button key={n} type="button" onClick={() => set({ awake: i })}>{m.awake === i && <Check />}{n}</button>)}</div>,
    Display: (m) => <div className="m-stay"><p className="m-toggle"><span>Keep the display on too</span><Switch label="Keep the display on too" on={m.display} set={(display) => set({ display })} /></p><button type="button" className="m-wide" disabled={m.awake === null} onClick={() => set({ awake: null })}>Turn Off</button><p className="m-note">Closing the lid still puts the Mac to sleep.</p></div>,
  },
  combined: { Readings: (m, r) => <>{([
    ['cpu', cpuRing(r, 50), '1 min load', r.load.toFixed(2), 'Uptime', '4 days, 18 hr', [['Xcode', r.cpu * 5.917], ['Safari', r.cpu * 1.608], ['Photos', r.cpu * 0.8875]]], ['memory', memoryRing(r, 50), 'Used of 36 GB', gb(r.memory * 0.36), 'Pressure', 'Normal'],
    ['network', <span className="m-arrows"><Icon name="network" /></span>, 'Download', speed(r.down), 'Upload', speed(r.up)], ['battery', simple(r.battery, C.green, `${Math.floor(r.battery)}%`, 50), 'Charging', 'Full in 38 min', 'Maximum capacity', '91%'],
  ] as [Id, ReactNode, string, string, string, string, [string, number][]?][]).filter(([id]) => m.options[`combined ${id}`] !== false).map(([id, ring, a, av, b, bv, busy]) => {
    const isOpen = m.section === id;
    return <div key={id} className={`m-block ${isOpen ? 'm-unfolded' : ''}`}><button type="button" aria-expanded={isOpen} onClick={() => set({ section: isOpen ? null : id })}>{ring}<span><b>{INFO[id].name}{isOpen ? <Up /> : <Down />}</b><span><small>{a}</small>{av}</span><span><small>{b}</small>{bv}</span></span></button>
      {isOpen && <div className="m-more">{VIEWS[id][id === 'battery' ? 'Charge history' : 'Usage history'](m, r)}{busy && <div className="m-brief">{busy.map(([n, v]) => <p key={n}><span>{n}</span><b>{v.toFixed(1)}%</b></p>)}</div>}<button type="button" className="m-wide" onClick={(e) => { e.stopPropagation(); turn(id, true); window.setTimeout(() => set({ open: id })); }}>Open {INFO[id].name}</button></div>}</div>;
  })}</> },
};
const CORNER: Partial<Record<Id, ReactNode>> = { cpu: <Bars />, gpu: <Bars />, memory: <Bars />, disk: <Icon name="disk" />, network: <Wifi size={15.5} />, battery: <Bolt />, bluetooth: <Icon name="bluetooth" />, sound: <Speaker /> };

export function Face({ h, m, s, size = 92 }: { h: number; m: number; s: number; size?: number }) {
  const hand = (angle: number, length: number, width: number, c = '#000', back = 0) => <line x1="46" y1={46 + back} x2="46" y2={46 - length} stroke={c} strokeWidth={width} strokeLinecap="round" transform={`rotate(${angle} 46 46)`} />;
  return <svg className="m-face" viewBox="0 0 92 92" width={size} height={size} aria-hidden="true"><circle cx="46" cy="46" r="45.500" fill="#fff" stroke="rgb(0 0 0 / .18)" />
    {[...Array(12)].map((_, i) => { const a = ((i + 1) * Math.PI) / 6; return <text key={i} x={46 + 35.500 * Math.sin(a)} y={46 - 35.500 * Math.cos(a) + 3.900} textAnchor="middle" fontSize="11" fontWeight="600" fill="#1d1d1f">{i + 1}</text>; })}
    {hand((h % 12) * 30 + m / 2, 21, 4)}{hand(m * 6, 32, 3)}{hand(s * 6, 36, 1.300, '#ff8d28', 7)}<circle cx="46" cy="46" r="3.200" fill="#ff8d28" /></svg>;
}

export default function Dropdown({ id, mac, picture }: { id: Id; mac: Mac; picture?: boolean }) {
  const r = mac.past[mac.past.length - 1], off = mac.hidden[id] ?? [];
  return (
    <div className="m-dropdown" inert={picture} style={mac.colors as CSSProperties}>
      <header><span>{CORNER[id]}</span><b>{INFO[id].name}</b><button type="button" aria-label={`${INFO[id].name} settings`} onClick={() => { go(id); set({ open: null }); show('settings'); }}><Gear /></button></header>
      {parts(id, mac).filter((p) => !off.includes(p)).map((p) => <section key={p} data-part={p}>{VIEWS[id][p]?.(mac, r)}</section>)}
    </div>
  );
}
