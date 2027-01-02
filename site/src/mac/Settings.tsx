// Gauge's Settings window, page by page as in the app. What is changed here changes the menu bar above.
import { type CSSProperties, type KeyboardEvent, type ReactNode, useState } from 'react';
import icons from '../data/icons.json';
import Clipboard, { CLIPBOARD_TABS } from './Clipboard';
import { ColorWell } from './colors';
import Dropdown, { App as AppIcon, Face } from './Dropdown';
import { APPS, CHARTS, colorKey, IDS, INFO, parts, TINT } from './info';
import {
  add,
  EntryView,
  find,
  type Item,
  isShown,
  isVisible,
  itemsOf,
  moduleOf,
  nextStyle,
  Reading,
  setStyle,
  styleName,
  timeIn,
  tintOf,
  titleOf,
  turn,
} from './items';
import { Card, COPY_TEXT, Line, OPTIONS, Rows, SWITCHER, Waiting } from './Pages';
import { plus, S, Segments, Slider, Switch, SymbolIcon, Tile, Trash } from './parts';
import {
  type City,
  change,
  degrees,
  type Entry,
  fresh,
  go,
  type Id,
  type Limit,
  type Look,
  type Mac,
  option,
  type Page,
  remove,
  type Shown,
  set,
  shortcut,
  show,
  useMac,
} from './store';
import { ask, MenuButton, PopoverButton, Popup, Sheet, useMenu } from './ui';

const sign = (name: keyof typeof icons.signs) => icons.signs[name] as { w: number; d: string };
const base = import.meta.env.BASE_URL.replace(/\/?$/, '/');
const icon = `${base}assets/gauge-icon-macos-256.png`;
const Grip = (
  <svg width="13" height="8" viewBox="0 0 13 8" aria-hidden="true" className="m-grip">
    <path d="M0 .5h13M0 4h13M0 7.5h13" stroke="currentColor" />
  </svg>
);

/** Rows that are dragged to their place, or moved with the up and down arrow keys. */
function useOrder<T>(list: T[], put: (list: T[]) => void) {
  const [held, setHeld] = useState<number | null>(null);
  const to = (from: number, at: number) => {
    if (at < 0 || at >= list.length) return;
    const next = [...list];
    next.splice(at, 0, ...next.splice(from, 1));
    put(next);
  };
  return (i: number) => ({
    draggable: true,
    tabIndex: 0,
    'data-held': held === i || undefined,
    onDragStart: () => setHeld(i),
    onDragEnd: () => setHeld(null),
    onDragOver: (e: { preventDefault: () => void }) => e.preventDefault(),
    onDragEnter: () => {
      if (held !== null && held !== i) {
        to(held, i);
        setHeld(i);
      }
    },
    onKeyDown: (e: KeyboardEvent<HTMLElement>) => {
      if (e.target !== e.currentTarget) return;
      const by = e.key === 'ArrowUp' ? -1 : e.key === 'ArrowDown' ? 1 : 0;
      if (by) {
        e.preventDefault();
        to(i, i + by);
        const row = e.currentTarget.parentElement?.children[i + by] as HTMLElement | undefined;
        row?.focus();
      }
    },
  });
}

/** A field that records a shortcut, kept under `name`: a module's id opens its dropdown. */
export function Recorder({ name, mac }: { name: string; mac: Mac }) {
  const [recording, setRecording] = useState(false),
    key = mac.keys[name],
    put = (k?: string) => set({ keys: { ...mac.keys, [name]: k } });
  return (
    <span className="m-record">
      <button
        type="button"
        aria-label="Record a shortcut"
        className={key ? 'm-has' : ''}
        onClick={() => setRecording(true)}
        onBlur={() => setRecording(false)}
        onKeyDown={(e) => {
          if (recording && e.key === 'Escape') {
            e.stopPropagation();
            setRecording(false);
          }
          const k = recording && shortcut(e);
          if (k) {
            e.preventDefault();
            e.stopPropagation();
            put(k);
            setRecording(false);
          }
        }}
      >
        {recording ? 'Type Shortcut' : (key ?? 'Record Shortcut')}
      </button>
      {key && (
        <button
          type="button"
          className="m-clear"
          aria-label="Clear the shortcut"
          onClick={() => put()}
        >
          ×
        </button>
      )}
    </span>
  );
}
const ShortcutCard = ({ id, mac }: { id: Id; mac: Mac }) => (
  <Card>
    <Line name="Shortcut" detail="Opens this dropdown from any app.">
      <Recorder name={id} mac={mac} />
    </Line>
  </Card>
);

/** The menu bar as it is now, with this page's items marked. */
const Strip = ({ mac, page }: { mac: Mac; page: Id }) => (
  <div className="m-strip" aria-hidden="true">
    {mac.entries
      .filter((e) => isVisible(e, mac))
      .map((e) => (
        <span key={e.key} className={moduleOf(e, mac) === page ? 'm-own' : ''}>
          <EntryView entry={e} mac={mac} />
        </span>
      ))}
  </div>
);

/** The items to add: a tick at those that are there, and each one's value now. */
function AddList({
  items,
  among,
  toReadings,
  mac,
  close,
}: {
  items: Item[];
  among: Shown[];
  toReadings?: boolean;
  mac: Mac;
  close: () => void;
}) {
  const has = (i: Item) => among.some((a) => a.item === i.id);
  return (
    <div className="m-additems">
      {items.map((i) => (
        <button
          key={i.id}
          type="button"
          disabled={!nextStyle(i, among)}
          onClick={() => {
            add(i, toReadings);
            close();
          }}
        >
          <span>{has(i) && <SymbolIcon d={S.check} size={13} />}</span>
          {i.title}
          <em>{i.read(mac, mac.past[mac.past.length - 1]).text}</em>
        </button>
      ))}
      {items.some(has) && <p>Pick a ticked one to add it again in another style.</p>}
    </div>
  );
}
/** The styles of an item as pictures. */
const Styles = ({ shown, mac, columns }: { shown: Shown; mac: Mac; columns: number }) => (
  <div
    className="m-looks"
    role="radiogroup"
    aria-label="Style"
    style={{ gridTemplateColumns: `repeat(${columns}, 1fr)` }}
  >
    {find(shown.item, mac)!.styles.map((s) => (
      <button
        key={s[2]}
        type="button"
        role="radio"
        aria-checked={shown.item === s[0] && shown.look === s[1]}
        onClick={() => setStyle(shown.key, s)}
      >
        <span>
          <Reading
            shown={{
              key: 0,
              item: s[0],
              look: s[1],
              color: null,
              small: false,
              weight: null,
              width: 1,
              value: false,
            }}
            mac={mac}
          />
        </span>
        {s[2]}
      </button>
    ))}
  </div>
);
const PLAIN = { color: null, small: false, weight: null, width: 1, value: false } as const;
const isPlain = (s: Shown) =>
  !s.color && !s.small && s.weight === null && s.width === 1 && !s.value;
