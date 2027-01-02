// What opens over a window on a Mac: menus, popovers, pop-up buttons and alerts.
import {
  type CSSProperties,
  type MouseEvent,
  type ReactNode,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
} from 'react';
import { createPortal } from 'react-dom';
import { set } from './store';
import { Check, Right } from './symbols';

type Box = { left: number; top: number; width: number; height: number };
const boxOf = (e: Element): Box => {
  const { left, top, width, height } = e.getBoundingClientRect();
  return { left, top, width, height };
};
/** The floating things that are open, the topmost last: Escape and a click outside close only what is above. */
const stack: symbol[] = [];

/** The button that was pressed last, but for those of menus: what it opened gives it the keyboard back. Remembered here, as Safari doesn't focus a button that is clicked. */
let pressed: HTMLElement | null = null;
if (typeof document !== 'undefined')
  document.addEventListener(
    'click',
    (e) => {
      const button = (e.target as Element).closest<HTMLElement>('button, a');
      if (button && !button.closest('[role="menu"]')) pressed = button;
    },
    true,
  );
/** Whether nothing has the keyboard, as after what had it was taken away. */
const isFree = () => !document.activeElement || document.activeElement === document.body;
/** Gives `button` the keyboard, unless it is gone or can't be used any more. */
const giveBack = (button: HTMLElement | null) => {
  button?.focus({ preventScroll: true });
  return !!button && document.activeElement === button;
};

function Float({
  box,
  close,
  className,
  arrow,
  over,
  from = 'button',
  children,
}: {
  box: Box;
  close: () => void;
  className: string;
  /** What opened it. Only a button gets the keyboard back. */
  from?: 'button' | 'menu' | 'pointer';
  arrow?: boolean;
  over?: number;
  children: ReactNode;
}) {
  const me = useRef<HTMLDivElement>(null),
    id = useRef(Symbol());
  const [at, setAt] = useState<CSSProperties>({ opacity: 0 });
  // biome-ignore lint/correctness/useExhaustiveDependencies: `box` is new each time, its numbers aren't; new content can have another size.
  useLayoutEffect(() => {
    const e = me.current!,
      wide = document.documentElement.clientWidth,
      high = window.innerHeight,
      w = e.offsetWidth,
      h = e.offsetHeight;
    if (arrow) {
      const left = Math.max(8, Math.min(box.left + box.width / 2 - w / 2, wide - w - 8)),
        above = box.top + box.height + h + 14 > high && box.top - h - 14 > 0;
      setAt({
        left,
        top: above ? box.top - h - 11 : box.top + box.height + 11,
        '--arrow': `${box.left + box.width / 2 - left}px`,
        '--up': above ? 1 : 0,
      } as CSSProperties);
    } else
      setAt({
        left: Math.max(4, Math.min(box.left, wide - w - 4)),
        top: Math.max(4, Math.min(box.top - (over ?? 0), high - h - 4)),
      });
  }, [box.left, box.top, children]);
  // biome-ignore lint/correctness/useExhaustiveDependencies: its place in the stack is taken once, when it opens.
  useEffect(() => {
    stack.push(id.current);
    const opener = from === 'button' ? pressed : null;
    const isTop = () => stack[stack.length - 1] === id.current;
    const down = (e: PointerEvent) => {
      const t = (e.target as Element).closest('[data-float]');
      if (
        t !== me.current &&
        !(t && Number((t as HTMLElement).dataset.float) > stack.indexOf(id.current))
      )
        close();
    };
    const key = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && isTop()) {
        e.stopPropagation();
        close();
      }
    };
    const scroll = (e: Event) => {
      if (!(e.target as Element).closest?.('[data-float]')) close();
    };
    document.addEventListener('pointerdown', down, true);
    document.addEventListener('keydown', key, true);
    window.addEventListener('scroll', scroll, { passive: true });
    me.current!.dataset.float = `${stack.length - 1}`;
    return () => {
      stack.splice(stack.indexOf(id.current), 1);
      if (isFree()) giveBack(opener);
      document.removeEventListener('pointerdown', down, true);
      document.removeEventListener('keydown', key, true);
      window.removeEventListener('scroll', scroll);
    };
  }, []);
  return createPortal(
    <div ref={me} data-float className={`m-float ${className}`} style={at}>
      {arrow && (
        <i className={`m-arrow-tip ${(at as Record<string, unknown>)['--up'] ? 'm-up' : ''}`} />
      )}
      {children}
    </div>,
    document.body,
  );
}

