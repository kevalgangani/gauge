// Gauge's dropdowns, part by part as in the app: the same widths, lines, colours and words, with live readings.
import type { CSSProperties, ReactNode } from 'react';
import Glyph from '../components/Glyph';
import { COLORS, INFO, colorKey, parts } from './info';
import { S, Slider, Switch, Symbol } from './parts';
import { degrees, go, set, show, turn, type Id, type Mac, type Readings } from './store';

const C = { blue: 'var(--m-accent)', red: 'var(--m-red)', orange: '#ff8d28', purple: 'var(--m-purple)', green: '#34c759', cyan: '#00c0e8' };
/** A chart colour: the one chosen in Settings, or its usual one. */
const k = (id: Id, name: string) => `var(${colorKey(id, name)}, ${COLORS[id]!.find(([n]) => n === name)![1]})`;
const asset = `${import.meta.env.BASE_URL.replace(/\/?$/, '/')}assets/apps/`;

const App = ({ name, size = 16 }: { name: string; size?: number }) => <img src={`${asset}${name.toLowerCase()}.png`} width={size} height={size} alt="" />;
const Dot = ({ c }: { c: string }) => <i className="m-dot" style={{ background: c }} />;
const Head = ({ children, right }: { children: ReactNode; right?: ReactNode }) => <p className="m-head"><b>{children}</b>{right && <span>{right}</span>}</p>;
const Last = <>Last 10 min <Symbol d={S.down} size={9} /></>;
const Row = ({ name, value, strong = true }: { name: ReactNode; value: ReactNode; strong?: boolean }) => <p className="m-row"><span>{name}</span><span className={strong ? 'm-strong' : 'm-soft'}>{value}</span></p>;
const Legend = ({ parts }: { parts: [string | null, string, string][] }) => <p className="m-legend">{parts.map(([c, name, value]) => <span key={name}>{c && <Dot c={c} />}<span className={c ? '' : 'm-soft'}>{name}</span> <span className="m-soft">{value}</span></span>)}</p>;
const More = () => <Symbol d={S.down} size={10} />;
const Bar = ({ part, c = C.blue }: { part: number; c?: string }) => <span className="m-bar"><i style={{ width: `${part}%`, background: c }} /></span>;

function Ring({ track, parts, children }: { track: string; parts: { from: number; to: number; c: string; r?: number; w?: number; o?: number }[]; children: ReactNode }) {
  return (
    <span className="m-ring"><svg viewBox="0 0 92 92" aria-hidden="true"><g fill="none" transform="rotate(-90 46 46)">
      <circle cx="46" cy="46" r="36.5" strokeWidth="19" stroke={track} opacity={track === 'currentColor' ? 0.1 : 0.27} />
      {parts.map((p, i) => <circle key={i} cx="46" cy="46" r={p.r ?? 36.5} strokeWidth={p.w ?? 19} stroke={p.c} opacity={p.o} pathLength="100" strokeDasharray={`${Math.max(0, p.to - p.from - 1.2)} 100`} strokeDashoffset={-p.from - 0.6} />)}
    </g></svg><b>{children}</b></span>
  );
}
const Facts = ({ facts }: { facts: [ReactNode, string, string][] }) => <ul className="m-facts">{facts.map(([icon, value, name]) => <li key={name}>{icon}<span><b>{value}</b><small>{name}</small></span></li>)}</ul>;
const I = ({ id }: { id: Id }) => <Glyph icon={INFO[id].icon} size={12} />;
const G = ({ d, fill }: { d: string; fill?: boolean }) => <Symbol d={d} size={14} fill={fill} />;
const Filled = ({ d }: { d: string }) => <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><circle cx="8" cy="8" r="7" fill="currentColor" /><path d={d} fill="none" stroke="var(--m-back)" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" /></svg>;
const GAUGE = 'M2.500 11.500a6 6 0 1 1 11 0M8 10l2.500-4', CLOCK = 'M8 4v4.3l2.4 1.3';

