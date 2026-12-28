// The site's pictures of the app, in both looks.
import { getImage } from 'astro:assets';

export type Picture = { light: string; dark: string; width: number; height: number };

const files = import.meta.glob<{ default: ImageMetadata }>('../assets/*.png', { eager: true });
const file = (name: string) => files[`../assets/${name}.png`].default;

/** A picture that follows the system's light or dark look, at `width` points for Retina displays. */
export async function picture(name: string, width: number, quality = 82): Promise<Picture> {
  const [light, dark] = [file(name), file(`${name}-dark`)];
  const [a, b] = await Promise.all(
    [light, dark].map((src) =>
      getImage({ src, width: Math.min(width * 2, src.width), format: 'webp', quality }),
    ),
  );
  return {
    light: a.src,
    dark: b.src,
    width,
    height: Math.round((width * light.height) / light.width),
  };
}
