// Rows of Settings pages, and every module's Alerts and Options and those of the tools as lists of them.
import type { ReactNode } from 'react';
import { Segments, Slider, Switch } from './parts';
import { type Id, type Mac, option, set } from './store';
import { Popup } from './ui';

export type Control =
  | boolean
  | { choose: string[]; at?: number; off?: boolean }
  | { pick: string[]; at?: number }
  | { ms: number }
  | { keys: string }
  | { fixed: string }
  | { ticks: string[] }
  | { system: true }
  | { show: ReactNode };
export type Row = [name: string, control: Control, detail?: ReactNode];
export type Group = { title?: string; rows: Row[]; note?: string };

export const Card = ({
  title,
  note,
  children,
}: {
  title?: ReactNode;
  note?: ReactNode;
  children: ReactNode;
}) => (
  <section className="m-group">
    {title && <h3>{title}</h3>}
    <div className="m-card">{children}</div>
    {note && <p className="m-under">{note}</p>}
  </section>
);
export const Line = ({
  name,
  detail,
  children,
}: {
  name: ReactNode;
  detail?: ReactNode;
  children?: ReactNode;
}) => (
  <div className="m-form">
    <span>
      {name}
      {detail && <small>{detail}</small>}
    </span>
    {children}
  </div>
);

/** The settings of a tool, which can't be changed until it is on. They can be read, also by screen readers. */
export const Waiting = ({ on, children }: { on: boolean; children: ReactNode }) => (
  <fieldset disabled={!on} className={on ? undefined : 'm-waiting'}>
    {children}
  </fieldset>
);

export const OPTIONS: Partial<Record<Id, Group[]>> = {
  battery: [
    {
      title: 'Style',
      rows: [
        [
          'Different style for each power state',
          false,
          'The Battery item changes when you plug in or unplug.',
        ],
      ],
    },
  ],
  keepAwake: [
    {
      title: "While it's on",
      rows: [
        [
          'Keep the display on too',
          false,
          'Otherwise the display turns off as usual while the Mac stays awake.',
        ],
        [
          'Stop at battery level',
          { pick: ['10%', '20%', '30%', 'Never'], at: 1 },
          '10%, 20%, 30%, or never.',
        ],
      ],
      note: 'Closing the lid still puts the Mac to sleep.',
    },
    {
      title: 'Shortcuts',
      rows: [
        ['Turn Keep Awake on or off', { keys: 'keepAwake.toggle' }],
        ['Open its dropdown', { keys: 'keepAwake' }],
      ],
    },
  ],
  network: [
    {
      title: 'Speeds',
      rows: [
        [
          'Count speed on',
          { pick: ['All adapters', 'Main adapter', 'Wi-Fi (en0)'] },
          'Every Wi-Fi and Ethernet adapter, the main one, or one you choose.',
        ],
        ['Units', { pick: ['Automatic', 'Bytes', 'Bits'] }, 'In bytes, or in bits such as Mbps.'],
        ['Decimal places', { choose: ['Automatic', '0', '1', '2'] }],
      ],
    },
    {
      title: 'Addresses',
      rows: [
        [
          'Show public IP address',
          false,
          'Asks geojs.io every 10 minutes and when your network changes. The IPv6 address is read from this Mac when possible. The menu bar item “Country” needs this.',
        ],
        [
          'Show Wi-Fi network name',
          false,
          'Needs Location permission, only to show this name. Gauge never asks your Mac for your location.',
        ],
      ],
    },
  ],
  sound: [
    {
      title: 'Output priority',
      rows: [['Choose by priority', false]],
      note: 'The first output in the list that is connected is used.',
    },
    {
      title: 'Microphone priority',
      rows: [['Choose by priority', false]],
      note: 'The first microphone in the list that is connected is used.',
    },
    {
      title: 'Volume',
      rows: [
        ['Finer volume key steps', false],
        ['Lower volume when headphones disconnect', false],
        [
          'Play sound effects through',
          { pick: ['MacBook Pro Speakers', 'AirPods Pro', 'Studio Display'] },
        ],
      ],
    },
    {
      title: 'Shortcuts',
      rows: [
        ['Next Sound Output', { keys: 'sound.next' }],
        [
          'It moves between',
          { ticks: ['AirPods Pro', 'MacBook Pro Speakers', 'Studio Display'] },
          'With none ticked, it moves between every output.',
        ],
        ['Mic Mute', { keys: 'sound.mute' }],
        ['Let call apps turn off Mic Mute', false],
      ],
    },
  ],
};
export const SWITCHER: [string, Group[]][] = [
  [
    'Shortcuts',
    [
      {
        title: 'Shortcuts',
        rows: [
          ['All apps and windows', { fixed: '⌘⇥' }],
          ['Windows of the app in front', { fixed: '⌘`' }],
          ['All windows', false, "Every app's windows, without apps that have none."],
          [
            "Replace macOS's shortcuts on the same keys",
            true,
            "macOS's shortcuts work again as soon as the switcher is off or Gauge quits.",
          ],
        ],
        note: 'Hold the modifier keys to keep it open and let go to choose. Add Shift to go backwards.',
      },
      {
        title: 'Permissions',
        rows: [
          [
            'Accessibility',
            { system: true },
            'Needed to see the shortcuts and to list and bring forward windows.',
          ],
          [
            'Screen Recording',
            { system: true },
            'Only for pictures of windows. Without it, app icons take their place.',
          ],
        ],
      },
    ],
  ],
  [
    'Appearance',
    [
      {
        title: 'Size and contents',
        rows: [
          ['Size', { choose: ['Small', 'Normal', 'Large', 'Extra Large'], at: 1 }],
          ['Most windows in a row', { pick: ['Automatic', '4', '6', '8'] }],
          ['Show only the pictures', false, 'Leaves out titles, app names and icons.'],
        ],
      },
      {
        title: 'Opening',
        rows: [
          [
            'Open on the display',
            { pick: ['With the pointer', 'With the menu bar', 'With the active window'] },
          ],
          [
            'Wait before opening',
            { ms: 100 },
            'Letting go sooner switches without showing anything.',
          ],
          [
            'Ignore the pointer until it clicks',
            false,
            "Moving it over an entry doesn't highlight that entry.",
          ],
        ],
      },
    ],
  ],
  [
    'Windows',
    [
      {
        title: 'Windows',
        rows: [
          ['Minimized windows', { choose: ['By Last Use', 'At the End', 'Not at All'] }],
          ['List fullscreen windows', true],
          ['Leave out windows on other Spaces', false, 'Fullscreen windows stay listed.'],
          ['Leave out windows on other displays', false, 'Apps without a window are left out too.'],
        ],
      },
      {
        title: 'Apps',
        rows: [
          [
            'List each app once',
            false,
            "“All apps and windows” then shows only an app's latest window.",
          ],
          [
            'Apps without a window',
            { choose: ['None', 'Finder', 'All'], at: 2, off: true },
            "While ⌘⇥ opens Gauge's switcher, apps without a window are always listed. Your own choice is kept.",
          ],
        ],
      },
    ],
  ],
  [
    'Apps',
    [
      {
        title: 'Rules for single apps',
        rows: ['Mail', 'Music', 'Podcasts'].map(
          (n, at): Row => [
            n,
            { pick: ['Only with a window', 'Always listed', 'Never listed'], at },
          ],
        ),
        note: 'A rule comes before the choices in Windows.',
      },
    ],
  ],
];
export const COPY_TEXT: Group[] = [
  { rows: [['Shortcut', { keys: 'copyText.area' }, 'Works in any app.']] },
  {
    rows: [
      ['Join lines', false, 'Makes one line of each paragraph.'],
      ['Show what was copied', true, 'The start of the text, for a moment.'],
    ],
    note: 'The text is read on this Mac and goes to the clipboard. If the area has no text but a QR code, what the code says is copied.',
  },
  {
    title: 'Mixed with English',
    rows: [
      ['Hindi and Marathi', true],
      ['Japanese and Chinese', false],
      ['Korean', false],
      ['Thai', false],
      ['Arabic', false],
    ],
    note: 'Finds words of these languages in lines that are mostly English. Each one makes reading slower, most of all of large areas. Lines in one language need nothing turned on.',
  },
  {
    title: 'Menu Bar',
    rows: [
      ['Show in menu bar', true, 'An icon to copy text and take screenshots.'],
      [
        'List recently copied texts',
        false,
        "The last five, in the icon's menu. Forgotten when Gauge quits.",
      ],
    ],
  },
  {
    title: 'Permissions',
    rows: [['Screen Recording', { system: true }, 'Needed to see the area you choose.']],
  },
];