function Plot({ lines, top, height = 60, zero = height - 1, base = true, dash = [0, 30] }: { lines: { v: number[]; c: string; fill?: boolean }[]; top: number; height?: number; zero?: number; base?: boolean; dash?: number[] }) {
  const curve = (v: number[]) => v.map((n, i) => {
    const at = (k: number): [number, number] => [(k / (v.length - 1)) * 292, zero - Math.min(1, Math.max(-1, v[k] / top)) * (zero - 3)];
    const [x, y] = at(i); if (!i) return `M${x} ${y.toFixed(1)}`;
    const [ax, ay] = at(i - 1), [bx, by] = at(Math.max(0, i - 2)), [cx, cy] = at(Math.min(v.length - 1, i + 1));
    return `C${(ax + (x - bx) / 6).toFixed(1)} ${(ay + (y - by) / 6).toFixed(1)} ${(x - (cx - ax) / 6).toFixed(1)} ${(y - (cy - ay) / 6).toFixed(1)} ${x.toFixed(1)} ${y.toFixed(1)}`;
  }).join('');
  return (
    <svg className="m-plot" viewBox={`0 0 292 ${height}`} height={height} aria-hidden="true">
      {dash.map((y) => <line key={y} x1="0" x2="292" y1={y + 0.5} y2={y + 0.5} stroke="currentColor" opacity=".16" strokeDasharray="2 2" />)}
      {lines.map((l, i) => { const d = curve(l.v); return <g key={i}>
        {l.fill !== false && <path d={`${d}L292 ${zero}L0 ${zero}Z`} fill={`color-mix(in srgb, ${l.c} 30%, var(--m-back))`} />}<path d={d} fill="none" stroke={l.c} strokeWidth="1.5" /></g>; })}
      {base && <line x1="0" x2="292" y1={height - 0.5} y2={height - 0.5} stroke="currentColor" opacity=".16" />}
    </svg>
  );
}

const Processes = ({ unit, values, rows = 9 }: { unit: string; values: [string, string][]; rows?: number }) => <><p className="m-columns"><span>Process</span><span>{unit}</span></p>{values.slice(0, rows).map(([name, value]) => <p key={name} className="m-row m-app"><span><App name={name} />{name} <More /></span><span className="m-strong">{value}</span></p>)}</>;
const shortcuts = (app: string) => <><Head>App shortcuts</Head><div className="m-shortcuts"><App name={app} size={24} /></div></>;

const PHONES = 'M2.500 10V8a5.500 5.500 0 0 1 11 0v2M2.500 9.500h2.200v4H3.500a1 1 0 0 1-1-1ZM13.500 9.500h-2.200v4h1.200a1 1 0 0 0 1-1Z';

type Part = (m: Mac, r: Readings) => ReactNode;
const past = (m: Mac, key: keyof Readings, by = 1, plus = 0) => m.past.map((p) => p[key] * by + plus);
const gb = (n: number) => `${n.toFixed(2)} GB`;

const cpuRing = (r: Readings) => <Ring track={C.blue} parts={[{ from: 0, to: 28, c: 'var(--m-back)' }, { from: 0, to: 28, c: C.cyan, o: 0.3 }, { from: 0, to: Math.min(28, r.cpu * 0.95), c: C.cyan, r: 34, w: 9 }, { from: 28, to: Math.min(100, 28 + r.cpu * 2.6), c: C.blue, r: 29.5, w: 3 }]}>{Math.round(r.cpu)}%</Ring>;
const memoryRing = (r: Readings) => <Ring track="currentColor" parts={[{ from: 0, to: r.memory * 0.56, c: k('memory', 'App') }, { from: r.memory * 0.56, to: r.memory * 0.7, c: k('memory', 'Wired') }, { from: r.memory * 0.7, to: r.memory, c: k('memory', 'Compressed') }]}>{Math.round(r.memory)}%</Ring>;