/** An item's options: they depend on its style. */
function ItemOptions({ shown }: { shown: Shown }) {
  const put = (by: Partial<Shown>) => change(shown.key, by),
    drawn: Look[] = ['graph', 'histogram', 'ring', 'bar', 'two'],
    usual = shown.look === 'label' || shown.look === 'stack' ? 600 : 400;
  return (
    <>
      <Line name="Colour">
        <Popup
          label="Colour"
          value={shown.color ? 'custom' : ''}
          set={(v) => put({ color: v ? (shown.color ?? '#007aff') : null })}
          options={[
            ['', 'Automatic'],
            ['custom', 'Custom'],
          ]}
        />
      </Line>
      {shown.color && (
        <Line name="Custom colour">
          <ColorWell
            label="Custom colour"
            color={shown.color}
            usual="#007aff"
            pick={(c) => put({ color: c ?? null })}
          />
        </Line>
      )}
      {(shown.look === 'graph' || shown.look === 'histogram') && (
        <Line name="Width">
          <Segments
            label="Width"
            value={shown.width}
            set={(width) => put({ width: width as 0 | 1 | 2 })}
            options={[
              [0, 'Narrow'],
              [1, 'Regular'],
              [2, 'Wide'],
            ]}
          />
        </Line>
      )}
      {drawn.includes(shown.look) ? (
        <Line name="Show the value next to it">
          <Switch
            small
            label="Show the value next to it"
            on={shown.value}
            set={(value) => put({ value })}
          />
        </Line>
      ) : (
        <>
          <Line name="Text size">
            <Segments
              label="Text size"
              value={shown.small ? 1 : 0}
              set={(v) => put({ small: v === 1 })}
              options={[
                [1, 'Small'],
                [0, 'Regular'],
              ]}
            />
          </Line>
          <Line name="Weight">
            <Segments
              label="Weight"
              value={shown.weight ?? usual}
              set={(w) => put({ weight: w === usual ? null : (w as 400 | 500 | 600) })}
              options={[
                [400, 'Regular'],
                [500, 'Medium'],
                [600, 'Semibold'],
              ]}
            />
          </Line>
        </>
      )}
    </>
  );
}
const Reset = ({ shown }: { shown: Shown }) => (
  <button
    type="button"
    className="m-button"
    disabled={isPlain(shown)}
    onClick={() => change(shown.key, PLAIN)}
  >
    Reset
  </button>
);
/** What an item's module adds to its options. */
function Extra({ id, mac }: { id: Id; mac: Mac }) {
  const flag = (key: string, name: string, on: boolean, detail?: string) => (
    <Line name={name} detail={detail}>
      <Switch
        small
        label={name}
        on={(mac.options[key] ?? on) as boolean}
        set={(v) => option(key, v)}
      />
    </Line>
  );
  const pick = (key: string, name: string, options: string[], detail?: string) => (
    <Line name={name} detail={detail}>
      <Popup
        label={name}
        value={`${mac.options[key] ?? 0}`}
        set={(v) => option(key, +v)}
        options={options.map((o, i) => [`${i}`, o])}
      />
    </Line>
  );
  if (id === 'memory') return flag('memory inactive', 'Count inactive memory as free', false);
  if (id === 'battery')
    return pick(
      'battery shows',
      'Menu bar shows',
      ['Charge', 'Time Remaining'],
      'Without a time estimate, the menu bar shows the charge.',
    );
  if (id === 'clock')
    return (
      <>
        {pick('clock format', 'Format', ['9:41 AM', 'Wed 9:41 AM', 'Wed Dec 23 9:41 AM'])}
        {flag('clock seconds', 'Show seconds', false)}
      </>
    );
  if (id === 'disk')
    return (
      <>
        <Line name="Disks show">
          <Segments
            label="Disks show"
            value={(mac.options['disk shows'] ?? 0) as number}
            set={(v) => option('disk shows', v)}
            options={[
              [0, 'Used'],
              [1, 'Free Space'],
            ]}
          />
        </Line>
        {flag('disk purgeable', 'Count purgeable space as free', true)}
      </>
    );
  return null;
}

function MenuBarTab({ id, mac }: { id: Id; mac: Mac }) {
  const mine = mac.entries.filter((e): e is Shown => isShown(e) && moduleOf(e, mac) === id),
    chosen = mine.find((e) => e.key === mac.chosen[id]) ?? mine[0];
  const order = useOrder(mine, (next) =>
    set((m) => {
      let n = 0;
      return { entries: m.entries.map((e) => (moduleOf(e, m) === id ? next[n++] : e)) };
    }),
  );
  const module = <Extra id={id} mac={mac} />,
    title = chosen && find(chosen.item, mac)!.title,
    own = ['memory', 'battery', 'clock', 'disk'].includes(id);
  return (
    <>
      <Strip mac={mac} page={id} />
      <Card
        title="Shown in the menu bar"
        note={
          mac.on[id]
            ? undefined
            : 'This module is off. Turn it on in the sidebar to show its items.'
        }
      >
        {!mine.length && (
          <div className="m-form">
            <span className="m-soft">Nothing here is in the menu bar.</span>
          </div>
        )}
        <div>
          {mine.map((e, i) => (
            // biome-ignore lint/a11y/useKeyWithClickEvents: useOrder() has its arrow keys. Choosing by key is missing.
            <div
              key={e.key}
              className={`m-item ${e === chosen ? 'm-chosen-item' : ''}`}
              {...order(i)}
              onClick={() => set({ chosen: { ...mac.chosen, [id]: e.key } })}
            >
              {Grip}
              <Reading shown={e} mac={mac} />
              <span>
                {find(e.item, mac)!.title} <em>{styleName(e, mac)}</em>
              </span>
              <Trash
                label={`Remove ${find(e.item, mac)!.title} from the menu bar`}
                act={() => remove(e.key)}
              />
            </div>
          ))}
        </div>
        <PopoverButton
          className="m-add"
          content={(close) => (
            <AddList
              items={itemsOf(id, mac)}
              among={mac.entries.filter(isShown)}
              mac={mac}
              close={close}
            />
          )}
        >
          {plus}Add Item
        </PopoverButton>
      </Card>
      {chosen && find(chosen.item, mac)!.styles.length > 1 && (
        <Card title="Style">
          <Styles shown={chosen} mac={mac} columns={6} />
        </Card>
      )}
      {chosen ? (
        <Card
          title={
            <>
              Options for {title}
              <Reset shown={chosen} />
            </>
          }
        >
          <ItemOptions shown={chosen} />
          {module}
        </Card>
      ) : (
        own && <Card title={INFO[id].name}>{module}</Card>
      )}
      {id === 'bluetooth' && (
        <Card>
          <Line
            name="AirPods as one item"
            detail="AirPods show their earbuds and their case on two lines."
          >
            <Switch
              small
              label="AirPods as one item"
              on={mac.options.airpods === true}
              set={(on) => option('airpods', on)}
            />
          </Line>
        </Card>
      )}
    </>
  );
}

