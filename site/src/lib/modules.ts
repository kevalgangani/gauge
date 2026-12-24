// Gauge's twelve modules: their colours in Settings, the app's own icons, and their dropdowns in both looks.
import { getImage } from 'astro:assets';
import icons from '../data/icons.json';

export type Picture = { light: string; dark: string; width: number; height: number };
export type Module = { id: string; name: string; text: string; tint: string; icon: { w: number; d: string }; shot: Picture };

const files = import.meta.glob<{ default: ImageMetadata }>('../assets/*.png', { eager: true });
const file = (name: string) => files[`../assets/${name}.png`].default;

/** A picture that follows the system's light or dark look, at `width` points for Retina displays. */
export async function picture(name: string, width: number, quality = 82): Promise<Picture> {
  const [light, dark] = [file(name), file(`${name}-dark`)];
  const [a, b] = await Promise.all([light, dark].map((src) => getImage({ src, width: Math.min(width * 2, src.width), format: 'webp', quality })));
  return { light: a.src, dark: b.src, width, height: Math.round((width * light.height) / light.width) };
}

const all: [string, string, string, string, string][] = [
  ['cpu', 'CPU', 'Load, every core and the busiest apps.', '#4aa8ff', '#0a6cf5'],
  ['gpu', 'GPU', 'Graphics load and its history.', '#d17bff', '#9a35d6'],
  ['memory', 'Memory', 'Memory used, its parts, pressure and swap.', '#6fe08a', '#23a748'],
  ['disk', 'Disk', 'Space and activity, and buttons to eject.', '#b4b4bb', '#77777f'],
  ['sensors', 'Sensors', 'Temperatures and every fan.', '#ffb655', '#f07f00'],
  ['network', 'Network', 'Speeds, addresses and the busiest apps.', '#8d8bff', '#4a47d1'],
  ['battery', 'Battery', 'Charge, health and what drains it.', '#6fe08a', '#23a748'],
  ['bluetooth', 'Bluetooth', 'Batteries of AirPods and Magic devices.', '#4aa8ff', '#0a6cf5'],
  ['clock', 'Clock', 'The time, a calendar and world clocks.', '#ff7a70', '#e2291f'],
  ['sound', 'Sound', 'Outputs, app volume and Mic Mute.', '#ff6d8a', '#e01a44'],
  ['keepAwake', 'Keep Awake', 'Stops your Mac from sleeping for a while.', '#c4a883', '#8b6c46'],
  ['combined', 'Combined', 'Several readings in one item.', '#8d8bff', '#4a47d1'],
];

export const modules: Module[] = await Promise.all(
  all.map(async ([id, name, text, from, to]) => ({
    id, name, text, tint: `linear-gradient(${from}, ${to})`, icon: icons[id as keyof typeof icons], shot: await picture(`dropdown-${id}`, 356),
  })),
);