const VIEWS: Record<Id, Record<string, Part>> = {
  cpu: {
    Overview: (_, r) => <div className="m-top">{cpuRing(r)}
      <Facts facts={[[<G d={GAUGE} />, (r.cpu / 11.6).toFixed(2), '1 min load'], [<Filled d={CLOCK} />, '4 days, 18 hr', 'Uptime'], [<I id="cpu" />, '14 cores', 'Apple M4 Max']]} /></div>,
    'Usage history': (m, r) => <><Head right={Last}>Usage history</Head><Plot top={75} lines={[{ v: past(m, 'cpu'), c: k('cpu', 'System') }, { v: past(m, 'cpu', 0.67), c: k('cpu', 'User') }]} /><Legend parts={[[k('cpu', 'System'), 'System', `${Math.round(r.cpu * 0.33)}%`], [k('cpu', 'User'), 'User', `${Math.round(r.cpu * 0.67)}%`], [null, 'Idle', `${100 - Math.round(r.cpu)}%`]]} /></>,
    GPU: (_, r) => <p className="m-row m-line"><span><I id="gpu" /> GPU <Symbol d={S.right} size={10} /></span><span className="m-strong">{Math.round(r.gpu)}%</span></p>,
    Cores: (_, r) => <><Head>Cores</Head><div className="m-cores">{[2.35, 1.85, 1.5, 1.15, 1.6, 1.25, 1, 0.8, 0.6, 0.52, 0.42, 0.32, 0.18, 0.18].map((k, i) => <span key={i} className={i === 4 ? 'm-apart' : ''}><i style={{ height: `${Math.min(100, r.cpu * k)}%`, background: i < 4 ? C.cyan : C.blue }} /></span>)}</div><Legend parts={[[C.cyan, '4 Efficiency', `${Math.round(r.cpu * 1.7)}%`], [C.blue, '10 Performance', `${Math.round(r.cpu * 0.7)}%`]]} /></>,
    'Load average': (m, r) => <><Head right={Last}>Load average</Head><Plot top={6} lines={[{ v: past(m, 'cpu', 0.075, -1), c: k('cpu', '1 min'), fill: false }, { v: past(m, 'cpu', 0.02, 0.55), c: k('cpu', '5 min'), fill: false }, { v: past(m, 'cpu', 0.006, 0.95), c: k('cpu', '15 min'), fill: false }]} /><Legend parts={[[k('cpu', '1 min'), '1 min', (r.cpu / 11.6).toFixed(2)], [k('cpu', '5 min'), '5 min', '2.56'], [k('cpu', '15 min'), '15 min', '2.81']]} /></>,
    'Top processes': (m, r) => <><Head>Top processes</Head><Processes rows={m.rows} unit="CPU" values={[['Xcode', `${(r.cpu * 5.9).toFixed(1)}%`], ['Safari', `${(r.cpu * 1.6).toFixed(1)}%`], ['Photos', `${(r.cpu * 0.89).toFixed(1)}%`], ['Music', `${(r.cpu * 0.27).toFixed(1)}%`]]} /><p className="m-note">Processes of other users and the system aren't shown.</p></>,
    'App shortcuts': () => shortcuts('activity'),
  },
  gpu: {
    Overview: (_, r) => <div className="m-top"><Ring track={C.purple} parts={[{ from: 0, to: r.gpu, c: C.purple }]}>{Math.round(r.gpu)}%</Ring><Facts facts={[[<G d="M8 1.500 14 5v6l-6 3.500L2 11V5ZM2 5l6 3.300L14 5M8 8.3v6" />, `${Math.round(r.gpu * 0.94)}%`, 'Renderer'], [<G d="M2 2h5v5H2ZM9 2h5v5H9ZM2 9h5v5H2ZM9 9h5v5H9Z" />, `${Math.round(r.gpu * 0.53)}%`, 'Tiler'], [<I id="gpu" />, '32 cores', 'Apple M4 Max']]} /></div>,
    'Usage history': (m) => <><Head right={Last}>Usage history</Head><Plot top={85} lines={[{ v: past(m, 'gpu'), c: k('gpu', 'Usage') }]} /></>,
    'App shortcuts': () => shortcuts('activity'),
  },
  memory: {
    Overview: (_, r) => <div className="m-top">{memoryRing(r)}<Facts facts={[[<I id="memory" />, gb(r.memory * 0.36), 'Used of 36 GB'], [<G d={GAUGE} />, 'Normal', 'Pressure'], [<Filled d="M5 6.5h5.8L9 4.6M11 9.5H5.2L7 11.4" />, '0 bytes', 'Swap used']]} /></div>,
    'Usage history': (m) => <><Head right={Last}>Usage history</Head><Plot top={100} lines={[{ v: past(m, 'memory'), c: k('memory', 'Compressed') }, { v: past(m, 'memory', 0.7), c: k('memory', 'Wired') }, { v: past(m, 'memory', 0.56), c: k('memory', 'App') }]} /></>,
    Breakdown: (_, r) => <><Head>Breakdown</Head><span className="m-parts">{([[0.557, k('memory', 'App')], [0.139, k('memory', 'Wired')], [0.304, k('memory', 'Compressed')]] as const).map(([k, c]) => <i key={c} style={{ width: `${r.memory * k}%`, background: c }} />)}</span>
      {([['App', k('memory', 'App'), r.memory * 0.557], ['Wired', k('memory', 'Wired'), r.memory * 0.139], ['Compressed', k('memory', 'Compressed'), r.memory * 0.304], ['Free', '#808080', 100 - r.memory]] as const).map(([n, c, v]) => <Row key={n} name={<><Dot c={c} /> {n}</>} value={gb(v * 0.36)} />)}</>,
    Pages: () => <><Head>Pages</Head><p className="m-row m-pair"><span>Page-ins</span><b>0/s</b><span>Page-outs</span><b>0/s</b></p></>,
    'Top processes': (m) => <><Head>Top processes</Head><Processes rows={m.rows} unit="Memory" values={[['Xcode', '6.42 GB'], ['Safari', '3.18 GB'], ['Photos', '1.94 GB'], ['Music', '419.8 MB']]} /><p className="m-note">Processes of other users and the system aren't shown.</p></>,
    'App shortcuts': () => shortcuts('activity'),
  },
  disk: {
    Overview: (_, r) => <div className="m-top"><Ring track={C.blue} parts={[{ from: 0, to: 62, c: C.blue }]}>62%</Ring><Facts facts={[[<I id="disk" />, '382 GB', 'Free of 995 GB'], [<Filled d="M8 4.5v6.6M5.5 8.7 8 11.2l2.5-2.5" />, `${r.read.toFixed(1)} MB/s`, 'Read'], [<Filled d="M8 11.5V5M5.5 7.3 8 4.8l2.5 2.5" />, `${r.write.toFixed(1)} MB/s`, 'Write']]} /></div>,
    Activity: (m) => <><Head right={Last}>Activity</Head><Plot top={19.5} height={62} zero={31} base={false} dash={[0]} lines={[{ v: past(m, 'read'), c: k('disk', 'Read') }, { v: past(m, 'write', -1), c: k('disk', 'Write') }]} /><Legend parts={[[k('disk', 'Read'), 'Read', 'peak 19.4 MB/s'], [k('disk', 'Write'), 'Write', 'peak 5.4 MB/s']]} /></>,
    Disks: () => <><Head>Disks</Head>{([['Macintosh HD', '382 GB free', 62, 'Internal', '613 GB of 995 GB used', C.blue], ['Backup', '140 GB free', 93, 'External', '1.86 TB of 2 TB used', C.red], ['Studio NAS', '2.9 TB free', 64, 'Network', '5.1 TB of 8 TB used', C.blue]] as const).map(([n, free, p, kind, used, c], i) => <div key={n} className="m-disk"><Row name={<>{kind === 'Network' ? <G d="M1.5 2.5h13v11h-13ZM1.5 6.2h13M1.5 9.8h13M11.5 4.4h1M11.5 8h1M11.5 11.6h1" /> : <I id="disk" />} {n} {i > 0 && <Symbol d={S.eject} size={11} />}</>} value={free} /><Bar part={p} c={c} /><p className="m-legend m-ends"><span>{kind}</span><span>{used}</span></p></div>)}</>,
    'App shortcuts': () => shortcuts('disk'),
  },
  sensors: {
    Overview: (m, r) => <div className="m-top"><Ring track={C.orange} parts={[{ from: 0, to: r.sensors - 12, c: C.orange }]}>{degrees(r.sensors, m).slice(0, -1)}</Ring><Facts facts={[[<I id="sensors" />, 'CPU die', 'Hottest sensor'], [<G d="M8 8c-4-1-4-6-.500-6S9 5 8 8c1-4 6-4 6-.500S11 9 8 8c4 1 4 6 .500 6S7 11 8 8c-1 4-6 4-6 .500S5 7 8 8Z" />, `${Math.round(1994 + (r.sensors - 62) * 48).toLocaleString('en')} rpm`, 'Fastest fan'], [<I id="gpu" />, degrees(r.sensors - 10, m), 'GPU average']]} /></div>,
    'Temperature history': (m, r) => <><Head right={Last}>Temperature history</Head><Plot top={122} lines={[{ v: past(m, 'sensors'), c: k('sensors', 'Hottest'), fill: false }, { v: past(m, 'sensors', 1, -3), c: k('sensors', 'CPU'), fill: false }, { v: past(m, 'sensors', 1, -11), c: k('sensors', 'GPU'), fill: false }]} /><Legend parts={[[k('sensors', 'Hottest'), 'Hottest', degrees(r.sensors, m)], [k('sensors', 'CPU'), 'CPU', degrees(r.sensors - 3, m)], [k('sensors', 'GPU'), 'GPU', degrees(r.sensors - 10, m)]]} /></>,
    'Fan history': (m) => <><Head right={Last}>Fan history</Head><Plot top={122} lines={[{ v: past(m, 'sensors', 1.3, -40), c: C.blue, fill: false }, { v: past(m, 'sensors', 1.3, -38), c: C.orange, fill: false }]} /><Legend parts={[[C.blue, 'Fan 1', '1,860 rpm'], [C.orange, 'Fan 2', '1,994 rpm']]} /></>,
    Fans: () => <><Head right="1,350 to 5,777 rpm">Fans</Head>{([['Fan 1', 12, '1,860 rpm'], ['Fan 2', 15, '1,994 rpm']] as const).map(([n, p, v]) => <p key={n} className="m-row m-fan"><span>{n}</span><Bar part={p} /><span className="m-strong">{v}</span></p>)}</>,
    Temperatures: (m, r) => <><Head>Temperatures</Head><Row name={<>CPU, average of 3 sensors <More /></>} value={degrees(r.sensors - 3, m)} /><Row name={<>GPU, average of 2 sensors <More /></>} value={degrees(r.sensors - 10, m)} /><Row name="Memory" value={degrees(47, m)} /><Row name="Storage" value={degrees(38, m)} /><Row name="Battery" value={degrees(31, m)} /></>,
  },
  network: {
    Overview: (_, r) => <div className="m-top m-net"><div>{([['down', r.down, 'Download', C.blue, 'M8 3v10M4 9l4 4 4-4'], ['up', r.up, 'Upload', C.red, 'M8 13V3M4 7l4-4 4 4']] as const).map(([k, v, n, c, d]) => <p key={k}><span style={{ color: c }}><Symbol d={d} size={16} /></span><span><b>{v.toFixed(1)} MB/s</b><small>{n}</small></span></p>)}</div><Facts facts={[[<G d={S.wifi} />, 'Wi-Fi (en0)', 'Connection'], [<G d="M3.500 7.500h9v6h-9ZM5.500 7.500V5a2.300 2.300 0 0 1 4.500-.600" />, 'Not connected', 'VPN'], [<G d="M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2M2 8h12M8 2c-4 4-4 8 0 12 4-4 4-8 0-12" />, '192.168.1.42', 'Local IP']]} /></div>,
    'Usage history': (m) => <><Head right={Last}>Usage history</Head><Plot top={17} height={62} zero={37} base={false} dash={[]} lines={[{ v: past(m, 'down'), c: k('network', 'Down') }, { v: past(m, 'up', -1), c: k('network', 'Up') }]} /><Legend parts={[[k('network', 'Down'), 'Down', 'peak 16.6 MB/s'], [k('network', 'Up'), 'Up', 'peak 1.8 MB/s']]} /></>,
    Interfaces: (_, r) => <><Head>Interfaces</Head><Row name={<>Wi-Fi <span className="m-soft">(en0)</span> <More /></>} value={`${r.down.toFixed(1)} MB/s down, ${r.up.toFixed(1)} MB/s up`} /><Row name="VPN" value="Not connected" strong={false} /></>,
    Addresses: () => <><Head>Addresses</Head><Row name={<>Local IP <More /></>} value="192.168.1.42" /></>,
    'This session': () => <><Head>This session</Head><p className="m-row m-pair"><span>Downloaded</span><b>6.18 GB</b><span>Uploaded</span><b>800.4 MB</b></p></>,
    'Top processes': (m, r) => <><Head>Top processes</Head><p className="m-columns m-three-columns"><span>Process</span><span>Down</span><span>Up</span></p>{([['Safari', r.down * 0.82, '310 kB/s'], ['Photos', r.down * 0.13, '840 kB/s'], ['Mail', 0.38, '50 kB/s'], ['Music', 0.09, '0 kB/s']] as const).slice(0, m.rows).map(([n, down, up]) => <p key={n} className="m-row m-app m-three-columns"><span>{n === 'Mail' ? <i className="m-mail" /> : <App name={n} />}{n}</span><span className="m-strong">{down < 1 ? `${Math.round(down * 1000)} kB/s` : `${down.toFixed(1)} MB/s`}</span><span className="m-strong">{up}</span></p>)}</>,
  },
  battery: {
    Overview: (_, r) => <div className="m-top m-batt"><svg width="106" height="50" viewBox="0 0 106 50" aria-hidden="true"><rect x="1.500" y="1.500" width="94" height="46" rx="12" fill="none" stroke="currentColor" strokeWidth="3" opacity=".5" /><path d="M99 18c5 1 5 13 0 14Z" fill="currentColor" opacity=".5" /><rect x="6" y="6" width={r.battery * 0.85} height="37" rx="7.500" fill={C.green} /><path d="M54 8 36 28h12l-5 15 19-21H50Z" fill="currentColor" stroke="var(--m-back)" strokeWidth="2.500" paintOrder="stroke" /></svg><p><b>{Math.floor(r.battery)}%</b><span>Charging</span><small>Full in 38 min</small></p></div>,
    'Charge history': (m, r) => <><Head right={Last}>Charge history</Head><Plot top={100} lines={[{ v: past(m, 'battery'), c: k('battery', 'Charge') }]} /><Legend parts={[[k('battery', 'Charge'), 'Charge', `${Math.floor(r.battery)}%`]]} /></>,
    Health: (m) => <><Head>Health</Head><Row name="Condition" value="Normal" /><Row name="Maximum capacity" value="91%" /><Row name="Cycle count" value="175" /><Row name="Temperature" value={degrees(31, m)} /></>,
    Power: (_, r) => <><Head>Power</Head><Row name="Source" value="140 W adapter" /><Row name="Charging at" value="24.6 W" /><Row name="Whole Mac" value={`${(22 + r.cpu * 0.31).toFixed(1)} W`} /></>,
    'Energy use': (_, r) => <><Head>Energy use</Head><Processes unit="Power" values={[['Xcode', `${(r.cpu * 0.39).toFixed(2)} W`], ['Safari', '2.26 W'], ['Photos', '0.84 W'], ['Music', '0.31 W']]} /><p className="m-note">Processor energy of your own processes. The display, graphics and system processes aren't counted, so this doesn't add up to what the whole Mac uses.</p></>,
    Bluetooth: () => <p className="m-row m-line"><span><I id="bluetooth" /> Bluetooth <Symbol d={S.right} size={10} /></span><span className="m-strong">2 devices</span></p>,
  },
  bluetooth: { Devices: () => <>{([['AirPods Pro', [['Left', 68], ['Right', 67]]], ['Magic Mouse', [['Battery', 50]]]] as [string, [string, number][]][]).map(([n, rows]) => <div key={n} className="m-device"><p className="m-row"><span><span className="m-round">{n === 'Magic Mouse' ? <svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true"><rect x="4.6" y="1.5" width="6.8" height="13" rx="3.4" fill="currentColor" /><rect x="7.4" y="4" width="1.2" height="3" rx=".6" fill="var(--m-fill)" /></svg> : <svg viewBox="0 0 18 16" width="18" height="16" aria-hidden="true" fill="currentColor"><path d="M5 2a3 3 0 0 0-3 3c0 1.5 1.2 2.6 2.7 2.6l.8-.1V13a1.1 1.1 0 0 0 2.3 0V4.7A2.8 2.8 0 0 0 5 2ZM13 2a3 3 0 0 1 3 3c0 1.5-1.2 2.6-2.7 2.6l-.8-.1V13a1.1 1.1 0 0 1-2.3 0V4.7A2.8 2.8 0 0 1 13 2Z" /></svg>}</span><b className="m-strong">{n}</b></span><span className="m-soft">Connected</span></p>{rows.map(([k, v]) => <p key={k} className="m-row m-fan"><span>{k}</span><Bar part={v} c={C.green} /><span className="m-strong">{v}%</span></p>)}</div>)}</> },
  clock: {
    Overview: () => <div className="m-top"><span className="m-ring"><Face h={9} m={41} s={24} size={86} numbers /></span><p className="m-time"><b>9:41 <small>AM</small></b><strong>Wednesday</strong><small>December 23, week 52</small></p></div>,
    Calendar: () => <><p className="m-head m-month"><b>December 2026</b><span><Symbol d="M10 3.5 5.5 8l4.5 4.5" size={13} /><i>Today</i><Symbol d="M6 3.5 10.5 8 6 12.5" size={13} /></span></p><div className="m-calendar">{[...'SMTWTFS'].map((d, i) => <small key={i} className={i === 3 ? 'm-now' : ''}>{d}</small>)}{Array.from({ length: 35 }, (_, i) => i - 1).map((d, i) => <span key={d}><i className={d === 23 ? 'm-today' : d < 1 || d > 31 ? 'm-other' : i % 7 === 0 || i % 7 === 6 ? 'm-weekend' : ''}>{d < 1 ? 30 + d : d > 31 ? d - 31 : d}</i></span>)}</div></>,
    'World clocks': () => <><Head>World clocks</Head>{([['New York', '+3 hr', '12:41 PM', [[17, 66]]], ['London', '+8 hr', '5:41 PM', [[0, 45], [96, 100]]], ['Tokyo', '+17 hr, tomorrow', '2:41 AM', [[0, 8], [59, 100]]]] as [string, string, string, [number, number][]][]).map(([c, o, t, days]) => <div key={c} className="m-city"><Row name={<><b>{c}</b> <small className="m-soft">{o}</small></>} value={t} /><span className="m-day">{days.map(([a, b]) => <i key={a} style={{ left: `${a}%`, width: `${b - a}%` }} />)}<em /></span></div>)}</>,
  },
  sound: {
    Outputs: (m) => <><p className="m-row m-vol"><Symbol d={S.speaker} /><Slider label="Volume" value={m.volume} set={(volume) => set({ volume })} /><span className="m-strong">{m.volume}%</span></p>{([['AirPods Pro', PHONES], ['MacBook Pro Speakers', S.laptop], ['Studio Display', S.display]] as const).map(([n, d], i) => <button key={n} type="button" className="m-row m-output" onClick={() => set({ output: i })}><span><span className={`m-round ${m.output === i ? 'm-chosen' : ''}`}><Symbol d={d} /></span>{n}</span>{m.output === i && <Symbol d={S.check} size={12} />}</button>)}</>,
    'App volume': (m) => <><Head right="0 to 200%">App volume</Head>{['Music', 'Safari', 'Podcasts'].map((n, i) => <p key={n} className="m-row m-mix"><span>{n === 'Podcasts' ? <i className="m-podcasts" /> : <span className="m-live"><App name={n} /></span>}{n} <More /></span><Slider label={`Volume of ${n}`} max={200} middle value={m.volumes[i]} color={m.volumes[i] > 100 ? C.orange : undefined} set={(v) => set({ volumes: m.volumes.map((o, k) => (k === i ? v : o)) })} /><span className="m-strong">{m.volumes[i]}%</span></p>)}</>,
    Microphone: (m) => <><Head>Microphone</Head><p className="m-row m-vol"><Symbol d={S.mic} /><Slider label="Microphone level" value={m.muted ? 0 : m.mic} set={(mic) => set({ mic, muted: false })} /><span className="m-strong">{m.muted ? 0 : m.mic}%</span></p>{([['MacBook Pro Microphone', S.mic], ['AirPods Pro', PHONES]] as const).map(([n, d], i) => <button key={n} type="button" className="m-row m-output" onClick={() => set({ microphone: i })}><span><span className={`m-round ${m.microphone === i ? 'm-chosen' : ''}`}><Symbol d={d} /></span>{n}</span>{m.microphone === i && <Symbol d={S.check} size={12} />}</button>)}<p className="m-row m-last"><span>Mute every microphone</span><Switch label="Mute every microphone" on={m.muted} set={(muted) => set({ muted })} /></p></>,
  },
  keepAwake: {
    Overview: (m) => <div className="m-top m-one"><Ring track="currentColor" parts={m.awake === null ? [] : [{ from: 0, to: 100, c: C.orange }]}>{m.awake === null ? 'Off' : 'On'}</Ring></div>,
    Durations: (m) => <div className="m-menu">{['30 Minutes', '1 Hour', '2 Hours', '5 Hours', 'Until I Turn It Off'].map((n, i) => <button key={n} type="button" onClick={() => set({ awake: i })}>{m.awake === i && <Symbol d={S.check} size={11} />}{n}</button>)}</div>,
    Display: (m) => <><p className="m-row m-last"><span>Keep the display on too</span><Switch label="Keep the display on too" on={m.display} set={(display) => set({ display })} /></p><button type="button" className="m-wide" disabled={m.awake === null} onClick={() => set({ awake: null })}>Turn Off</button><p className="m-note">Closing the lid still puts the Mac to sleep.</p></>,
  },
  combined: { Readings: (m, r) => <>{([
    ['cpu', cpuRing(r), '1 min load', (r.cpu / 11.6).toFixed(2), 'Uptime', '4 days, 18 hr'], ['memory', memoryRing(r), 'Used of 36 GB', gb(r.memory * 0.36), 'Pressure', 'Normal'],
    ['network', <span className="m-arrows"><Glyph icon={INFO.network.icon} size={21} /></span>, 'Download', `${r.down.toFixed(1)} MB/s`, 'Upload', `${r.up.toFixed(1)} MB/s`],
    ['battery', <Ring track={C.green} parts={[{ from: 0, to: r.battery, c: C.green }]}>{Math.floor(r.battery)}%</Ring>, 'Charging', 'Full in 38 min', 'Maximum capacity', '91%'],
  ] as [Id, ReactNode, string, string, string, string][]).filter(([id]) => m.options[`combined ${id}`] !== false).map(([id, ring, a, av, b, bv]) => {
    const isOpen = m.section === id;
    return <div key={id} className={`m-block ${isOpen ? 'm-unfolded' : ''}`}><button type="button" aria-expanded={isOpen} onClick={() => set({ section: isOpen ? null : id })}>{ring}<span><b>{INFO[id].name} <Symbol d={isOpen ? 'M4 10 8 6l4 4' : S.down} size={11} /></b><span><small>{a}</small>{av}</span><span><small>{b}</small>{bv}</span></span></button>
      {isOpen && <>{VIEWS[id][id === 'battery' ? 'Charge history' : 'Usage history'](m, r)}<button type="button" className="m-wide" onClick={(e) => { e.stopPropagation(); turn(id, true); window.setTimeout(() => set({ open: id })); }}>Open {INFO[id].name}</button></>}</div>;
  })}</> },
};
const CORNER: Partial<Record<Id, string>> = { cpu: S.bars, gpu: S.bars, memory: S.bars, network: S.wifi, battery: S.bolt, sound: S.speaker, bluetooth: 'M5 5l6.5 6L8 14.5V1.5L11.5 5 5 11' };

export function Face({ h, m, s, size, numbers }: { h: number; m: number; s: number; size: number; numbers?: boolean }) {
  const hand = (turn: number, length: number, width: number, c = '#111') => <line x1="50" y1="50" x2="50" y2={50 - length} stroke={c} strokeWidth={width} strokeLinecap="round" transform={`rotate(${turn} 50 50)`} />;
  return <svg viewBox="0 0 100 100" width={size} height={size} aria-hidden="true"><circle cx="50" cy="50" r="49.300" fill="#fff" stroke="rgb(0 0 0 / .18)" />
    {[...Array(12)].map((_, i) => { const a = ((i + 1) * Math.PI) / 6; return numbers ? <text key={i} x={50 + 39 * Math.sin(a)} y={50 - 39 * Math.cos(a) + 4} textAnchor="middle" fontSize="11.500" fontWeight="600" fill="#111">{i + 1}</text> : <line key={i} x1="50" y1="7" x2="50" y2="12" stroke="#111" strokeWidth="2" transform={`rotate(${i * 30} 50 50)`} />; })}
    {hand((h % 12) * 30 + m / 2, 24, 4.600)}{hand(m * 6, 35, 3.600)}{hand(s * 6, 38, 1.400, '#ff9500')}<circle cx="50" cy="50" r="3.200" fill="#ff9500" /></svg>;
}

export default function Dropdown({ id, mac, picture }: { id: Id; mac: Mac; picture?: boolean }) {
  const r = mac.past[mac.past.length - 1], off = mac.hidden[id] ?? [], corner = CORNER[id];
  return (
    <div className="m-dropdown" inert={picture} style={mac.colors as CSSProperties}>
      <header>{corner ? <Symbol d={corner} size={16} /> : <span>{id === 'disk' && <Glyph icon={INFO.disk.icon} size={13} />}</span>}<b>{INFO[id].name}</b><button type="button" aria-label={`${INFO[id].name} settings`} onClick={() => { go(id); set({ open: null }); show('settings'); }}><Symbol d={S.gear} size={16} /></button></header>
      {parts(id, mac).filter((p) => !off.includes(p)).map((p) => <section key={p} className={p === 'Overview' ? 'm-first' : ''}>{VIEWS[id][p]?.(mac, r)}</section>)}
    </div>
  );
}
