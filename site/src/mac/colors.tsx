// The colour well of macOS: its grid of colours, and the Colors window behind "Show Colors…".
import {
  type CSSProperties,
  type PointerEvent as Pointer,
  useEffect,
  useRef,
  useState,
} from 'react';
import { createPortal } from 'react-dom';
import { set, useMac } from './store';
import { PopoverButton, Popup, useMenu } from './ui';

const TOP =
  'ff2600 ff9300 fffb00 00f900 00fdff 0433ff ff40ff 942192 aa7942 ffffff 8e8e93 000000'.split(' ');
const GRID = `- ffffff ebebeb d6d6d6 c2c2c2 adadad 999999 858585 707070 5c5c5c 333333 000000
00374a 011d57 11053b 2e063d 3c071b 5c0701 5a1c00 583300 563d00 666100 4f5504 263e0f
004d65 012f7b 1a0a52 450d59 551029 831100 7b2900 7a4a00 785800 8d8602 6f760a 38571a
016e8f 0042a9 2c0977 61187c 791a3d b51a00 ad3e00 a96800 a67b01 c4bc00 9ba50e 4e7a27
008cb4 0056d6 371a94 7a219e 99244f e22400 da5100 d38301 d19d01 f5ec00 c3d117 669d34
00a1d8 0061fd 4d22b2 982abc b92d5d ff4015 ff6a00 ffab01 fcc700 fefb41 d9ec37 76bb40
01c7fc 3a87fd 5e30eb be38f3 e63b7a fe6250 fe8648 feb43f fecb3e fff76b e4ef65 96d35f
52d6fc 74a7ff 864ffd d357fe ee719e ff8c82 ffa57d ffc777 ffd977 fff994 eaf28f b1dd8b
93e3fc a7c6ff b18cfe e292fe f4a4c0 ffb5af ffc5ab ffd9a8 fde4a8 fffbb9 f1f7b7 cde8b5
cbf0ff d2e2fe d8c9fe efcafe f9d3e0 ffdad8 ffe2d6 feecd4 fef1d5 fdfbdd f6fadb deeed4`.split(/\s+/);
const PENCILS =
  `Licorice 000000 Lead 212121 Tungsten 424242 Iron 5e5e5e Steel 797979 Tin 919191 Nickel 929292 Aluminum a9a9a9 Magnesium c0c0c0 Silver d6d6d6 Mercury ebebeb Snow ffffff
Cayenne 941100 Mocha 945200 Asparagus 929000 Fern 4f8f00 Clover 008f00 Moss 009051 Teal 009193 Ocean 005493 Midnight 011993 Eggplant 531b93 Plum 942193 Maroon 941751
Maraschino ff2600 Tangerine ff9300 Lemon fffb00 Lime 8efa00 Spring 00f900 Sea_Foam 00fa92 Turquoise 00fdff Aqua 0096ff Blueberry 0433ff Grape 9437ff Magenta ff40ff Strawberry ff2f92
Salmon ff7e79 Cantaloupe ffd479 Banana fffc79 Honeydew d4fb79 Flora 73fa79 Spindrift 73fcd6 Ice 73fdff Sky 76d6ff Orchid 7a81ff Lavender d783ff Bubblegum ff85ff Carnation ff8ad8`
    .split(/\s+/)
    .flatMap((word, i, words): [string, string][] =>
      i % 2 ? [] : [[word.replace('_', ' '), words[i + 1]]],
    );
const APPLE: [string, string][] = [
  ['Black', '000000'],
  ['Blue', '0433ff'],
  ['Brown', 'aa7942'],
  ['Cyan', '00fdff'],
  ['Green', '00f900'],
  ['Magenta', 'ff40ff'],
  ['Orange', 'ff9300'],
  ['Purple', '942192'],
  ['Red', 'ff2600'],
  ['Yellow', 'fffb00'],
  ['White', 'ffffff'],
];

type Three = [number, number, number];
const toRgb = (hex: string): Three =>
  [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16)) as Three;
const toHex = (rgb: number[]) =>
  `#${rgb
    .map((v) =>
      Math.round(Math.max(0, Math.min(255, v)))
        .toString(16)
        .padStart(2, '0'),
    )
    .join('')}`;
