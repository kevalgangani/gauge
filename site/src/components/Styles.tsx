// The ways a menu bar item can look, larger than life and moving, drawn as the app draws them.
import { useEffect, useState } from 'react';
import Glyph from './Glyph';

const FIRST = [18, 22, 31, 27, 24, 36, 52, 44, 30, 26, 22, 28, 41, 38, 29, 24];

export default function Styles({ icon }: { icon: { w: number; d: string } }) {
  const [history, setHistory] = useState(FIRST);
  useEffect(() => {
    const timer = window.setInterval(() => {
      if (!document.hidden)
        setHistory((h) => [
          ...h.slice(1),
          Math.min(78, Math.max(9, h[h.length - 1] + (Math.random() - 0.5) * 26)),
        ]);
    }, 1400);
    return () => window.clearInterval(timer);
  }, []);
  const now = history[history.length - 1];
  const points = history.map((v, i) => `${(i / 15) * 30},${12.4 - (v / 100) * 12}`);
  const value = `${Math.round(now)}%`;
  const looks: [string, React.ReactNode][] = [
    [
      'Symbol & Value',
      <>
        <Glyph icon={icon} />
        {value}
      </>,
    ],
    [
      'Label & Value',
      <span className="flex flex-col items-center text-[6.6px] leading-[1.02] font-semibold">
        <span>CPU</span>
        <span>{value}</span>
      </span>,
    ],
    [
      'Graph',
      <svg width="30" height="13" viewBox="0 0 30 13" aria-hidden="true">
        <polygon points={`0,13 ${points.join(' ')} 30,13`} fill="currentColor" opacity=".28" />
        <polyline
          points={points.join(' ')}
          fill="none"
          stroke="currentColor"
          strokeWidth="1.1"
          strokeLinejoin="round"
        />
      </svg>,
    ],
    [
      'Histogram',
      <svg width="30" height="13" viewBox="0 0 30 13" aria-hidden="true">
        {history.slice(-10).map((v, i) => (
          <rect
            key={i}
            x={i * 3}
            width="2"
            y={13 - v / 7.7}
            height={v / 7.7}
            rx=".5"
            fill="currentColor"
          />
        ))}
      </svg>,
    ],
    [
      'Ring',
      <svg width="13" height="13" viewBox="0 0 13 13" aria-hidden="true">
        <g fill="none" stroke="currentColor" strokeWidth="2.2" transform="rotate(-90 6.5 6.5)">
          <circle cx="6.5" cy="6.5" r="5.2" opacity=".28" />
          <circle
            cx="6.5"
            cy="6.5"
            r="5.2"
            pathLength="100"
            strokeDasharray={`${now} 100`}
            strokeLinecap="round"
            className="ease"
          />
        </g>
      </svg>,
    ],
    [
      'Bar',
      <svg width="6" height="13" viewBox="0 0 6 13" aria-hidden="true">
        <rect width="6" height="13" rx="2" fill="currentColor" opacity=".28" />
        <rect
          y={13 - now * 0.13}
          width="6"
          height={now * 0.13}
          rx="2"
          fill="currentColor"
          className="ease"
        />
      </svg>,
    ],
  ];
  return (
    <ul className="looks">
      {looks.map(([name, look]) => (
        <li key={name}>
          <span className="look">{look}</span>
          <span className="look-name">{name}</span>
        </li>
      ))}
    </ul>
  );
}
