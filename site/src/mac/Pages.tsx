// The rows of Settings that aren't about an item or a dropdown: every module's Alerts and Options, and the App Switcher.
import type { ReactNode } from 'react';
import { Segments, Slider, Switch } from './parts';
import { option, set, setItem, type Id, type Mac } from './store';

type Control = boolean | { choose: string[]; at?: number } | { pick: string[]; at?: number } | { limit: number; max: number; unit: string } | { say: string } | { button: string } | { keys: string; on?: boolean };
type Row = [name: string, control: Control, detail?: string];
type Group = { title?: string; rows: Row[]; note?: string };

export const Card = ({ title, note, children }: { title?: string; note?: ReactNode; children: ReactNode }) => <section className="m-group">{title && <h3>{title}</h3>}<div className="m-card">{children}</div>{note && <p className="m-under">{note}</p>}</section>;
export const Line = ({ name, detail, children }: { name: ReactNode; detail?: string; children?: ReactNode }) => <div className="m-form"><span>{name}{detail && <small>{detail}</small>}</span>{children}</div>;
export const Popup = ({ label, value, set: change, options }: { label: string; value: string; set: (v: string) => void; options: [string, string][] }) => (
  <span className="m-popup-button">{options.find(([v]) => v === value)?.[1]}<i><svg viewBox="0 0 8 12" width="8" height="12" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="m1.5 4.3 2.5-2.5 2.5 2.5M1.5 7.7 4 10.2l2.5-2.5" /></svg></i><select aria-label={label} value={value} onChange={(e) => change(e.target.value)}>{options.map(([v, n]) => <option key={n} value={v}>{n}</option>)}</select></span>
);

const alert = (title: string, max: number, limit: number, unit: string, red = false, below = false): Group => {
  const way = below ? 'below' : 'above';
  return { title, rows: [[`Turn red ${way} a limit`, red], ['Limit', { limit, max, unit }], ['Notify Me', false, `When it stays ${way} this limit for 30 seconds.`]] };
};
export const ALERTS: Partial<Record<Id, Group[]>> = {
  cpu: [alert('CPU load', 100, 90, '%', true), alert('Load average', 28, 21, ''), alert('CPU temperature', 110, 95, '°C')], gpu: [alert('GPU load', 100, 90, '%'), alert('GPU temperature', 110, 95, '°C')],
  memory: [{ title: 'Memory pressure', rows: [['Turn red when pressure is high', true], ['Notify Me', false, 'When it lasts for 30 seconds.']] }],
  disk: [alert('Macintosh HD', 100, 90, '%', true), alert('Backup', 100, 90, '%', true), alert('Studio NAS', 100, 90, '%')],
  sensors: [alert('Hottest sensor', 110, 95, '°C', true), alert('Fastest fan', 100, 90, '%')], battery: [alert('Charge', 50, 20, '%', true, true)], bluetooth: [alert('Every device', 50, 20, '%', true, true)],
};
export const OPTIONS: Partial<Record<Id, Group[]>> = {
  battery: [{ title: 'Time remaining', rows: [['Show the charge until there is an estimate', true]] }],
  clock: [{ title: 'World clocks', rows: [['New York +3 hr', { say: '12:41 PM' }], ['London +8 hr', { say: '5:41 PM' }], ['Tokyo +17 hr', { say: '2:41 AM' }]] }, { title: 'Calendar', rows: [['First day of the week', { pick: ['Sunday', 'Monday', 'Saturday'] }]] }],
  keepAwake: [{ title: "While it's on", rows: [['Keep the display on too', false, 'Otherwise the display turns off as usual while the Mac stays awake.'], ['Stop when the battery reaches', { pick: ['10%', '20%', '30%', 'Never'], at: 1 }]], note: 'Closing the lid still puts the Mac to sleep.' }, { title: 'Starting it', rows: [['Clicking the menu bar item', { pick: ['Opens the dropdown', 'Turns it on or off'] }], ['Usual time', { pick: ['30 minutes', '1 hour', '2 hours', '5 hours'], at: 1 }]] }],
  network: [{ title: 'Speeds', rows: [['Count speed on', { pick: ['All adapters', 'The main adapter', 'Wi-Fi (en0)'] }, 'Every Wi-Fi and Ethernet adapter, the main one, or one you choose.'], ['Units', { pick: ['Automatic (MB/s)', 'Bytes', 'Bits'] }, 'In bytes or bits, such as Mbps.'], ['Decimal places', { choose: ['Automatic', '0', '1', '2'] }]] },
    { title: 'Connection', rows: [['Measure latency', false, 'Contacts your router every few seconds. Nothing leaves your network.'], ['Keep connection history', true]] }, { title: 'Addresses', rows: [['Show public IP address', false, 'Asks geojs.io every 10 minutes and when your network changes.'], ['Show Wi-Fi network name', false, 'Needs Location permission. Gauge never uses or stores your location.']] }],
  sound: [{ title: 'Output priority', rows: [['Choose by priority', true], ['1  AirPods Pro', { say: 'In use' }], ['2  Studio Display', { say: '' }], ['3  MacBook Pro Speakers', { say: '' }]], note: 'The first connected one is used.' }, { title: 'Volume', rows: [['Finer volume key steps', true], ['Lower volume when headphones disconnect', true], ['Play sound effects through', { pick: ['MacBook Pro Speakers', 'AirPods Pro', 'Studio Display'] }]] }, { title: 'Shortcuts', rows: [['Next Sound Output', { keys: '⌃⌥O' }]] }],
};
export const SWITCHER: [string, Group[]][] = [
  ['Shortcuts', [{ title: 'Shortcuts', rows: [['All apps and windows', { keys: '⌘Tab' }], ['Windows of the app in front', { keys: '⌘`' }], ['All windows', { keys: '⌥Tab', on: true }, "Every app's windows, without apps that have none."], ["Replace macOS's shortcuts on the same keys", true, 'They work again as soon as the switcher is off or Gauge quits.']], note: 'Hold the modifier keys to keep it open and let go to choose. Add Shift to go backwards.' }, { title: 'Permissions', rows: [['Accessibility', { say: '✓ Allowed' }, 'Needed to see the shortcuts and to list and bring forward windows.'], ['Screen Recording', { say: '✓ Allowed' }, 'Only for pictures of windows. Without it, app icons take their place.']] }]],
  ['Appearance', [{ title: 'Size and contents', rows: [['Size', { choose: ['Small', 'Normal', 'Large', 'Extra Large'], at: 1 }], ['Most windows in a row', { pick: ['Automatic', '4', '6', '8'] }], ['Show only the pictures', false, 'Leaves out titles, app names and icons.']] }, { title: 'Opening', rows: [['Open on the display', { pick: ['With the pointer', 'With the menu bar', 'With the active window'] }], ['Wait before opening', { limit: 100, max: 440, unit: ' ms' }, 'Letting go sooner switches without showing anything.'], ['Ignore the pointer until it clicks', false, "Moving it over an entry doesn't highlight that entry."]] }]],
  ['Windows', [{ title: 'Windows', rows: [['Minimised windows', { choose: ['By Last Use', 'At the End', 'Not at All'], at: 1 }], ["Treat hidden apps' windows the same", true], ['List fullscreen windows', true], ['Leave out windows on other Spaces', false, 'Fullscreen windows stay listed.'], ['Leave out windows on other displays', false, 'Apps without a window are left out too.']] }, { title: 'Apps', rows: [['List each app once', false, "“All apps and windows” then shows only an app's latest window."], ['Apps without a window', { choose: ['None', 'Finder', 'All'], at: 2 }]] }]],
  ['Apps', [{ title: 'Rules for single apps', rows: ['Mail', 'Music', 'Podcasts'].map((n, at): Row => [n, { pick: ['Only with a window', 'Always listed', 'Never listed'], at }]), note: 'A rule comes before the choices in Windows.' }]],
];