const toHsv = ([r, g, b]: Three): Three => {
  const high = Math.max(r, g, b),
    d = high - Math.min(r, g, b);
  const h = !d
    ? 0
    : high === r
      ? ((g - b) / d + 6) % 6
      : high === g
        ? (b - r) / d + 2
        : (r - g) / d + 4;
  return [h * 60, high ? d / high : 0, high / 255];
};
const fromHsv = ([h, s, v]: Three): Three =>
  [5, 3, 1].map((n) => {
    const k = (n + h / 60) % 6;
    return 255 * (v - v * s * Math.max(0, Math.min(k, 4 - k, 1)));
  }) as Three;

/** The well itself: a click opens the grid, a right click offers the standard colour. */
export function ColorWell({
  label,
  color,
  usual,
  pick,
}: {
  label: string;
  color?: string;
  usual: string;
  pick: (color: string | undefined) => void;
}) {
  const [menu, openMenu] = useMenu(),
    shown = color ?? usual;
  const grid = (list: string[], close: () => void) =>
    list.map((c, i) => (
      <button
        key={i}
        type="button"
        aria-label={c === '-' ? 'No colour' : `#${c}`}
        className={c === '-' ? 'm-none' : `#${c}` === shown.toLowerCase() ? 'm-picked' : ''}
        style={{ background: c === '-' ? undefined : `#${c}` }}
        onClick={() => {
          pick(c === '-' ? undefined : `#${c}`);
          close();
        }}
      />
    ));
  return (
    <span
      className="m-well"
      onContextMenu={(e) =>
        openMenu(e, [{ label: 'Use Standard Colour', off: !color, act: () => pick(undefined) }])
      }
    >
      <PopoverButton
        label={`${label}, colour`}
        content={(close) => (
          <div className="m-swatches">
            <div>{grid(TOP, close)}</div>
            <div>{grid(GRID, close)}</div>
            <button
              type="button"
              className="m-button"
              onClick={() => {
                close();
                set({ panel: { color: shown.toLowerCase(), pick } });
              }}
            >
              Show Colors…
            </button>
          </div>
        )}
      >
        <i style={{ background: shown }} />
      </PopoverButton>
      {menu}
    </span>
  );
}

/** A coloured track with a round knob. */
function Track({
  label,
  value,
  stops,
  at,
  pick,
}: {
  label: string;
  value: string;
  stops: string[];
  at: number;
  pick: (at: number) => void;
}) {
  return (
    <span
      className="m-track"
      style={
        {
          background: `linear-gradient(90deg, ${stops.join()})`,
          '--at': at,
          '--knob': value,
        } as CSSProperties
      }
    >
      <input
        type="range"
        min="0"
        max="1"
        step=".002"
        value={at}
        aria-label={label}
        onChange={(e) => pick(+e.target.value)}
      />
    </span>
  );
}
type Mode = {
  name: string;
  parts: string[];
  max: number[];
  get: (rgb: Three) => number[];
  make: (v: number[]) => Three;
};
const MODES: Mode[] = [
  {
    name: 'Grayscale Slider',
    parts: ['Brightness'],
    max: [100],
    get: (c) => [toHsv(c)[2] * 100],
    make: ([v]) => [v * 2.55, v * 2.55, v * 2.55],
  },
  {
    name: 'RGB Sliders',
    parts: ['Red', 'Green', 'Blue'],
    max: [255, 255, 255],
    get: (c) => c,
    make: (v) => v as Three,
  },
  {
    name: 'CMYK Sliders',
    parts: ['Cyan', 'Magenta', 'Yellow', 'Black'],
    max: [100, 100, 100, 100],
    get: (c) => {
      const k = 1 - Math.max(...c) / 255;
      return [...c.map((v) => (k === 1 ? 0 : ((1 - v / 255 - k) / (1 - k)) * 100)), k * 100];
    },
    make: ([c, m, y, k]) => [c, m, y].map((v) => 255 * (1 - v / 100) * (1 - k / 100)) as Three,
  },
  {
    name: 'HSB Sliders',
    parts: ['Hue', 'Saturation', 'Brightness'],
    max: [359, 100, 100],
    get: (c) => {
      const [h, s, v] = toHsv(c);
      return [h, s * 100, v * 100];
    },
    make: ([h, s, v]) => fromHsv([h, s / 100, v / 100]),
  },
];
const TABS = ['Color Wheel', 'Color Sliders', 'Color Palettes', 'Image Palettes', 'Pencils'];

