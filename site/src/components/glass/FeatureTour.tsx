// A tour of Gauge's real screens: the library's GlassTabs choose one, shown on a pastel panel
// with a GlassCard caption, as Apple's product pages switch between views.
import { useState } from 'react';
import { GlassCard } from '../liquid-glass/glass-card';
import { GlassTabs } from '../liquid-glass/glass-tabs';

export type TourStop = {
  id: string;
  label: string;
  title: string;
  text: string;
  img: { src: string; srcset: string; width: number; height: number; alt: string };
  /** A wide screenshot (a Settings window) rather than a narrow dropdown. */
  wide?: boolean;
};

export default function FeatureTour({ stops }: { stops: TourStop[] }) {
  const [current, setCurrent] = useState(stops[0].id);
  const stop = stops.find((s) => s.id === current) ?? stops[0];
  return (
    <div className="pastel relative overflow-hidden rounded-[28px] px-5 pt-8 pb-10 sm:px-10">
      {/* On a narrow screen the tabs scroll sideways. */}
      <div className="-mx-5 -my-2 flex overflow-x-auto px-5 py-2 [scrollbar-width:none] sm:-mx-10 sm:px-10">
        <GlassTabs className="mx-auto shrink-0" aria-label="Choose a screen" size="md" value={current} onValueChange={setCurrent}
          options={stops.map((s) => ({ value: s.id, label: s.label }))} />
      </div>
      <div className="relative mt-8 flex flex-col items-center sm:min-h-[560px] sm:flex-row sm:items-start sm:justify-center">
        <img key={stop.id} src={stop.img.src} srcSet={stop.img.srcset} sizes={stop.wide ? '(min-width: 1024px) 780px, 100vw' : '340px'}
          width={stop.img.width} height={stop.img.height} alt={stop.img.alt} loading="lazy" decoding="async"
          className={stop.wide ? 'h-auto w-full max-w-[780px]' : 'h-auto w-[300px] sm:w-[340px]'} />
        <GlassCard tint={0.6} blur={14} className="mt-6 w-full max-w-[340px] rounded-[22px] p-6 text-neutral-900 sm:absolute sm:bottom-0 sm:left-0 sm:mt-0 sm:w-[320px]">
          <h3 className="m-0 text-[21px] font-semibold tracking-[-0.01em]">{stop.title}</h3>
          <p className="mt-1.5 mb-0 text-[15px] leading-[1.45] text-neutral-600">{stop.text}</p>
        </GlassCard>
      </div>
    </div>
  );
}
