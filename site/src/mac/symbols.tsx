// Symbols drawn for the page, in points, at the sizes and weights the app shows them in.
import type { ReactNode } from 'react';
import icons from '../data/icons.json';

type Icon = { w: number; d: string; f?: string };
const round = { strokeLinecap: 'round', strokeLinejoin: 'round' } as const;
const Svg = ({
  w,
  h,
  children,
  line,
}: {
  w: number;
  h: number;
  children: ReactNode;
  line?: number;
}) => (
  <svg
    viewBox={`0 0 ${w} ${h}`}
    width={w}
    height={h}
    aria-hidden="true"
    fill={line ? 'none' : 'currentColor'}
    stroke={line ? 'currentColor' : 'none'}
    strokeWidth={line}
    {...round}
  >
    {children}
  </svg>
);
/** One of the app's own icons. In the menu bar it fills with the reading: `level` is from 0 to 1. */
export function Icon({ name, level }: { name: string; level?: number }) {
  const steps = (icons.bar as Record<string, Icon[]>)[name],
    sign = (icons.signs as Record<string, Icon>)[name];
  const icon =
    level !== undefined && steps ? steps[Math.min(steps.length - 1, Math.round(level * 10))] : sign;
  return (
    <Svg w={icon.w} h={13}>
      <path d={icon.d} fillRule="evenodd" />
      {icon.f && <path d={icon.f} fillRule="evenodd" opacity=".38" />}
    </Svg>
  );
}

const teeth = (() => {
  const at = (r: number, a: number) =>
    `${(7.25 + r * Math.sin(a)).toFixed(2)} ${(7.25 - r * Math.cos(a)).toFixed(2)}`;
  return `M${[...Array(8)]
    .map((_, i) => {
      const a = (i * Math.PI) / 4;
      return [
        [5.15, -0.29],
        [6.6, -0.19],
        [6.6, 0.19],
        [5.15, 0.29],
      ]
        .map(([r, d]) => at(r, a + d))
        .join('L');
    })
    .join('L')}Z`;
})();
const wedge =
  'M8.5 8.3c.9 0 1.700.3 2.300.8.300.2.300.6 0 .8L9 11.7a.7.7 0 0 1-1 0L6.2 9.9c-.3-.2-.3-.6 0-.8.6-.5 1.4-.8 2.3-.8Z'.replace(
    /(\.\d)00/g,
    '$1',
  );

