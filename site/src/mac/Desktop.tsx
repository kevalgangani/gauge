// The desktop: windows to move, close, minimise and zoom, and a Dock that makes room for the icon under the pointer.
import { type PointerEvent as Pointer, type ReactNode, useEffect, useRef, useState } from 'react';
import { ColorsPanel } from './colors';
import Dropdown, { stretch } from './Dropdown';
import { IDS, INFO } from './info';
import { turn } from './items';
import { Segments, Switch, Tile } from './parts';
import Settings from './Settings';
import { front, type Id, type Mac, move, option, type Readings, set, show, useMac } from './store';

type Links = { download: string; page: string; changelog: string; faq: string; source: string };
type Name = keyof Mac['windows'];
const FOLDER = (
  <svg viewBox="0 0 100 84" aria-hidden="true">
    <defs>
      <linearGradient id="m-f" x2="0" y2="1">
        <stop stopColor="#86d0ff" />
        <stop offset="1" stopColor="#3a96f2" />
      </linearGradient>
    </defs>
    <path
      d="M4 13a8 8 0 0 1 8-8h22c4 0 5 1 8 4l3 3h43a8 8 0 0 1 8 8v50a9 9 0 0 1-9 9H13a9 9 0 0 1-9-9z"
      fill="#2f86e4"
    />
    <path
      d="M4 26a7 7 0 0 1 7-7h78a7 7 0 0 1 7 7v44a9 9 0 0 1-9 9H13a9 9 0 0 1-9-9z"
      fill="url(#m-f)"
    />
  </svg>
);

