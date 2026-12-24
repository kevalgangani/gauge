// Gauge's dropdowns, drawn live: the same numbers as the menu bar above them, on glass. Laid out like the app's.
import type { ReactNode } from 'react';

export type Readings = { cpu: number; memory: number; sensors: number; down: number; up: number; battery: number };
type Props = { now: Readings; past: Readings[] };

const C = { blue: 'var(--sys-blue)', red: 'var(--sys-red)', orange: 'var(--sys-orange)', purple: 'var(--sys-purple)', green: 'var(--sys-green)', cyan: 'var(--sys-cyan)' };

function Ring({ parts, children }: { parts: [number, string][]; children: ReactNode }) {
  let from = 0;
  return (
    <span className="live-ring">
      <svg viewBox="0 0 100 100" aria-hidden="true"><g fill="none" strokeWidth="13" transform="rotate(-90 50 50)">
        <circle cx="50" cy="50" r="42" stroke="currentColor" opacity=".12" />
        {parts.map(([share, color], i) => {
          const start = from; from += share;
          return <circle key={i} className="ease" cx="50" cy="50" r="42" stroke={color} pathLength="100" strokeDasharray={`${Math.max(0, share - 1.4)} 100`} strokeDashoffset={-start} />;
        })}
      </g></svg>
      <b>{children}</b>
    </span>
  );
}

function Graph({ lines, top, fill = true }: { lines: [number[], string][]; top: number; fill?: boolean }) {
  return (
    <svg className="live-graph" viewBox="0 0 300 64" preserveAspectRatio="none" aria-hidden="true">
      {lines.map(([values, color], i) => {
        const p = values.map((v, x) => [(x / (values.length - 1)) * 300, 62 - Math.min(1, v / top) * 58]);
        const d = p.map(([x, y], n) => (n ? `C${(p[n - 1][0] + x) / 2} ${p[n - 1][1]} ${(p[n - 1][0] + x) / 2} ${y} ${x} ${y}` : `M${x} ${y}`)).join('');
        return <g key={i}>{fill && <path d={`${d}L300 64L0 64Z`} fill={color} opacity=".22" />}<path d={d} fill="none" stroke={color} strokeWidth="1.8" vectorEffect="non-scaling-stroke" /></g>;
      })}
    </svg>
  );
}

const Row = ({ dot, name, value }: { dot?: string; name: ReactNode; value: ReactNode }) => <p className="live-row"><span>{dot && <i style={{ background: dot }} />}{name}</span><b>{value}</b></p>;
const Part = ({ title, children }: { title: string; children: ReactNode }) => <section><h3>{title}</h3>{children}</section>;
const Facts = ({ facts }: { facts: [string, string][] }) => <dl className="live-facts">{facts.map(([value, name]) => <div key={name}><dd>{value}</dd><dt>{name}</dt></div>)}</dl>;

function Cpu({ now, past }: Props) {
  const user = now.cpu * 0.68;
  const cores = [1.9, 1.5, 1.2, 0.9, 1.6, 1.25, 1, 0.8, 0.62, 0.5, 0.4, 0.3, 0.22, 0.15];
  return <>
    <div className="live-top"><Ring parts={[[user, C.blue], [now.cpu - user, C.red]]}>{Math.round(now.cpu)}%</Ring>
      <Facts facts={[[(now.cpu / 11.6).toFixed(2), '1 min load'], ['4 days, 18 hr', 'Uptime'], ['14 cores', 'Apple M4 Max']]} /></div>
    <Part title="Usage history"><Graph top={80} lines={[[past.map((r) => r.cpu), C.red], [past.map((r) => r.cpu * 0.68), C.blue]]} /></Part>
    <Part title="Cores"><span className="live-cores">{cores.map((k, i) => <span key={i}><i className="ease" style={{ height: `${Math.min(100, now.cpu * k)}%`, background: i < 4 ? C.cyan : C.blue }} /></span>)}</span></Part>
    <Part title="Top processes"><Row name="Xcode" value={`${(now.cpu * 5.9).toFixed(1)}%`} /><Row name="Safari" value={`${(now.cpu * 1.6).toFixed(1)}%`} /><Row name="Photos" value={`${(now.cpu * 0.9).toFixed(1)}%`} /></Part>
  </>;
}

