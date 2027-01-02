// Clipboard's page in Settings, tab by tab as in the app. What is saved is made up, as all readings are.
import { type FormEvent, type ReactNode, useState } from 'react';
import { App as AppIcon } from './Dropdown';
import { APPS } from './info';
import { Card, type Group, Line, Rows, Waiting } from './Pages';
import { plus, Switch, Trash } from './parts';
import { type Amount, type Clips, type Collection, type Mac, option, set } from './store';
import { ask, MenuButton, Popup } from './ui';

export const CLIPBOARD_TABS = ['General', 'Links', 'Collections', 'Privacy'];
type Props = { mac: Mac; keys: (name: string) => ReactNode };

const change = (by: (clips: Clips) => Partial<Clips>) =>
  set((m) => ({ clips: { ...m.clips, ...by(m.clips) } }));
const items = (n: number) => (n === 0 ? 'No items' : n === 1 ? '1 item' : `${n} items`);
const sum = (all: Amount[]): Amount => ({
  items: all.reduce((n, a) => n + a.items, 0),
  size: all.reduce((n, a) => n + a.size, 0),
});
const size = (mb: number) => `${+mb.toFixed(1)} MB`;

const KEEP = ['1 day', '1 week', '1 month', '3 months', 'Forever'],
  LIMITS = ['250 MB', '500 MB', '1 GB', '5 GB'];
/** The places of both in the list of General's rows below the shortcuts, by which they are kept. */
const KEPT = { time: 'clipboard 2 0', limit: 'clipboard 2 1' };

function General({ mac, keys }: Props) {
  const { loose, collections } = mac.clips,
    kept = sum(collections),
    allowed = mac.options['clipboard pastes'] === true;
  const clear: Group['rows'][number] = [
    'Clear history',
    {
      show: (
        <button
          type="button"
          className="m-button"
          disabled={!loose.items}
          onClick={() =>
            ask(
              'Clear history?',
              "This deletes all items except pinned ones and those in collections. You can't undo this.",
              'Clear History',
              () => change(() => ({ loose: { items: 0, size: 0 } })),
            )
          }
        >
          Clear History…
        </button>
      ),
    },
    <>
      {items(loose.items)}
      {loose.items > 0 && `, ${size(loose.size)}`}
      {kept.items > 0 && (
        <>
          <br />
          Pinned or in collections: {items(kept.items)}, {size(kept.size)}
        </>
      )}
    </>,
  ];
  const shortcuts: Group[] = [
    {
      rows: [
        [
          'Show History',
          { keys: 'clipboard.show' },
          'Works in any app, instead of what the app does with these keys. ⇧⌘V is often Paste and Match Style.',
        ],
        [
          'Paste Next from Queue',
          { keys: 'clipboard.next' },
          'Pastes the next item of the queue, in any app.',
        ],
      ],
    },
  ];
  const groups: Group[] = [
    {
      rows: [
        [
          'Open at the edge of the screen',
          false,
          'Hold the pointer at the bottom edge, beside the Dock. A full Dock leaves little of it free.',
        ],
        ['Show in menu bar', true],
      ],
    },
    {
      title: 'Copy and Paste',
      rows: [
        ["Paste into the app you're using", true, 'When off, items are only copied.'],
        ['Always paste as plain text', false, 'Leaves out fonts, colors and sizes.'],
        ['Between several items, put', { pick: ['A new line', 'A space', 'A comma', 'Nothing'] }],
        ['Play a sound when something is copied', false],
      ],
    },
    {
      title: 'History',
      rows: [
        [
          'Keep items for',
          { pick: KEEP, at: 2 },
          'Pinned items and collections stay until you delete them.',
        ],
        [
          'Use at most',
          { pick: LIMITS, at: 1 },
          'The oldest items go first, but no pinned ones and none in collections.',
        ],
        ['Search text in images', true, 'Images are read on this Mac.'],
        ...(mac.clipboard ? [clear] : []),
      ],
      note: 'Everything is kept on this Mac only.',
    },
    {
      title: 'Permissions',
      rows: [
        ['Paste from Other Apps', { show: <em>✓ Allowed</em> }, 'Needed to save what you copy.'],
        [
          'Accessibility',
          {
            show: allowed ? (
              <em>✓ Allowed</em>
            ) : (
              <button
                type="button"
                className="m-button"
                onClick={() => option('clipboard pastes', true)}
              >
                Open System Settings
              </button>
            ),
          },
          allowed
            ? 'Needed to paste for you.'
            : 'Needed to paste for you. Without it, items are only copied.',
        ],
      ],
    },
  ];
  return (
    <>
      <Waiting on={mac.clipboard}>
        <Rows groups={shortcuts} at="clipboard shortcuts" mac={mac} keys={keys} />
      </Waiting>
      {!mac.clipboard && loose.items + kept.items > 0 && (
        <Rows
          groups={[
            {
              rows: [clear],
              note: 'Clipboard is off: nothing new is saved, and what was saved before is kept.',
            },
          ]}
          at="clipboard kept"
          mac={mac}
          keys={keys}
        />
      )}
      <Waiting on={mac.clipboard}>
        <Rows groups={groups} at="clipboard" mac={mac} keys={keys} />
      </Waiting>
    </>
  );
}

