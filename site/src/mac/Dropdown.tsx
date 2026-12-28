// Gauge's dropdowns, section by section as in the app: its spacings, text sizes, colours and words, with live readings.
import { type CSSProperties, type ReactNode, useState } from 'react';
import { CHARTS, colorKey, INFO, parts } from './info';
import { timeIn, turn } from './items';
import { Slider, Switch } from './parts';
import { degrees, go, type Id, type Mac, option, type Readings, set, show } from './store';
import {
  Arrow,
  Bars,
  Bolt,
  Check,
  Cube,
  Display,
  Down,
  Eject,
  Gear,
  Globe,
  Grid,
  Icon,
  Laptop,
  Lock,
  Mic,
  Mouse,
  Pods,
  Rack,
  Right,
  Ring,
  Round,
  Speaker,
  Up,
  Wifi,
} from './symbols';
import { ask, MenuButton, useMenu } from './ui';

const C = {
  blue: 'var(--m-blue)',
  red: 'var(--m-red)',
  orange: 'var(--m-orange)',
  purple: 'var(--m-purple)',
  green: 'var(--m-green)',
  cyan: 'var(--m-cyan)',
};
/** A chart colour: the one chosen in Settings, or its usual one. */
const k = (id: Id, name: string) =>
  `var(${colorKey(id, name)}, ${CHARTS[id]!.find(([n]) => n === name)![1]})`;
const asset = `${import.meta.env.BASE_URL.replace(/\/?$/, '/')}assets/apps/`;
const gb = (n: number) => `${n.toFixed(2)} GB`;
const speed = (n: number) => (n < 1 ? `${Math.round(n * 1000)} kB/s` : `${n.toFixed(1)} MB/s`);
const past = (m: Mac, key: keyof Readings, by = 1, plus = 0) =>
  m.past.map((p) => p[key] * by + plus);

export const App = ({ name, size = 20 }: { name: string; size?: number }) => (
  <span className="m-icon">
    <img src={`${asset}${name.toLowerCase()}.png`} width={size} height={size} alt="" />
  </span>
);
const Title = ({ children, right }: { children: ReactNode; right?: ReactNode }) => (
  <p className="m-head">
    <b>{children}</b>
    {right && <span>{right}</span>}
  </p>
);
const RANGES = ['Last 10 min', 'Last hour', 'Last 24 hours', 'Last 7 days', 'Last 30 days'];
const rangeOf = (m: Mac, id: Id) => (m.options[`range ${id}`] ?? 0) as number;
/** The menu of a graph's title: how far back it goes, and the history window. */
const Range = ({ id, m }: { id: Id; m: Mac }) => (
  <MenuButton
    label="How far back this graph goes"
    items={[
      ...RANGES.map((label, i) => ({
        label,
        on: rangeOf(m, id) === i,
        act: () => option(`range ${id}`, i),
      })),
      null,
      {
        label: 'Open in Window',
        act: () => {
          set({ history: id, open: null });
          show('history');
        },
      },
    ]}
  >
    {RANGES[rangeOf(m, id)]} <Down />
  </MenuButton>
);
/** A longer range is made from the live curve: more busy moments, closer together. */
export const stretch = (v: number[], range: number) =>
  range
    ? v.map((_, i) => {
        const n = v.length - 1,
          at = (i * [1, 1.9, 3.1, 4.3, 5.7][range] + range * 37) % (2 * n),
          x = at > n ? 2 * n - at : at,
          low = Math.floor(x),
          high = Math.min(n, low + 1);
        return v[low] + (v[high] - v[low]) * (x - low);
      })
    : v;
const Row = ({
  name,
  value,
  soft,
  tall,
}: {
  name: ReactNode;
  value: ReactNode;
  soft?: boolean;
  tall?: number;
}) => (
  <p className="m-row" style={tall ? { height: tall } : undefined}>
    <span>{name}</span>
    <span className={soft ? 'm-soft' : 'm-strong'}>{value}</span>
  </p>
);
const Legend = ({ of }: { of: [string | null, string, string][] }) => (
  <p className="m-legend">
    {of.map(([c, name, value]) => (
      <span key={name}>
        {c && <i className="m-dot" style={{ background: c }} />}
        <span className={c ? '' : 'm-soft'}>{name}</span>
        <span className="m-soft">{value}</span>
      </span>
    ))}
  </p>
);
const Bar = ({ part, c = C.blue }: { part: number; c?: string }) => (
  <span className="m-bar">
    <i style={{ width: `${part}%`, background: c }} />
  </span>
);
const Overview = ({ lead, facts }: { lead: ReactNode; facts: [ReactNode, string, string][] }) => (
  <div className="m-top">
    <div>{lead}</div>
    <ul className="m-facts">
      {facts.map(([icon, value, name]) => (
        <li key={name}>
          <i>{icon}</i>
          <span>
            <b>{value}</b>
            <small>{name}</small>
          </span>
        </li>
      ))}
    </ul>
  </div>
);

type Curve = { v: number[]; c: string; fill?: boolean };
/** A graph of 292 by 60 points. A mirrored one has its zero in the middle, any other two dashed lines above it. */
function Plot({
  lines,
  top,
  mirrored,
  range = 0,
}: {
  lines: Curve[];
  top: number;
  mirrored?: boolean;
  range?: number;
}) {
  const zero = mirrored ? 30 : 60;
  const curve = (v: number[]) =>
    v
      .map(
        (n, i) =>
          `${i ? 'L' : 'M'}${((i / (v.length - 1)) * 292).toFixed(1)} ${(zero - Math.min(1, Math.max(-1, n / top)) * zero).toFixed(1)}`,
      )
      .join('');
  return (
    <svg className="m-plot" viewBox="0 0 292 60" width="292" height="60" aria-hidden="true">
      {lines.map((l, i) => {
        const d = curve(stretch(l.v, range));
        return (
          <g key={i}>
            {l.fill !== false && (
              <path
                d={`${d}L292 ${zero}L0 ${zero}Z`}
                fill={`color-mix(in srgb, ${l.c} 30%, var(--m-back))`}
              />
            )}
            <path d={d} fill="none" stroke={l.c} strokeWidth="1.5" strokeLinejoin="round" />
          </g>
        );
      })}
      {!mirrored &&
        [0.5, 30].map((y) => (
          <line key={y} x2="292" y1={y} y2={y} stroke="var(--m-line)" strokeDasharray="2 3" />
        ))}
      <line x2="292" y1={mirrored ? 30 : 59.5} y2={mirrored ? 30 : 59.5} stroke="var(--m-line)" />
    </svg>
  );
}

