// Controls as macOS draws them.
import type { CSSProperties } from 'react';
import Glyph from '../components/Glyph';

export const Tile = ({ tint, icon }: { tint: string; icon: { w: number; d: string } }) => (
  <span className="m-tile" style={{ background: tint }}>
    <Glyph icon={icon} />
  </span>
);
export const Switch = ({
  on,
  set,
  label,
  small,
}: {
  on: boolean;
  set: (on: boolean) => void;
  label: string;
  small?: boolean;
}) => (
  <button
    type="button"
    role="switch"
    aria-checked={on}
    aria-label={label}
    className={`m-switch ${small ? 'm-small' : ''}`}
    onClick={(e) => {
      e.stopPropagation();
      set(!on);
    }}
  />
);
export function Segments<V extends string | number>({
  options,
  value,
  set,
  label,
}: {
  options: [V, string][];
  value: V;
  set: (value: V) => void;
  label: string;
}) {
  return (
    <span className="m-segments" role="radiogroup" aria-label={label}>
      {options.map(([v, name]) => (
        <button
          key={v}
          type="button"
          role="radio"
          aria-checked={v === value}
          onClick={() => set(v)}
        >
          {name}
        </button>
      ))}
    </span>
  );
}
export const Slider = ({
  value,
  max = 100,
  set,
  label,
  color,
  middle,
}: {
  value: number;
  max?: number;
  set: (value: number) => void;
  label: string;
  color?: string;
  middle?: boolean;
}) => (
  <span className={`m-slider ${middle ? 'm-middle' : ''}`}>
    <input
      type="range"
      min="0"
      max={max}
      value={value}
      aria-label={label}
      onChange={(e) => set(+e.target.value)}
      style={{ '--part': value / max, '--fill': color ?? 'var(--m-accent)' } as CSSProperties}
    />
  </span>
);
export const SymbolIcon = ({
  d,
  size = 15,
  fill,
}: {
  d: string;
  size?: number;
  fill?: boolean;
}) => (
  <svg
    viewBox="0 0 16 16"
    width={size}
    height={size}
    aria-hidden="true"
    fill={fill ? 'currentColor' : 'none'}
    stroke={fill ? 'none' : 'currentColor'}
    strokeWidth="1.25"
    strokeLinecap="round"
    strokeLinejoin="round"
  >
    <path d={d} />
  </svg>
);
export const S = {
  gear: 'M8 5.6a2.4 2.4 0 1 0 0 4.8 2.4 2.4 0 0 0 0-4.8M8 1.4l.9 1.7 1.9-.5.5 1.9 1.9.6-.6 1.8L14.6 8l-1.9 1.1.6 1.8-1.9.6-.5 1.9-1.9-.5L8 14.6l-.9-1.7-1.9.5-.5-1.9-1.9-.6.6-1.8L1.4 8l1.9-1.1-.6-1.8 1.9-.6.5-1.9 1.9.5Z',
  bars: 'M1.5 9.5h3.2v4H1.5ZM6.4 6h3.2v7.5H6.4ZM11.3 2.5h3.2v11h-3.2Z',
  down: 'M4 6.2 8 10l4-3.8',
  right: 'M6.2 4 10 8l-3.8 4',
  plus: 'M8 2.5v11M2.5 8h11',
  check: 'M3 8.6 6.3 12 13 4.2',
  trash: 'M2.8 4h10.4M6 4V2.5h4V4M4 4l.6 9.5h6.8L12 4M6.5 6.5v4.5M9.5 6.5v4.5',
  wifi: 'M1.5 6.2a9.3 9.3 0 0 1 13 0M4 8.9a5.7 5.7 0 0 1 8 0M6.5 11.5a2.1 2.1 0 0 1 3 0',
  bolt: 'M9.5 1 3.5 9h4L6.5 15l6-8h-4Z',
  speaker: 'M2 6v4h2.5L8 13V3L4.5 6ZM10.5 6a3 3 0 0 1 0 4M12.4 4a5.6 5.6 0 0 1 0 8',
  mic: 'M8 1.5a2 2 0 0 0-2 2v4a2 2 0 0 0 4 0v-4a2 2 0 0 0-2-2M3.8 7.5a4.2 4.2 0 0 0 8.4 0M8 11.7v2.8M5.8 14.5h4.4',
  laptop: 'M3.5 3.5h9v7h-9ZM1.5 12.5h13',
  display: 'M1.8 3h12.4v8H1.8ZM6 13.5h4M8 11v2.5',
  eject: 'M8 4 3.5 9h9ZM3.5 11.5h9',
};
/** The red button that takes a row out of a list. */
export const Trash = ({ label, act }: { label: string; act: () => void }) => (
  <button
    type="button"
    className="m-delete"
    aria-label={label}
    onClick={(e) => {
      e.stopPropagation();
      act();
    }}
  >
    <SymbolIcon d={S.trash} size={16} />
  </button>
);
export const plus = <SymbolIcon d={S.plus} size={13} />;