function DropdownTab({ id, mac }: { id: Id; mac: Mac }) {
  const off = mac.hidden[id] ?? [],
    list = parts(id, mac),
    order = useOrder(list, (next) => set({ parts: { ...mac.parts, [id]: next } })),
    usualOff = id === 'gpu' ? 'Details' : id === 'disk' ? 'Not mounted' : '';
  const turnPart = (part: string, on: boolean) =>
    set({ hidden: { ...mac.hidden, [id]: on ? off.filter((p) => p !== part) : [...off, part] } });
  const charts = [...(CHARTS[id] ?? []), ['Section titles', '#808080']] as [string, string][],
    own = [...charts.map(([n]) => (n === 'Section titles' ? '--c-titles' : colorKey(id, n)))],
    apps = mac.apps[id] ?? [];
  const isUsual =
    off.join() === usualOff &&
    !mac.parts[id] &&
    !own.some((c) => mac.colors[c]) &&
    (mac.apps[id] ?? []).length === (['cpu', 'gpu', 'memory', 'disk'].includes(id) ? 1 : 0);
  const reset = () =>
    set((m) => ({
      hidden: { ...m.hidden, [id]: usualOff ? [usualOff] : [] },
      parts: { ...m.parts, [id]: undefined },
      colors: Object.fromEntries(Object.entries(m.colors).filter(([c]) => !own.includes(c))),
      apps: {
        ...m.apps,
        [id]: ['cpu', 'gpu', 'memory'].includes(id) ? ['activity'] : id === 'disk' ? ['disk'] : [],
      },
    }));
  const flag = (key: string, name: string, on: boolean) => (
    <Line name={name}>
      <Switch
        small
        label={name}
        on={(mac.options[key] ?? on) as boolean}
        set={(v) => option(key, v)}
      />
    </Line>
  );
  const two = (key: string, name: string, a: string, b: string) => (
    <Line name={name}>
      <Segments
        label={name}
        value={(mac.options[key] ?? 0) as number}
        set={(v) => option(key, v)}
        options={[
          [0, a],
          [1, b],
        ]}
      />
    </Line>
  );
  const look = (key: string, name: string, detail: string, pictures: [string, ReactNode][]) => (
    <div className="m-form m-clocklook">
      <span>
        {name}
        <small>{detail}</small>
      </span>
      <div className="m-looks" role="radiogroup" aria-label={name}>
        {pictures.map(([n, p], i) => (
          <button
            key={n}
            type="button"
            role="radio"
            aria-checked={(mac.options[key] ?? 0) === i}
            onClick={() => option(key, i)}
          >
            <span>{p}</span>
            {n}
          </button>
        ))}
      </div>
    </div>
  );
  const rows =
    id === 'cpu' || id === 'memory' ? 'Top processes' : id === 'battery' ? 'Energy use' : null;
  return (
    <div className="m-two-columns">
      <div>
        {id === 'clock' && (
          <Card title="Look">
            {look('clock top', 'Top', 'Your own time', [
              ['Clock Face', <Face h={9} m={41} s={24} size={50} plain />],
              [
                'Day Ring',
                <svg viewBox="0 0 50 50" width="50" height="50" aria-hidden="true">
                  <g fill="none" strokeWidth="9" transform="rotate(-90 25 25)">
                    <circle cx="25" cy="25" r="20" stroke="#ff383c" opacity=".27" />
                    <circle
                      cx="25"
                      cy="25"
                      r="20"
                      stroke="#ff383c"
                      pathLength="100"
                      strokeDasharray="40 100"
                    />
                  </g>
                  <text
                    x="25"
                    y="28.5"
                    textAnchor="middle"
                    fontSize="10"
                    fontWeight="700"
                    fill="currentColor"
                  >
                    9:41
                  </text>
                </svg>,
              ],
            ])}
            {look('clock cities', 'Cities', 'World clocks', [
              [
                'Day and Night',
                <svg viewBox="0 0 98 42" width="98" height="42" aria-hidden="true">
                  {[
                    [18, 62],
                    [0, 40],
                    [58, 98],
                  ].map(([a, b], i) => (
                    <g key={i}>
                      <rect
                        y={5 + i * 15}
                        width="98"
                        height="2.5"
                        rx="1"
                        fill="#6155f5"
                        opacity=".32"
                      />
                      <rect x={a} y={3 + i * 15} width={b - a} height="6.5" rx="3" fill="#ffcc70" />
                      <rect
                        x="38"
                        y={i * 15}
                        width="3"
                        height="12.500"
                        rx="1"
                        fill="currentColor"
                      />
                    </g>
                  ))}
                </svg>,
              ],
              [
                'Clock Faces',
                <span className="m-faces">
                  <Face h={12} m={41} s={0} size={28} plain />
                  <Face h={5} m={41} s={0} size={28} plain />
                  <Face h={2} m={41} s={0} size={28} plain night />
                </span>,
              ],
            ])}
          </Card>
        )}
        <Card
          title="Sections"
          note={
            <>
              Drag to reorder. The preview follows.
              <button
                type="button"
                className="m-button"
                disabled={isUsual}
                onClick={() =>
                  ask(
                    `Reset the ${INFO[id].name} dropdown?`,
                    'Its sections, colours and app shortcuts go back to how they were at first.',
                    'Reset to Standard',
                    reset,
                  )
                }
              >
                Reset to Standard
              </button>
            </>
          }
        >
          {list.map((p, i) => (
            <div key={p} className={`m-form ${id === 'clock' ? 'm-tall' : ''}`} {...order(i)}>
              <span className={off.includes(p) ? 'm-soft' : ''}>
                {Grip}
                {p === 'World clocks' ? (
                  <span>
                    {p}
                    <small>
                      Choose cities and time zones in{' '}
                      <button type="button" className="m-link" onClick={() => set({ tab: 2 })}>
                        Options
                      </button>
                      .
                    </small>
                  </span>
                ) : (
                  p
                )}
              </span>
              <Switch small label={p} on={!off.includes(p)} set={(on) => turnPart(p, on)} />
            </div>
          ))}
        </Card>
        <Card title="Contents">
          {rows && (
            <Line name={rows}>
              <Popup
                label={rows}
                value={`${mac.options[`${id} rows`] ?? 5}`}
                set={(v) => option(`${id} rows`, +v)}
                options={['1', '2', '3', '4', '5', '8', '10'].map((n) => [n, n])}
              />
            </Line>
          )}
          {id === 'disk' && two('disk graph', 'Activity', 'Total', 'Per Disk')}
          {id === 'network' && two('network graph', 'Graph', 'Centred', 'Overlaid')}
          {id === 'sensors' && (
            <div className="m-form m-checks">
              <span>Temperatures to show</span>
              <div>
                {['CPU', 'GPU', 'SoC', 'Memory', 'Storage', 'Battery'].map((n) => (
                  <label key={n}>
                    <input
                      type="checkbox"
                      checked={mac.options[`sensor ${n}`] !== false}
                      onChange={(e) => option(`sensor ${n}`, e.target.checked)}
                    />
                    {n}
                  </label>
                ))}
              </div>
            </div>
          )}
          {(rows || id === 'network') && flag(`${id} grouped`, 'Group by app', true)}
          {id === 'cpu' && flag('cores', 'Group cores by type', false)}
          {id === 'network' && flag('network all', "Show adapters that aren't connected", true)}
          <div className="m-form m-colors">
            <span>Colours</span>
            <div>
              {charts.map(([name, usual]) => {
                const key = name === 'Section titles' ? '--c-titles' : colorKey(id, name);
                return (
                  <span key={name}>
                    <ColorWell
                      label={name}
                      color={mac.colors[key]}
                      usual={usual}
                      pick={(c) =>
                        set((m) => {
                          const { [key]: _, ...rest } = m.colors;
                          return { colors: c ? { ...rest, [key]: c } : rest };
                        })
                      }
                    />
                    {name}
                  </span>
                );
              })}
            </div>
          </div>
          <Line name="App shortcuts">
            <span className="m-apps">
              {apps.map((a) => (
                <MenuButton
                  key={a}
                  label={a}
                  items={[
                    {
                      label: `Remove ${APPS.find(([k]) => k === a)![1]}`,
                      act: () => set({ apps: { ...mac.apps, [id]: apps.filter((x) => x !== a) } }),
                    },
                  ]}
                >
                  <AppIcon name={a} size={24} />
                </MenuButton>
              ))}
              <MenuButton
                className="m-button"
                items={APPS.map(([k, n]) => ({
                  label: n,
                  off: apps.includes(k),
                  act: () => set({ apps: { ...mac.apps, [id]: [...apps, k] } }),
                }))}
              >
                Add App
              </MenuButton>
            </span>
          </Line>
        </Card>
        <ShortcutCard id={id} mac={mac} />
      </div>
      <div className="m-preview">
        <div>
          <Dropdown id={id} mac={mac} picture />
        </div>
      </div>
    </div>
  );
}

