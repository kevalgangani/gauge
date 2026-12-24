// A Dock with Gauge's modules, on the library's glass. The tiles near the pointer grow, as in macOS; a click opens
// that module's dropdown in the menu bar.
import { useRef, useState } from 'react';
import type { Module } from '../lib/modules';
import Glyph from './Glyph';
import { GlassCard } from './liquid-glass/glass-card';

export default function Dock({ modules }: { modules: Module[] }) {
  const row = useRef<HTMLUListElement>(null);
  const [pointer, setPointer] = useState<number | null>(null);
  const scale = (index: number) => {
    const tile = row.current?.children[index] as HTMLElement | undefined;
    if (pointer === null || !tile || !row.current) return 1;
    const middle = row.current.getBoundingClientRect().left + tile.offsetLeft + tile.offsetWidth / 2;
    return 1 + 0.42 * Math.exp(-(((pointer - middle) / 62) ** 2));
  };
  return (
    <GlassCard tint={0.18} blur={10} className="dock">
      <ul ref={row} data-dock onPointerMove={(e) => e.pointerType === 'mouse' && setPointer(e.clientX)} onPointerLeave={() => setPointer(null)}>
        {modules.map((m, i) => (
          <li key={m.id}>
            <button type="button" aria-label={`${m.name}: show its dropdown`} style={{ transform: `scale(${scale(i)})` }}
              onClick={() => window.dispatchEvent(new CustomEvent('gauge:open', { detail: m.id }))}>
              <span className="tile" style={{ background: m.tint }}><Glyph icon={m.icon} size={26} /></span>
              <span className="dock-label" aria-hidden="true">{m.name}</span>
            </button>
          </li>
        ))}
      </ul>
    </GlassCard>
  );
}