function Memory({ now, past }: Props) {
  const gb = (share: number) => `${(36 * share * now.memory / 100).toFixed(1)} GB`;
  return <>
    <div className="live-top"><Ring parts={[[now.memory * 0.56, C.blue], [now.memory * 0.14, C.orange], [now.memory * 0.3, C.purple]]}>{Math.round(now.memory)}%</Ring>
      <Facts facts={[[gb(1), 'Used of 36 GB'], ['Normal', 'Pressure'], ['0 bytes', 'Swap used']]} /></div>
    <Part title="Usage history"><Graph top={100} lines={[[past.map((r) => r.memory), C.purple], [past.map((r) => r.memory * 0.7), C.orange], [past.map((r) => r.memory * 0.56), C.blue]]} /></Part>
    <Part title="Breakdown"><Row dot={C.blue} name="App" value={gb(0.56)} /><Row dot={C.orange} name="Wired" value={gb(0.14)} /><Row dot={C.purple} name="Compressed" value={gb(0.3)} /><Row dot="currentColor" name="Free" value={`${(36 * (1 - now.memory / 100)).toFixed(1)} GB`} /></Part>
  </>;
}

function Sensors({ now, past }: Props) {
  const degrees = (less: number) => `${Math.round(now.sensors - less)}°C`;
  const fan = Math.round(1350 + (now.sensors - 50) * 48);
  return <>
    <div className="live-top"><Ring parts={[[now.sensors, C.orange]]}>{Math.round(now.sensors)}°</Ring>
      <Facts facts={[['CPU die', 'Hottest sensor'], [`${fan.toLocaleString('en')} rpm`, 'Fastest fan'], [degrees(10), 'GPU average']]} /></div>
    <Part title="Temperature history"><Graph top={95} fill={false} lines={[[past.map((r) => r.sensors), C.orange], [past.map((r) => r.sensors - 10), C.purple]]} /></Part>
    <Part title="Temperatures"><Row name="CPU" value={degrees(3)} /><Row name="GPU" value={degrees(10)} /><Row name="Memory" value={degrees(15)} /><Row name="Storage" value={degrees(24)} /></Part>
  </>;
}

function Network({ now, past }: Props) {
  return <>
    <Facts facts={[[`↓ ${now.down.toFixed(1)} MB/s`, 'Download'], [`↑ ${now.up.toFixed(1)} MB/s`, 'Upload']]} />
    <Part title="Speed history"><Graph top={20} lines={[[past.map((r) => r.down), C.blue], [past.map((r) => r.up), C.red]]} /></Part>
    <Part title="Wi-Fi"><Row name="Local address" value="192.168.1.24" /><Row name="Router" value="192.168.1.1" /><Row name="VPN" value="Not connected" /></Part>
    <Part title="Top processes"><Row name="Safari" value={`${(now.down * 0.7).toFixed(1)} MB/s`} /><Row name="Music" value={`${(now.down * 0.2).toFixed(1)} MB/s`} /></Part>
  </>;
}

function Battery({ now }: Props) {
  return <>
    <div className="live-top"><Ring parts={[[now.battery, C.green]]}>{now.battery}%</Ring>
      <Facts facts={[['6 hr 40 min', 'Left'], ['91%', 'Maximum capacity'], ['Normal', 'Condition']]} /></div>
    <Part title="Power"><Row name="Cycles" value="212" /><Row name="Whole Mac" value={`${(6 + now.cpu / 6).toFixed(1)} W`} /></Part>
    <Part title="Using the most energy"><Row name="Xcode" value="High" /><Row name="Safari" value="Low" /></Part>
  </>;
}

const views: Record<string, (props: Props) => ReactNode> = { cpu: Cpu, memory: Memory, sensors: Sensors, network: Network, battery: Battery };

export default function Live({ id, name, ...props }: Props & { id: string; name: string }) {
  const View = views[id];
  return <div className="live"><h2>{name}</h2><View {...props} /></div>;
}
