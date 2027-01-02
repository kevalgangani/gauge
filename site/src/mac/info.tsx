// What the app knows of its modules: names, colours, icons, the parts of their dropdowns and pages.
import icons from '../data/icons.json';
import type { Id, Mac } from './store';

const T = {
  blue: ['#33a1ff', '#0070f0'],
  purple: ['#e04bf0', '#b020d8'],
  green: ['#4cd964', '#22b14c'],
  gray: ['#a6a6ab', '#7d7d83'],
  orange: ['#ffae42', '#f57f17'],
  indigo: ['#7d7aff', '#4f46e0'],
  red: ['#ff5a50', '#e8241a'],
  pink: ['#ff4f70', '#ea0f3c'],
  brown: ['#c39a78', '#94684a'],
  teal: ['#4fd0d8', '#1ba0b0'],
  amber: ['#eda42f', '#e08a00'],
};
type Info = {
  name: string;
  tint: string;
  icon: { w: number; d: string };
  third: 'Alerts' | 'Options';
  parts: [string, string][];
  about: string;
};
const info = (
  name: string,
  tint: keyof typeof T,
  id: string,
  third: Info['third'],
  parts: string[],
  about: string,
): Info => ({
  name,
  tint: `linear-gradient(${T[tint][0]}, ${T[tint][1]})`,
  icon: (icons.signs as Record<string, { w: number; d: string }>)[id],
  third,
  about,
  parts: parts.map((p) => [p, p]),
});

export const INFO: Record<Id, Info> = {
  cpu: info(
    'CPU',
    'blue',
    'cpu',
    'Alerts',
    ['Overview', 'Usage history', 'GPU', 'Cores', 'Load average', 'Top processes', 'App shortcuts'],
    'Load, every core and the busiest apps.',
  ),
  gpu: info(
    'GPU',
    'purple',
    'gpu',
    'Alerts',
    ['Overview', 'Usage history', 'Details', 'App shortcuts'],
    'Graphics load and its history.',
  ),
  memory: info(
    'Memory',
    'green',
    'memory',
    'Alerts',
    ['Overview', 'Usage history', 'Breakdown', 'Pages', 'Top processes', 'App shortcuts'],
    'Memory used, its parts, pressure and swap.',
  ),
  disk: info(
    'Disk',
    'gray',
    'disk',
    'Alerts',
    [
      'Overview',
      'Activity',
      'Disks',
      'Network disks',
      'Removable disks',
      'Not mounted',
      'App shortcuts',
    ],
    'Space and activity, and buttons to eject.',
  ),
  sensors: info(
    'Sensors',
    'orange',
    'sensors',
    'Alerts',
    ['Overview', 'Temperature history', 'Fan history', 'Fans', 'Temperatures', 'App shortcuts'],
    'Temperatures and every fan.',
  ),
  network: info(
    'Network',
    'indigo',
    'network',
    'Options',
    [
      'Overview',
      'Usage history',
      'Interfaces',
      'Addresses',
      'Public address',
      'This session',
      'Top processes',
      'App shortcuts',
    ],
    'Speeds, addresses and the busiest apps.',
  ),
  battery: info(
    'Battery',
    'green',
    'battery',
    'Alerts',
    ['Overview', 'Charge history', 'Health', 'Power', 'Energy use', 'Devices', 'App shortcuts'],
    'Charge, health and what drains it.',
  ),
  bluetooth: info(
    'Bluetooth',
    'blue',
    'bluetooth',
    'Alerts',
    ['Devices', 'App shortcuts'],
    'Batteries of AirPods and Magic devices.',
  ),
  clock: info(
    'Clock',
    'red',
    'clock',
    'Options',
    ['Overview', 'Calendar', 'World clocks', 'App shortcuts'],
    'The time, a calendar and world clocks.',
  ),
  sound: info(
    'Sound',
    'pink',
    'sound',
    'Options',
    ['Output', 'App volume', 'Microphone', 'App shortcuts'],
    'Outputs, app volume and Mic Mute.',
  ),
  keepAwake: info(
    'Keep Awake',
    'brown',
    'keepAwake',
    'Options',
    ['Overview', 'Durations', 'Display'],
    'Stops your Mac from sleeping for a while.',
  ),
  combined: info(
    'Combined',
    'indigo',
    'combined',
    'Options',
    ['Readings'],
    'Several readings in one item.',
  ),
};
/** The apps of this Mac that can be added to a list: the names of their icons, and their own. */
export const APPS = [
  ['disk', 'Disk Utility'],
  ['activity', 'Activity Monitor'],
  ['safari', 'Safari'],
  ['photos', 'Photos'],
  ['music', 'Music'],
  ['xcode', 'Xcode'],
];
/** The colours a dropdown's charts can take: their names and what they are unless changed. */
export const CHARTS: Partial<Record<Id, [string, string][]>> = {
  cpu: [
    ['System', '#ff383c'],
    ['User', '#0088ff'],
    ['1 min', '#0088ff'],
    ['5 min', '#cb30e0'],
    ['15 min', '#00c3d0'],
  ],
  gpu: [['Usage', '#cb30e0']],
  memory: [
    ['App', '#0088ff'],
    ['Wired', '#ff8d28'],
    ['Compressed', '#cb30e0'],
  ],
  disk: [
    ['Read', '#34c759'],
    ['Write', '#ff8d28'],
    ['Used', '#0088ff'],
  ],
  sensors: [['Temperature', '#ff8d28']],
  clock: [['Today', '#ff383c']],
  network: [
    ['Download', '#0088ff'],
    ['Upload', '#ff383c'],
  ],
  battery: [['Charge', '#34c759']],
};
/** A dropdown's sections, in the order chosen in Settings. */
export const parts = (id: Id, mac: Mac) => mac.parts[id] ?? INFO[id].parts.map(([p]) => p);
export const colorKey = (id: Id, name: string) =>
  `--c-${id}-${name.replace(/ /g, '').toLowerCase()}`;
export const IDS = [
  'cpu',
  'gpu',
  'memory',
  'disk',
  'sensors',
  'network',
  'battery',
  'bluetooth',
  'clock',
  'sound',
  'keepAwake',
  'combined',
] as Id[];
export const TINT = Object.fromEntries(
  Object.entries(T).map(([k, [a, b]]) => [k, `linear-gradient(${a}, ${b})`]),
) as Record<keyof typeof T, string>;