function Links({ mac, keys }: Props) {
  const name = 'Show previews of links',
    put = (on: boolean) => option('clipboard previews', on);
  const previews = (
    <Switch
      small
      label={name}
      on={mac.options['clipboard previews'] === true}
      set={(on) =>
        on
          ? ask(
              'Show previews of links?',
              'Gauge will open each link you copy to get its title and image. Each site sees your IP address, as when you visit it.\n\nGauge skips links that look like sign-in, password reset or local network links.',
              'Show Previews',
              () => put(true),
              true,
            )
          : put(false)
      }
    />
  );
  return (
    <Rows
      groups={[
        {
          rows: [
            [
              name,
              { show: previews },
              'Gauge opens each link you copy to get its title and image.',
            ],
            [
              'Remove tracking from links',
              true,
              'Takes out parts such as utm_source and fbclid when you paste.',
            ],
          ],
          note: 'With previews on, each site sees your IP address, as when you visit it. Gauge skips links that look like sign-in, password reset or local network links.',
        },
      ]}
      at="clipboard links"
      mac={mac}
      keys={keys}
    />
  );
}

const COLORS: Record<string, string> = {
  Red: 'var(--m-red)',
  Orange: 'var(--m-orange)',
  Yellow: '#ffcc00',
  Green: 'var(--m-green)',
  Mint: '#00c8b3',
  Blue: 'var(--m-blue)',
  Purple: 'var(--m-purple)',
  Pink: '#f591eb',
};
const Dot = ({ color }: { color: string }) => (
  <i className="m-dot" style={{ background: COLORS[color] }} />
);

/** The panel's own lists, which no collection can be called after. */
const RESERVED = ['history', 'pinned'];

/** The sheet that makes a collection, or renames `old`. */
function CollectionForm({ old, all }: { old?: Collection; all: Collection[] }) {
  const names = Object.keys(COLORS),
    [name, setName] = useState(old?.name ?? ''),
    [color, setColor] = useState(
      old?.color ??
        names.find((n) => all.every((c) => c.color !== n)) ??
        names[all.length % names.length],
    ),
    [typed, setTyped] = useState(false);
  const title = old ? 'Rename Collection' : 'New Collection',
    clean = name.trim(),
    taken =
      RESERVED.includes(clean.toLowerCase()) ||
      all.some((c) => c !== old && c.name.toLowerCase() === clean.toLowerCase()),
    close = () => set({ sheet: null });
  const save = (e: FormEvent) => {
    e.preventDefault();
    if (!clean || taken) return;
    change(({ collections }) => ({
      collections: old
        ? collections.map((c) => (c === old ? { ...c, name: clean, color } : c))
        : [...collections, { name: clean, color, items: 0, size: 0 }],
    }));
    close();
  };
  return (
    <form
      className="m-shortcuts-sheet m-collection"
      role="dialog"
      aria-modal="true"
      aria-label={title}
      onSubmit={save}
    >
      <div>
        <h2>{title}</h2>
        <div className="m-card">
          <Line name="Name">
            <input
              // biome-ignore lint/a11y/noAutofocus: it opens by a click, to type into this field.
              autoFocus
              aria-label="Name"
              value={name}
              onChange={(e) => {
                setName(e.target.value);
                setTyped(true);
              }}
            />
          </Line>
          <Line name="Color">
            <span>
              <Dot color={color} />
              <Popup
                label="Color"
                value={color}
                set={setColor}
                options={names.map((n) => [n, n, COLORS[n]])}
              />
            </span>
          </Line>
        </div>
        {taken ? (
          <p role="alert">
            <svg width="14" height="13" viewBox="0 0 14 13" aria-hidden="true">
              <path d="M7 1 13 12H1Z" fill="#fc0" stroke="#fc0" strokeLinejoin="round" />
              <path d="M7 4.8V8M7 10v.1" stroke="#fff" strokeLinecap="round" strokeWidth="1.3" />
            </svg>
            That name is already used.
          </p>
        ) : (
          <p>{!clean && typed && 'A collection needs a name.'}</p>
        )}
      </div>
      <footer>
        <button type="button" className="m-button" onClick={close}>
          Cancel
        </button>
        <button type="submit" className="m-default" disabled={!clean || taken}>
          {old ? 'Rename' : 'Create'}
        </button>
      </footer>
    </form>
  );
}