export type Choice = {
  label: string;
  /** The color of a dot before it. */
  dot?: string;
  act?: () => void;
  on?: boolean;
  off?: boolean;
  keys?: string;
  sub?: Choice[];
} | null;
/** The rows of a menu. `null` is a line between groups. */
function Rows({ items, close }: { items: Choice[]; close: () => void }) {
  const [sub, setSub] = useState<{ at: number; box: Box } | null>(null),
    list = useRef<HTMLUListElement>(null),
    ticks = items.some((i) => i?.on !== undefined);
  useEffect(() => {
    (
      list.current?.querySelector('[data-on="true"]') ??
      (list.current?.querySelector('button:not(:disabled)') as HTMLElement | null)
    )?.dispatchEvent(new Event('noop'));
    list.current?.focus();
  }, []);
  const step = (by: number) => {
    const all = [
        ...list.current!.querySelectorAll<HTMLButtonElement>(':scope > li > button:not(:disabled)'),
      ],
      i = all.indexOf(document.activeElement as HTMLButtonElement);
    all[(i + by + all.length) % all.length]?.focus();
  };
  return (
    <ul
      ref={list}
      role="menu"
      tabIndex={-1}
      className={ticks ? 'm-ticked' : ''}
      onKeyDown={(e) => {
        if (e.key === 'ArrowDown') {
          e.preventDefault();
          step(1);
        }
        if (e.key === 'ArrowUp') {
          e.preventDefault();
          step(-1);
        }
      }}
    >
      {items.map((item, i) =>
        item === null ? (
          <li key={i} role="separator" />
        ) : (
          <li key={i} role="none">
            {/* biome-ignore lint/a11y/useAriaPropsSupportedByRole: aria-checked is there only for a menuitemradio. */}
            <button
              type="button"
              role={item.on === undefined ? 'menuitem' : 'menuitemradio'}
              aria-checked={item.on}
              aria-haspopup={item.sub ? 'menu' : undefined}
              data-on={item.on}
              disabled={item.off}
              className={sub?.at === i ? 'm-held' : ''}
              onPointerEnter={(e) => {
                e.currentTarget.focus({ preventScroll: true });
                setSub(item.sub ? { at: i, box: boxOf(e.currentTarget) } : null);
              }}
              onClick={(e) => {
                e.stopPropagation();
                if (item.sub) {
                  setSub({ at: i, box: boxOf(e.currentTarget) });
                  return;
                }
                close();
                item.act?.();
              }}
            >
              {item.on && <Check />}
              {item.dot && <i className="m-dot" style={{ background: item.dot }} />}
              <span>{item.label}</span>
              {item.keys && <kbd>{item.keys}</kbd>}
              {item.sub && <Right />}
            </button>
          </li>
        ),
      )}
      {sub && items[sub.at]?.sub && (
        <Float
          box={{ ...sub.box, left: sub.box.left + sub.box.width + 2, top: sub.box.top - 5 }}
          close={() => setSub(null)}
          className="m-popup"
          from="menu"
        >
          <Rows
            items={items[sub.at]!.sub!}
            close={() => {
              setSub(null);
              close();
            }}
          />
        </Float>
      )}
    </ul>
  );
}
/** A menu at a place, for a right click: `const [menu, open] = useMenu()`. */
export function useMenu(): [ReactNode, (e: MouseEvent, items: Choice[]) => void] {
  const [state, setState] = useState<{ box: Box; items: Choice[] } | null>(null);
  return [
    state && (
      <Float box={state.box} close={() => setState(null)} className="m-popup" from="pointer">
        <Rows items={state.items} close={() => setState(null)} />
      </Float>
    ),
    (e, items) => {
      e.preventDefault();
      e.stopPropagation();
      setState({ box: { left: e.clientX, top: e.clientY, width: 0, height: 0 }, items });
    },
  ];
}
/** A button that opens a menu under itself. */
export function MenuButton({
  items,
  className,
  label,
  children,
}: {
  items: Choice[];
  className?: string;
  label?: string;
  children: ReactNode;
}) {
  const [box, setBox] = useState<Box | null>(null);
  return (
    <>
      <button
        type="button"
        className={className}
        aria-label={label}
        aria-haspopup="menu"
        onClick={(e) => {
          e.stopPropagation();
          const b = boxOf(e.currentTarget);
          setBox({ ...b, top: b.top + b.height + 4 });
        }}
      >
        {children}
      </button>
      {box && (
        <Float box={box} close={() => setBox(null)} className="m-popup">
          <Rows items={items} close={() => setBox(null)} />
        </Float>
      )}
    </>
  );
}
/** A pop-up button: its menu opens with the chosen row over the button, as on a Mac. */
export function Popup({
  label,
  value,
  set: pick,
  options,
}: {
  label: string;
  value: string;
  set: (v: string) => void;
  /** Each with its name, and the color of its dot if it has one. */
  options: [value: string, name: string, dot?: string][];
}) {
  const [box, setBox] = useState<Box | null>(null),
    at = Math.max(
      0,
      options.findIndex(([v]) => v === value),
    );
  return (
    <>
      <button
        type="button"
        className="m-popup-button"
        aria-label={`${label}: ${options[at]?.[1]}`}
        aria-haspopup="menu"
        onClick={(e) => {
          e.stopPropagation();
          const b = boxOf(e.currentTarget);
          setBox({ ...b, left: b.left - (options[at]?.[2] ? 43 : 25) });
        }}
      >
        {options[at]?.[1]}
        <i>
          <svg
            viewBox="0 0 8 12"
            width="8"
            height="12"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.5"
            strokeLinecap="round"
            strokeLinejoin="round"
            aria-hidden="true"
          >
            <path d="m1.5 4.3 2.5-2.5 2.5 2.5M1.5 7.7 4 10.2l2.5-2.5" />
          </svg>
        </i>
      </button>
      {box && (
        <Float box={box} over={5 + at * 24 + 2} close={() => setBox(null)} className="m-popup">
          <Rows
            items={options.map(([v, name, dot]) => ({
              label: name,
              dot,
              on: v === value,
              act: () => pick(v),
            }))}
            close={() => setBox(null)}
          />
        </Float>
      )}
    </>
  );
}
/** A button with a popover below it. `content` gets what closes it. */
export function PopoverButton({
  className,
  label,
  disabled,
  children,
  content,
}: {
  className?: string;
  label?: string;
  disabled?: boolean;
  children: ReactNode;
  content: (close: () => void) => ReactNode;
}) {
  const [box, setBox] = useState<Box | null>(null),
    button = useRef<HTMLButtonElement>(null);
  return (
    <>
      <button
        ref={button}
        type="button"
        className={className}
        aria-label={label}
        aria-expanded={!!box}
        disabled={disabled}
        onClick={(e) => {
          e.stopPropagation();
          setBox(box ? null : boxOf(e.currentTarget));
        }}
      >
        {children}
      </button>
      {box && (
        <Float box={box} arrow close={() => setBox(null)} className="m-popover">
          {content(() => setBox(null))}
        </Float>
      )}
    </>
  );
}
/** What lies over the Settings window until it is answered. It keeps the keyboard, Escape cancels it, and the button that opened it has the keyboard afterwards. What is under it is to be inert meanwhile. */
export function Sheet({ children }: { children: ReactNode }) {
  const me = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const sheet = me.current!,
      dialog = sheet.firstElementChild as HTMLElement,
      settings = sheet.parentElement!,
      opener = pressed;
    // So a click between its controls leaves the keyboard here.
    dialog.tabIndex = -1;
    if (!sheet.contains(document.activeElement)) dialog.focus({ preventScroll: true });
    const key = (e: KeyboardEvent) => {
      const at = document.activeElement;
      if (e.key === 'Tab' && at?.closest('[data-float]')) {
        // A menu of the sheet is open. Tab does nothing in a menu on a Mac.
        e.preventDefault();
        return;
      }
      // Elsewhere on the web page the keys are not the sheet's.
      if (!at?.contains(sheet) && !sheet.contains(at)) return;
      if (e.key === 'Escape') {
        e.preventDefault();
        set({ sheet: null });
      } else if (e.key === 'Tab') {
        const all = [
          ...sheet.querySelectorAll<HTMLElement>('button:not(:disabled), input:not(:disabled)'),
        ];
        const i = all.indexOf(at as HTMLElement),
          to = e.shiftKey ? (i > 0 ? i - 1 : all.length - 1) : (i + 1) % all.length;
        e.preventDefault();
        all[to]?.focus();
      }
    };
    document.addEventListener('keydown', key);
    return () => {
      document.removeEventListener('keydown', key);
      if (document.activeElement?.contains(settings) && !giveBack(opener))
        settings.focus({ preventScroll: true });
    };
  }, []);
  return (
    <div ref={me} className="m-sheet">
      {children}
    </div>
  );
}

/** An alert over the Settings window, with the app's icon. `harmless` if its action can be undone. */
export function ask(
  title: string,
  text: string,
  action: string,
  act: () => void,
  harmless = false,
) {
  const close = () => set({ sheet: null });
  set({
    sheet: (
      <div
        className="m-alertbox"
        role="alertdialog"
        aria-modal="true"
        aria-label={title}
        aria-describedby="m-alert-text"
      >
        <img
          src={`${import.meta.env.BASE_URL.replace(/\/?$/, '/')}assets/gauge-icon-macos-256.png`}
          width="56"
          height="56"
          alt=""
        />
        <b>{title}</b>
        <p id="m-alert-text">{text}</p>
        <button
          type="button"
          className={harmless ? 'm-agree' : 'm-danger'}
          onClick={() => {
            close();
            act();
          }}
        >
          {action}
        </button>
        {/* biome-ignore lint/a11y/noAutofocus: a dialog takes the focus, on its safe choice. */}
        <button type="button" autoFocus onClick={close}>
          Cancel
        </button>
      </div>
    ),
  });
}