function Alerts({ id, mac }: { id: Id; mac: Mac }) {
  const all: Partial<Record<Id, [key: string, title: string, max: number, unit: string][]>> = {
    cpu: [
      ['cpu', 'CPU', 100, '%'],
      ['cpu.load', 'Load Average', 28, ''],
    ],
    gpu: [['cpu.gpu', 'GPU', 100, '%']],
    disk: [['disk', 'Disk', 100, '%']],
    sensors: [
      ['temperature', 'Temperature', 110, '°'],
      ['fans', 'Fans', 100, '%'],
    ],
    battery: [['battery', 'Battery', 50, '%']],
    bluetooth: [['bluetooth', 'Every device', 50, '%']],
    memory: [['memory', 'Memory', 100, '']],
  };
  const put = (key: string, by: Partial<Limit>) =>
    set((m) => ({ limits: { ...m.limits, [key]: { ...m.limits[key], ...by } } }));
  const list = all[id]!,
    way = id === 'battery' || id === 'bluetooth' ? 'below' : 'above',
    say = (n: number, unit: string) =>
      unit === '°' ? degrees(n, mac) : unit ? `${n}%` : n.toFixed(1),
    [key, title, , unit] = list[0],
    at = mac.limits[key].limit;
  const now =
    id === 'battery' ? Math.max(1, at - 5) : id === 'sensors' ? at + 1 : Math.min(100, at + 5);
  return (
    <>
      {id !== 'memory' && id !== 'bluetooth' && (
        <div className="m-strip m-alert" aria-hidden="true">
          <div>
            <img src={icon} width="34" height="34" alt="" />
            <p>
              <b>
                {title} at {say(now, unit)}
              </b>
              <span>
                {way === 'below' ? 'Below' : 'Above'} your {say(at, unit)} limit for 30 seconds.
              </span>
            </p>
            <small>now</small>
          </div>
        </div>
      )}
      {list.map(([k, t, max, u]) => {
        const l = mac.limits[k];
        return (
          <Card key={k} title={t}>
            <Line
              name={id === 'memory' ? 'Turn red when pressure is high' : `Turn red ${way} a limit`}
            >
              <Switch small label={`${t}: turn red`} on={l.on} set={(on) => put(k, { on })} />
            </Line>
            {id !== 'memory' && (
              <Line name="Limit">
                <span
                  className={`m-limit m-ticks ${l.on || l.notify ? '' : 'm-idle'}`}
                  style={{ '--step': `${u === '%' ? 20 : 4}px` } as CSSProperties}
                >
                  <Slider
                    label={`${t}: limit`}
                    value={l.limit}
                    max={max}
                    set={(limit) => put(k, { limit: Math.max(5, limit) })}
                  />
                  <b>{say(l.limit, u)}</b>
                </span>
              </Line>
            )}
            <Line
              name="Notify Me"
              detail={
                id === 'memory'
                  ? 'When it lasts for 30 seconds.'
                  : `When it stays ${way} this limit for 30 seconds.`
              }
            >
              <Switch
                small
                label={`${t}: notify me`}
                on={l.notify}
                set={(notify) => put(k, { notify })}
              />
            </Line>
          </Card>
        );
      })}
    </>
  );
}

const CITIES: City[] = `Abu Dhabi|United Arab Emirates|Asia/Dubai
Amsterdam|Netherlands|Europe/Amsterdam
Anchorage|United States|America/Anchorage
Athens|Greece|Europe/Athens
Auckland|New Zealand|Pacific/Auckland
Bangkok|Thailand|Asia/Bangkok
Barcelona|Spain|Europe/Madrid
Beijing|China|Asia/Shanghai
Bengaluru|India|Asia/Kolkata
Berlin|Germany|Europe/Berlin
Bogotá|Colombia|America/Bogota
Boston|United States|America/New_York
Brisbane|Australia|Australia/Brisbane
Brussels|Belgium|Europe/Brussels
Buenos Aires|Argentina|America/Argentina/Buenos_Aires
Cairo|Egypt|Africa/Cairo
Cape Town|South Africa|Africa/Johannesburg
Chicago|United States|America/Chicago
Copenhagen|Denmark|Europe/Copenhagen
Delhi|India|Asia/Kolkata
Denver|United States|America/Denver
Dubai|United Arab Emirates|Asia/Dubai
Dublin|Ireland|Europe/Dublin
Helsinki|Finland|Europe/Helsinki
Hong Kong|China|Asia/Hong_Kong
Honolulu|United States|Pacific/Honolulu
Istanbul|Türkiye|Europe/Istanbul
Jakarta|Indonesia|Asia/Jakarta
Karachi|Pakistan|Asia/Karachi
Kathmandu|Nepal|Asia/Kathmandu
Kolkata|India|Asia/Kolkata
Lagos|Nigeria|Africa/Lagos
Lima|Peru|America/Lima
Lisbon|Portugal|Europe/Lisbon
London|United Kingdom|Europe/London
Los Angeles|United States|America/Los_Angeles
Madrid|Spain|Europe/Madrid
Manila|Philippines|Asia/Manila
Melbourne|Australia|Australia/Melbourne
Mexico City|Mexico|America/Mexico_City
Montréal|Canada|America/Toronto
Moscow|Russia|Europe/Moscow
Mumbai|India|Asia/Kolkata
Nairobi|Kenya|Africa/Nairobi
New York|United States|America/New_York
Oslo|Norway|Europe/Oslo
Paris|France|Europe/Paris
Phoenix|United States|America/Phoenix
Prague|Czechia|Europe/Prague
Reykjavik|Iceland|Atlantic/Reykjavik
Rio de Janeiro|Brazil|America/Sao_Paulo
Rome|Italy|Europe/Rome
San Francisco|United States|America/Los_Angeles
Santiago|Chile|America/Santiago
São Paulo|Brazil|America/Sao_Paulo
Seattle|United States|America/Los_Angeles
Seoul|South Korea|Asia/Seoul
Shanghai|China|Asia/Shanghai
Singapore|Singapore|Asia/Singapore
Stockholm|Sweden|Europe/Stockholm
Sydney|Australia|Australia/Sydney
Taipei|Taiwan|Asia/Taipei
Tel Aviv|Israel|Asia/Jerusalem
Tokyo|Japan|Asia/Tokyo
Toronto|Canada|America/Toronto
Vancouver|Canada|America/Vancouver
Vienna|Austria|Europe/Vienna
Warsaw|Poland|Europe/Warsaw
Washington|United States|America/New_York
Zurich|Switzerland|Europe/Zurich`
  .split('\n')
  .map((c) => {
    const [name, place, zone] = c.split('|');
    return { name, place, zone };
  });
