// The FAQ as the library's GlassAccordion tiles: one question opens at a time.
import {
  GlassAccordion,
  GlassAccordionContent,
  GlassAccordionItem,
  GlassAccordionTrigger,
} from '../liquid-glass/glass-accordion';

type Props = { items: { q: string; a: string }[] };

export default function GlassFaq({ items }: Props) {
  return (
    <GlassAccordion variant="tiles" className="w-full text-ink">
      {items.map((item, i) => (
        <GlassAccordionItem key={item.q} value={`q${i}`}>
          <GlassAccordionTrigger>{item.q}</GlassAccordionTrigger>
          <GlassAccordionContent>{item.a}</GlassAccordionContent>
        </GlassAccordionItem>
      ))}
    </GlassAccordion>
  );
}