export function ColorsPanel() {
  const { panel } = useMac();
  return panel && createPortal(<Colors color={panel.color} pick={panel.pick} />, document.body);
}
function Colors({ color, pick }: { color: string; pick: (c: string) => void }) {
  const [tab, setTab] = useState(0),
    [mode, setMode] = useState(1),
    [at, setAt] = useState<[number, number] | null>(null),
    [kept, setKept] = useState<(string | null)[]>(() => Array(30).fill(null)),
    [name, setName] = useState('');
  const [hsv, setHsv] = useState<Three>(() => toHsv(toRgb(color))),
    [typed, setTyped] = useState<string | null>(null),
    wheel = useRef<HTMLDivElement>(null);
  // biome-ignore lint/correctness/useExhaustiveDependencies: only when another colour comes from outside.
  useEffect(() => {
    if (toHex(fromHsv(hsv)) !== color) setHsv(toHsv(toRgb(color)));
  }, [color]);
  const put = (next: string) => {
    pick(next);
    set((m) => (m.panel ? { panel: { ...m.panel, color: next } } : {}));
  };
  const putHsv = (next: Three) => {
    setHsv(next);
    put(toHex(fromHsv(next)));
  };
  const rgb = toRgb(color),
    m = MODES[mode],
    values = m.get(rgb),
    usable = typeof window !== 'undefined' && 'EyeDropper' in window;
  const drag = (
    e: Pointer<HTMLElement>,
    move: (e: { clientX: number; clientY: number }) => void,
  ) => {
    const t = e.currentTarget;
    t.setPointerCapture(e.pointerId);
    move(e);
    const on = (x: PointerEvent) => move(x);
    t.addEventListener('pointermove', on);
    t.addEventListener('pointerup', () => t.removeEventListener('pointermove', on), { once: true });
  };
  const turnWheel = (e: { clientX: number; clientY: number }) => {
    const b = wheel.current!.getBoundingClientRect(),
      x = (e.clientX - b.left) / b.width - 0.5,
      y = (e.clientY - b.top) / b.height - 0.5;
    putHsv([
      (Math.atan2(-y, x) * (180 / Math.PI) + 360) % 360,
      Math.min(1, Math.hypot(x, y) * 2),
      hsv[2] || 1,
    ]);
  };
  const angle = (hsv[0] * Math.PI) / 180;
  return (
    <div
      className="m-colorspanel"
      data-float="-1"
      role="dialog"
      aria-label="Colors"
      style={at ? { left: at[0], top: at[1], right: 'auto' } : undefined}
    >
      <header
        onPointerDown={(e) => {
          if ((e.target as Element).closest('button')) return;
          const b = e.currentTarget.parentElement!.getBoundingClientRect(),
            dx = e.clientX - b.left,
            dy = e.clientY - b.top;
          drag(e, (p) => setAt([p.clientX - dx, Math.max(30, p.clientY - dy)]));
        }}
      >
        <span className="m-lights">
          <button type="button" aria-label="Close" onClick={() => set({ panel: null })}>
            <i>×</i>
          </button>
          <i />
          <i />
        </span>
        <b>Colors</b>
      </header>
      <nav role="tablist">
        {TABS.map((t, i) => (
          <button
            key={t}
            type="button"
            role="tab"
            aria-label={t}
            title={t}
            aria-selected={tab === i}
            onClick={() => setTab(i)}
          >
            <i className={`m-tab-${i}`} />
          </button>
        ))}
      </nav>
      <div className="m-pane">
        {tab === 0 && (
          <>
            <div ref={wheel} className="m-wheel" onPointerDown={(e) => drag(e, turnWheel)}>
              <u style={{ opacity: 1 - hsv[2] }} />
              <i
                style={{
                  left: `${50 + 50 * hsv[1] * Math.cos(angle)}%`,
                  top: `${50 - 50 * hsv[1] * Math.sin(angle)}%`,
                }}
              />
            </div>
            <Track
              label="Brightness"
              value={color}
              stops={[toHex(fromHsv([hsv[0], hsv[1], 1])), '#000']}
              at={1 - hsv[2]}
              pick={(v) => putHsv([hsv[0], hsv[1], 1 - v])}
            />
          </>
        )}
        {tab === 1 && (
          <>
            <Popup
              label="Sliders"
              value={`${mode}`}
              set={(v) => setMode(+v)}
              options={MODES.map((x, i) => [`${i}`, x.name])}
            />
            {m.parts.map((part, i) => {
              const make = (v: number) => m.make(values.map((o, n) => (n === i ? v : o))),
                all = part === 'Hue' ? [0, 1, 2, 3, 4, 5, 6] : [0, 1];
              return (
                <label key={part}>
                  <span>{part}</span>
                  <Track
                    label={part}
                    value={color}
                    stops={all.map((s) => toHex(make((m.max[i] * s) / (all.length - 1))))}
                    at={values[i] / m.max[i]}
                    pick={(v) => put(toHex(make(v * m.max[i])))}
                  />
                  <input
                    inputMode="numeric"
                    aria-label={`${part}, value`}
                    value={Math.round(values[i])}
                    onChange={(e) =>
                      put(toHex(make(Math.min(m.max[i], +e.target.value.replace(/\D/g, '') || 0))))
                    }
                  />
                </label>
              );
            })}
            <label className="m-hex">
              <span>Hex Color #</span>
              <input
                aria-label="Hex colour"
                maxLength={6}
                value={typed ?? color.slice(1).toUpperCase()}
                onChange={(e) => {
                  const v = e.target.value.replace(/[^0-9a-f]/gi, '');
                  setTyped(v);
                  if (v.length === 6) {
                    put(`#${v.toLowerCase()}`);
                    setTyped(null);
                  }
                }}
                onBlur={() => setTyped(null)}
              />
            </label>
          </>
        )}
        {tab === 2 && (
          <ul>
            {APPLE.map(([n, c]) => (
              <li key={n}>
                <button type="button" aria-pressed={color === `#${c}`} onClick={() => put(`#${c}`)}>
                  <i style={{ background: `#${c}` }} />
                  {n}
                </button>
              </li>
            ))}
          </ul>
        )}
        {tab === 3 && (
          <div
            className="m-spectrum"
            onPointerDown={(e) => {
              const b = e.currentTarget.getBoundingClientRect();
              drag(e, (p) => {
                const x = Math.max(0, Math.min(1, (p.clientX - b.left) / b.width)),
                  y = Math.max(0, Math.min(1, (p.clientY - b.top) / b.height));
                putHsv([x * 359, y < 0.5 ? y * 2 : 1, y < 0.5 ? 1 : 2 - y * 2]);
              });
            }}
          />
        )}
        {tab === 4 && (
          <>
            <div className="m-pencils">
              {PENCILS.map(([n, c]) => (
                <button
                  key={n}
                  type="button"
                  aria-label={n}
                  aria-pressed={color === `#${c}`}
                  style={{ '--pencil': `#${c}` } as CSSProperties}
                  onPointerEnter={() => setName(n)}
                  onPointerLeave={() => setName('')}
                  onClick={() => put(`#${c}`)}
                />
              ))}
            </div>
            <p>{name || PENCILS.find(([, c]) => color === `#${c}`)?.[0] || 'Pencils'}</p>
          </>
        )}
      </div>
      <footer>
        <div>
          <i style={{ background: color }} />
          <button
            type="button"
            aria-label="Pick a colour from the screen"
            disabled={!usable}
            onClick={() =>
              new (
                window as unknown as {
                  EyeDropper: new () => { open: () => Promise<{ sRGBHex: string }> };
                }
              ).EyeDropper()
                .open()
                .then(
                  (r) => put(r.sRGBHex),
                  () => {},
                )
            }
          >
            <svg viewBox="0 0 16 16" width="18" height="18" fill="currentColor" aria-hidden="true">
              <path d="M13.9 2.100a2.2 2.2 0 0 0-3.100 0L9 3.900l-.7-.7-1 1 4.500 4.500 1-1-.7-.7 1.800-1.800a2.2 2.2 0 0 0 0-3.100ZM8 5.300 2.800 10.500c-.5.5-.4 1.300-.7 1.900l-.8 1.400.9.9 1.400-.8c.6-.3 1.400-.2 1.900-.7L10.700 8Z" />
            </svg>
          </button>
        </div>
        <div>
          {kept.map((c, i) => (
            <button
              key={i}
              type="button"
              aria-label={c ? `Kept colour ${c}` : 'Keep this colour'}
              style={{ background: c ?? undefined }}
              onClick={() => (c ? put(c) : setKept(kept.map((k, n) => (n === i ? color : k))))}
              onContextMenu={(e) => {
                e.preventDefault();
                setKept(kept.map((k, n) => (n === i ? null : k)));
              }}
            />
          ))}
        </div>
      </footer>
    </div>
  );
}