/** How far a zone's clock is from this Mac's, in hours. */
export function hoursFrom(zone: string, now: number) {
  const at = (timeZone?: string) => {
    const p = new Intl.DateTimeFormat('en-US', {
        timeZone,
        hourCycle: 'h23',
        year: 'numeric',
        month: 'numeric',
        day: 'numeric',
        hour: 'numeric',
        minute: 'numeric',
      }).formatToParts(now),
      n = (t: string) => +p.find((x) => x.type === t)!.value;
    return Date.UTC(n('year'), n('month') - 1, n('day'), n('hour'), n('minute'));
  };
  return (at(zone) - at()) / 3600000;
}
export const saysHours = (h: number) =>
  h === 0
    ? 'Same time'
    : `${h > 0 ? '+' : '-'}${Math.floor(Math.abs(h))}${Math.abs(h) % 1 ? `:${`${(Math.abs(h) % 1) * 60}`.padStart(2, '0')}` : ''} hr`;
function CitySearch({ mac, pick }: { mac: Mac; pick: (c: City) => void }) {
  const [text, setText] = useState(''),
    [at, setAt] = useState(0),
    plain = (s: string) => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
  const found = CITIES.filter((c) =>
    plain(`${c.name} ${c.place}`).includes(plain(text.trim())),
  ).slice(0, text ? 30 : 0);
  return (
    <div className="m-cities-search">
      <input
        // biome-ignore lint/a11y/noAutofocus: it opens by a click, to type into this field.
        autoFocus
        placeholder="Search Cities"
        aria-label="Search Cities"
        value={text}
        onChange={(e) => {
          setText(e.target.value);
          setAt(0);
        }}
        onKeyDown={(e) => {
          if (e.key === 'ArrowDown') {
            e.preventDefault();
            setAt(Math.min(found.length - 1, at + 1));
          }
          if (e.key === 'ArrowUp') {
            e.preventDefault();
            setAt(Math.max(0, at - 1));
          }
          if (e.key === 'Enter' && found[at]) pick(found[at]);
        }}
      />
      {found.length > 0 && (
        <div>
          {found.map((c, i) => (
            <button
              key={c.name}
              type="button"
              className={i === at ? 'm-held' : ''}
              onPointerEnter={() => setAt(i)}
              onClick={() => pick(c)}
            >
              <span>
                <b>{c.name}</b>
                <small>{c.place}</small>
              </span>
              {mac.cities.some((x) => x.name === c.name) && <SymbolIcon d={S.check} size={13} />}
              <span>
                <b>{timeIn(c.zone, mac.now)}</b>
                <small>{saysHours(hoursFrom(c.zone, mac.now))}</small>
              </span>
            </button>
          ))}
        </div>
      )}
      {text && !found.length && <p>No city found.</p>}
    </div>
  );
}
function ClockOptions({ mac }: { mac: Mac }) {
  const order = useOrder(mac.cities, (cities) => set({ cities })),
    put = (at: number, c: City) => {
      if (!mac.cities.some((x) => x.name === c.name))
        set({ cities: at < 0 ? [...mac.cities, c] : mac.cities.map((x, i) => (i === at ? c : x)) });
    };
  return (
    <>
      <Card
        title="World clocks"
        note={
          mac.cities.length
            ? 'Click a city to change it. Drag to change their order in the dropdown.'
            : undefined
        }
      >
        <div>
          {mac.cities.map((c, i) => (
            <div key={c.name} className="m-form m-city-row" {...order(i)}>
              <span>
                {Grip}
                <PopoverButton
                  content={(close) => (
                    <CitySearch
                      mac={mac}
                      pick={(n) => {
                        put(i, n);
                        close();
                      }}
                    />
                  )}
                >
                  {c.name}
                  <SymbolIcon d={S.down} size={11} />
                </PopoverButton>
                <em>{saysHours(hoursFrom(c.zone, mac.now))}</em>
              </span>
              <em>{timeIn(c.zone, mac.now)}</em>
              <Trash
                label={`Remove ${c.name}`}
                act={() => set({ cities: mac.cities.filter((x) => x !== c) })}
              />
            </div>
          ))}
        </div>
        <PopoverButton
          className="m-add"
          content={(close) => (
            <CitySearch
              mac={mac}
              pick={(n) => {
                put(-1, n);
                close();
              }}
            />
          )}
        >
          {plus}Add City
        </PopoverButton>
      </Card>
      <Card title="Calendar">
        <Line name="First day of the week">
          <Popup
            label="First day of the week"
            value={`${mac.options.week ?? 0}`}
            set={(v) => option('week', +v)}
            options={[
              'Sunday',
              'Monday',
              'Tuesday',
              'Wednesday',
              'Thursday',
              'Friday',
              'Saturday',
            ].map((d, i) => [`${i}`, d])}
          />
        </Line>
      </Card>
    </>
  );
}