const HELPERS: Record<string, string[]> = {
  Xcode: ['swift-frontend', 'Xcode', 'SourceKitService', '6 others'],
  Safari: ['Safari Networking', 'Web pages, 6', 'Safari'],
  Photos: ['Photos', 'photolibraryd'],
  Music: ['Music', 'AMPLibraryAgent'],
  Mail: ['Mail', 'Mail Web Content'],
};
/** Apps, busiest first. A click opens one: its processes, and what can be done with it. */
function Processes({
  columns,
  rows,
  note,
  m,
  plain,
}: {
  columns: string[];
  rows: [string, ...string[]][];
  note?: string;
  m: Mac;
  plain?: boolean;
}) {
  const [open, setOpen] = useState(''),
    [menu, openMenu] = useMenu(),
    shares = [0.432, 0.367, 0.143, 0.058];
  const part = (value: string, by: number) =>
    value.replace(/[\d.]+/, (n) => (+n * by).toFixed(n.split('.')[1]?.length ?? 0));
  const quit = (name: string) => {
      setOpen('');
      set((x) => ({ gone: [...x.gone, name] }));
    },
    force = (name: string) => {
      set({ open: null });
      show('settings');
      ask(
        `Force ${name} to quit?`,
        "You will lose any changes that aren't saved.",
        'Force Quit',
        () => quit(name),
      );
    };
  return (
    <>
      <div className={`m-processes ${columns.length > 1 ? 'm-both' : ''}`}>
        <p>
          <span>Process</span>
          {columns.map((c) => (
            <span key={c}>{c}</span>
          ))}
        </p>
        {rows
          .filter(([name]) => !m.gone.includes(name))
          .map(([name, ...values]) => {
            const isOpen = open === name,
              helpers = HELPERS[name];
            return (
              <div key={name} className={isOpen ? 'm-process-open' : ''}>
                <button
                  type="button"
                  aria-expanded={isOpen}
                  onClick={() => setOpen(isOpen ? '' : name)}
                  onContextMenu={(e) =>
                    openMenu(e, [
                      { label: 'Show', act: () => setOpen('') },
                      { label: 'Show in Finder', act: () => setOpen('') },
                      null,
                      { label: 'Quit', act: () => quit(name) },
                      { label: 'Force Quit…', act: () => force(name) },
                    ])
                  }
                >
                  <span>
                    {name === 'Mail' ? (
                      <span className="m-icon">
                        <i className="m-mail" />
                      </span>
                    ) : (
                      <App name={name} />
                    )}
                    {name}
                    {!plain && (isOpen ? <Up /> : <Down />)}
                  </span>
                  {values.map((v, i) => (
                    <b key={i}>{v}</b>
                  ))}
                </button>
                {isOpen && (
                  <>
                    <div className="m-helpers">
                      {helpers.map((h, i) => (
                        <p key={h}>
                          <span>{h}</span>
                          {values.map((v, n) => (
                            <span key={n}>
                              {part(
                                v,
                                helpers.length > 2
                                  ? shares[i] /
                                      shares.slice(0, helpers.length).reduce((x, y) => x + y)
                                  : [0.8, 0.2][i],
                              )}
                            </span>
                          ))}
                        </p>
                      ))}
                    </div>
                    <div className="m-actions">
                      <button type="button" onClick={() => setOpen('')}>
                        Show
                      </button>
                      <button type="button" onClick={() => setOpen('')}>
                        Show in Finder
                      </button>
                      <button type="button" onClick={() => quit(name)}>
                        Quit
                      </button>
                      <button type="button" onClick={() => force(name)}>
                        Force Quit
                      </button>
                    </div>
                  </>
                )}
              </div>
            );
          })}
      </div>
      {note && <p className="m-note">{note}</p>}
      {menu}
    </>
  );
}
/** A row that opens to more rows. */
function More({
  name,
  value,
  rows,
}: {
  name: ReactNode;
  value: ReactNode;
  rows: [string, string][];
}) {
  const [open, setOpen] = useState(false);
  return (
    <div className={open ? 'm-process-open' : ''}>
      <button type="button" className="m-row" aria-expanded={open} onClick={() => setOpen(!open)}>
        <span>
          {name}
          {open ? <Up /> : <Down />}
        </span>
        <span className="m-strong">{value}</span>
      </button>
      {open && (
        <div className="m-helpers m-flat">
          {rows.map(([n, v]) => (
            <p key={n}>
              <span>{n}</span>
              <span>{v}</span>
            </p>
          ))}
        </div>
      )}
    </div>
  );
}
const OTHERS = "Processes of other users and the system aren't shown.";
const shortcuts = (id: Id, m: Mac) =>
  m.apps[id]?.length ? (
    <>
      <Title>App shortcuts</Title>
      <div className="m-shortcuts">
        {m.apps[id]!.map((a) => (
          <App key={a} name={a} size={28} />
        ))}
      </div>
    </>
  ) : null;
const Related = ({
  icon,
  name,
  value,
  to,
}: {
  icon: string;
  name: string;
  value: string;
  to: Id;
}) => (
  <button
    type="button"
    className="m-row m-related"
    onClick={(e) => {
      e.stopPropagation();
      set({ open: to });
    }}
  >
    <span>
      <i>
        <Icon name={icon} />
      </i>
      {name}
      <Right />
    </span>
    <span className="m-strong">{value}</span>
  </button>
);

const cpuRing = (r: Readings, size?: number) => (
  <Ring
    size={size}
    parts={[
      { share: 0.286, c: C.cyan, fill: Math.min(1, r.cpu * 0.0175) },
      { share: 0.714, c: C.blue, fill: Math.min(1, r.cpu * 0.007) },
    ]}
  >
    {Math.round(r.cpu)}%
  </Ring>
);
const memoryRing = (r: Readings, size?: number) => (
  <Ring
    size={size}
    parts={[
      { share: r.memory / 100 - 0.35, c: k('memory', 'App') },
      { share: 0.11, c: k('memory', 'Wired') },
      { share: 0.24, c: k('memory', 'Compressed') },
    ]}
  >
    {Math.round(r.memory)}%
  </Ring>
);
const simple = (part: number, c: string, text: ReactNode, size?: number) => (
  <Ring size={size} parts={[{ share: part / 100, c }]} rest={c}>
    {text}
  </Ring>
);
const Devices = ({
  of,
  chosen,
  choose,
}: {
  of: [string, ReactNode][];
  chosen: number;
  choose: (i: number) => void;
}) => (
  <div className="m-devices">
    {of.map(([n, icon], i) => (
      <button key={n} type="button" onClick={() => choose(i)}>
        <span className={`m-round ${chosen === i ? 'm-chosen' : ''}`}>{icon}</span>
        {n}
        {chosen === i && <Check />}
      </button>
    ))}
  </div>
);