export const Gear = () => (
  <Svg w={14.5} h={14.5} line={1.15}>
    <path d={teeth} />
    <circle cx="7.25" cy="7.25" r="2.05" />
  </Svg>
);
export const Bars = () => (
  <Svg w={18} h={13} line={1}>
    <path d="M.6 4.5H4.5v8H.6ZM6.8 2.7H10.7v9.8H6.8ZM13 .6H17.2v11.9H13Z" />
  </Svg>
);
export const Wifi = ({ size = 17 }: { size?: number }) => (
  <svg viewBox="0 0 17 12.2" width={size} height={size * 0.718} aria-hidden="true">
    <path
      d="M1 4.2a11.2 11.2 0 0 1 15 0M4 7.2a6.7 6.7 0 0 1 9 0"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
    />
    <path d={wedge} fill="currentColor" />
  </svg>
);
export const Bolt = () => (
  <Svg w={10.5} h={16} line={1.15}>
    <path d="M7.600.9 1 9.2h3.7L3.1 15.1 9.6 6.9H5.9Z" />
  </Svg>
);
export const Speaker = ({ solid }: { solid?: boolean }) => (
  <Svg w={16.5} h={13} line={1.15}>
    <path d="M.7 4.2H3.3L7.2 .9V12.1L3.3 8.8H.7Z" fill={solid ? 'currentColor' : 'none'} />
    <path d="M10.3 4.3a3.5 3.5 0 0 1 0 4.4M12.8 2.3a6.5 6.5 0 0 1 0 8.4" />
  </Svg>
);
export const Mic = () => (
  <Svg w={11} h={15} line={1.05}>
    <rect x="3.2" y=".6" width="4.6" height="8.4" rx="2.3" fill="currentColor" />
    <path d="M.7 6.5V7.2a4.8 4.8 0 0 0 9.6 0V6.5M5.5 12V14M2.6 14.2H8.4" />
  </Svg>
);
export const Laptop = () => (
  <Svg w={17} h={9.5} line={1.2}>
    <rect x="2.4" y=".7" width="12.2" height="7.2" rx="1" fill="currentColor" fillOpacity=".34" />
    <path d="M.8 8.7H16.2" />
  </Svg>
);
export const Display = () => (
  <Svg w={15.5} h={13.5} line={1.2}>
    <rect x=".7" y=".7" width="14.1" height="9.6" rx="1.4" fill="currentColor" fillOpacity=".34" />
    <path d="M6.7 11.3H8.8M5.8 12.6H9.7" strokeWidth="1.6" />
  </Svg>
);
export const Mouse = () => (
  <Svg w={7} h={13}>
    <rect width="7" height="13" rx="3.5" />
  </Svg>
);
export const Pods = () => (
  <Svg w={17} h={13}>
    {[0, 1].map((side) => (
      <g key={side} transform={side ? 'matrix(-1 0 0 1 17 0)' : undefined}>
        <path d="M5.2 0A2.9 2.9 0 0 1 8 2.9V3.4C8 4.6 7.1 5.7 5.9 6.1V11.9A1.15 1.15 0 0 1 3.6 11.9V7.2L2.5 1.7C3 .7 4 0 5.2 0Z" />
        <circle
          cx="2.7"
          cy="4.9"
          r="2.05"
          fill="var(--m-fill)"
          stroke="currentColor"
          strokeOpacity=".5"
          strokeWidth="1.3"
        />
      </g>
    ))}
  </Svg>
);
export const Cube = () => (
  <Svg w={11.4} h={13}>
    <path d="M5.7 0 11 3 5.7 6 .4 3ZM0 3.8 5.3 6.8V13L.4 10.2A.8.8 0 0 1 0 9.5ZM11.4 3.8 6.1 6.8V13L11 10.2A.8.8 0 0 0 11.4 9.5Z" />
  </Svg>
);
export const Grid = () => (
  <Svg w={13} h={13}>
    {[
      [0, 0],
      [7, 0],
      [0, 7],
      [7, 7],
    ].map(([x, y]) => (
      <rect key={`${x}${y}`} x={x} y={y} width="6" height="6" rx="1.5" />
    ))}
  </Svg>
);
export const Eject = () => (
  <Svg w={9.6} h={9.6} line={0.9}>
    <path d="M4.800.6 9 5.6H.6ZM.8 7.2H8.8V9H.8Z" />
  </Svg>
);
export const Rack = () => (
  <Svg w={17} h={13} line={0.95}>
    <rect x=".5" y=".5" width="16" height="12" rx="1.9" />
    <path d="M.5 4.5H16.5M.5 8.5H16.5" />
    {[2.5, 6.5, 10.5].map((y) => (
      <circle key={y} cx="13" cy={y} r=".35" />
    ))}
  </Svg>
);
export const Lock = () => (
  <Svg w={13} h={13}>
    <rect y="5.3" width="8.7" height="7.7" rx="1.5" />
    <path
      d="M7.5 5.5V3.5a2.5 2.5 0 0 1 5 0V4.8"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.15"
    />
  </Svg>
);
export const Globe = () => (
  <Svg w={13} h={13} line={0.85}>
    <circle cx="6.5" cy="6.5" r="5.9" />
    <path d="M1 4.5C4 6 9.5 6 12 4.3M.8 8C4 9.8 9 9.8 12.2 8M6.500.6C3 3.5 3 9.5 6 12.4M7 .6C10.5 3.5 10.5 9 7.6 12.3" />
  </Svg>
);
const PATHS = {
  down: 'M6.5 3.3V9.5M4.4 7.5 6.5 9.7 8.6 7.5',
  up: 'M6.5 9.7V3.5M4.4 5.5 6.5 3.3 8.6 5.5',
  swap: 'M9.3 4.5H3.9M5.5 2.9 3.8 4.5 5.5 6.1M3.7 8.5H9.1M7.5 6.9 9.2 8.5 7.5 10.1',
  clock: 'M6.5 2.7V6.8L9 8.2',
};
export const Round = ({ kind }: { kind: keyof typeof PATHS }) => (
  <Svg w={13} h={13}>
    <circle cx="6.5" cy="6.5" r="6.45" />
    <path
      d={PATHS[kind]}
      fill="none"
      stroke="var(--m-back)"
      strokeWidth={kind === 'clock' ? 1.35 : 1.1}
    />
  </Svg>
);
export const Arrow = ({ up }: { up?: boolean }) => (
  <Svg w={11} h={13} line={1.25}>
    <path
      d={up ? 'M5.5 12.3V.8M.8 5.5 5.500.8 10.2 5.5' : 'M5.500.7V12.2M.8 7.5 5.5 12.2 10.2 7.5'}
    />
  </Svg>
);
export const Down = () => (
  <Svg w={7.4} h={4.6} line={1.05}>
    <path d="M.6.6 3.7 3.9 6.800.6" />
  </Svg>
);
export const Up = () => (
  <Svg w={7.4} h={4.6} line={1.05}>
    <path d="M.6 4 3.700.7 6.8 4" />
  </Svg>
);
export const Right = ({ big, left }: { big?: boolean; left?: boolean }) => (
  <svg
    viewBox="0 0 4.6 7.6"
    width={big ? 6.2 : 4.6}
    height={big ? 10.2 : 7.6}
    fill="none"
    stroke="currentColor"
    strokeWidth={big ? 0.8 : 1.05}
    {...round}
    aria-hidden="true"
  >
    <path d={left ? 'M4 .6.7 3.8 4 7' : 'M.6.6 3.9 3.800.6 7'} />
  </svg>
);
export const Check = () => (
  <Svg w={11} h={11} line={1.15}>
    <path d="M.7 6.2 4.2 10 10.200.9" />
  </Svg>
);