function Combined({ mac }: { mac: Mac }) {
  const [menu, openMenu] = useMenu(),
    order = useOrder(mac.readings, (readings) => set({ readings })),
    hasOff = mac.readings.some((r) => !mac.on[find(r.item, mac)!.module]);
  const modules = IDS.filter((i) => i !== 'combined' && i !== 'clock'),
    rows = [...mac.blocks, ...modules.filter((i) => !mac.blocks.includes(i))],
    move = useOrder(mac.blocks, (blocks) => set({ blocks }));
  return (
    <>
      <section className="m-group">
        {mac.on.combined ? (
          <Strip mac={mac} page="combined" />
        ) : (
          <div className="m-strip">
            {mac.readings.length ? (
              <span className="m-own">
                <EntryView entry={{ key: 0, combined: true }} mac={mac} />
              </span>
            ) : (
              <em>Add a reading below.</em>
            )}
          </div>
        )}
        {!mac.on.combined ? (
          <p className="m-under">
            Combined is off. Turn it on in the sidebar to show it in the menu bar.
          </p>
        ) : (
          !mac.readings.length && (
            <p className="m-under">
              Combined has no readings to show, so it isn't in the menu bar. Add at least one below.
            </p>
          )
        )}
      </section>
      <Card
        title="Readings in the menu bar item"
        note={
          hasOff ? 'Readings of modules that are off are left out of the menu bar item.' : undefined
        }
      >
        <div>
          {mac.readings.map((r, i) => {
            const it = find(r.item, mac)!,
              one = nextStyle(it, mac.readings);
            return (
              <div
                key={r.key}
                className="m-form m-reading-row"
                {...order(i)}
                onContextMenu={(e) =>
                  openMenu(e, [
                    {
                      label: 'Options',
                      act: () =>
                        (
                          document.querySelector(`[data-reading="${r.key}"] button`) as HTMLElement
                        )?.click(),
                    },
                    { label: 'Add in Another Style', off: !one, act: () => add(it, true) },
                    null,
                    { label: 'Remove', act: () => remove(r.key) },
                  ])
                }
              >
                <span>
                  {Grip}
                  <Tile
                    tint={INFO[it.module].tint}
                    icon={sign(
                      it.id === 'cpu.load'
                        ? 'load'
                        : it.id === 'fans'
                          ? 'fans'
                          : (it.module as 'cpu'),
                    )}
                  />
                  <span>
                    {it.title} <em>{styleName(r, mac)}</em>
                  </span>
                </span>
                <span data-reading={r.key}>
                  <PopoverButton
                    className="m-style"
                    label={`${it.title} options`}
                    content={() => <ReadingOptions id={r.key} />}
                  >
                    <span>
                      <Reading shown={r} mac={mac} />
                    </span>
                    <SymbolIcon d={S.down} size={12} />
                  </PopoverButton>
                </span>
                <Trash label={`Remove ${it.title}`} act={() => remove(r.key)} />
              </div>
            );
          })}
        </div>
        <PopoverButton className="m-add" content={(close) => <AddReading close={close} />}>
          {plus}Add Reading
        </PopoverButton>
        {menu}
      </Card>
      <Card title="Modules in the dropdown" note="Drag to change their order.">
        <div className="m-modules">
          {rows.map((id, i) => {
            const on = mac.blocks.includes(id);
            return (
              <span key={id} {...(on ? move(i) : {})}>
                <span>{on && Grip}</span>
                <Tile tint={INFO[id].tint} icon={INFO[id].icon} />
                {INFO[id].name}
                <Switch
                  small
                  label={`${INFO[id].name} in the dropdown`}
                  on={on}
                  set={(v) =>
                    set({ blocks: v ? [...mac.blocks, id] : mac.blocks.filter((b) => b !== id) })
                  }
                />
              </span>
            );
          })}
        </div>
      </Card>
      <ShortcutCard id="combined" mac={mac} />
    </>
  );
}
function ReadingOptions({ id }: { id: number }) {
  const mac = useMac(),
    r = mac.readings.find((x) => x.key === id);
  if (!r) return null;
  return (
    <div className="m-reading-options">
      {find(r.item, mac)!.styles.length > 1 && (
        <Card>
          <Styles shown={r} mac={mac} columns={4} />
        </Card>
      )}
      <Card>
        <ItemOptions shown={r} />
        <div className="m-form">
          <span />
          <Reset shown={r} />
        </div>
      </Card>
    </div>
  );
}
function AddReading({ close }: { close: () => void }) {
  const mac = useMac(),
    modules = IDS.filter((i) => i !== 'combined' && i !== 'clock' && mac.on[i]),
    [id, setId] = useState(modules[0]);
  return (
    <div className="m-addreading">
      <ul>
        {modules.map((i) => (
          <li key={i}>
            <button type="button" aria-pressed={i === id} onClick={() => setId(i)}>
              <Tile tint={INFO[i].tint} icon={INFO[i].icon} />
              {INFO[i].name}
            </button>
          </li>
        ))}
      </ul>
      {id && (
        <AddList items={itemsOf(id, mac)} among={mac.readings} toReadings mac={mac} close={close} />
      )}
    </div>
  );
}