const from = (zone: string, now: number) => {
  const at = (timeZone?: string) =>
    Date.parse(`${new Date(now).toLocaleString('en-US', { timeZone, hourCycle: 'h23' })} UTC`);
  return Math.round((at(zone) - at()) / 900000) / 4;
};
const week = (d: Date) => {
  const first = new Date(d.getFullYear(), 0, 1);
  return Math.min(
    52,
    Math.ceil(((d.getTime() - first.getTime()) / 86400000 + first.getDay() + 1) / 7),
  );
};
/** An app's volume. A click opens it: mute, hide, and where it plays. */
function Volume({ name, m }: { name: string; m: Mac }) {
  const [open, setOpen] = useState(false),
    v = m.volumes[name],
    put = (volume: number) => set({ volumes: { ...m.volumes, [name]: volume } }),
    through = (m.options[`plays ${name}`] ?? 0) as number;
  return (
    <div className={open ? 'm-process-open' : ''}>
      <p>
        <button type="button" aria-expanded={open} onClick={() => setOpen(!open)}>
          {name === 'Podcasts' ? (
            <span className="m-icon">
              <i className="m-podcasts" />
            </span>
          ) : (
            <span className="m-live">
              <App name={name} />
            </span>
          )}
          {name}
          {open ? <Up /> : <Down />}
        </button>
        <Slider
          label={`Volume of ${name}`}
          max={200}
          middle
          value={v}
          color={v > 100 ? C.orange : undefined}
          set={put}
        />
        <b>{v}%</b>
      </p>
      {open && (
        <>
          <div className="m-actions">
            <button
              type="button"
              onClick={() => {
                option(`was ${name}`, v || ((m.options[`was ${name}`] ?? 100) as number));
                put(v ? 0 : ((m.options[`was ${name}`] ?? 100) as number));
              }}
            >
              {v ? 'Mute' : 'Unmute'}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                set((x) => ({ gone: [...x.gone, `volume ${name}`] }));
              }}
            >
              Hide
            </button>
          </div>
          <small>Play through</small>
          <div className="m-through">
            {['Default Output', 'AirPods Pro', 'MacBook Pro Speakers', 'Studio Display'].map(
              (o, i) => (
                <button
                  key={o}
                  type="button"
                  aria-pressed={through === i}
                  onClick={() => option(`plays ${name}`, i)}
                >
                  <i>{[<Speaker />, <Icon name="headphones" />, <Laptop />, <Display />][i]}</i>
                  {o}
                  {through === i && <Check />}
                </button>
              ),
            )}
          </div>
          <div className="m-actions">
            <button
              type="button"
              disabled={v === 100 && !through}
              onClick={() => {
                put(100);
                option(`plays ${name}`, 0);
              }}
            >
              Reset to 100% and Default Output
            </button>
          </div>
        </>
      )}
    </div>
  );
}
function Calendar({ m }: { m: Mac }) {
  const [shift, setShift] = useState(0),
    today = new Date(m.now),
    first = new Date(today.getFullYear(), today.getMonth() + shift, 1),
    start = (m.options.week ?? 0) as number,
    lead = (first.getDay() - start + 7) % 7,
    length = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
  const days = Array.from(
    { length: Math.ceil((lead + length) / 7) * 7 },
    (_, i) => new Date(first.getFullYear(), first.getMonth(), i - lead + 1),
  );
  return (
    <>
      <p className="m-month">
        <b>{first.toLocaleDateString('en-US', { month: 'long', year: 'numeric' })}</b>
        <span>
          <button type="button" aria-label="Previous month" onClick={() => setShift(shift - 1)}>
            <Right big left />
          </button>
          <button type="button" className="m-today-button" onClick={() => setShift(0)}>
            Today
          </button>
          <button type="button" aria-label="Next month" onClick={() => setShift(shift + 1)}>
            <Right big />
          </button>
        </span>
      </p>
      <div className="m-calendar">
        {Array.from({ length: 7 }, (_, i) => (i + start) % 7).map((d) => (
          <small key={d} className={d === today.getDay() && !shift ? 'm-now' : ''}>
            {'SMTWTFS'[d]}
          </small>
        ))}
        {days.map((d) => (
          <span key={d.getTime()}>
            <i
              className={
                d.toDateString() === today.toDateString()
                  ? 'm-today'
                  : d.getMonth() !== first.getMonth()
                    ? 'm-other'
                    : d.getDay() % 6 === 0
                      ? 'm-weekend'
                      : ''
              }
            >
              {d.getDate()}
            </i>
          </span>
        ))}
      </div>
    </>
  );
}