/** The ring of a dropdown: parts with rounded corners and a gap between them, by the app's own geometry. */
export function Ring({
  size = 92,
  parts,
  rest,
  children,
}: {
  size?: number;
  parts: { share: number; c: string; fill?: number }[];
  rest?: string;
  children: ReactNode;
}) {
  const out: ReactNode[] = [],
    inner = (size / 2) * 0.63,
    mid = size / 2;
  const segment = (start: number, end: number, fill: number) => {
    const full = size / 2 - inner,
      thick = fill > 0 ? Math.min(Math.max(full * fill, 2.6), full) : 0,
      outer = inner + thick;
    if (!thick || end <= start) return '';
    const p = (r: number, a: number) =>
      `${(mid + r * Math.cos(a)).toFixed(2)} ${(mid + r * Math.sin(a)).toFixed(2)}`;
    if (end - start >= 1)
      return [outer, inner]
        .map((r) => `M${p(r, 0)}A${r} ${r} 0 1 1 ${p(r, Math.PI)}A${r} ${r} 0 1 1 ${p(r, 0)}Z`)
        .join('');
    const first = start * 2 * Math.PI - Math.PI / 2,
      last = end * 2 * Math.PI - Math.PI / 2,
      gap = (size * 0.024) / 2,
      sweep = last - first;
    let corner = Math.min(size * 0.045, thick / 2);
    if (sweep < Math.PI) {
      const h = Math.sin(sweep / 2);
      corner = Math.max(
        Math.min(corner, (h * inner - gap) / (1 - h), (h * outer - gap) / (1 + h)),
        0,
      );
    }
    const o = Math.asin(Math.min((gap + corner) / (outer - corner), 1)),
      n = Math.asin(Math.min((gap + corner) / (inner + corner), 1));
    const side = (r: number, a: number, turn: number) => {
      const x = mid + r * Math.cos(a),
        y = mid + r * Math.sin(a);
      return `${(x + corner * Math.cos(turn)).toFixed(2)} ${(y + corner * Math.sin(turn)).toFixed(2)}`;
    };
    const c = `A${corner.toFixed(2)} ${corner.toFixed(2)} 0 0 1 `;
    return `M${side(outer - corner, first + o, first - Math.PI / 2)}${c}${p(outer, first + o)}A${outer} ${outer} 0 ${sweep - 2 * o > Math.PI ? 1 : 0} 1 ${p(outer, last - o)}${c}${side(outer - corner, last - o, last + Math.PI / 2)}L${side(inner + corner, last - n, last + Math.PI / 2)}${c}${p(inner, last - n)}A${inner} ${inner} 0 ${sweep - 2 * n > Math.PI ? 1 : 0} 0 ${p(inner, first + n)}${c}${side(inner + corner, first + n, first + 1.5 * Math.PI)}Z`;
  };
  let at = 0;
  parts.forEach((part, i) => {
    const end = Math.min(1, at + part.share);
    if (part.fill !== undefined)
      out.push(<path key={`${i}u`} d={segment(at, end, 1)} fill={part.c} opacity=".28" />);
    if (end > at) out.push(<path key={i} d={segment(at, end, part.fill ?? 1)} fill={part.c} />);
    at = end;
  });
  if (at < 0.995)
    out.push(
      <path
        key="rest"
        d={segment(at, 1, 1)}
        fill={rest ?? 'var(--m-fill)'}
        opacity={rest ? 0.26 : 1}
        fillRule="evenodd"
      />,
    );
  return (
    <span className="m-ring" style={{ width: size, height: size, fontSize: size * 0.2 }}>
      <svg viewBox={`0 0 ${size} ${size}`} aria-hidden="true">
        {out}
      </svg>
      <b>{children}</b>
    </span>
  );
}