function Shortcuts() {
  const mac = useMac(),
    row = (name: string, title: string, id: Id) => (
      <div key={name} className="m-form">
        <span>
          <Tile tint={INFO[id].tint} icon={INFO[id].icon} />
          {title}
        </span>
        <Recorder name={name} mac={mac} />
      </div>
    );
  return (
    <div
      className="m-shortcuts-sheet"
      role="dialog"
      aria-modal="true"
      aria-label="Keyboard shortcuts"
    >
      <div>
        <h2>Keyboard shortcuts</h2>
        <p>Press one in any app to open or close that dropdown.</p>
        <div className="m-card">{IDS.map((i) => row(i, INFO[i].name, i))}</div>
        <p>These work in any app too.</p>
        <div className="m-card">
          {row('sound.next', 'Next Sound Output', 'sound')}
          {row('sound.mute', 'Mic Mute', 'sound')}
          {row('keepAwake.toggle', 'Keep Awake', 'keepAwake')}
          <div className="m-form">
            <span>
              <Tile tint={TINT.teal} icon={sign('copyText')} />
              Copy Text
            </span>
            <Recorder name="copyText.area" mac={mac} />
          </div>
          {[
            ['clipboard.show', 'Clipboard: Show History'],
            ['clipboard.next', 'Clipboard: Paste Next from Queue'],
          ].map(([name, title]) => (
            <div key={name} className="m-form">
              <span>
                <Tile tint={TINT.amber} icon={sign('clipboard')} />
                {title}
              </span>
              <Recorder name={name} mac={mac} />
            </div>
          ))}
        </div>
      </div>
      <footer>
        <span>Use at least one of ⌘, ⌃ or ⌥, or a function key.</span>
        <button type="button" className="m-default" onClick={() => set({ sheet: null })}>
          Done
        </button>
      </footer>
    </div>
  );
}
function General({ mac }: { mac: Mac }) {
  const order = useOrder(mac.entries, (entries) => set({ entries })),
    keeps = mac.options.history !== false,
    row = (e: Entry) =>
      isShown(e)
        ? sign(
            e.item === 'cpu.load'
              ? 'load'
              : e.item === 'fans'
                ? 'fans'
                : (moduleOf(e, mac) as 'cpu'),
          )
        : 'gap' in e
          ? sign('gap')
          : INFO.combined.icon;
  return (
    <>
      <Card>
        <Line name="Launch at login">
          <Switch
            small
            label="Launch at login"
            on={mac.options.login === true}
            set={(on) => option('login', on)}
          />
        </Line>
        <Line name="Update frequency" detail="Every 5, 3 or 2 seconds, or every second.">
          <Segments
            label="Update frequency"
            value={mac.seconds}
            set={(seconds) => set({ seconds })}
            options={[
              [5, 'Very Slow'],
              [3, 'Slow'],
              [2, 'Medium'],
              [1, 'Fast'],
            ]}
          />
        </Line>
        <Line name="Temperature unit">
          <Segments
            label="Temperature unit"
            value={mac.fahrenheit ? 1 : 0}
            set={(v) => set({ fahrenheit: v === 1 })}
            options={[
              [0, 'Celsius'],
              [1, 'Fahrenheit'],
            ]}
          />
        </Line>
        <Line
          name="Pause monitoring"
          detail={
            mac.paused
              ? "Paused. Menu bar items show their last values, dimmed, and history isn't recorded."
              : 'Items keep their last values, dimmed.'
          }
        >
          <button type="button" className="m-button" onClick={() => set({ paused: !mac.paused })}>
            {mac.paused ? 'Resume' : 'Pause'}
          </button>
        </Line>
      </Card>
      <Card
        title="Menu bar order"
        note="Drag an item to move it. Items of a module that is off are dimmed and keep their place."
      >
        <div>
          {mac.entries.map((e, i) => {
            const module = moduleOf(e, mac),
              off = module !== null && !mac.on[module];
            return (
              <div key={e.key} className={`m-form m-order ${off ? 'm-dim' : ''}`} {...order(i)}>
                <span>
                  {Grip}
                  <Tile tint={tintOf(e, mac)} icon={row(e)} />
                  {titleOf(e, mac)} {isShown(e) && <em>{styleName(e, mac)}</em>}
                </span>
                {'gap' in e ? (
                  <Segments
                    label="Width"
                    value={e.gap}
                    set={(gap) =>
                      set({
                        entries: mac.entries.map((x) =>
                          x === e ? { ...e, gap: gap as 0 | 1 | 2 } : x,
                        ),
                      })
                    }
                    options={[
                      [0, 'Narrow'],
                      [1, 'Regular'],
                      [2, 'Wide'],
                    ]}
                  />
                ) : (
                  off && <em>Off</em>
                )}
                {!('combined' in e) && (
                  <Trash label={`Remove ${titleOf(e, mac)}`} act={() => remove(e.key)} />
                )}
              </div>
            );
          })}
        </div>
        <Line name="Blank gap between items">
          <button
            type="button"
            className="m-button"
            onClick={() =>
              set({ entries: [...mac.entries, { key: fresh('', 'text').key, gap: 1 }] })
            }
          >
            Add Gap
          </button>
        </Line>
      </Card>
      <Card title="History">
        <Line
          name="Keep history"
          detail={
            keeps
              ? 'Stored only on this Mac, for up to 30 days.'
              : 'History is off. Recorded history was deleted.'
          }
        >
          <Switch small label="Keep history" on={keeps} set={(on) => option('history', on)} />
        </Line>
        <Line name="Recorded so far" detail="Asks first. This can't be undone.">
          <button
            type="button"
            className="m-button"
            disabled={!keeps}
            onClick={() =>
              ask('Clear all recorded history?', "This can't be undone.", 'Clear History', () =>
                option('cleared', true),
              )
            }
          >
            Clear History
          </button>
        </Line>
      </Card>
      <Card>
        <Line
          name="Keyboard shortcuts"
          detail="Set one for each dropdown, and for Next Sound Output, Mic Mute and Keep Awake."
        >
          <button type="button" className="m-button" onClick={() => set({ sheet: <Shortcuts /> })}>
            Edit Shortcuts
          </button>
        </Line>
        <Line name="Welcome window">
          <button
            type="button"
            className="m-button"
            onClick={(e) => {
              e.stopPropagation();
              show('welcome');
            }}
          >
            Show
          </button>
        </Line>
      </Card>
    </>
  );
}

const Layouts = ({ kind }: { kind: number }) => (
  <svg
    width="96"
    height="34"
    viewBox="0 0 96 34"
    fill="currentColor"
    aria-hidden="true"
    className="m-picture"
  >
    {kind === 0 &&
      [2, 34, 66].map((x) => (
        <g key={x}>
          <rect x={x} y="2" width="28" height="20" rx="4" />
          <rect x={x} y="26" width="18" height="2.6" rx="1" />
        </g>
      ))}
    {kind === 1 &&
      [3, 27, 51, 75].map((x) => <rect key={x} x={x} y="3" width="18" height="18" rx="4" />)}
    {kind === 1 && <rect x="27" y="25" width="18" height="2.6" rx="1" />}
    {kind === 2 &&
      [2, 14, 26].map((y) => (
        <g key={y}>
          <rect x="12" y={y} width="7" height="7" rx="1.5" />
          <rect x="25" y={y + 2} width="58" height="3" rx="1" />
        </g>
      ))}
  </svg>
);
const Switcher = ({ mac, keys }: { mac: Mac; keys: (name: string) => ReactNode }) => (
  <>
    {mac.tab === 1 && (
      <Card title="Layout">
        <div className="m-looks m-three" role="radiogroup" aria-label="Layout">
          {['Pictures of Windows', 'App Icons and Pictures', 'App Icons and Titles'].map((n, i) => (
            <button
              key={n}
              type="button"
              role="radio"
              aria-checked={mac.layout === i}
              onClick={() => set({ layout: i })}
            >
              <span>
                <Layouts kind={i} />
              </span>
              {n}
            </button>
          ))}
        </div>
      </Card>
    )}
    <Rows groups={SWITCHER[mac.tab][1]} at={`switcher ${mac.tab}`} mac={mac} keys={keys} />
  </>
);
/** Its settings wait for its switch, as in the app; the permission doesn't. */
const CopyText = ({ mac, keys }: { mac: Mac; keys: (name: string) => ReactNode }) => (
  <>
    <Waiting on={mac.copyText}>
      <Rows groups={COPY_TEXT.slice(0, 4)} at="copyText" mac={mac} keys={keys} />
    </Waiting>
    <Rows groups={COPY_TEXT.slice(4)} at="copyText permissions" mac={mac} keys={keys} />
  </>
);