/** The rows of `groups`, each with its control. What a row is set to is kept under `at`. */
export function Rows({
  groups,
  at,
  mac,
  keys,
}: {
  groups: Group[];
  at: string;
  mac: Mac;
  keys: (name: string) => ReactNode;
}) {
  const control = (key: string, name: string, c: Control): ReactNode => {
    const value = mac.options[key];
    if (typeof c === 'boolean')
      return name === 'Keep the display on too' ? (
        <Switch small label={name} on={mac.display} set={(display) => set({ display })} />
      ) : (
        <Switch small label={name} on={(value ?? c) as boolean} set={(on) => option(key, on)} />
      );
    if ('choose' in c)
      return (
        <span className={c.off ? 'm-disabled' : 'm-plain'} inert={c.off}>
          <Segments
            label={name}
            value={(value ?? c.at ?? 0) as number}
            set={(v) => option(key, v)}
            options={c.choose.map((n, i) => [i, n])}
          />
        </span>
      );
    if ('pick' in c)
      return (
        <Popup
          label={name}
          value={`${value ?? c.at ?? 0}`}
          set={(v) => option(key, +v)}
          options={c.pick.map((n, i) => [`${i}`, n])}
        />
      );
    if ('ms' in c) {
      const v = (value ?? c.ms) as number;
      return (
        <span className="m-limit m-ticks">
          <Slider
            label={name}
            value={v}
            max={440}
            set={(n) => option(key, Math.round(n / 20) * 20)}
          />
          <b>{v} ms</b>
        </span>
      );
    }
    if ('keys' in c) return keys(c.keys);
    if ('ticks' in c)
      return (
        <span className="m-ticklist">
          {c.ticks.map((n) => (
            <label key={n}>
              <input
                type="checkbox"
                checked={mac.options[`${key} ${n}`] === true}
                onChange={(e) => option(`${key} ${n}`, e.target.checked)}
              />
              {n}
            </label>
          ))}
        </span>
      );
    if ('show' in c) return c.show;
    if ('fixed' in c) return <kbd className="m-fixed">{c.fixed}</kbd>;
    return value ? (
      <em>✓ Allowed</em>
    ) : (
      <button type="button" className="m-button" onClick={() => option(key, true)}>
        Open System Settings
      </button>
    );
  };
  return (
    <>
      {groups.map((g, i) => (
        <Card key={g.title ?? i} title={g.title} note={g.note}>
          {g.rows.map(([name, c, detail], k) => (
            <Line key={name} name={name} detail={detail}>
              {control(`${at} ${i} ${k}`, name, c)}
            </Line>
          ))}
        </Card>
      ))}
    </>
  );
}
