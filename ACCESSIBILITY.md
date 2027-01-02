# Accessibility

Gauge should be usable by everyone who uses a Mac, whether they work with VoiceOver, the
keyboard, Reduce Motion or other macOS accessibility settings. This page says what Gauge
supports today, what it doesn't yet, and how to tell us about a barrier.

## Supported environments

- Apple Silicon Macs running macOS 14 Sonoma or later.
- English, German, French, Spanish, Brazilian Portuguese, Hindi, Japanese and Simplified
  Chinese, also in what VoiceOver says.

## What Gauge supports

- **Menu bar.** Every item has a label and a live value, for example "CPU, 12%" or "Battery,
  80%, charging". An item without a reading says "No data", and an extra copy of an item also
  says its style, such as "CPU, Graph". The menu of a right click is VoiceOver's action Show
  Menu.
- **Dropdowns.** Section titles are headings. A ring is read as one picture with what it shows
  and its value, and each reading beside it as its name and value. A row that opens says
  whether it is expanded or collapsed. A process row is read in one piece, with its context
  menu's commands as actions.
- **Disks.** A volume row is read with its name, free space and use. Its button says which disk
  it ejects, disconnects or mounts, and a question before other disks are ejected too, or a
  failure, is announced.
- **Sound.** An app's row is read with its name, whether it is playing and why it has no slider
  or which output it uses, and pinning, hiding and moving it are actions. Its slider is read in
  percent, and the percent is a button that lets you type a value.
- **Combined.** A module's name is a button that says expanded or collapsed, or, where there
  is nothing to add, that it opens the module's dropdown.
- **Clipboard.** A card is a button read in one piece, with its menu's commands as actions.
  While the keyboard is in the search field, VoiceOver says each card the arrow keys choose.
  What a hidden item holds isn't read out. In the paste queue a row is read with its number,
  and Move Up, Move Down and Remove from Queue are actions. What the line under the cards says,
  such as that saving is paused, is announced once when it appears. So is why there are no
  cards. That a search found nothing is said for each search, a second after you stop typing.
- **Notices.** What Gauge shows on the screen for a moment is announced too: that Mic Mute was
  turned on or off, that Copy Text copied a text, or why Clipboard couldn't paste. The copied
  text itself isn't said aloud. For Mic Mute's switch in the Sound dropdown VoiceOver says the
  new value instead, and what the dropdown warns of, such as a microphone that may not be muted.
- **Graphs.** A live graph says its latest values. The time range is a control of its own, and
  a recorded graph or the history window carries an Audio Graph description, so VoiceOver can
  play it as sound and read its range and values.
- **Settings.** Switches, pop-up buttons and sliders are the system's own. A switch beside a
  name in a row is read with that name. The pictures you choose a style from act as one group
  of radio buttons.
- **Alternatives to dragging.** Anything you can drag also has VoiceOver actions: Move Up,
  Move Down and, where a row can be removed, Remove in Menu Bar Order and lists such as a
  module's items and dropdown sections; Move Up and Move Down on Sound's apps.
- **Keyboard.** Each module's dropdown can have its own hotkey (Settings › General ›
  Keyboard shortcuts › Edit Shortcuts), so you can open it without the pointer. With macOS's
  Keyboard Navigation on, Tab stops at the handle of a row that can be moved, and the arrow
  keys move it. In a module's list of menu bar items, the arrow keys choose an item and the
  Delete key removes it.
- **Keys in Clipboard.** ⇧⌘V opens the history, unless you choose other keys. The up and down
  arrows choose an item. Return pastes it, Shift-Return pastes it as plain text, and ⌘1 to ⌘9
  paste one of the first nine; with pasting turned off in Settings, these only copy. ⌘C copies,
  ⌘K opens the menu with all commands and Escape closes. While the search field is empty, the
  left and right arrows choose an item too, and Space shows Quick Look. Once you type, those
  keys belong to the field.
- **Reduce Motion.** With Reduce Motion on, rows open, lists change, graph ranges switch and
  dropdowns and the Settings window resize without animation. Clipboard's history and dialogs
  open without moving, and its loading bars stand still.
- **System appearance.** Gauge uses standard SwiftUI and AppKit controls, system fonts and
  semantic colours, so Light and Dark mode, the accent colour, Increase Contrast and Reduce
  Transparency apply as they do in Apple's own apps. Menu bar icons are drawn in the menu
  bar's own text colour. In Clipboard, Increase Contrast makes the edges of cards and dialogs
  and the ring around the chosen card stronger, Reduce Transparency gives its windows a plain
  background, and Differentiate Without Colour adds a tick to each of several chosen cards.

## What a new part has to do

- Give every picture a label and a value, or hide it from accessibility when words beside it
  say the same. A shape that means something is never the only thing that says it.
- Read a name and its value as one element. Use the shared rows: they do this already.
- Say "No data" for "—" and "Loading" for an empty value, as `ValueRow` does.
- Say a warning or a state in words or with a symbol, not by colour alone.
- Give a heading the header trait, a choice the selected trait, and anything done by dragging,
  hovering or a context menu an action too.
- Animate only when Reduce Motion is off.
- Use `BareSwitch` for a switch in a row that draws the name itself: with its label hidden,
  VoiceOver can read a `Toggle` in a form or a list, but not press it.
- Put every spoken text in the module's String Catalog, as visible texts are.
- Test what VoiceOver gets: `HostedView` in `GaugeTestSupport` reads a view's accessibility
  elements and presses them.

## Known limitations

- **Not yet checked on screen with VoiceOver from end to end.** The labels and actions above
  are in the code and covered by tests, but a full pass with VoiceOver through every menu bar
  item, dropdown and Settings page is still open on our release checklist
  ([docs/RELEASING.md](docs/RELEASING.md)).
- **Menu bar warnings use colour.** When a reading crosses its warning level, the menu bar
  item turns red. The value itself stays visible, and VoiceOver reads it, but the item has no
  second visual cue besides the colour yet.
- **The paste queue's window never gets the keyboard.** ⌃⌥⌘V pastes the next item from any app,
  but its rows and buttons need the pointer or VoiceOver.
- **Differentiate Without Colour.** Graphs tell their lines apart by colour; Gauge doesn't
  yet change them when Differentiate Without Colour is on.
- **Text size.** The menu bar uses the system's menu bar font, and dropdowns use fixed system
  text styles; macOS doesn't offer a larger text setting for menu bar apps.

## Report a barrier

If something in Gauge is hard or impossible to use with the way you work, please
[open an issue](https://github.com/kevalgangani/gauge/issues/new?template=bug_report.yml) and
put "Accessibility" in the title. Tell us:

- what you were trying to do and where (menu bar item, dropdown, Settings page);
- the assistive technology or setting you use (VoiceOver, Full Keyboard Access, Reduce
  Motion, Increase Contrast, and so on);
- your macOS version and Gauge version (Settings › About).

We treat accessibility problems as bugs, not feature requests.
