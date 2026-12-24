# Architecture

Gauge is a thin Xcode app target plus one local Swift package, `Packages/GaugeKit`, with a module per layer and per feature. SwiftPM target dependencies make the layering a compiler-enforced rule. The full rationale is in the [design spec](specs/2026-12-07-menubar-monitor-design.md).

## Layers

Dependencies point downward only.

```
┌──────────────────────────────────────────────────────────┐
│ App (Xcode target, App/Gauge)                            │  composition root: status items,
│                                                          │  popovers, Settings window
├──────────────────────────────────────────────────────────┤
│ GaugeFeatures  FeatureRegistry                           │  the only importer of features
├──────────────────────────────────────────────────────────┤
│ Feature modules   CPU, GPU, Memory, Sensors, Network,    │  each = Reader + Model + Views,
│   Disk, Battery, Bluetooth, Sound, KeepAwake, Clock      │  never import each other
│   (and SwitcherFeature, a tool rather than a module)     │
├──────────────────────────────────────────────────────────┤
│ GaugeUI    Feature protocol, MenuBar/ and Dropdown/      │  shared SwiftUI
│            parts (see "GaugeUI parts" below)             │
│ HotkeyKit  Hotkey, HotkeyCenter, HotkeyEditModel,        │  the only importer of
│            HotkeyRecorder (beside GaugeUI)               │  KeyboardShortcuts
│ GaugeCore  Sampler, RingBuffer, Formatters, SettingsStore│  no SwiftUI/AppKit
│            FeatureID, MenuBarStyle, WarningRule,         │
│            SampleStatus, Log, PrivilegedOperations       │
│ HistoryKit HistoryStore, HistoryRecorder, tier maths     │  no SwiftUI/AppKit; the only
│            (beside GaugeCore, depends on it)             │  importer of SQLite3
├──────────────────────────────────────────────────────────┤
│ SystemKit  SMC, HID, Mach (CPU, processes), Memory, GPU, │  the only layer that touches
│            Sensors, Network, Storage, Power              │
│ CPrivateHID  C target: pins the build to Apple Silicon   │  low-level system APIs
└──────────────────────────────────────────────────────────┘
```

Target dependencies in `Packages/GaugeKit/Package.swift`:

