// Gauge's Settings window on the desktop: the library's glass tabs turn its pages.
import { useState } from 'react';
import type { Picture } from '../../lib/modules';
import { GlassTabs } from '../liquid-glass/glass-tabs';

export type TourStop = { id: string; label: string; text: string; alt: string; shot: Picture };

export default function FeatureTour({ stops }: { stops: TourStop[] }) {
  const [current, setCurrent] = useState(stops[0].id);
  const stop = stops.find((s) => s.id === current) ?? stops[0];
  return (
    <div className="flex flex-col items-center">
      <GlassTabs aria-label="Choose a page of Settings" size="md" value={current} onValueChange={setCurrent} options={stops.map((s) => ({ value: s.id, label: s.label }))} />
      <p className="mt-6 mb-0 min-h-[3.2em] max-w-[34em] text-center text-[17px] text-muted">{stop.text}</p>
      <picture key={stop.id} className="rise block w-full max-w-[936px]">
        <source srcSet={stop.shot.dark} media="(prefers-color-scheme: dark)" />
        <img src={stop.shot.light} width={stop.shot.width} height={stop.shot.height} alt={stop.alt} loading="lazy" className="h-auto w-full" />
      </picture>
    </div>
  );
}
