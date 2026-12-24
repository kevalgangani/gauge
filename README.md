<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/social/readme-banner-dark.png">
  <img alt="Gauge — Your Mac, at a glance." src="brand/social/readme-banner-light.png">
</picture>
</p>

<p align="center">
  <a href="https://github.com/kevalgangani/gauge/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/kevalgangani/gauge?label=release&color=4c6ef5"></a>
  <a href="https://github.com/kevalgangani/gauge/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/kevalgangani/gauge/total?color=4c6ef5"></a>
  <a href="https://github.com/kevalgangani/gauge/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/kevalgangani/gauge/actions/workflows/ci.yml/badge.svg?branch=main"></a>
  <a href="https://github.com/kevalgangani/gauge/actions/workflows/codeql.yml"><img alt="CodeQL" src="https://github.com/kevalgangani/gauge/actions/workflows/codeql.yml/badge.svg"></a>
  <br>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-111?logo=apple&logoColor=white">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple%20Silicon-only-111">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/kevalgangani/gauge?color=2f9e44"></a>
</p>

<p align="center">
  A free, open-source menu bar monitor for Apple Silicon Macs.<br>
  CPU, memory, temperatures, network, disks, battery and sound, in native macOS controls, with no telemetry.
</p>

<p align="center">
  <a href="https://github.com/kevalgangani/gauge/releases/latest"><b>Download the latest release</b></a>
  &nbsp;·&nbsp;
  <a href="https://kevalgangani.github.io/gauge/">Website</a>
  &nbsp;·&nbsp;
  <a href="CHANGELOG.md">What's new</a>
</p>

<br>

<table>
  <tr>
    <td align="center" valign="top" width="33%"><img src="docs/images/dropdown-cpu.png" alt="The CPU dropdown: load history, GPU, load average and per-core bars" width="260"><br><sub><b>CPU</b> · load, GPU, cores, uptime</sub></td>
    <td align="center" valign="top" width="33%"><img src="docs/images/dropdown-memory.png" alt="The Memory dropdown: a graph of App, Wired and Compressed memory, the breakdown, swap and top processes" width="260"><br><sub><b>Memory</b> · graph, breakdown, swap</sub></td>
    <td align="center" valign="top" width="33%"><img src="docs/images/dropdown-temperature.png" alt="The Temperature dropdown: hottest sensor history and grouped temperatures" width="260"><br><sub><b>Temperature</b> · hottest sensor, groups, fans</sub></td>
  </tr>
</table>

## Highlights

<table>
  <tr>
    <td valign="top" width="50%"><b>One item per reading</b><br>Turn each module on or off, give it several menu bar items, and pick a style for each: symbol and value, label and value, graph, histogram, ring or bar. Items can turn red past a threshold you set, and notify you when they stay past it.</td>
    <td valign="top" width="50%"><b>Dropdowns that explain</b><br>Each item opens a dropdown with live graphs and detail tiles. Rest the pointer on a graph for up to 30 days of history.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Sound control</b><br>Switch outputs, set each app's volume from 0% to 200% or send it to another output, set device priority lists, and mute every microphone at once with Mic Mute.</td>
    <td valign="top" width="50%"><b>App Switcher</b><br>An optional ⌘Tab replacement with window previews, large icons or a simple list. Type to filter, or press W to close a window and Q to quit its app.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Feels like macOS</b><br>Standard SwiftUI and AppKit controls, SF Symbols and system colors. Light and Dark mode, accent color, Reduce Transparency, Increase Contrast and VoiceOver all come from the system.</td>
    <td valign="top" width="50%"><b>Private by default</b><br>No analytics and no crash reporting. History stays on your Mac. The only network requests are update checks and an optional public IP lookup, and both ask first.</td>
  </tr>
</table>

## Modules

<details open>
<summary><b>CPU</b>: load, GPU, load average and top processes</summary>

Total load with a user and system history, per-core bars grouped as Performance and Efficiency, GPU use, the 1, 5 and 15 minute load averages, uptime, and the busiest apps. Right-click one to show, quit or force quit it, here and in Memory and Network.
</details>

<details>
<summary><b>Memory</b>: graph, breakdown, swap and pages</summary>

A graph of memory used, split into App, Wired and Compressed, with what's free and macOS's own pressure level under it, the sizes of each part, swap used, page-ins and page-outs per second, and the apps using the most memory.
</details>

<details>
<summary><b>Sensors</b>: temperatures and fans</summary>

The hottest CPU, GPU or SoC temperature and the fastest fan, with temperatures grouped by part. Sensor names come from a table that contributors extend for each Mac model ([docs/SENSOR_LABELS.md](docs/SENSOR_LABELS.md)).
</details>

<details>
<summary><b>Network</b>: rates, addresses, VPN and the busiest apps</summary>

Download and upload rates in bytes or bits, with history, each Wi-Fi and Ethernet adapter, local addresses, routers and DNS, VPN status, and the apps moving the most data. An optional public IPv4 and IPv6 lookup adds a location, a provider and a country flag. Only the optional Wi-Fi network name needs Location permission.
</details>

<details>
<summary><b>Disk</b>: space and activity for every volume</summary>

How full each disk is, with read and write rates, and network, removable and unmounted volumes in their own sections. Eject, disconnect or mount a volume from the dropdown. Any volume can have its own menu bar item, showing the space used or left. Off by default.
</details>

<details>
<summary><b>Battery</b>: your Mac, its energy use and your Bluetooth devices</summary>

Charge, time remaining, health, cycle count and power details, including what the whole Mac draws, and the apps using the most processor energy. AirPods, Magic Mouse, Magic Keyboard and Magic Trackpad batteries can each have their own menu bar item.
</details>

<details>
<summary><b>Sound</b>: outputs, app volume and Mic Mute</summary>