type Part = (m: Mac, r: Readings) => ReactNode;
const VIEWS: Record<Id, Record<string, Part>> = {
  cpu: {
    Overview: (_, r) => (
      <Overview
        lead={cpuRing(r)}
        facts={[
          [<Icon name="load" />, r.load.toFixed(2), '1 min load'],
          [<Round kind="clock" />, '4 days, 18 hr', 'Uptime'],
          [<Icon name="cpu" />, '14 cores', 'Apple M4 Max'],
        ]}
      />
    ),
    'Usage history': (m, r) => (
      <>
        <Title right={<Range id="cpu" m={m} />}>Usage history</Title>
        <Plot
          range={rangeOf(m, 'cpu')}
          top={100}
          lines={[
            { v: past(m, 'cpu'), c: k('cpu', 'System') },
            { v: past(m, 'cpu', 0.69), c: k('cpu', 'User') },
          ]}
        />
        <Legend
          of={[
            [k('cpu', 'System'), 'System', `${Math.round(r.cpu / 3)}%`],
            [k('cpu', 'User'), 'User', `${Math.round((r.cpu * 2) / 3)}%`],
            [null, 'Idle', `${100 - Math.round(r.cpu)}%`],
          ]}
        />
      </>
    ),
    GPU: (_, r) => <Related to="gpu" icon="gpu" name="GPU" value={`${Math.round(r.gpu)}%`} />,
    Cores: (m, r) => (
      <>
        <Title>Cores</Title>
        <div className={`m-cores ${m.options.cores ? 'm-grouped' : ''}`}>
          {[2.4, 1.9, 1.5, 1.2, 1.6, 1.3, 1, 0.8, 0.7, 0.5, 0.4, 0.3, 0.2, 0.2].map((own, i) => (
            <span key={i} className={i === 4 ? 'm-apart' : ''}>
              <i
                style={{
                  height: `${Math.min(100, r.cpu * own)}%`,
                  background: i < 4 ? C.cyan : C.blue,
                }}
              />
            </span>
          ))}
        </div>
        <Legend
          of={[
            [C.cyan, '4 Efficiency', `${Math.round(r.cpu * 1.75)}%`],
            [C.blue, '10 Performance', `${Math.round(r.cpu * 0.7)}%`],
          ]}
        />
      </>
    ),
    'Load average': (m, r) => (
      <>
        <Title right={<Range id="cpu" m={m} />}>Load average</Title>
        <Plot
          range={rangeOf(m, 'cpu')}
          top={14}
          lines={[
            { v: past(m, 'load'), c: k('cpu', '1 min'), fill: false },
            {
              v: m.past.map((_, i) => 2.56 + 1.9 * Math.exp(-(((1 - i / 149 - 0.36) / 0.14) ** 2))),
              c: k('cpu', '5 min'),
              fill: false,
            },
            {
              v: m.past.map((_, i) => 2.81 + 0.5 * Math.exp(-(((1 - i / 149 - 0.4) / 0.16) ** 2))),
              c: k('cpu', '15 min'),
              fill: false,
            },
          ]}
        />
        <Legend
          of={[
            [k('cpu', '1 min'), '1 min', r.load.toFixed(2)],
            [k('cpu', '5 min'), '5 min', '2.56'],
            [k('cpu', '15 min'), '15 min', '2.81'],
          ]}
        />
      </>
    ),
    'Top processes': (m, r) => (
      <>
        <Title>Top processes</Title>
        <Processes
          m={m}
          columns={['CPU']}
          rows={(
            [
              ['Xcode', `${(r.cpu * 5.917).toFixed(1)}%`],
              ['Safari', `${(r.cpu * 1.608).toFixed(1)}%`],
              ['Photos', `${(r.cpu * 0.8875).toFixed(1)}%`],
              ['Music', `${(r.cpu * 0.2667).toFixed(1)}%`],
            ] as [string, string][]
          ).slice(0, (m.options['cpu rows'] ?? 5) as number)}
          note={OTHERS}
        />
      </>
    ),
    'App shortcuts': (m) => shortcuts('cpu', m),
  },
  gpu: {
    Overview: (_, r) => (
      <Overview
        lead={simple(r.gpu, C.purple, `${Math.round(r.gpu)}%`)}
        facts={[
          [<Cube />, `${Math.round(r.gpu * 0.94)}%`, 'Renderer'],
          [<Grid />, `${Math.round(r.gpu * 0.53)}%`, 'Tiler'],
          [<Icon name="gpu" />, '32 cores', 'Apple M4 Max'],
        ]}
      />
    ),
    'Usage history': (m) => (
      <>
        <Title right={<Range id="gpu" m={m} />}>Usage history</Title>
        <Plot
          range={rangeOf(m, 'gpu')}
          top={100}
          lines={[{ v: past(m, 'gpu'), c: k('gpu', 'Usage') }]}
        />
      </>
    ),
    Details: (m) => (
      <>
        <Title>Details</Title>
        <Row name="Temperature" value={degrees(52, m)} />
        <Row name="Memory in use" value="3.92 GB" />
      </>
    ),
    'App shortcuts': (m) => shortcuts('gpu', m),
  },
  memory: {
    Overview: (_, r) => (
      <Overview
        lead={memoryRing(r)}
        facts={[
          [<Icon name="memory" />, gb(r.memory * 0.36), 'Used of 36 GB'],
          [<Icon name="load" />, 'Normal', 'Pressure'],
          [<Round kind="swap" />, '0 bytes', 'Swap used'],
        ]}
      />
    ),
    'Usage history': (m) => (
      <>
        <Title right={<Range id="memory" m={m} />}>Usage history</Title>
        <Plot
          range={rangeOf(m, 'memory')}
          top={100}
          lines={[
            { v: past(m, 'memory'), c: k('memory', 'Compressed') },
            { v: past(m, 'memory', 1, -24), c: k('memory', 'Wired') },
            { v: past(m, 'memory', 1, -35), c: k('memory', 'App') },
          ]}
        />
      </>
    ),
    Breakdown: (_, r) => {
      const all = [
        ['App', k('memory', 'App'), r.memory - 35],
        ['Wired', k('memory', 'Wired'), 11],
        ['Compressed', k('memory', 'Compressed'), 24],
        ['Free', '#808080', 100 - r.memory],
      ] as const;
      return (
        <>
          <Title>Breakdown</Title>
          <span className="m-parts">
            {all.slice(0, 3).map(([n, c, v]) => (
              <i key={n} style={{ width: `${v}%`, background: c }} />
            ))}
          </span>
          {all.map(([n, c, v]) => (
            <Row
              key={n}
              name={
                <>
                  <i className="m-dot" style={{ background: c, marginRight: 3 }} />
                  {n}
                </>
              }
              value={gb(v * 0.36)}
            />
          ))}
        </>
      );
    },
    Pages: () => (
      <>
        <Title>Pages</Title>
        <p className="m-row m-pair">
          <span>Page-ins</span>
          <b>0/s</b>
          <span>Page-outs</span>
          <b>0/s</b>
        </p>
      </>
    ),
    'Top processes': (m) => (
      <>
        <Title>Top processes</Title>
        <Processes
          m={m}
          columns={['Memory']}
          rows={(
            [
              ['Xcode', '6.42 GB'],
              ['Safari', '3.18 GB'],
              ['Photos', '1.94 GB'],
              ['Music', '419.8 MB'],
            ] as [string, string][]
          ).slice(0, (m.options['memory rows'] ?? 5) as number)}
          note={OTHERS}
        />
      </>
    ),
    'App shortcuts': (m) => shortcuts('memory', m),
  },
  disk: {
    Overview: (_, r) => (
      <Overview
        lead={simple(62, k('disk', 'Used'), '62%')}
        facts={[
          [<Icon name="disk" />, '382 GB', 'Free of 995 GB'],
          [<Round kind="down" />, speed(r.read), 'Read'],
          [<Round kind="up" />, speed(r.write), 'Write'],
        ]}
      />
    ),
    Activity: (m) => (
      <>
        <Title right={<Range id="disk" m={m} />}>Activity</Title>
        <Plot
          range={rangeOf(m, 'disk')}
          mirrored
          top={19.4}
          lines={[
            { v: past(m, 'read'), c: k('disk', 'Read') },
            { v: past(m, 'write', -1), c: k('disk', 'Write') },
          ]}
        />
        <Legend
          of={[
            [k('disk', 'Read'), 'Read', 'peak 19.4 MB/s'],
            [k('disk', 'Write'), 'Write', 'peak 5.4 MB/s'],
          ]}
        />
      </>
    ),
    Disks: (m) => (
      <>
        <Title>Disks</Title>
        <div className="m-disks">
          {(
            [
              [
                'Macintosh HD',
                '382 GB free',
                61.6,
                'Internal',
                '613 GB of 995 GB used',
                k('disk', 'Used'),
              ],
              ['Backup', '140 GB free', 93, 'External', '1.86 TB of 2 TB used', C.red],
              [
                'Studio NAS',
                '2.9 TB free',
                63.8,
                'Network',
                '5.1 TB of 8 TB used',
                k('disk', 'Used'),
              ],
            ] as const
          )
            .filter(
              ([n, , , kind]) =>
                !m.gone.includes(n) &&
                !(m.hidden.disk ?? []).includes(
                  kind === 'Network'
                    ? 'Network disks'
                    : kind === 'External'
                      ? 'Removable disks'
                      : '',
                ),
            )
            .map(([n, free, p, kind, used, c]) => (
              <div key={n}>
                <p className="m-row">
                  <span>
                    <i>{kind === 'Network' ? <Rack /> : <Icon name="disk" />}</i>
                    {n}
                    {kind !== 'Internal' && (
                      <button
                        type="button"
                        aria-label={`Eject ${n}`}
                        onClick={() => set((x) => ({ gone: [...x.gone, n] }))}
                      >
                        <Eject />
                      </button>
                    )}
                  </span>
                  <span className="m-strong">{free}</span>
                </p>
                <Bar part={p} c={c} />
                <p className="m-ends">
                  <span>{kind}</span>
                  <span>{used}</span>
                </p>
              </div>
            ))}
        </div>
      </>
    ),
    'Not mounted': () => (
      <>
        <Title>Not mounted</Title>
        <Row name="Archive" value="500 GB" soft />
      </>
    ),
    'App shortcuts': (m) => shortcuts('disk', m),
  },
  sensors: {
    Overview: (m, r) => (
      <Overview
        lead={simple(r.sensors - 12, C.orange, degrees(r.sensors, m).slice(0, -1))}
        facts={[
          [<Icon name="sensors" />, 'CPU die', 'Hottest sensor'],
          [
            <Icon name="fans" />,
            `${Math.round(1994 + Math.max(0, r.sensors - 62) * 95).toLocaleString('en')} rpm`,
            'Fastest fan',
          ],
          [<Icon name="gpu" />, degrees(r.sensors - 10, m), 'GPU average'],
        ]}
      />
    ),
    'Temperature history': (m, r) => (
      <>
        <Title right={<Range id="sensors" m={m} />}>Temperature history</Title>
        <Plot
          range={rangeOf(m, 'sensors')}
          top={86}
          lines={[
            { v: past(m, 'sensors', 1, -20), c: k('sensors', 'Temperature'), fill: false },
            { v: past(m, 'sensors', 1, -23), c: C.blue, fill: false },
            { v: past(m, 'sensors', 1, -30), c: C.purple, fill: false },
          ]}
        />
        <Legend
          of={[
            [k('sensors', 'Temperature'), 'Hottest', degrees(r.sensors, m)],
            [C.blue, 'CPU', degrees(r.sensors - 3, m)],
            [C.purple, 'GPU', degrees(r.sensors - 10, m)],
          ]}
        />
      </>
    ),
    'Fan history': (m) => {
      const rpm = (base: number) => m.past.map((p) => base + Math.max(0, p.sensors - 62) * 95);
      return (
        <>
          <Title right={<Range id="sensors" m={m} />}>Fan history</Title>
          <Plot
            range={rangeOf(m, 'sensors')}
            top={5777}
            lines={[
              { v: rpm(1860), c: C.blue, fill: false },
              { v: rpm(1994), c: C.orange, fill: false },
            ]}
          />
          <Legend
            of={[
              [C.blue, 'Fan 1', '1,860 rpm'],
              [C.orange, 'Fan 2', '1,994 rpm'],
            ]}
          />
        </>
      );
    },
    Fans: () => (
      <>
        <Title right="1,350 to 5,777 rpm">Fans</Title>
        {(
          [
            ['Fan 1', 12, '1,860 rpm'],
            ['Fan 2', 15, '1,994 rpm'],
          ] as const
        ).map(([n, p, v]) => (
          <p key={n} className="m-row m-fan">
            <span>{n}</span>
            <Bar part={p} />
            <span className="m-strong">{v}</span>
          </p>
        ))}
      </>
    ),
    Temperatures: (m, r) => {
      const has = (n: string) => m.options[`sensor ${n}`] !== false,
        say = (n: string) => <span style={{ letterSpacing: '-.28px' }}>{n}</span>;
      return (
        <>
          <Title>Temperatures</Title>
          {has('CPU') && (
            <More
              name={say('CPU, average of 3 sensors')}
              value={degrees(r.sensors - 3, m)}
              rows={[
                ['CPU die 1', degrees(r.sensors, m)],
                ['CPU die 2', degrees(r.sensors - 3, m)],
                ['CPU die 3', degrees(r.sensors - 6, m)],
              ]}
            />
          )}
          {has('GPU') && (
            <More
              name={say('GPU, average of 2 sensors')}
              value={degrees(r.sensors - 10, m)}
              rows={[
                ['GPU die 1', degrees(r.sensors - 9, m)],
                ['GPU die 2', degrees(r.sensors - 11, m)],
              ]}
            />
          )}
          {has('Memory') && <Row name="Memory" value={degrees(47, m)} />}
          {has('Storage') && <Row name="Storage" value={degrees(38, m)} />}
          {has('Battery') && <Row name="Battery" value={degrees(31, m)} />}
        </>
      );
    },
    'App shortcuts': (m) => shortcuts('sensors', m),
  },
  network: {
    Overview: (_, r) => (
      <Overview
        lead={
          <div className="m-net">
            {(
              [
                [r.down, 'Download', C.blue],
                [r.up, 'Upload', C.red],
              ] as const
            ).map(([v, n, c], i) => (
              <p key={n}>
                <i style={{ color: c }}>
                  <Arrow up={i === 1} />
                </i>
                <span>
                  <b>{speed(v)}</b>
                  <small>{n}</small>
                </span>
              </p>
            ))}
          </div>
        }
        facts={[
          [<Wifi />, 'Wi-Fi (en0)', 'Connection'],
          [<Lock />, 'Not connected', 'VPN'],
          [<Globe />, '192.168.1.42', 'Local IP'],
        ]}
      />
    ),
    'Usage history': (m) => (
      <>
        <Title right={<Range id="network" m={m} />}>Usage history</Title>
        <Plot
          range={rangeOf(m, 'network')}
          mirrored={!m.options['network graph']}
          top={m.options['network graph'] ? 18 : 16.8}
          lines={[
            { v: past(m, 'down'), c: k('network', 'Download') },
            { v: past(m, 'up', m.options['network graph'] ? 1 : -1), c: k('network', 'Upload') },
          ]}
        />
        <Legend
          of={[
            [k('network', 'Download'), 'Down', 'peak 16.6 MB/s'],
            [k('network', 'Upload'), 'Up', 'peak 1.8 MB/s'],
          ]}
        />
      </>
    ),
    Interfaces: (m, r) => (
      <>
        <Title>Interfaces</Title>
        <More
          name={
            <>
              Wi-Fi <span className="m-soft">(en0)</span>
            </>
          }
          value={
            <span style={{ letterSpacing: '-.45px' }}>
              {speed(r.down)} down, {speed(r.up)} up
            </span>
          }
          rows={[
            ['Router', '192.168.1.1'],
            ['Downloaded', '6.18 GB'],
            ['Uploaded', '800.4 MB'],
          ]}
        />
        {m.options['network all'] !== false && <Row name="VPN" value="Not connected" soft />}
      </>
    ),
    Addresses: () => (
      <>
        <Title>Addresses</Title>
        <More
          name="Local IP"
          value={<span style={{ fontVariantNumeric: 'normal' }}>192.168.1.42</span>}
          rows={[
            ['Wi-Fi (en0)', '192.168.1.42'],
            ['IPv6', 'fe80::1c2a:9ff:fe31:42'],
          ]}
        />
      </>
    ),
    'Public address': (m) =>
      m.options['network options 1 0'] ? (
        <>
          <Title>Public address</Title>
          <Row name="Public IP" value="203.0.113.42" />
        </>
      ) : null,
    'This session': () => (
      <>
        <Title>This session</Title>
        <p className="m-row m-pair">
          <span>Downloaded</span>
          <b>6.18 GB</b>
          <span>Uploaded</span>
          <b>800.4 MB</b>
        </p>
      </>
    ),
    'Top processes': (m, r) => (
      <>
        <Title>Top processes</Title>
        <Processes
          m={m}
          plain
          columns={['Down', 'Up']}
          rows={
            [
              ['Safari', speed(r.down * 0.8214), '310 kB/s'],
              ['Photos', speed(r.down * 0.131), '840 kB/s'],
              ['Mail', '380 kB/s', '50 kB/s'],
              ['Music', '90 kB/s', '0 kB/s'],
            ] as [string, string, string][]
          }
        />
      </>
    ),
    'App shortcuts': (m) => shortcuts('network', m),
  },
  battery: {
    Overview: (_, r) => (
      <div className="m-batt">
        <svg width="104" height="48" viewBox="0 0 104 48" aria-hidden="true">
          <rect
            x="1.5"
            y="1.5"
            width="94"
            height="45"
            rx="10.500"
            fill="none"
            stroke="var(--m-soft)"
            strokeWidth="3"
          />
          <path
            d="M99 16.500H100.200A3.300 3.300 0 0 1 103.500 19.800V28.200A3.300 3.300 0 0 1 100.200 31.500H99Z"
            fill="var(--m-soft)"
          />
          <rect x="5.500" y="5.500" width={r.battery * 0.86} height="37" rx="7" fill={C.green} />
          <path
            d="M53.500 10.500 37.500 26.500H46.800L43.200 38.500 58.500 22H49.500Z"
            fill="currentColor"
            stroke="var(--m-back)"
            strokeWidth="3"
            strokeLinejoin="round"
            paintOrder="stroke"
          />
        </svg>
        <p>
          <b>{Math.floor(r.battery)}%</b>
          <span>Charging</span>
          <small>Full in 38 min</small>
        </p>
      </div>
    ),
    'Charge history': (m, r) => (
      <>
        <Title right={<Range id="battery" m={m} />}>Charge history</Title>
        <Plot
          range={rangeOf(m, 'battery')}
          top={100}
          lines={[{ v: past(m, 'battery'), c: k('battery', 'Charge') }]}
        />
        <Legend of={[[k('battery', 'Charge'), 'Charge', `${Math.floor(r.battery)}%`]]} />
      </>
    ),
    Health: (m) => (
      <>
        <Title>Health</Title>
        <Row name="Condition" value="Normal" />
        <Row name="Maximum capacity" value="91%" />
        <Row name="Cycle count" value="175" />
        <Row name="Temperature" value={degrees(31, m)} />
      </>
    ),
    Power: (_, r) => (
      <>
        <Title>Power</Title>
        <Row name="Source" value="140 W adapter" />
        <Row name="Charging at" value="24.6 W" />
        <Row name="Whole Mac" value={`${(22.06 + r.cpu * 0.31).toFixed(1)} W`} />
      </>
    ),
    'Energy use': (m, r) => (
      <>
        <Title>Energy use</Title>
        <Processes
          m={m}
          columns={['Power']}
          rows={[
            ['Xcode', `${(r.cpu * 0.3921).toFixed(2)} W`],
            ['Safari', '2.26 W'],
            ['Photos', '0.84 W'],
            ['Music', '0.31 W'],
          ]}
          note="Processor energy of your own processes. The display, graphics and system processes aren't counted, so this doesn't add up to what the whole Mac uses."
        />
      </>
    ),
    Devices: () => <Related to="bluetooth" icon="bluetooth" name="Bluetooth" value="2 devices" />,
    'App shortcuts': (m) => shortcuts('battery', m),
  },
  bluetooth: {
    'App shortcuts': (m) => shortcuts('bluetooth', m),
    Devices: () => (
      <>
        {(
          [
            [
              'AirPods Pro',
              <Pods />,
              [
                ['Left', 68],
                ['Right', 67],
              ],
            ],
            ['Magic Mouse', <Mouse />, [['Battery', 50]]],
          ] as [string, ReactNode, [string, number][]][]
        ).map(([n, icon, rows]) => (
          <div key={n} className="m-device">
            <p>
              <span className="m-round">{icon}</span>
              <b>{n}</b>
              <span className="m-soft">Connected</span>
            </p>
            {rows.map(([name, v]) => (
              <p key={name}>
                <span>{name}</span>
                <Bar part={v} c={C.green} />
                <b>{v}%</b>
              </p>
            ))}
          </div>
        ))}
      </>
    ),
  },
  clock: {
    Overview: (m) => {
      const d = new Date(m.now),
        [time, half] = d
          .toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' })
          .split(/\s/);
      return (
        <div className="m-now-time">
          {m.options['clock top'] ? (
            <Ring
              parts={[{ share: (d.getHours() + d.getMinutes() / 60) / 24, c: k('clock', 'Today') }]}
              rest={k('clock', 'Today')}
            >
              {time}
            </Ring>
          ) : (
            <Face h={d.getHours()} m={d.getMinutes()} s={d.getSeconds()} />
          )}
          <p>
            <b>
              {time}
              <small>{half}</small>
            </b>
            <strong>{d.toLocaleDateString('en-US', { weekday: 'long' })}</strong>
            <span>
              {d.toLocaleDateString('en-US', { month: 'long', day: 'numeric' })}, week {week(d)}
            </span>
          </p>
        </div>
      );
    },
    Calendar: (m) => <Calendar m={m} />,
    'World clocks': (m) =>
      m.cities.length ? (
        <>
          <Title>World clocks</Title>
          {m.options['clock cities'] ? (
            <div className="m-face-cities">
              {m.cities.map((c) => {
                const at = new Date(m.now + from(c.zone, m.now) * 3600000),
                  h = at.getHours();
                return (
                  <span key={c.name}>
                    <Face
                      h={h}
                      m={at.getMinutes()}
                      s={0}
                      size={48}
                      plain
                      night={h < 7 || h >= 19}
                    />
                    <b>{c.name}</b>
                    <small>{timeIn(c.zone, m.now)}</small>
                  </span>
                );
              })}
            </div>
          ) : (
            <div className="m-cities">
              {m.cities.map((c) => {
                const hours = from(c.zone, m.now),
                  here = new Date(m.now),
                  there = new Date(m.now + hours * 3600000),
                  day = Math.sign(
                    new Date(there.toDateString()).getTime() -
                      new Date(here.toDateString()).getTime(),
                  ),
                  a = (((7 - hours) % 24) + 24) % 24,
                  spans =
                    a + 12 > 24
                      ? [
                          [0, a - 12],
                          [a, 24],
                        ]
                      : [[a, a + 12]],
                  now = here.getHours() + here.getMinutes() / 60;
                return (
                  <div key={c.name}>
                    <p>
                      <b>{c.name}</b>
                      <small>
                        {hours === 0
                          ? 'Same time'
                          : `${hours > 0 ? '+' : '-'}${Math.floor(Math.abs(hours))}${Math.abs(hours) % 1 ? `:${(Math.abs(hours) % 1) * 60}` : ''} hr`}
                        {day > 0 ? ', tomorrow' : day < 0 ? ', yesterday' : ''}
                      </small>
                      <b>{timeIn(c.zone, m.now).replace(' ', '\u202f')}</b>
                    </p>
                    <span className="m-day">
                      {spans.map(([x, y]) => (
                        <i
                          key={x}
                          style={{ left: `${(x / 24) * 100}%`, width: `${((y - x) / 24) * 100}%` }}
                        />
                      ))}
                      <em style={{ left: `${(now / 24) * 100}%` }} />
                    </span>
                  </div>
                );
              })}
            </div>
          )}
        </>
      ) : null,
    'App shortcuts': (m) => shortcuts('clock', m),
  },
  sound: {
    Output: (m) => (
      <div className="m-sound">
        <p className="m-vol">
          <i>
            <Speaker solid />
          </i>
          <Slider label="Volume" value={m.volume} set={(volume) => set({ volume })} />
          <b>{m.volume}%</b>
        </p>
        <Devices
          of={[
            ['AirPods Pro', <Icon name="headphones" />],
            ['MacBook Pro Speakers', <Laptop />],
            ['Studio Display', <Display />],
          ]}
          chosen={m.output}
          choose={(output) => set({ output })}
        />
      </div>
    ),
    'App volume': (m) => (
      <>
        <Title right="0 to 200%">App volume</Title>
        <div className="m-mix">
          {['Music', 'Safari', 'Podcasts']
            .filter((n) => !m.gone.includes(`volume ${n}`))
            .map((n) => (
              <Volume key={n} name={n} m={m} />
            ))}
        </div>
      </>
    ),
    Microphone: (m) => (
      <>
        <Title>Microphone</Title>
        <div className="m-sound">
          <p className="m-vol">
            <i>
              <Mic />
            </i>
            <Slider
              label="Microphone level"
              value={m.muted ? 0 : m.mic}
              set={(mic) => set({ mic, muted: false })}
            />
            <b>{m.muted ? 0 : m.mic}%</b>
          </p>
          <Devices
            of={[
              ['MacBook Pro Microphone', <Icon name="mic" />],
              ['AirPods Pro', <Icon name="headphones" />],
            ]}
            chosen={m.microphone}
            choose={(microphone) => set({ microphone })}
          />
          <p className="m-toggle">
            <span>Mute every microphone</span>
            <Switch label="Mute every microphone" on={m.muted} set={(muted) => set({ muted })} />
          </p>
        </div>
      </>
    ),
  },
  keepAwake: {
    Overview: (m) => (
      <div className="m-one">
        <Ring parts={m.awake === null ? [] : [{ share: 1, c: C.orange }]}>
          {m.awake === null ? 'Off' : 'On'}
        </Ring>
      </div>
    ),
    Durations: (m) => (
      <div className="m-menu">
        {['30 Minutes', '1 Hour', '2 Hours', '5 Hours', 'Until I Turn It Off'].map((n, i) => (
          <button key={n} type="button" onClick={() => set({ awake: i })}>
            {m.awake === i && <Check />}
            {n}
          </button>
        ))}
      </div>
    ),
    Display: (m) => (
      <div className="m-stay">
        <p className="m-toggle">
          <span>Keep the display on too</span>
          <Switch
            label="Keep the display on too"
            on={m.display}
            set={(display) => set({ display })}
          />
        </p>
        <button
          type="button"
          className="m-wide"
          disabled={m.awake === null}
          onClick={() => set({ awake: null })}
        >
          Turn Off
        </button>
        <p className="m-note">Closing the lid still puts the Mac to sleep.</p>
      </div>
    ),
  },
  combined: {
    Readings: (m, r) => (
      <>
        {(
          [
            [
              'cpu',
              cpuRing(r, 50),
              '1 min load',
              r.load.toFixed(2),
              'Uptime',
              '4 days, 18 hr',
              [
                ['Xcode', r.cpu * 5.917],
                ['Safari', r.cpu * 1.608],
                ['Photos', r.cpu * 0.8875],
              ],
            ],
            [
              'memory',
              memoryRing(r, 50),
              'Used of 36 GB',
              gb(r.memory * 0.36),
              'Pressure',
              'Normal',
            ],
            [
              'network',
              <span className="m-arrows">
                <Icon name="network" />
              </span>,
              'Download',
              speed(r.down),
              'Upload',
              speed(r.up),
            ],
            [
              'battery',
              simple(r.battery, C.green, `${Math.floor(r.battery)}%`, 50),
              'Charging',
              'Full in 38 min',
              'Maximum capacity',
              '91%',
            ],
            [
              'gpu',
              simple(r.gpu, C.purple, `${Math.round(r.gpu)}%`, 50),
              'Renderer',
              `${Math.round(r.gpu * 0.94)}%`,
              'Tiler',
              `${Math.round(r.gpu * 0.53)}%`,
            ],
            [
              'disk',
              simple(62, k('disk', 'Used'), '62%', 50),
              'Free of 995 GB',
              '382 GB',
              'Read',
              speed(r.read),
            ],
            [
              'sensors',
              simple(
                r.sensors - 12,
                k('sensors', 'Temperature'),
                degrees(r.sensors, m).slice(0, -1),
                50,
              ),
              'Hottest sensor',
              'CPU die',
              'Fastest fan',
              '1,994 rpm',
            ],
            [
              'bluetooth',
              <span className="m-arrows">
                <Icon name="bluetooth" />
              </span>,
              'AirPods Pro',
              '67%',
              'Magic Mouse',
              '50%',
            ],
            [
              'sound',
              simple(m.volume, '#ff2d55', `${m.volume}%`, 50),
              'Output',
              ['AirPods Pro', 'MacBook Pro Speakers', 'Studio Display'][m.output],
              'Microphone',
              m.muted ? 'Muted' : 'On',
            ],
            [
              'keepAwake',
              <Ring size={50} parts={m.awake === null ? [] : [{ share: 1, c: C.orange }]}>
                {m.awake === null ? 'Off' : 'On'}
              </Ring>,
              'Keep Awake',
              m.awake === null ? 'Off' : 'On',
              'Display',
              m.display ? 'Stays on' : 'Turns off',
            ],
          ] as [Id, ReactNode, string, string, string, string, [string, number][]?][]
        )
          .filter(([id]) => m.blocks.includes(id))
          .sort((a, b) => m.blocks.indexOf(a[0]) - m.blocks.indexOf(b[0]))
          .map(([id, ring, a, av, b, bv, busy]) => {
            const isOpen = m.section === id;
            return (
              <div key={id} className={`m-block ${isOpen ? 'm-unfolded' : ''}`}>
                <button
                  type="button"
                  aria-expanded={isOpen}
                  onClick={() => set({ section: isOpen ? null : id })}
                >
                  {ring}
                  <span>
                    <b>
                      {INFO[id].name}
                      {isOpen ? <Up /> : <Down />}
                    </b>
                    <span>
                      <small>{a}</small>
                      {av}
                    </span>
                    <span>
                      <small>{b}</small>
                      {bv}
                    </span>
                  </span>
                </button>
                {isOpen && (
                  <div className="m-more">
                    {VIEWS[id][
                      (
                        {
                          battery: 'Charge history',
                          disk: 'Activity',
                          sensors: 'Temperature history',
                          bluetooth: 'Devices',
                          sound: 'App volume',
                          keepAwake: 'Durations',
                        } as Partial<Record<Id, string>>
                      )[id] ?? 'Usage history'
                    ](m, r)}
                    {busy && (
                      <div className="m-brief">
                        {busy.map(([n, v]) => (
                          <p key={n}>
                            <span>{n}</span>
                            <b>{v.toFixed(1)}%</b>
                          </p>
                        ))}
                      </div>
                    )}
                    <button
                      type="button"
                      className="m-wide"
                      onClick={(e) => {
                        e.stopPropagation();
                        turn(id, true);
                        window.setTimeout(() => set({ open: id }));
                      }}
                    >
                      Open {INFO[id].name}
                    </button>
                  </div>
                )}
              </div>
            );
          })}
      </>
    ),
  },
};
const CORNER: Partial<Record<Id, ReactNode>> = {
  cpu: <Bars />,
  gpu: <Bars />,
  memory: <Bars />,
  disk: <Icon name="disk" />,
  network: <Wifi size={15.5} />,
  battery: <Bolt />,
  bluetooth: <Icon name="bluetooth" />,
  sound: <Speaker />,
};