function Collections({ mac }: { mac: Mac }) {
  const all = mac.clips.collections,
    time = KEEP[(mac.options[KEPT.time] ?? 2) as number],
    limit = LIMITS[(mac.options[KEPT.limit] ?? 1) as number],
    goes =
      time === 'Forever'
        ? `The oldest ones are deleted when the history takes more than ${limit}.`
        : `Items older than ${time} are deleted, and the oldest ones when the history takes more than ${limit}.`;
  const remove = (gone: Collection) =>
    change(({ loose, collections }) => ({
      loose: sum([loose, gone]),
      collections: collections.filter((c) => c !== gone),
    }));
  return (
    <div className="m-collections">
      <Card note="Items in a collection are kept until you delete them, and still appear in History.">
        {!all.length && (
          <Line name="No collections" detail="Make one to keep items that belong together." />
        )}
        {all.map((c, i) => (
          // By its place: a renamed one keeps its row, and so the button that has the keyboard.
          <div key={i} className="m-form">
            <span>
              <Dot color={c.color} />
              <span>
                {c.name}
                <small>{items(c.items)}</small>
              </span>
            </span>
            <span>
              <button
                type="button"
                className="m-button"
                aria-label={`Rename ${c.name}`}
                onClick={() => set({ sheet: <CollectionForm old={c} all={all} /> })}
              >
                Rename…
              </button>
              <button
                type="button"
                className="m-button"
                aria-label={`Delete ${c.name}`}
                onClick={() =>
                  ask(
                    `Delete “${c.name}”?`,
                    `Its items stay in History, but are no longer kept for good. ${goes} Pinned items stay.\n\nNo items will be deleted right away.`,
                    'Delete Collection',
                    () => remove(c),
                  )
                }
              >
                Delete…
              </button>
            </span>
          </div>
        ))}
        <button
          type="button"
          className="m-add"
          onClick={() => set({ sheet: <CollectionForm all={all} /> })}
        >
          {plus}New Collection…
        </button>
      </Card>
    </div>
  );
}

function Privacy({ mac, keys }: Props) {
  const [word, setWord] = useState(''),
    { apps, words } = mac.clips,
    clean = word.trim(),
    canAdd = clean !== '' && !words.some((w) => w.toLowerCase() === clean.toLowerCase());
  const add = (e: FormEvent) => {
    e.preventDefault();
    if (!canAdd) return;
    change(() => ({ words: [...words, clean] }));
    setWord('');
  };
  return (
    <>
      <Rows
        groups={[
          {
            rows: [
              [
                'Skip passwords and private items',
                true,
                'Leaves out what an app marks as confidential or temporary.',
              ],
              [
                'Save what is copied on other devices',
                false,
                'Your other Apple devices can share their clipboard with this Mac.',
              ],
              [
                'Text that looks like a password, key or card number',
                { pick: ['Hide in history', "Don't save", 'Save as usual'] },
                "Gauge can't recognize every one.",
              ],
              [
                'Hide history from screen sharing and screenshots',
                true,
                'Some apps that record the screen may still show the history.',
              ],
            ],
          },
        ]}
        at="clipboard privacy"
        mac={mac}
        keys={keys}
      />
      <Card title="Never save what is copied from these apps">
        {apps.map((name) => {
          const icon = APPS.find(([, n]) => n === name)?.[0];
          return (
            <div key={name} className="m-form">
              <span>
                {icon ? <AppIcon name={icon} size={18} /> : <i className="m-blank-app" />}
                {name}
              </span>
              <Trash
                label={`Remove ${name}`}
                act={() => change(() => ({ apps: apps.filter((a) => a !== name) }))}
              />
            </div>
          );
        })}
        <MenuButton
          className="m-add"
          items={APPS.map(([, n]) => ({
            label: n,
            off: apps.includes(n),
            act: () => change(() => ({ apps: [...apps, n].sort() })),
          }))}
        >
          {plus}Add Apps
        </MenuButton>
      </Card>
      <div className="m-words m-group">
        <Card
          title="Never save text with these words"
          note="In upper or lower case, and also as a part of longer words."
        >
          {words.map((w) => (
            <Line key={w} name={w}>
              <Trash
                label={`Remove ${w}`}
                act={() => change(() => ({ words: words.filter((x) => x !== w) }))}
              />
            </Line>
          ))}
          <form className="m-form" onSubmit={add}>
            <input
              placeholder="Word or phrase"
              aria-label="Word or phrase"
              value={word}
              onChange={(e) => setWord(e.target.value)}
            />
            <button type="submit" className="m-button" aria-label="Add Word" disabled={!canAdd}>
              Add
            </button>
          </form>
        </Card>
      </div>
    </>
  );
}

/** Its settings wait for its switch. What was saved before can be cleared without it. */
export default function Clipboard({ mac, keys }: Props) {
  if (mac.tab === 0) return <General mac={mac} keys={keys} />;
  return (
    <Waiting on={mac.clipboard}>
      {mac.tab === 1 ? (
        <Links mac={mac} keys={keys} />
      ) : mac.tab === 2 ? (
        <Collections mac={mac} />
      ) : (
        <Privacy mac={mac} keys={keys} />
      )}
    </Waiting>
  );
}
