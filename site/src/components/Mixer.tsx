// The Sound dropdown's app volumes, to move with one's own hand.
import { useState } from 'react';

const apps: [string, string, number][] = [['Music', 'linear-gradient(#ff6d8a,#e01a44)', 70], ['Safari', 'linear-gradient(#5cc0ff,#1673e6)', 100], ['Podcasts', 'linear-gradient(#d17bff,#8a2fd0)', 150]];

export default function Mixer() {
  const [volumes, setVolumes] = useState(apps.map((a) => a[2]));
  const [muted, setMuted] = useState(false);
  return (
    <div className="mt-10 flex flex-col gap-6">
      {apps.map(([name, tint], i) => (
        <label key={name} className="grid grid-cols-[30px_5em_1fr_3.2em] items-center gap-3 text-[16px]">
          <span className="grid size-[30px] place-items-center rounded-[8px] text-[14px] font-bold text-white" style={{ background: tint }} aria-hidden="true">{name[0]}</span>
          <span>{name}</span>
          <input type="range" min="0" max="200" value={volumes[i]} className="slider" style={{ '--part': `${volumes[i] / 2}%`, '--fill': volumes[i] > 100 ? 'var(--sys-orange)' : 'var(--sys-blue)' } as React.CSSProperties}
            onChange={(e) => setVolumes(volumes.map((v, n) => (n === i ? +e.target.value : v)))} />
          <output className="text-right font-semibold tabular-nums">{volumes[i]}%</output>
        </label>
      ))}
      <label className="mt-1 flex items-center justify-between border-t border-line pt-6 text-[16px]">Mute every microphone
        <input type="checkbox" role="switch" className="switch" checked={muted} onChange={() => setMuted(!muted)} />
      </label>
    </div>
  );
}