- `GaugeCore` depends only on `swift-collections` (`DequeModule`).
- `GaugeUI` depends on `GaugeCore` and `SystemKit`. Only the process rows use `SystemKit` (see [Process lists](#process-lists)).
- `HotkeyKit` depends only on [`KeyboardShortcuts`](https://github.com/sindresorhus/KeyboardShortcuts) (Sindre Sorhus, MIT, `from: "3.1.0"`), the one third-party package besides Sparkle. It registers the modules' dropdown hotkeys with Carbon's `RegisterEventHotKey` (no Accessibility permission, no event tap) and provides the shortcut recorder, which refuses shortcuts the app's menus use and asks before taking one macOS already uses. It was chosen over a hand-written Carbon wrapper because the recorder (layout-aware key names, the system-shortcut check) is most of the work. It is built with Swift 6.2 and main-actor default isolation, like Gauge, and supports macOS 10.15 and later. The package's registrations are process-wide, so `HotkeyCenter` is a single `shared` instance. The app sees only HotkeyKit's types.
- `HistoryKit` depends on `GaugeCore` and links `sqlite3` (the system library; no new package).
- `SystemKit` depends on `CPrivateHID` and links `SystemConfiguration`, `CoreWLAN` and `DiskArbitration` (`DiskArbitrationInventory`: one shared Disk Arbitration session on its own queue keeps a live list of disks and volumes, mounted or not, from its appeared, disappeared and description-changed callbacks; the Disk feature reads it for volume UUIDs, removable media and the Not Mounted section; `SystemVolumeActions`, behind the `VolumeActing` protocol, ejects disks and disconnects shares through `FileManager.unmountVolume` and mounts volumes through a Disk Arbitration session of its own, never by force; tests use a fake). `CPrivateHID` links `IOKit`.
- Feature targets depend on `GaugeCore`, `GaugeUI` and `SystemKit` (`ClockFeature` needs no `SystemKit`). This includes `CPUFeature`, `GPUFeature`, `MemoryFeature`, `SensorsFeature`, `NetworkFeature`, `DiskFeature`, `BatteryFeature`, `BluetoothFeature` and `SoundFeature`, which each depend on `GaugeCore`, `GaugeUI` and `SystemKit`. `SensorsFeature` also bundles `SensorLabels.json` (see [SENSOR_LABELS.md](SENSOR_LABELS.md)); `NetworkFeature` links `CoreLocation`, used only for the opt-in Wi-Fi network name. While the feature runs, `LocalNetworkModel` keeps the routing state (`SystemKit.DynamicStoreNetwork`: primary interface and service, addresses, routers, DNS servers, VPN tunnel) current from `NetworkChangeWatcher`, which is notified by the SystemConfiguration dynamic store and an `NWPathMonitor` and never polls; it compares each state with the last (`networkEvents(from:to:)`) and publishes primary-interface, local-address, Wi-Fi-network and online/offline changes on `NetworkEvents`, an in-process stream. `NetworkFeature` is also the only module that makes a network request of its own: with the opt-in `network.showPublicAddress` on, it asks geojs.io for the public address, with one request a round (`GeoJSClient`: `https://get.geojs.io/v1/ip/geo.json`, over `ForcedFamilyHTTPS`: an `NWConnection` with TLS and the IP version forced, 5 s timeout, a GET carrying only `Host`, `Connection` and `Accept`, no cookies or User-Agent). A service sees only the address it is asked from, so `SingleRequestPublicAddress` asks it over IPv4 and reads the IPv6 address from the Mac (`SystemKit.OutgoingAddress`: the source address the kernel picks for a connected UDP socket, which sends nothing). It asks the service over IPv6 too only when that address is a tunnel's or isn't global unicast (2000::/3), or when there is no IPv4, so that only the IPv6 answer has a location. `GeoJSClient`'s doc comment records the service's terms, limit, privacy and what is sent. While the feature runs with the option on, `PublicAddressRefresher` asks every 10 minutes and 2 s after the last of a burst of network change events, dropdown open or not, backing off from 30 s, doubling to 30 min, when the service doesn't answer a round (an IPv6 address read from the Mac isn't an answer, so the country stays too); it uses an injected `RefreshScheduling` clock, cancels everything and forgets the answers when the option or the feature turns off, and raises a public-address-changed event when an address differs from the last one found. `PublicAddressModel` also asks when the dropdown opens: on the first open and after a network change (primary interface or addresses, from the snapshots the feature already reads). Answers and failures are cached per network; a family that failed is retried on an open only after a 10-minute cooldown. The Refresh action asks again at once, at most every 3 s. Answers are untrusted input: the HTTP status and address family are checked, text is capped, and geojs.io's stand-ins for "not known" are dropped. It contacts nothing else. Apart from this and Sparkle's update check after consent, Gauge makes no network requests.
- `KeepAwakeFeature` depends on `GaugeCore`, `GaugeUI` and `SystemKit`. It acts instead of sampling: `KeepAwakeModel` holds at most one `SystemKit.PowerAssertion` (the public `PreventUserIdleSystemSleep`, or `PreventUserIdleDisplaySleep` with "Keep the display on too"; changing the time keeps it, changing the display option releases one before taking the other). While on, it wakes once a minute for the time left and follows `SystemKit.PowerSourceWatcher` (IOKit's power source notification, not polled) and waking from sleep; while off it holds, watches and schedules nothing. Times are counted on the continuous clock, so setting the clock or time zone doesn't move the end and time asleep counts. It ends with its time, at the battery limit on battery power, in `stop()` (its last item or its module turned off) and on `NSApplication.willTerminateNotification`; macOS drops the assertion of a process that dies any other way. It is never saved or restored.
- `SwitcherFeature` depends on `GaugeCore`, `GaugeUI`, `HotkeyKit` (for how a shortcut is written) and `SystemKit` (for `ProcessOwner`). It isn't a menu bar module but a `SettingsTool`; see [App Switcher](#app-switcher).
- `GaugeFeatures` depends on `GaugeUI` and every feature module, and holds `FeatureRegistry`.
- `sensor-probe` (executable) depends on `SystemKit` and `swift-argument-parser`.
- The package's library products are `GaugeCore`, `GaugeUI`, `GaugeFeatures` and `HistoryKit`; the app target links exactly these four. Adding a feature therefore never changes the Xcode project. The `GaugeUI` product also carries the `HotkeyKit` target, so the app imports `HotkeyKit` without a fifth product in the Xcode project.

### Features

`FeatureRegistry.makeAll(migrating:)` first runs `SettingsMigration`, then creates the features in the menu bar order of a new user. Settings lists them in its own order (`SettingsModel.sidebarOrder`).

| Module | Menu bar item ids | On for a new user |
|---|---|---|
| CPU | `cpu`, `cpu.load` | `cpu` |
| GPU | `cpu.gpu` (the id it had as part of CPU) | no item; only when a GPU reports utilisation |
| Memory | `memory`, `memory.pages`, `memory.usedFree` | `memory` |
| Sensors | `temperature`, `fans` (one dropdown) | `temperature` |
| Network | `network`, `network.vpn`, `network.country` | `network`; Country only while the public address lookup knows the country |
| Disk | `disk`, `disk.activity`, `disk.activityDots`, `disk.volume.<volume UUID>` per chosen volume | none; a volume item only while the volume is mounted |
| Battery | `battery` | yes, on a Mac with a battery; unavailable elsewhere |
| Bluetooth | `battery.device.<id>` per device (the ids they had as part of Battery) | none |
| Sound | `sound.volume`, `sound.mic` | none |
| Keep Awake | `keepAwake` | none |
| Clock | `clock`, `clock.city.<key>` per city | the module is off (`isOnByDefault`) |

An unavailable feature (for example Battery on a desktop Mac, or Sensors with no SMC or HID sensors) is never started and shows no status item.

### Dependency rules

1. Feature modules depend on `GaugeCore`, `GaugeUI` and `SystemKit`, and never on each other.
2. `GaugeCore`, `HistoryKit` and `SystemKit` never import SwiftUI or AppKit. One exception: `SystemKit/Processes` imports AppKit for `NSRunningApplication` alone, the only API that says which processes are apps.
3. Only `SystemKit` imports `IOKit` or `CPrivateHID`. Only `HistoryKit` imports `SQLite3`. Only `HotkeyKit` imports `KeyboardShortcuts`.
4. Only `GaugeFeatures` imports feature modules; the app sees features only as `any Feature`.
5. Everything is `internal` unless the next layer up needs it; every `public` symbol has a `///` doc comment.
6. Feature modules never import `HistoryKit`. A feature only describes what to record (see [ADDING_A_FEATURE.md](ADDING_A_FEATURE.md#8-history)); the app owns the recorder.

## GaugeUI parts

Features describe; `GaugeUI` renders, so every feature looks the same. Features never draw their own menu bar label.

**`MenuBar/`** (who renders what: the app's `StatusBarController` hosts `LiveMenuBarLabel` in each status item).

- `MenuBarItem`: the feature's description of one item, plus a `reading` closure. `caption` is the short word above the value in Label & Value; `summary` is a sentence describing the item in Settings; `tint` colours the item's tile in Settings only, never the menu bar; `supportedStyles` lists the styles offered, the first being the default (a stored style not supported falls back to it); `widestValueText` is the widest value text, locale-formatted, from which the label's slot width is fixed; `warningRule` (an optional `WarningRule`) and `formatThreshold` drive the red warning and its Settings slider. `styleOverride`, called while rendering like `reading`, can replace every instance's style in the menu bar (`LiveMenuBarLabel(followsStyleOverride: true)`), so the label re-renders without its status item being rebuilt; Battery uses it for its look per power state.
- `MenuBarReading`: the current value text, fraction, history and warning value; optionally a `MenuBarPair` (two stacked values) or a `MenuBarActivity` (two on/off indicators, drawn as `MeterDots` in place of the value; the value text is then only spoken).
- `MenuBarOptions`: the user's choices for the item (`style`, `showValue`, warning on/off and threshold), read from `SettingsStore`.
- `MenuBarLabel` / `LiveMenuBarLabel`: render an item's reading in one of the `MenuBarStyle` cases (`value`, `labelValue`, `graph`, `ring`, `bar`, `histogram`, `text`, `stack`) using `Sparkline` and the meter views, in the menu bar's foreground colour (system red past a `WarningRule`), in a fixed-width slot sized from `widestValueText`.
- `StyleChoices`: the tiles a style grid lists for an item, from the item's `styleNames`, `sameDrawing` and `presentedUnder`, and which tile a saved style selects.
- `WarningStates` (`@Observable`): which items are past their limit, remembered from one reading to the next, because a warning that is on turns off only once the value is the rule's `margin` back inside. `StatusBarController` owns the one instance and sets it as `\.warningStates` on every menu bar label and on the Combined item's; `GaugeApp` sets it on Settings, so its previews agree. A label only reads it while drawing (`MenuBarLabel(wasWarning:)`) and `LiveMenuBarLabel` records each new reading in `onChange`, after drawing. The memory is per item and limit: moving the limit starts afresh, a missing reading changes nothing, and `reload()` forgets items nothing shows. It keeps track whether or not the red warning is on.

**`Dropdown/`** (who renders what: a feature's `detailView` builds its dropdown from these; the app hosts it in the popover and gives its title bar the module's command and the gear).

- `SectionedDropdown`: header, then the sections the user chose, in their order, that have something in them (`DropdownCustomization.presentSections`), then the apps row. It draws less in Combined (`\.isDropdownSummary`, `\.isSummaryDetail`). `DropdownContainer` underneath is 320 pt wide, pins the header and caps its height to the screen (`\.dropdownVisibleHeight`).
- `DropdownHeader` (the module's name and its two buttons; its `value` isn't drawn there, Combined shows it beside the name of a module without an overview), `OverviewSection` with `RingView`, `Tile`, `ValueRow`, `BarRow`, `SwitchRow`, `LimitRow` (in `Settings/`), `DisclosureRow` (one open at a time, kept by the dropdown), `ProcessSection`, `LoadStateView`, `LoadingIndicator`, `WarningLabel`, `RelatedModuleRow`.
- `CombinedBlock`: one module of the Combined dropdown; see [App layer](#app-layer).
- `HistorySection`: a graph with a range menu, live or recorded. It takes its recorded side from `\.historySource`, which the app sets on a dropdown while history can be shown, and draws its lines from the module's `HistoryChartSpec`, so live and recorded can't differ. The picked range is kept until Gauge quits. A section can say the range it `opensAt` until one is picked, which it does once something of that range is recorded. `showsLegend: false` leaves out the live legend of a recorded graph, `keepsLegendInCombined` keeps the legend in an open block of Combined, and `footer { }` adds lines inside the section, which that block leaves out.
- `HistoryChart`, `MirroredChart` and `LegendRow` draw the graphs.
- `DropdownMenuItem`: a module's own command (the first of `Feature.menuItems`), in the title bar and the right-click menu.
- `GaugeColor`: the one place that maps meanings (user load, download, memory used, ...) to system colours.
- `DropdownCustomization` (`@Observable`, one per feature, returned by `Feature.dropdownCustomization`): the feature's `DropdownSection`s and `DropdownColorWell`s and the saved order, visibility, colours and apps row, read from `SettingsStore`, and `present:`, a closure saying which sections have something in them now. `SectionedDropdown` follows it and sets `\.dropdownPalette` (the user's colour or the well's default). The Dropdown tab of Settings saves through the same object, so an open dropdown and the tab's preview follow at once.

**`Settings/`** (who renders what: the app builds each module's page and its tabs; a feature adds groups with `settingsSections(in:)` and rows with `settingsRows(in:)`, see [ADDING_A_FEATURE.md](ADDING_A_FEATURE.md#6-settings)).

- `SettingsPicker`: a pop-up button row, label leading and button trailing, laid out the same on every macOS.
- `SliderRow`, `PicturePicker`, `PermissionRow`, `ReorderableList`, `ProcessOptionsRows`, `ColorWell`, `AppPicker`: the other shared controls.
- `BareSwitch`: a switch for a row that shows the name itself (sidebar, dropdown sections, Combined's modules, Welcome's cards, `SwitchRow`). VoiceOver gets the name and can press it, which macOS doesn't give a `Toggle` with `labelsHidden()` in a form or list.
- `ReorderableList` is a list in a settings form whose rows are dragged, with VoiceOver actions and Keyboard Navigation in place of the drag, optionally in up to a given number of columns. It draws them with `DraggableRows` (in the root of `GaugeUI`), which Sound's app list uses directly: rows in one column or several, of one height or each its own, and `isPaused` while one is open.
- `NotifyMeRow`: the "Notify Me" switch under an item's warning (part of `LimitRow`). Turning it on asks for macOS's permission through `AlertPermission` (`@Observable`, in Settings' environment, over the app's `AlertPermissionProviding`); while the alert is on and the permission is refused or missing, a second row says so with a button that helps.

The walkthrough for using these is in [ADDING_A_FEATURE.md](ADDING_A_FEATURE.md).

## Process lists

CPU's and Memory's Top Processes, Network's Processes and Battery's Energy Use share one implementation, so they group, look and act the same. A new list needs three calls:

1. **Owners, with the sample.** The reader keeps one `ProcessDirectory` (`SystemKit/Processes`) and calls `owners()` right after reading the processes, only while the dropdown is open and off the main thread. It reads the kernel's process table once (`sysctl` `KERN_PROC_ALL`) and looks up each process's path and owner a single time, remembered by pid and start time until the process exits or runs another executable.
2. **Rows.** `ProcessOwners.rows(for:byApp:limit:adding:rankedBy:)` turns every process's reading (`ProcessSample`) into `ProcessListRow`s: added up per app, then ranked, then cut to the limit. Never cut a list before it. With `byApp` off, each process is a row. `ProcessOwners.none` (the default in snapshots, for tests and previews) gives every process a row with no actions.
3. **View.** `ProcessSection` (`GaugeUI`) draws them as a section of the dropdown, with their columns, icons, the context menu and the same actions for VoiceOver.

**What belongs to an app.** A process whose executable lies in the app's bundle (the outermost one), or one of macOS's own XPC services, such as a WebKit process, that macOS holds the app responsible for. A tool keeps its own row, whichever terminal or editor started it. That includes a tool that lies in some app's bundle, such as Xcode's compilers, when a process outside that app is responsible for it and it wasn't started by the app around it. Some tools are an app bundle's main executable, such as Python or an editor's command-line program; `NSRunningApplication` tells them from apps, as macOS doesn't list them. One that something else started keeps its own row, and several runs of one are a row each, never one app. A helper whose owner has exited, or whose owner's pid now belongs to a later process, keeps its own row.

**Actions.** A row's `ProcessSubject` says what can be done with it: `showTargets`, `filePath` and `quitTargets`. Quitting an app ends its main process (each one, if several copies are open), or, if none runs, what is left of it in its bundle. Quit asks first when that is more than one process, and says how many; Force Quit always asks. `ProcessProtection` leaves out Gauge itself, other users' processes and those the login session runs on (`loginwindow`, `WindowServer`, `launchd`). Finder offers only Force Quit, after which macOS opens it again. `ProcessActions` checks right before acting, and after a question is answered, that each pid still has the start time it had in the list. Everything done to the system goes through the `ProcessControlling` protocol; tests use a fake and never quit anything.

**Energy Use.** Battery's list ranks by average power since the last reading, in watts: the difference of two `Processes.energy()` readings (`ri_energy_nj`; see [PRIVATE_APIS.md](PRIVATE_APIS.md#process-energy-counters-undocumented-meaning)) over the time between them, in the pure `processPower(from:to:elapsed:)`. A process is matched by pid and start time and counts only when it is in both readings, so one that is new, or was given a used pid, appears one reading later instead of as a spike of everything it has used since it started. `EnergyModel` reads only between `open()` and `close()`. Opening takes a reading at once and a second after 1 s, with a spinner in between; after that it reads on the sampler's ticks. The reading before is dropped on closing and on resume, so nothing is averaged over the time the dropdown was closed. `BatteryMonitor.updateEnergySampling()` opens it only while the dropdown is open, on a Mac with a battery, and the section is shown with a row count above 0. A Mac without a battery has no Battery dropdown, only its Bluetooth devices' own, so it has no Energy Use tile and reads nothing.

## Data flow

```
Sampler tick ──▶ Model.sample() ──▶ Reader.read() ──▶ pure calculator ──▶ Model state ──▶ View
 (main actor)    (main actor)       (background)       (snapshot diff)     (@Observable)   (SwiftUI)
```

Using the CPU feature as the example:

1. **Sampler** (`GaugeCore`). One shared timer fires every subscribed handler once on `start()` and then every `interval` (1, 2, 3 or 5 seconds: the `UpdateFrequency` from `SettingsStore`).
2. **Reader** (`CPUReading`, a `Sendable` protocol). Takes one snapshot of cumulative counters. The real `SystemCPUReader` calls `SystemKit`; tests inject a fake. Readers may block and throw.
3. **Pure calculation** (`cpuUsage(from:to:processLimit:)`). Turns two snapshots into load figures. It has no side effects and is unit-tested directly.
4. **Model** (`CPUModel`, `@MainActor @Observable`). Holds the latest value, a `RingBuffer` history and a `SampleStatus`.
5. **Views** (`CPUDetailView` and its sections) render the model and never read the system themselves. The menu bar label is the shared `MenuBarLabel`, fed by the item's `MenuBarReading`.
6. **History recorder** (`HistoryKit`). After every feature has sampled, the `Sampler` runs an after-sample phase. The `HistoryRecorder` calls `historyValues()` on each running feature, stamps the values with one clock reading, and folds them into in-memory buckets. It reads nothing from the system itself. `isRecorded` leaves out a module that runs only for an alert, so history holds readings only for modules shown in the menu bar.
7. **Alerts** (the app's `AlertCenter`), also in the after-sample phase; see [App layer](#app-layer).

```
Sampler tick ──▶ every Feature samples ──▶ after-sample phase ──▶ HistoryRecorder ──▶ HistoryStore ──▶ History.sqlite
 (main actor)        (as above)             historyValues()        (main actor)         (actor)        (every 30 s)
```

Sound doesn't sample: Core Audio reports every change of devices, volumes and the apps using audio, and its models (`SoundModel`, `MicrophoneModel`, `AppAudioModel`) follow those while the module runs, plus once when the dropdown opens. Volume sliders change a volume only as far as the hand moved (`SliderHand`), whatever the device answers, so a slow or coarse device can't jump louder. Read-only (`setReadOnly`), it applies no saved volume, device priority or Mic Mute.

Disk lists and measures other volumes only for what needs them (the Disk sections, volume items, warnings); Combined's summary reads the startup volume and the rates. Its volume sections that follow each other are drawn as one group (`DiskSections`), and ejecting, disconnecting and mounting go through `DiskActions`.

### Errors and status

Readers throw typed errors (`SystemKitError`). Models catch them, keep the last good value, and expose a `SampleStatus`: `.ok`, `.stale` (a read failed or nothing has been read yet) or `.unavailable` (repeated failures, or the first read failed). Views show "—" and dim when data is unavailable, and a small spinner while nothing has arrived yet; `LoadState(status:hasData:)` tells the two apart. Nothing crashes.

## Threading model

- The UI, `Feature` objects, models and the `Sampler` are all `@MainActor`. `Sampler` runs one `Task` loop on the main actor.
- Blocking reads run off the main actor (`readInBackground` in `GaugeCore`), return a `Sendable` snapshot, and the model assigns its state back on the main actor.
- Expensive reads happen only when needed: `CPUModel.includeProcesses` is switched on by `detailDidOpen()` and off by `detailDidClose()`, so process enumeration, and looking up which app each process belongs to, runs only while the popover is open. Network's `NetworkProcessModel` likewise runs `nettop` (about a second per sample, then a 1 s pause) only between `detailDidOpen()` and `detailDidClose()`, and Battery's `EnergyModel` reads the processes' energy counters only then.
- Features show data promptly instead of waiting for the next tick; see [ADDING_A_FEATURE.md](ADDING_A_FEATURE.md#4-reading-the-system).
- `HistoryRecorder` is `@MainActor` and only folds values into memory. `HistoryStore` is an `actor` that owns the SQLite connection, so all database work runs off the main actor, in the background. Gauge flushes to it every 30 s, and on sleep, on quit and before a history query.
- The package builds in Swift 6 language mode with strict concurrency; shared types are `Sendable` or main-actor isolated.

## App layer

`App/Gauge` is the composition root:

- `AppDelegate` creates the `SettingsStore`, the features from `FeatureRegistry.makeAll(migrating:)` (in `GaugeFeatures`), the `Sampler` and the `StatusBarController`, and starts sampling after launch.
- `StatusBarController` creates one `NSStatusItem` per shown instance from `MenuBarLayout.instances(features:settings:)` (an instance is a copy of a feature's `MenuBarItem` with its own style and options; see `MenuBarInstanceID`), plus a blank fixed-width item per spacer. Each instance opens its feature's `detailView(for:)` for that item in a transient `NSPopover` (by default the feature's one `detailView`; Bluetooth gives each device's item that device's dropdown). The graphs' recorded ranges and the history window draw the feature's `historyCharts`. `DropdownEnvironment` puts what a dropdown needs from the app into its environment: its commands, the related modules, the pause, `warningStates`, the history source and the sampling interval. It starts a feature when its module is on and has an instance, a reading in Combined or an alert, or while a `ModuleHold` asks for it (`runFeatures(for:)`), stops it otherwise. A feature that runs only to be looked at, for a preview in Settings or for Welcome, is told `setReadOnly(true)` first. The controller forwards popover show/close to `detailDidOpen()` / `detailDidClose()`. `NSStatusItem` and `NSPopover` are used instead of SwiftUI `MenuBarExtra` because scenes cannot be generated from an array and give no open/close callbacks.
- `MonitoringPause` (owned by `StatusBarController`, toggled from General and from every dropdown's "Pause Monitoring" item) stops the `Sampler`, which also stops history recording. While paused, `\.isMonitoringPaused` dims every menu bar label and puts "Paused" under the name in `DropdownHeader`, and dropdowns open without `detailDidOpen()`, so they show the last values. Resuming stops and starts every running feature (a fresh baseline) and restarts the sampler. A feature turned on while paused waits for resume, unless it `startsWhilePaused`: Keep Awake does, as it acts rather than monitors, and a pause neither ends it nor stops its battery check. The pause is not saved.
- `DropdownHotkeys` (owned by `AppDelegate`, in Settings' environment) gives each module one global hotkey, named `dropdown.<feature id>`, none set by default. Pressing one calls `StatusBarController.toggleDropdown(featureID:)`: it closes the module's dropdown if it is open from any of its instances, else opens it from the module's first shown instance in menu bar order, closing any other dropdown as a click does; a module with no shown instance opens in a related module's dropdown, or in one that has a line of it (`hotkeyTarget(for:)`), and is ignored when there is neither. Paused or not, it opens like a click, so while paused it shows the last values. A module's page, Combined's page (`ModuleShortcutRow`) and General's `ShortcutsSheet`, which lists every shortcut, save one as soon as it is recorded: the recorder (`HotkeyRecorder`) edits `HotkeyEditModel`, which refuses keys that another of Gauge's shortcuts has.
- The Combined item (`MenuBarInstanceID.combinedID`, off by default) is one more status item placed by Menu Bar Order. `CombinedLayout` (GaugeUI) resolves its saved `CombinedEntry` readings (a template id and a style) into `CombinedLabelEntry`s, drawn side by side by `CombinedMenuBarLabel` (6 pt apart, each with its own options and warning; VoiceOver reads "Combined" and each reading's title and value). It is independent of the modules' instances; a module that is off is left out, and the features of its readings and dropdown run even without instances of their own (`CombinedLayout.featureIDsToRun`). `StatusBarController+Combined` rebuilds the label only when the readings or their options change. Its dropdown (`CombinedDropdownView` in a `CombinedStatusItem` popover) stacks a `CombinedBlock` for each chosen module: `Feature.combinedSummary`, by default the feature's `detailView` with `\.isDropdownSummary` set, which draws its overview (or first section) without the header, with the module's name beside it (`hasNameInSummary`). A click on the name opens the block to `combinedDetail`, by default the shown sections marked `isInCombined` that have something in them, drawn in short, and a button that shows the module's full dropdown in place of this one. One block is open at a time, and the name of a module that adds nothing leads to its dropdown at once. `CombinedDropdownLifecycle` sends every module on screen `summaryDidOpen()` / `summaryDidClose()`, and the one whose block is open `detailDidOpen()` / `detailDidClose()`; while paused only a module that `startsWhilePaused` hears of it. Its hotkey is `dropdown.combined` in `DropdownHotkeys`. Settings: `CombinedSettingsModel` and `CombinedSettingsPane`: the item as it looks, `CombinedReadingsSection` (only the chosen readings, dragged into order, each with a popover of styles and look, and Add Reading), the dropdown's modules (a `ReorderableList` in three columns with a switch each) and the shortcut; changing a style keeps the reading's place, look and row.
- `AlertCenter` (`App/Gauge/Alerts/`, owned by `AppDelegate`) sends the notifications of items whose "Notify Me" is on (`Feature.alertItems(in:)`). After each tick it records the reading of every such item of the running modules in `WarningStates`, so it can't disagree with the menu bar, and feeds the answer to the item's `AlertCountdown` (GaugeCore), which is due after 30 seconds past the limit, once, and again only after a return to normal and 30 minutes. The countdown takes time as an `AlertTime`: the 30 seconds run on the clock that stops while the Mac sleeps, the 30 minutes on the one that doesn't, and the difference between the two tells that the Mac slept. When the last alert was sent, by the wall clock, and whether the value has returned since are saved per item (`AlertRecord`), so a value that is still past its limit after a login or an update isn't announced again; what it did while Gauge wasn't running is unknown and counts as no return. The first reading after sleep, after a pause or of a new item is left out, since a rate may be averaged over the gap. A missing reading starts the 30 seconds over but is no return to normal, so a disk or device that comes and goes isn't announced each time. An alert is sent only on a reading that is itself past the limit, not just within the margin. Notifications go through `AlertNotifying`: `SystemAlertNotifier` (`UserNotifications`), or `SilentAlertNotifier` when Gauge hosts its unit tests; one that macOS doesn't take counts as not sent. The permission is asked for only by "Notify Me". Clicking an alert calls `SettingsModel.open(_:)`: the item's dropdown, else its module's first one, else the Combined dropdown if it includes the module, else a dropdown with a line of the module, else the Alerts tab of its page in Settings.
- When no feature item is shown, `StatusBarController` shows one fallback status item (`FallbackStatusItem`, a gauge SF Symbol) whose standard menu offers **Gauge Settings** and **Quit Gauge**, so the user is never locked out. Reopening the app (Finder, Spotlight) also opens Settings (`AppDelegate.applicationShouldHandleReopen`).
- SwiftUI's `openSettings` action exists only in a view's environment. AppKit callers use `StatusBarController.openSettings()`, which bumps an observable `SettingsOpener`; an invisible `SettingsOpenerView`, kept inside a status item button, reacts by calling `openSettings`. `SettingsActivation` makes the window come to the front.
- `SettingsView` and its panes follow the System Settings layout, and macOS draws the window, the sidebar, its selection and the toolbar on every supported version (no `#available` branches). The window is a standard SwiftUI `Settings` scene, 900 pt wide and at least 640 pt high (`windowResizability(.contentSize)`), holding a `NavigationSplitView`: a `List(selection:)` in `.listStyle(.sidebar)`, 214 pt wide, with no sidebar toggle, and the selected page as the detail. The unified toolbar shows the page's `navigationTitle` and, in its centre, the page's tabs (`SettingsTabBar`). It is SwiftUI's own: a page without tabs has an invisible item in it, because macOS takes an empty toolbar away, and an `NSToolbar` put there by hand crashes when SwiftUI replaces it. `SettingsModel.destination` holds the open page and tab. On a module's Dropdown tab the window is as high as the longer of its two columns needs, up to its screen (`SettingsWindowSizer`, with the rule in `SettingsWindowHeight`). It gets its own height back when the tab is left and when it closes. The sizer saves the window's frame itself from the first such page on, so only a height of the user's own is there after a relaunch. The sidebar has General (which holds Menu Bar Order), a "Modules" section with one row per available feature (each with a switch that turns it on or off) and Combined, a "Tools" section with App Switcher, and a "Gauge" section with About. A page is always selected, and `SettingsModel.open(_:)` turns to any page and tab.

  Every page is a `Form` with `.formStyle(.grouped)`. The sidebar rows take their icons, colours and help tags from `SettingsPageAppearance`, so from the feature's `symbolName`, `tint` and `summary`. A module's page (`ModuleSettingsPane`) shows one tab: `MenuBarTab` (`ItemEditor`: the module's instances, the style grid and `ItemOptions` of the selected one), `DropdownTab` (sections, contents and shortcut beside `DropdownPreview`, the module's real detail view as a picture; `PreviewedDetail` holds the module running, read-only unless something else needs it, and sends `detailDidOpen()` while the preview can be seen and monitoring isn't paused), `AlertsTab` (a `LimitRow` for each limit) or Options. General (`GeneralSettingsPane`: monitoring, `MenuBarOrderSection`, history, `ShortcutsSheet`, the Welcome window) and About (`AboutPane` with `UpdatesSettingsSection`) have no tabs. About says how far a check or an update is with `UpdateState`, which `SparkleUpdater` moves on from Sparkle's delegate calls; Sparkle's own windows do the rest. The Welcome window has one card per module and Combined (`WelcomeItem`); while it is open, a `ModuleHold` runs what is chosen, so its strip shows live values. The strip is `MenuBarLayout` with the unsaved `MenuBarChoices` that Continue then saves, so the two can't differ. Welcome opens on the first launch (`hasSeenWelcome` unset), and General can show it again. A card switched off remembers the items it hid (`welcome.hidden.<feature id>`), so switching it on brings them back. On first launch the menu bar stays empty until Continue, whatever a feature reports or Settings changes behind it (`StatusBarController.isWaitingForWelcome`).

## Settings from 1.7.0

`SettingsMigration` (`GaugeCore`) runs once, before any feature reads its settings, and records `settings.version`. It carries over what moved with the new modules: CPU's and Battery's switches to GPU and Bluetooth, the GPU's colour, "Show cores" off to a hidden Cores section, and the Combined dropdown's modules where a reading changed module. It only adds keys, so going back to 1.7.0 keeps working, with one exception: `dropdown.cpu.hidden` can gain `cores`. `SavedSettings` and `Fixtures/settings-1.7.0.json` in `GaugeTestSupport` hold what 1.7.0 saved, for tests.

## Settings keys

`SettingsStore` wraps `UserDefaults`. Per-item keys are `item.<id>.enabled` and `item.<id>.style`, where `<id>` is the `MenuBarItem.id`. Per-item options add `item.<id>.showValue`, `item.<id>.warning.enabled`, `item.<id>.warning.threshold` and `item.<id>.alert.enabled` ("Notify Me", off by default; it uses the warning's threshold and, like it, `MenuBarItem.warningSettingsID`, so Bluetooth devices share `item.battery.devices.*`). `item.<id>.alert.lastSent` (a date) and `item.<id>.alert.hasReturned` aren't settings but the record of the item's last alert, absent once it no longer holds up the next one. Stored raw values never change (`MenuBarStyle.value` keeps `"value"`), unknown styles fall back to the item's default and missing keys to the item's defaults. Global keys: `sampling.intervalSeconds` (the `UpdateFrequency` in seconds; an older or unknown value reads as the nearest speed) and `display.temperatureUnit` (the Temperature unit picker in General).

Instances: the first instance of an item keeps the item's id, so its `item.<id>.*` keys apply unchanged; further instances are `<id>#2`, `<id>#3`…, each with its own `item.<instance>.style`, `.showValue`, `.color` (`#RRGGBBAA`), `.graphWidth`, `.textSize` and `.textWeight`. Warning and alert keys stay per item. `item.<id>.instances` lists an item's instances (absent means just `<id>` while `item.<id>.enabled` is on). `module.<feature id>.enabled` turns a whole module off (on by default, except for a module with `isOnByDefault` false). `menuBar.spacers` lists spacer ids (`spacer`, `spacer#2`…), each with `item.<spacer>.spacerWidth`. `menuBar.order` orders instance and spacer ids.

The Dropdown tab (per feature, `SettingsStore+Dropdown`): `dropdown.<feature id>.sections` (section ids in order), `dropdown.<feature id>.hidden` (section ids hidden), `dropdown.<feature id>.color.<well id>` (`#RRGGBBAA`; absent for the `GaugeColor` default) and `dropdown.<feature id>.apps` (bundle identifiers in order; absent for the feature's default apps). `hidden` counts only for sections named in the saved order. `DropdownLayout.merge` drops saved ids the feature no longer has and puts a section missing from the saved order right after the section before it by default, with its default visibility. A section with a `visibilityKey` keeps its shown flag under that older key instead (Disk's `disk.showNetwork`, `disk.showRemovable` and `disk.showNotMounted`), so an older version's choice is kept.

Feature keys (they never change once shipped):

- CPU: `cpu.groupCores` (default off: a line for each kind of core), `cpu.topProcessCount` (rows, counted after grouping) and `cpu.groupsProcesses` (default on: one row per app, its helpers added in). 1.7.0's `cpu.showCores` is only read by the migration.
- Memory: `memory.topProcessCount` (rows, counted after grouping), `memory.inactiveIsFree`, `memory.groupsProcesses` (default on, as for CPU). 1.7.0's `memory.processMemory` is retired: processes show their footprint.
- Sensors: `sensors.hiddenGroups` (an array of hidden category raw values). `sensors.showFans` is retired and must not be reused.
- Network: `network.showWiFiName` (default off; switching it on is the only thing that asks for Location permission) `network.showInactiveAdapters` (default on) and `network.showPublicAddress` (default off; when on, the public-address lookup goes to geojs.io every 10 minutes, after network changes and when the dropdown opens; these are the only requests the feature makes), `network.rateAllInterfaces` (default on: the rates add up every Wi-Fi and Ethernet adapter, as before), `network.rateInterface` (the adapter counted when that is off; empty for Automatic, the primary interface), `network.rateUnit` (`automatic`, `kilobytes`, `megabytes`, `bitsAutomatic` or `megabits`; an unknown value reads as `automatic`), `network.rateDecimals` (0, 1 or 2; absent or -1 for Automatic), `network.showBSDNames` (default off), `network.graphLayout` (`centred`, the default, or `overlaid`) and `network.groupsProcesses` (default on, as for CPU).
- Disk: `disk.menuBarValue` (`used`, the default, a percentage, or `free`, the space left; for the Disk item and the volume items, whose meter, graph and warning follow the used fraction either way), `disk.countsPurgeableAsFree` (default on: free space includes purgeable space, as before), `disk.showRemovable` (default on), `disk.showNetwork` (default on), `disk.showNotMounted` (default off; these three are the dropdown sections' shown flags, read through `DiskDropdown`), `disk.activityMode` (`total`, the default, or `perDisk`) and `disk.knownVolumes` (volume names by volume UUID, JSON).
- Battery: `battery.menuBarValue` (`charge`, the default, or `timeRemaining`, which shows the charge while there is no estimate; the meter, graph and warning follow the charge either way), `battery.lookPerPowerState` (default off) with `battery.style.charging`, `battery.style.onBattery` and `battery.style.charged` (a `MenuBarStyle` raw value each; unset or unknown keeps each instance's own style), `battery.airPodsAsOneItem` (default off: an AirPods item shows the lower earbud; on, the earbuds over the case as a `MenuBarPair` while the case level is known), `battery.topProcessCount` (the Energy Use tile's rows, counted after grouping: 0, 3, 5, the default, or 10; 0 hides the tile) and `battery.groupsProcesses` (default on, as for CPU), besides the per-item `item.battery.*` keys and `devices.known`.
- Clock: `clock.cities` (time zone identifiers, in order), `clock.cityItemKeys`, `clock.format`, `clock.showsSeconds`, `clock.firstWeekday`, `clock.overviewStyle` and `clock.cityStyle` (see `ClockPreferences`).
- Sound: `sound.lowerOnHeadphonesDisconnect`, `sound.disconnectVolume`, `sound.cycleOutputs` and `sound.finerVolumeSteps`; per app `sound.apps.settings`, `sound.apps.pinned`, `sound.apps.order`, `sound.apps.hidden`, `sound.apps.hideInactive` and `sound.apps.callAppsAllowed`; `sound.mic.preferred`; Mic Mute's `sound.micMute.on`, `.saved`, `.owed` and `.callAppsUnmute`; and `sound.priority.output.enabled` / `.list` with the same for `input`.
- Welcome: `hasSeenWelcome` and `welcome.hidden.<feature id>` (the items a card hid).
- Keep Awake: `keepAwake.keepsDisplayOn` (default off) and `keepAwake.batteryLimit` (`10`, `20`, the default, or `30` percent, or `0` for Never; an unknown value reads as `20`). Whether it is on, and for how long, is not saved.
- History: `history.enabled` (default on). Turning it off deletes the history files.
- Combined: `combined.enabled` (default off), `combined.entries` (`<template id>:<style>` ids, left to right), `combined.dropdown` (module ids, top to bottom; absent for the modules of the readings, in order) and per reading `combined.entry.<entry id>.showValue`, `.color`, `.graphWidth`, `.textSize`, `.textWeight`.
- Hotkeys: `KeyboardShortcuts_dropdown.<feature id>` and `KeyboardShortcuts_dropdown.combined` (written by the `KeyboardShortcuts` package: JSON with the Carbon key code and modifiers; absent for none). A module's own shortcuts (`Feature.shortcuts`) are saved the same way under their id, such as `KeyboardShortcuts_keepAwake.toggle`.
- App Switcher: `switcher.enabled` (default off), `switcher.layout` (`previews`, `icons`, `simple`), `switcher.shortcut.apps`, `.windows` and `.allWindows` (JSON as data, `{"keyCode":48,"modifiers":1}`; modifiers are a sum of ⌘ 1, ⌥ 2, ⌃ 4 and ⇧ 8), `switcher.shortcut.allWindows.enabled` (default off), `switcher.replacesSystemSwitcher` (default on), `switcher.appearanceDelay` (0 to 500 ms, default 100), `switcher.maximumColumns` (0 for automatic, or 2 to 10), `switcher.previewSize` (`small`, `normal`, `large`, `extraLarge`), `switcher.placement` (`pointer`, `menuBar`, `activeWindow`), `switcher.minimizedPlacement` (`normal`, `end`, `hidden`), `switcher.windowlessApps` (`none`, `finder`, `all`), `switcher.appRules` (bundle id to `showWithoutWindows`, `windowsOnly` or `never`), `switcher.previewPausedApps` (bundle ids), and the flags `switcher.oneEntryPerApp`, `.ignoresHover`, `.minimalPreviews`, `.currentDisplayOnly`, `.currentDesktopOnly` (all default off), `.showsHints`, `.showsFullscreen` and `.hiddenAppsLikeMinimized` (default on). A value of the wrong type or an unknown word counts as absent; a number out of range reads as the nearest allowed one. `switcher.suppressedSystemShortcuts` isn't a setting but the crash record: the macOS shortcuts Gauge has turned off, absent when none is.
- Updates: Gauge stores no `updates.*` keys. The automatic-check choice and the last check date are Sparkle's own defaults (`SUEnableAutomaticChecks`, `SULastCheckTime`) in Gauge's domain, written only through Sparkle; Info.plist sets neither, so Sparkle asks on the second launch.

## History

Design: [history design spec](specs/2026-12-07-history-design.md). `HistoryKit` keeps up to 30 days of readings in one SQLite file.

- **File.** `~/Library/Application Support/<bundle id>/History.sqlite`, plus SQLite's `-wal` and `-shm` files. SQLite is the system `libsqlite3`, wrapped in one file so no other code sees it.
- **Tiers.** Four levels of detail. Each bucket stores min, average and max, so a short spike survives into the coarser tiers.

  | Tier | Resolution | Kept for |
  |---|---|---|
  | 0 | 2 s | 1 hour |
  | 1 | 1 min | 24 hours |
  | 2 | 5 min | 7 days |
  | 3 | 30 min | 30 days |

  Each tier is rolled up from the next finer tier, never from raw samples. Old rows are trimmed after the rollup.
- **Series keys.** `<item>.<name>`, for example `network.upload`. Like settings keys, they never change once shipped.
- **Flush cadence.** Values collect in memory and are written every 30 s, and on sleep, on quit, before a history query and when history is turned off. A crash loses at most the last unflushed 30 s.
- **Gaps.** Nothing is stored when nothing was recorded. The reader splits the data into segments where buckets are further apart than `max(3 × resolution, 15 s)`, and charts do not draw across a gap. On wake from sleep the recorder skips one tick, so rates are not averaged over the sleep.
- **Clock handling.** Times are UTC Unix seconds from an injected clock. A wall clock that jumps back by more than 60 s is treated as the truth: rows in the future are deleted. A jump forward is just a gap.
- **Corrupt or unreadable file.** The file is checked at open. If it is corrupt, Gauge deletes it and starts a new one, and logs the error. A file from a newer Gauge is renamed to `History.unsupported.sqlite` and a fresh one is started. If the store cannot be opened at all, recording turns itself off, the dropdown graphs don't open history and Clear History is unavailable; Gauge keeps running.
- **Keep history off.** The files (`History.sqlite`, `-wal`, `-shm`) are deleted, including leftovers that were never opened. No file is created while history is off. The one-run launch argument `-history.enabled NO` never deletes anything.
- **Clear History.** Replaces the file with a fresh, empty one.
- **Tests.** App tests never touch the real Application Support folder.
- **Network.** History adds no network access.

## App Switcher

`AppSwitcher` (`SwitcherFeature`) is the public face of Gauge's own ⌘Tab: `isEnabled`, `apply()` and `tabs`, the tabs of its Settings page (one so far). Creating it starts nothing. The first `apply()` puts back macOS shortcuts that a crash left off, and from then on every change to `SwitcherSettings` is applied at once. `SwitcherEngine` joins the parts:

```
keyboard ─▶ EventWatcher ─▶ KeyRouter ─▶ SignalRelay ─▶ SwitcherController ─▶ SwitcherSession ─▶ PanelModel ─▶ panel
          (own thread)    (withhold or    (main queue,     (main actor)         (pure value)       (PanelPlan)
                            pass on)       in order)            │
              WindowRoster ─▶ WindowSurvey ─▶ ListBuilder ──────┤
              (follows apps)  (one moment)    (pure)            └─▶ WindowActivator, WindowCloser, WindowPictures
```

- **Who has the keys.** `SwitcherGate` decides whether Gauge or macOS answers ⌘Tab, so that it is always exactly one of them. `ConditionsPoller` looks four times a second whether Accessibility is allowed and Secure Input is on, and every 2 s, or when another app comes forward, whether a game covers a display. `SystemShortcutKeeper` turns macOS's shortcuts off and on and keeps the crash record; `TerminationGuard` hands them back on `SIGTERM`.
- **When macOS stops the watching.** The permission can go on reading as granted while the event tap is dead, so it isn't trusted alone. Four times a second `EventWatcher.revive()` starts a stopped tap again; if it stays off, the gate hands ⌘Tab back to macOS, says so in Settings, and tries again after 1 s, then 2 s, and so on up to every 30 s. macOS's shortcuts are turned off only once the tap is known to work.
- **When others change macOS's shortcuts.** Another switcher that quits, or a second copy of Gauge, can turn them on again without a word. The gate looks at them whenever an app comes forward or the list of running apps changes. One that keeps coming back is turned off again three times and then left on.
- **Keys.** macOS holds every key back until the event tap has answered. `EventWatcher` therefore runs on a thread of its own that never waits for the main one, and `KeyRouter` only decides whether a key is the switcher's. What it means is worked out on the main actor by `SessionKeys`. The scroll tap is on only while the switcher is open.
- **Windows.** While the switcher is closed, `WindowRoster` only listens to Accessibility notifications, with one queue per app, so an app that hangs holds nobody up. Opening reads the window server's list once and combines it with what apps have said: `WindowJudge` decides what a window is, and `ListBuilder` applies order, rules and limit. Both are pure and tested with made-up desktops. A window that was just chosen counts as the focused one until its app answers, so a quick switch back works in a slow app too.
- **Panel.** `PanelPlan` computes every frame. The SwiftUI views draw by it and the pointer is read by it, so what lights up is what a click chooses. `SwitcherPanel` never becomes key.
- **Pictures** are taken one at a time on their own queue and their own window server connection, only while the panel shows.

The private calls it needs are in [PRIVATE_APIS.md](PRIVATE_APIS.md).

## Testing

- `scripts/test-package.sh` runs the package tests and fails when a test target ended early: a test that presses an AppKit control can stop the run loop, and `swift test` then succeeds with tests never run. Such a suite has the `.survivesRunLoopStops` trait and presses inside `inOwnRunLoop`.
- `GaugeTestSupport` (in `Tests/`) has `TestDefaults` (settings in memory, so no test goes through macOS's preferences service), `HostedView` (a view in a window that never shows, read and pressed through accessibility), `ViewRenderer` (pictures, written when `GAUGE_RENDER_DIR` is set) and the settings of 1.7.0.
- App tests (`App/GaugeTests`) are hosted in the app, which then shows no Welcome, sends no notification and leaves the App Switcher off.

## Privileged helper seam

`GaugeCore.PrivilegedOperations` is a protocol with a `NoPrivilegedOperations` implementation that offers nothing. A future root helper would implement it without touching feature modules. None ships today.

One known use case: Gauge runs unprivileged, and `proc_pid_rusage` fails for processes of other users and the system, so the CPU popover's Top Processes lists only the user's own processes (its footer says so). A full process list needs the helper.

## Native look

All UI uses standard SwiftUI and AppKit controls, SF Symbols, system fonts and semantic colors. No custom theming.

Where the [native UI spec](specs/2026-12-07-native-ui-design.md) and the code differ, the code follows later user rulings: the Settings sidebar ends with a "Gauge" section holding an About row, and the Ring style is 15 pt across, not 16 pt.