export function Face({
  h,
  m,
  s,
  size = 92,
  plain,
  night,
}: {
  h: number;
  m: number;
  s: number;
  size?: number;
  plain?: boolean;
  night?: boolean;
}) {
  const ink = night ? '#fff' : '#000',
    hand = (angle: number, length: number, width: number, c = ink, back = 0) => (
      <line
        x1="46"
        y1={46 + back}
        x2="46"
        y2={46 - length}
        stroke={c}
        strokeWidth={width}
        strokeLinecap="round"
        transform={`rotate(${angle} 46 46)`}
      />
    );
  return (
    <svg className="m-face" viewBox="0 0 92 92" width={size} height={size} aria-hidden="true">
      <circle
        cx="46"
        cy="46"
        r="45.500"
        fill={night ? '#1c1c1e' : '#fff'}
        stroke="rgb(0 0 0 / .18)"
      />
      {[...Array(12)].map((_, i) => {
        const a = ((i + 1) * Math.PI) / 6;
        return plain ? (
          <line
            key={i}
            x1="46"
            y1="5"
            x2="46"
            y2="11"
            stroke={ink}
            strokeWidth={i % 3 === 2 ? 3.5 : 1.8}
            transform={`rotate(${(i + 1) * 30} 46 46)`}
          />
        ) : (
          <text
            key={i}
            x={46 + 35.5 * Math.sin(a)}
            y={46 - 35.5 * Math.cos(a) + 3.9}
            textAnchor="middle"
            fontSize="11"
            fontWeight="600"
            fill="#1d1d1f"
          >
            {i + 1}
          </text>
        );
      })}
      {hand((h % 12) * 30 + m / 2, 21, 4)}
      {hand(m * 6, 32, 3)}
      {(!plain || s > 0) && hand(s * 6, 36, 1.3, '#ff8d28', 7)}
      <circle cx="46" cy="46" r="3.200" fill="#ff8d28" />
    </svg>
  );
}

export default function Dropdown({ id, mac, picture }: { id: Id; mac: Mac; picture?: boolean }) {
  const r = mac.past[mac.past.length - 1],
    off = mac.hidden[id] ?? [];
  return (
    <div className="m-dropdown" inert={picture} style={mac.colors as CSSProperties}>
      <header>
        {['cpu', 'gpu', 'memory'].includes(id) ? (
          <button
            type="button"
            className="m-corner"
            aria-label={`${INFO[id].name} history`}
            onClick={() => {
              set({ history: id, open: null });
              show('history');
            }}
          >
            {CORNER[id]}
          </button>
        ) : (
          <span>{CORNER[id]}</span>
        )}
        <b>{INFO[id].name}</b>
        <button
          type="button"
          aria-label={`${INFO[id].name} settings`}
          onClick={() => {
            go(id);
            set({ open: null });
            show('settings');
          }}
        >
          <Gear />
        </button>
      </header>
      {parts(id, mac)
        .filter((p) => !off.includes(p))
        .map((p) => [p, VIEWS[id][p]?.(mac, r)] as const)
        .filter(([, view]) => view)
        .map(([p, view]) => (
          <section key={p} data-part={p} data-of={id}>
            {view}
          </section>
        ))}
    </div>
  );
}