Output and input switching, per-app volume and output, priority lists for speakers and microphones, finer volume key steps, monitor speaker volume, lowering the volume when headphones disconnect, and Mic Mute with an on-screen indicator. Off until you turn it on.
</details>

<details>
<summary><b>Keep Awake</b>: stop your Mac from sleeping</summary>

Keeps the Mac awake for 30 minutes, 1, 2 or 5 hours, or until you turn it off, with the time left in the menu bar. It can keep the display on too, has an optional shortcut, and stops when the battery gets low. Closing the lid still puts the Mac to sleep. Off until you turn it on.
</details>

<details>
<summary><b>Combined</b>: several readings in one item</summary>

Several readings side by side in a single menu bar item, to save room next to the notch. Add the readings you want, pick a style for each and drag them into order.
</details>

## Settings

Settings looks and works like System Settings, with one page per module.

<table>
  <tr>
    <td align="center" valign="top" width="33%"><img src="docs/images/settings-general.png" alt="General settings: launch at login, menu bar order and update frequency"><br><sub><b>General</b> · order, refresh rate, units</sub></td>
    <td align="center" valign="top" width="33%"><img src="docs/images/settings-cpu.png" alt="CPU settings: shown menu bar items and every available style"><br><sub><b>Menu bar items</b> · drag in a style</sub></td>
    <td align="center" valign="top" width="33%"><img src="docs/images/settings-app-switcher.png" alt="App Switcher settings: layout, appearance delay, columns and preview size"><br><sub><b>App Switcher</b> · layouts and options</sub></td>
  </tr>
</table>

## Install

1. Download the latest `Gauge-X.Y.Z.dmg` from [Releases](https://github.com/kevalgangani/gauge/releases/latest).
2. Open it and drag **Gauge** into **Applications**.
3. Open Gauge. Choose your menu bar items in the Welcome window, and they appear in the menu bar.

Gauge keeps itself up to date with [Sparkle](https://sparkle-project.org). It asks on its second launch whether to check automatically.

| | Minimum |
|---|---|
| Mac | Apple Silicon (Intel isn't supported) |
| macOS | 14 Sonoma or later |
| To build | Xcode 26 or later (CI uses Xcode 27) |

## Build from source

```bash
git clone https://github.com/kevalgangani/gauge.git
cd gauge
scripts/bootstrap.sh   # optional: installs the lint tools through Homebrew
open App/Gauge.xcodeproj
```

Choose the **Gauge** scheme and press **Run** (⌘R). Xcode is the only tool you need to build and run.

```bash
scripts/test-package.sh                       # unit tests
scripts/lint.sh                               # swift-format and SwiftLint
```

Every pull request runs the tests, an app build and lint on GitHub Actions. CodeQL scans the code too.

## Privacy

Gauge has **no telemetry**: no analytics and no crash reporting. Readings stay on your Mac, and logs go only to the macOS unified log on this Mac.

Notifications are off until you turn on Notify Me for an item. macOS then asks for your permission, and Gauge creates them on your Mac.

<details>
<summary><b>History stored on this Mac</b></summary>

Gauge keeps up to 30 days of readings for the items shown in the menu bar, in `~/Library/Application Support/<bundle id>/History.sqlite`. It is never uploaded or sent anywhere, and history makes no network requests. Settings → General → "Keep history" turns it off, which deletes the file (and its `-wal` and `-shm` files). "Clear History" replaces the file with an empty one at any time. With history off, Gauge creates no file.
</details>

<details>
<summary><b>The only network requests, both with your consent</b></summary>

- **Update checks** by Sparkle: Gauge asks on its second launch whether to check automatically, and you can change it in Settings → About. A check downloads `appcast.xml` from GitHub and sends no system profile.
- **Public address lookup**, off by default: with Settings → Network → "Show public IP address" on, Gauge asks [geojs.io](https://www.geojs.io) (`get.geojs.io`) for your public address, with one request. GeoJS is free and open source, and keeps no access logs.

  The IPv6 address is read from this Mac, which already knows it. Only when that isn't the public one, as on some VPNs, or when the network has no IPv4, does Gauge ask geojs.io over IPv6.

  It asks when the lookup is turned on, every 10 minutes after that, and shortly after your network changes, whether or not the dropdown is open, so the country flag stays current. After failures it asks less often, and it doesn't ask at all while Gauge is paused. It contacts nothing else. The service sees your public address, as any website does. The requests send no User-Agent, cookie or other identifier.
</details>

## Contributing

Contributions are welcome, from sensor labels for your Mac model to whole new features.

- Start with [CONTRIBUTING.md](CONTRIBUTING.md), then read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/ADDING_A_FEATURE.md](docs/ADDING_A_FEATURE.md).
- Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).
- Report security issues as [SECURITY.md](SECURITY.md) describes. [ACCESSIBILITY.md](ACCESSIBILITY.md) covers VoiceOver, keyboard and display support.

## License

Gauge is released under the [MIT License](LICENSE). It uses these open-source packages; Settings → About lists those in the app with the full text of their licences:

- [Sparkle](https://github.com/sparkle-project/Sparkle) for update checks ([MIT-style licence](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE)).
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) by Sindre Sorhus for the dropdown hotkeys and their shortcut recorder ([MIT](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/license)).
- [Lucide](https://lucide.dev) for the line icons of the menu bar items, the Settings sidebar and the Welcome window ([ISC](https://github.com/lucide-icons/lucide/blob/main/LICENSE), and MIT for those from Feather). Their outlines are in `GaugeIcon+Outlines.swift`, with the licence notice.
- [swift-collections](https://github.com/apple/swift-collections) and, for the `sensor-probe` tool only, [swift-argument-parser](https://github.com/apple/swift-argument-parser) by Apple (Apache 2.0).