/** The rows of `groups`, each with its control. What a row is set to is kept under `at`. */
export function Rows({ groups, at, mac }: { groups: Group[]; at: string; mac: Mac }) {
  const control = (key: string, name: string, c: Control, group: number): ReactNode => {
    const value = mac.options[key];
    if (typeof c === 'boolean') {
      // Two rows are more than their own switch: the CPU's limit colours its item, and the display's is the dropdown's.
      if (key === 'cpu alerts 0 0') return <Switch small label={name} on={mac.items.cpu.limit !== null && value !== false} set={(on) => { option(key, on); setItem('cpu', { limit: on ? 90 : null }); }} />;
      if (name === 'Keep the display on too') return <Switch small label={name} on={mac.display} set={(display) => set({ display })} />;
      return <Switch small label={name} on={(value ?? c) as boolean} set={(on) => option(key, on)} />;
    }
    if ('choose' in c) return <Segments label={name} value={(value ?? c.at ?? 0) as number} set={(v) => option(key, v)} options={c.choose.map((n, i) => [i, n])} />;
    if ('pick' in c) return <Popup label={name} value={`${value ?? c.at ?? 0}`} set={(v) => option(key, +v)} options={c.pick.map((n, i) => [`${i}`, n])} />;
    if ('limit' in c) { const v = (value ?? c.limit) as number; return <span className={`m-limit ${c.unit === ' ms' ? 'm-ticks' : ''}`}><Slider label={name} value={v} max={c.max} set={(n) => { option(key, n); if (at === 'cpu alerts' && group === 0 && mac.items.cpu.limit !== null) setItem('cpu', { limit: Math.max(5, n) }); }} /><b>{v}{c.unit}</b></span>; }
    if ('keys' in c) return <span className="m-keys"><span className="m-record"><i>{c.keys}</i></span>{c.on && <Switch small label={name} on={(value ?? true) as boolean} set={(on) => option(key, on)} />}</span>;
    return <em>{'say' in c ? c.say : c.button}</em>;
  };
  return <>{groups.map((g, i) => <Card key={g.title ?? i} title={g.title} note={g.note}>{g.rows.map(([name, c, detail], k) => <Line key={name} name={name} detail={detail}>{control(`${at} ${i} ${k}`, name, c, i)}</Line>)}</Card>)}</>;
}
