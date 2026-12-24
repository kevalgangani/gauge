// The Clock dropdown's face and cities, with the real time.
import { useEffect, useState } from 'react';

const cities: [string, string][] = [['New York', 'America/New_York'], ['London', 'Europe/London'], ['Tokyo', 'Asia/Tokyo']];

export default function Clocks() {
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => { setNow(new Date()); const t = window.setInterval(() => setNow(new Date()), 1000); return () => window.clearInterval(t); }, []);
  const [h, m, s] = now ? [now.getHours(), now.getMinutes(), now.getSeconds()] : [9, 41, 0];
  const time = (zone?: string) => (now ? now.toLocaleTimeString('en', { hour: 'numeric', minute: '2-digit', timeZone: zone }) : '9:41 AM');
  const hour = (zone: string) => (now ? Number(now.toLocaleString('en', { hour: 'numeric', hourCycle: 'h23', timeZone: zone })) : 9);
  const hand = (turn: number, length: number, width: number, color = 'currentColor') => <line x1="50" y1="50" x2="50" y2={50 - length} stroke={color} strokeWidth={width} strokeLinecap="round" transform={`rotate(${turn} 50 50)`} />;
  return (
    <div className="mt-9">
      <div className="flex items-center gap-7">
        <svg viewBox="0 0 100 100" className="size-[124px] shrink-0 text-[#10131a]" aria-hidden="true">
          <circle cx="50" cy="50" r="49" fill="#fff" stroke="rgb(0 0 0 / .15)" />
          {[...Array(12)].map((_, i) => <line key={i} x1="50" y1="7" x2="50" y2={i % 3 ? 11 : 15} stroke="currentColor" strokeWidth={i % 3 ? 1.4 : 2.4} strokeLinecap="round" transform={`rotate(${i * 30} 50 50)`} />)}
          {hand((h % 12) * 30 + m / 2, 25, 5)}{hand(m * 6 + s / 10, 36, 4)}{hand(s * 6, 39, 1.4, '#ff9500')}<circle cx="50" cy="50" r="2.6" fill="#ff9500" />
        </svg>
        <p className="m-0 text-[46px] leading-none font-bold tracking-[-0.04em] tabular-nums">{time()}</p>
      </div>
      <ul className="m-0 mt-8 list-none p-0 text-[16px]">
        {cities.map(([city, zone]) => <li key={city} className="flex items-center justify-between border-t border-line py-3"><span>{city}</span><span className="font-semibold tabular-nums">{hour(zone) >= 6 && hour(zone) < 18 ? '☀︎' : '☾'} {time(zone)}</span></li>)}
      </ul>
    </div>
  );
}