export default function Desktop({
  version,
  icon,
  links,
}: {
  version: string;
  icon: string;
  links: Links;
}) {
  const mac = useMac();
  const desk = useRef<HTMLDivElement>(null);
  const [zoomed, setZoomed] = useState(false);
  const [away, setAway] = useState<Name | null>(null);

  const drag = (name: Name) => ({
    onPointerDown: (e: Pointer<HTMLElement>) => {
      front(name);
      if ((e.target as Element).closest('button') || e.button) return;
      const { x, y } = mac.windows[name],
        from = [e.clientX - x, e.clientY - y],
        target = e.currentTarget;
      target.setPointerCapture(e.pointerId);
      const on = (m: globalThis.PointerEvent) =>
        move(name, { x: m.clientX - from[0], y: Math.max(-300, m.clientY - from[1]) });
      const end = () => {
        target.removeEventListener('pointermove', on);
      };
      target.addEventListener('pointermove', on);
      target.addEventListener('pointerup', end, { once: true });
      target.addEventListener('pointercancel', end, { once: true });
    },
  });
  const minimise = (name: Name) => {
    setAway(name);
    window.setTimeout(() => {
      move(name, { min: true });
      setAway(null);
    }, 280);
  };
  const lights = (name: Name) => (
    <span className="m-lights">
      <button type="button" aria-label="Close" onClick={() => move(name, { open: false })}>
        <i>×</i>
      </button>
      <button type="button" aria-label="Minimise" onClick={() => minimise(name)}>
        <i>−</i>
      </button>
      <button
        type="button"
        aria-label="Zoom"
        onClick={() => name === 'settings' && setZoomed(!zoomed)}
      >
        <i>+</i>
      </button>
    </span>
  );
  const frame = (name: Name, label: string, children: ReactNode) =>
    mac.windows[name].open &&
    !mac.windows[name].min && (
      <div
        role="dialog"
        aria-label={label}
        className={`m-window m-${name} ${zoomed && name === 'settings' ? 'm-zoomed' : ''} ${away === name ? 'm-away' : ''} ${
          mac.windows[name].z <
          Math.max(
            ...Object.values(mac.windows)
              .filter((w) => w.open && !w.min)
              .map((w) => w.z),
          )
            ? 'm-behind'
            : ''
        }`}
        style={{
          translate: `${mac.windows[name].x}px ${mac.windows[name].y}px`,
          zIndex: mac.windows[name].z,
        }}
        onPointerDown={() => front(name)}
      >
        {children}
      </div>
    );
  return (
    <div ref={desk} className="m-desk">
      <div className="m-stage">
        {frame(
          'settings',
          'Gauge Settings',
          <Settings
            mac={mac}
            version={version}
            links={links}
            drag={drag('settings')}
            lights={lights('settings')}
          />,
        )}
        {frame(
          'install',
          'Install Gauge',
          <>
            <header className="m-title" {...drag('install')}>
              {lights('install')}
              <b>Gauge {version}</b>
            </header>
            <div className="m-install">
              <figure>
                <img src={icon} width="116" height="116" alt="" draggable={false} />
                <figcaption>Gauge</figcaption>
              </figure>
              <svg
                viewBox="0 0 60 24"
                width="60"
                aria-hidden="true"
                fill="none"
                stroke="currentColor"
                strokeWidth="3.500"
                strokeLinecap="round"
                strokeLinejoin="round"
              >
                <path d="M3 12h52M46 3l9 9-9 9" />
              </svg>
              <figure>
                <span>{FOLDER}</span>
                <figcaption>Applications</figcaption>
              </figure>
            </div>
            <a className="pill" href={links.download}>
              Download Gauge {version}
            </a>
          </>,
        )}
        {frame(
          'welcome',
          'Welcome to Gauge',
          <div className="m-welcome">
            <header {...drag('welcome')}>{lights('welcome')}</header>
            <img src={icon} width="72" height="72" alt="" />
            <h2>Welcome to Gauge</h2>
            <p>Choose what to show in your menu bar. You can change it any time.</p>
            <div>
              {IDS.map((id) => (
                // biome-ignore lint/a11y/noLabelWithoutControl: Switch is a button, which a label can name.
                <label key={id}>
                  <Tile tint={INFO[id].tint} icon={INFO[id].icon} />
                  <span>
                    <b>{INFO[id].name}</b>
                    <small>{INFO[id].about}</small>
                  </span>
                  <Switch
                    small
                    label={`${INFO[id].name} on or off`}
                    on={mac.on[id]}
                    set={(on) => turn(id, on)}
                  />
                </label>
              ))}
            </div>
            <footer>
              <Switch
                small
                label="Launch at login"
                on={mac.options.login === true}
                set={(on) => option('login', on)}
              />
              Launch at login
              <button
                type="button"
                className="m-default"
                onClick={() => move('welcome', { open: false })}
              >
                Continue
              </button>
            </footer>
          </div>,
        )}
        {frame(
          'history',
          `${INFO[mac.history].name} history`,
          <History mac={mac} drag={drag('history')} lights={lights('history')} />,
        )}
        {frame(
          'trash',
          'Trash',
          <>
            <header className="m-title" {...drag('trash')}>
              {lights('trash')}
              <b>Trash</b>
            </header>
            <p className="m-empty">0 items</p>
          </>,
        )}
      </div>
      <div className="m-phone">
        <Dropdown id="cpu" mac={mac} picture />
      </div>
      <Dock icon={icon} links={links} />
      <ColorsPanel />
    </div>
  );
}