const Packages = () => (
  <div
    className="m-shortcuts-sheet m-packages"
    role="dialog"
    aria-modal="true"
    aria-label="Open-source packages"
  >
    <div>
      <h2>Open-source packages</h2>
      <p>Gauge is built with this free software.</p>
      <div className="m-card">
        <Line name="KeyboardShortcuts">
          <em>MIT</em>
        </Line>
        <Line name="Sparkle">
          <em>MIT, BSD, zlib</em>
        </Line>
        <Line name="Swift Collections">
          <em>Apache 2.0</em>
        </Line>
      </div>
    </div>
    <footer>
      <span />
      <button type="button" className="m-default" onClick={() => set({ sheet: null })}>
        Done
      </button>
    </footer>
  </div>
);
const About = ({ mac, version, links }: { mac: Mac; version: string; links: Links }) => (
  <>
    <div className="m-about">
      <img src={icon} width="98" height="98" alt="" />
      <b>Gauge</b>
      <span>Version {version}</span>
    </div>
    <Card title="Updates">
      <Line
        name="Gauge is up to date"
        detail={mac.options.checked ? 'Last checked just now' : 'Last checked today at 9:12 AM'}
      >
        <button type="button" className="m-button" onClick={() => option('checked', true)}>
          Check Now
        </button>
      </Line>
      <Line name="Check for updates automatically">
        <Switch
          small
          label="Check for updates automatically"
          on={mac.options.check !== false}
          set={(on) => option('check', on)}
        />
      </Line>
    </Card>
    <Card>
      <Line name="What's new">
        <a className="m-button" href={links.changelog}>
          Open
        </a>
      </Line>
      <Line name="Source code">
        <a className="m-button" href={links.source}>
          Open GitHub
        </a>
      </Line>
      <Line name="Wrong word or translation">
        <a className="m-button" href={`${links.source}/issues/new?template=translation.yml`}>
          Report
        </a>
      </Line>
      <Line name="Licence">
        <em>MIT</em>
      </Line>
      <Line name="Open-source packages">
        <button type="button" className="m-button" onClick={() => set({ sheet: <Packages /> })}>
          Show
        </button>
      </Line>
    </Card>
    <button type="button" className="m-button m-quit" onClick={() => quit()}>
      Quit Gauge
    </button>
  </>
);
/** Gauge goes from the menu bar and its windows close. Its icon in the Dock starts it again. */
export const quit = () =>
  set((m) => ({
    quit: true,
    open: null,
    sheet: null,
    panel: null,
    windows: {
      ...m.windows,
      settings: { ...m.windows.settings, open: false },
      welcome: { ...m.windows.welcome, open: false },
      history: { ...m.windows.history, open: false },
    },
  }));

type Links = { changelog: string; source: string };
export default function Settings({
  mac,
  version,
  links,
  drag,
  lights,
}: {
  mac: Mac;
  version: string;
  links: Links;
  drag: object;
  lights: ReactNode;
}) {
  const row = (
    page: Page,
    name: string,
    tint: string,
    image: { w: number; d: string },
    id?: Id,
    end?: ReactNode,
  ) => (
    <li key={page} className={mac.page === page ? 'm-selected' : ''}>
      <button
        type="button"
        aria-current={mac.page === page ? 'page' : undefined}
        onClick={() => go(page)}
      >
        <Tile tint={tint} icon={image} />
        {name}
      </button>
      {id && (
        <Switch small label={`${name} on or off`} on={mac.on[id]} set={(on) => turn(id, on)} />
      )}
      {end}
    </li>
  );
  const id = IDS.find((i) => i === mac.page),
    alerts: Id[] = ['cpu', 'gpu', 'memory', 'disk', 'sensors', 'battery', 'bluetooth'];
  const tabs =
    id === 'combined'
      ? []
      : id
        ? [
            'Menu Bar',
            ...(id === 'keepAwake' ? [] : ['Dropdown']),
            ...(alerts.includes(id) ? ['Alerts'] : []),
            ...(OPTIONS[id] || id === 'clock' ? ['Options'] : []),
          ]
        : mac.page === 'switcher'
          ? SWITCHER.map(([n]) => n)
          : mac.page === 'clipboard'
            ? CLIPBOARD_TABS
            : [];
  const tab = tabs[mac.tab],
    keys = (name: string) => <Recorder name={name} mac={mac} />;
  return (
    <div className="m-settings" tabIndex={-1}>
      <aside inert={!!mac.sheet}>
        <div className="m-lights-row" {...drag}>
          {lights}
        </div>
        <ul>
          {row('general', 'General', TINT.gray, sign('general'))}
          <h4>Modules</h4>
          {IDS.map((i) => row(i, INFO[i].name, INFO[i].tint, INFO[i].icon, i))}
          <h4>Tools</h4>
          {row(
            'switcher',
            'App Switcher',
            TINT.purple,
            sign('switcher'),
            undefined,
            <Switch
              small
              label="App Switcher on or off"
              on={mac.switcher}
              set={(switcher) => set({ switcher })}
            />,
          )}
          {row(
            'copyText',
            'Copy Text',
            TINT.teal,
            sign('copyText'),
            undefined,
            <Switch
              small
              label="Copy Text on or off"
              on={mac.copyText}
              set={(copyText) => set({ copyText })}
            />,
          )}
          {row(
            'clipboard',
            'Clipboard',
            TINT.amber,
            sign('clipboard'),
            undefined,
            <Switch
              small
              label="Clipboard on or off"
              on={mac.clipboard}
              set={(clipboard) => set({ clipboard })}
            />,
          )}
          <h4>Gauge</h4>
          {row('about', 'About', TINT.gray, sign('about'))}
        </ul>
      </aside>
      <div className="m-page" inert={!!mac.sheet}>
        <header {...drag}>
          <b>
            {id
              ? INFO[id].name
              : {
                  general: 'General',
                  switcher: 'App Switcher',
                  copyText: 'Copy Text',
                  clipboard: 'Clipboard',
                  about: 'About',
                }[mac.page as 'general']}
          </b>
          {tabs.length > 0 && (
            <div className="m-tabs" role="tablist">
              {tabs.map((t, i) => (
                <button
                  key={t}
                  type="button"
                  role="tab"
                  aria-selected={mac.tab === i}
                  onClick={() => set({ tab: i })}
                >
                  {t}
                </button>
              ))}
              <i style={{ '--at': mac.tab, '--tabs': tabs.length } as CSSProperties} />
            </div>
          )}
        </header>
        <div className="m-scroll" key={`${mac.page}${mac.tab}`}>
          {id === 'combined' ? (
            <Combined mac={mac} />
          ) : tab === 'Menu Bar' ? (
            <MenuBarTab id={id!} mac={mac} />
          ) : tab === 'Dropdown' ? (
            <DropdownTab id={id!} mac={mac} />
          ) : id && tab === 'Alerts' ? (
            <Alerts id={id} mac={mac} />
          ) : id === 'clock' ? (
            <ClockOptions mac={mac} />
          ) : id ? (
            <Rows groups={OPTIONS[id]!} at={`${id} options`} mac={mac} keys={keys} />
          ) : mac.page === 'general' ? (
            <General mac={mac} />
          ) : mac.page === 'switcher' ? (
            <Switcher mac={mac} keys={keys} />
          ) : mac.page === 'copyText' ? (
            <CopyText mac={mac} keys={keys} />
          ) : mac.page === 'clipboard' ? (
            <Clipboard mac={mac} keys={keys} />
          ) : (
            <About mac={mac} version={version} links={links} />
          )}
        </div>
      </div>
      {mac.sheet && <Sheet>{mac.sheet}</Sheet>}
    </div>
  );
}