function Dock({ icon, links }: { icon: string; links: Links }) {
  const mac = useMac();
  const row = useRef<HTMLUListElement>(null);
  const [sizes, setSizes] = useState<number[] | null>(null);
  const SIZE = 60,
    MORE = 36,
    REACH = 165;
  const apps: {
    name: string;
    art: ReactNode;
    running?: boolean;
    href?: string;
    act?: () => void;
    apart?: boolean;
  }[] = [
    {
      name: 'Gauge',
      running: !mac.quit,
      act: () => {
        set({ quit: false });
        show('settings');
      },
      art: <img src={icon} alt="" draggable={false} className="m-own-icon" />,
    },
    {
      name: "What's New",
      href: links.changelog,
      art: (
        <svg viewBox="0 0 54 54" aria-hidden="true">
          <rect width="54" height="54" rx="12.500" fill="#fff" />
          <rect
            width="54"
            height="15"
            rx="0"
            fill="#ffd429"
            clipPath="inset(0 round 12.5px 12.5px 0 0)"
          />
          <path
            d="M10 24h34M10 32h34M10 40h22"
            stroke="#c4c4c8"
            strokeWidth="2.600"
            strokeLinecap="round"
          />
        </svg>
      ),
    },
    {
      name: 'Questions',
      href: links.faq,
      art: (
        <svg viewBox="0 0 54 54" aria-hidden="true">
          <rect width="54" height="54" rx="12.500" fill="url(#m-q)" />
          <defs>
            <linearGradient id="m-q" x2="0" y2="1">
              <stop stopColor="#6be36f" />
              <stop offset="1" stopColor="#1fb536" />
            </linearGradient>
          </defs>
          <path
            d="M27 12c-9.500 0-17 6-17 13.500 0 4.600 2.800 8.600 7.200 11-.4 2.200-1.600 4-3 5.300 3.400-.2 6.300-1.300 8.400-3 1.400.2 2.900.3 4.400.3 9.500 0 17-6 17-13.600S36.500 12 27 12Z"
            fill="#fff"
          />
        </svg>
      ),
    },
    {
      name: 'Source Code',
      href: links.source,
      art: (
        <svg viewBox="0 0 54 54" aria-hidden="true">
          <rect width="54" height="54" rx="12.500" fill="#23252b" />
          <path
            d="m12 17 9 9-9 9M25 37h16"
            stroke="#fff"
            strokeWidth="3.600"
            fill="none"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
      ),
    },
    {
      name: 'Downloads',
      apart: true,
      act: () => show('install'),
      art: <span className="m-folder">{FOLDER}</span>,
    },
    {
      name: 'Trash',
      act: () => show('trash'),
      art: (
        <svg viewBox="0 0 54 54" aria-hidden="true">
          <defs>
            <linearGradient id="m-bin" x2="0" y2="1">
              <stop stopColor="#f4f7fa" stopOpacity=".95" />
              <stop offset="1" stopColor="#aab4c0" stopOpacity=".85" />
            </linearGradient>
          </defs>
          <path
            d="M5 6h44l-5.5 41a5.5 5.5 0 0 1-5.5 5H16a5.5 5.5 0 0 1-5.5-5z"
            fill="url(#m-bin)"
            stroke="rgb(255 255 255 / .8)"
          />
          <rect
            x="3.5"
            y="2.5"
            width="47"
            height="6"
            rx="3"
            fill="#e9eef3"
            stroke="rgb(120 130 145 / .55)"
          />
        </svg>
      ),
    },
  ];
  // As in macOS: every icon's size follows its distance from the pointer, and the others move aside.
  const over = (x: number) => {
    const list = row.current;
    if (!list) return;
    const box = list.getBoundingClientRect(),
      wide = list.children.length * (SIZE + 2.4),
      start = box.left + box.width / 2 - wide / 2;
    setSizes(
      [...list.children].map((_, i) => {
        const far = Math.abs(x - (start + (i + 0.5) * (SIZE + 2.4)));
        return SIZE + (far < REACH ? MORE * Math.cos((far / REACH) * (Math.PI / 2)) ** 2 : 0);
      }),
    );
  };
  useEffect(() => () => setSizes(null), []);
  return (
    <nav className="m-dock" aria-label="Dock">
      <ul
        ref={row}
        onPointerMove={(e) => e.pointerType === 'mouse' && over(e.clientX)}
        onPointerLeave={() => setSizes(null)}
      >
        {apps.map((a, i) => {
          const inside = (
            <>
              <span
                className="m-art"
                style={{ width: sizes?.[i] ?? SIZE, height: sizes?.[i] ?? SIZE }}
              >
                {a.art}
              </span>
              <span className="m-name">{a.name}</span>
              {a.running && <i className="m-running" />}
            </>
          );
          return (
            <li key={a.name} className={a.apart ? 'm-apart-icon' : ''}>
              {a.href ? (
                <a href={a.href} aria-label={a.name}>
                  {inside}
                </a>
              ) : (
                <button
                  type="button"
                  aria-label={a.name}
                  onClick={(e) => {
                    e.stopPropagation();
                    set({ open: null });
                    a.act?.();
                  }}
                >
                  {inside}
                </button>
              )}
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

/** The history window: a longer look at a graph, with the time and value under the pointer. */
function History({ mac, drag, lights }: { mac: Mac; drag: object; lights: ReactNode }) {
  const [at, setAt] = useState<number | null>(null),
    id = mac.history,
    range = (mac.options[`range ${id}`] ?? 0) as number,
    key =
      (
        {
          gpu: 'gpu',
          memory: 'memory',
          sensors: 'sensors',
          network: 'down',
          battery: 'battery',
          disk: 'read',
        } as Partial<Record<Id, keyof Readings>>
      )[id] ?? 'cpu';
  const top = { down: 20, read: 20 }[key as 'read'] ?? 100,
    unit = { down: ' MB/s', read: ' MB/s', sensors: '°C' }[key as 'read'] ?? '%',
    v = stretch(
      mac.past.map((p) => p[key]),
      range,
    ),
    color =
      {
        gpu: '#cb30e0',
        memory: '#cb30e0',
        sensors: '#ff8d28',
        battery: '#34c759',
        read: '#34c759',
      }[key as 'read'] ?? '#0088ff';
  const W = 560,
    H = 190,
    span = [600, 3600, 86400, 604800, 2592000][range] * 1000,
    line = (by: number) =>
      v
        .map(
          (n, i) =>
            `${i ? 'L' : 'M'}${((i / (v.length - 1)) * W).toFixed(1)} ${(H - Math.min(1, (n * by) / top) * H).toFixed(1)}`,
        )
        .join(''),
    say = (n: number) => `${top === 20 ? n.toFixed(1) : Math.round(n)}${unit}`;
  const when = (part: number) => {
    const d = new Date(mac.now - span * (1 - part));
    return range > 2
      ? d.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })
      : d.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
  };
  return (
    <div className="m-history">
      <header {...drag}>
        {lights}
        <b>{INFO[id].name} history</b>
        <Segments
          label="How far back"
          value={range}
          set={(r) => option(`range ${id}`, r)}
          options={[
            [0, '10 min'],
            [1, '1 hour'],
            [2, '24 hours'],
            [3, '7 days'],
            [4, '30 days'],
          ]}
        />
      </header>
      <div
        onPointerMove={(e) => {
          const b = e.currentTarget.querySelector('svg')!.getBoundingClientRect();
          setAt(
            Math.max(
              0,
              Math.min(v.length - 1, Math.round(((e.clientX - b.left) / b.width) * (v.length - 1))),
            ),
          );
        }}
        onPointerLeave={() => setAt(null)}
      >
        <svg viewBox={`0 0 ${W} ${H}`} width={W} height={H} aria-hidden="true">
          {[0, 0.25, 0.5, 0.75, 1].map((p) => (
            <line key={p} x2={W} y1={p * H} y2={p * H} stroke="var(--m-line)" />
          ))}
          {(id === 'cpu'
            ? [
                [1, '#ff383c'],
                [0.68, color],
              ]
            : [[1, color]]
          ).map(([by, c]) => (
            <g key={c as string}>
              <path
                d={`${line(by as number)}L${W} ${H}L0 ${H}Z`}
                fill={`color-mix(in srgb, ${c} 30%, var(--m-back))`}
              />
              <path d={line(by as number)} fill="none" stroke={c as string} strokeWidth="1.5" />
            </g>
          ))}
          {at !== null && (
            <>
              <line
                x1={(at / (v.length - 1)) * W}
                x2={(at / (v.length - 1)) * W}
                y2={H}
                stroke="currentColor"
              />
              <circle
                cx={(at / (v.length - 1)) * W}
                cy={H - Math.min(1, v[at] / top) * H}
                r="4"
                fill={id === 'cpu' ? '#ff383c' : color}
                stroke="var(--m-back)"
                strokeWidth="1.5"
              />
            </>
          )}
        </svg>
        <ul>
          {[1, 0.75, 0.5, 0.25, 0].map((p) => (
            <li key={p}>{say(p * top)}</li>
          ))}
        </ul>
        {at !== null && (
          <p className="m-tip" style={{ left: Math.min(W - 150, (at / (v.length - 1)) * W + 12) }}>
            <b>
              {say(v[at])} at {when(at / (v.length - 1))}
            </b>
            {id === 'cpu' && (
              <span>
                User {Math.round(v[at] * 0.68)}%, system {Math.round(v[at] * 0.32)}%
              </span>
            )}
          </p>
        )}
        <p className="m-times">
          {[0, 0.25, 0.5, 0.75].map((p) => (
            <span key={p}>{when(p)}</span>
          ))}
          <span>Now</span>
        </p>
      </div>
      <footer>
        Average <b>{say(v.reduce((x, y) => x + y) / v.length)}</b> Highest{' '}
        <b>{say(Math.max(...v))}</b> Lowest <b>{say(Math.min(...v))}</b>
      </footer>
    </div>
  );
}
