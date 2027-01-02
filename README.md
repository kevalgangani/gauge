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
  CPU, memory, temperatures, network, disks, battery, sound and clocks, in native macOS controls, with no telemetry.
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
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/dropdown-cpu-dark.png"><img src="docs/images/dropdown-cpu.png" alt="The CPU dropdown: a ring for the two kinds of cores, a graph of the last ten minutes, the cores, load average and top processes" width="260"></picture><br><sub><b>CPU</b> · cores, history, top processes</sub></td>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/dropdown-memory-dark.png"><img src="docs/images/dropdown-memory.png" alt="The Memory dropdown: a ring of app, wired and compressed memory, their graph, the breakdown and top processes" width="260"></picture><br><sub><b>Memory</b> · breakdown, pressure, swap</sub></td>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/dropdown-sensors-dark.png"><img src="docs/images/dropdown-sensors.png" alt="The Sensors dropdown: the hottest sensor, temperature and fan graphs, fans and temperatures by part" width="260"></picture><br><sub><b>Sensors</b> · temperatures and fans</sub></td>
  </tr>
  <tr>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/dropdown-combined-dark.png"><img src="docs/images/dropdown-combined.png" alt="The Combined dropdown: a block for each module, with CPU opened to its graph and processes" width="260"></picture><br><sub><b>Combined</b> · several modules in one</sub></td>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/dropdown-sound-dark.png"><img src="docs/images/dropdown-sound.png" alt="The Sound dropdown: output volume and devices, the volume of each app, the microphone and Mic Mute" width="260"></picture><br><sub><b>Sound</b> · outputs, app volume, Mic Mute</sub></td>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/dropdown-clock-dark.png"><img src="docs/images/dropdown-clock.png" alt="The Clock dropdown: a clock face, a month calendar and the time in New York, London and Tokyo" width="260"></picture><br><sub><b>Clock</b> · calendar and world clocks</sub></td>
  </tr>
</table>

## Highlights

<table>
  <tr>
    <td valign="top" width="50%"><b>A menu bar you put together</b><br>Turn each module on or off, give it several menu bar items, and pick a style for each: symbol and value, label and value, graph, histogram, ring or bar. Items can turn red past a limit you set, and notify you when they stay past it.</td>
    <td valign="top" width="50%"><b>Dropdowns you arrange</b><br>A click on an item opens its dropdown: a ring with the main reading, live graphs, and rows that open for more. Choose the sections, their order and their colours. A menu on each graph goes back up to 30 days.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Sound control</b><br>Switch outputs, set each app's volume from 0% to 200% or send it to another output, set device priority lists, and mute every microphone at once with Mic Mute.</td>
    <td valign="top" width="50%"><b>App Switcher</b><br>An optional ⌘Tab replacement with window previews, large icons or a simple list. Type to filter, or press W to close a window and Q to quit its app.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Copy Text</b><br>Press a shortcut or click its menu bar icon, choose an area of the screen, and its text is on the clipboard. It reads many languages, and QR codes, all on your Mac. The same menu takes screenshots.</td>
    <td valign="top" width="50%"><b>Clipboard</b><br>Keeps what you copy: text, links, images, files and colours. Press a shortcut to search it and paste an item again, sort items into collections, or line up several in a queue. Off until you turn it on.</td>
  </tr>
  <tr>
    <td valign="top" width="50%"><b>Feels like macOS</b><br>Standard SwiftUI and AppKit controls, system fonts and system colours. Light and Dark mode, accent colour, Reduce Motion, Increase Contrast and VoiceOver all come from the system.</td>
    <td valign="top" width="50%"><b>Private by default</b><br>No analytics and no crash reporting. History stays on your Mac. The only network requests are update checks, an optional public IP lookup and optional link previews, each only with your consent.</td>
  </tr>
</table>

<p align="center">
<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/clipboard-panel-dark.png"><img src="docs/images/clipboard-panel.png" alt="Clipboard's history: cards of links, a text, an image and code in a row, a search field and collections above them, and the keys below" width="100%"></picture><br><sub><b>Clipboard</b> · what you copied, as cards along the bottom of the screen</sub>
</p>

## Modules

| | What it does |
|---|---|
| **CPU** | Load, each core, load average and uptime, and the apps that use the most processor time. |
| **GPU** | Graphics load, and that of the renderer and the tiler. |
| **Memory** | Memory used by apps, wired and compressed, pressure, swap and paging, and the apps that use the most. |
| **Disk** | Space on each disk, reading and writing, and buttons to eject, disconnect or mount one. |
| **Sensors** | The hottest sensor, temperatures by part and fan speeds. The names come from a table that contributors extend for each Mac model ([docs/SENSOR_LABELS.md](docs/SENSOR_LABELS.md)). |
| **Network** | Download and upload speeds, adapters, addresses, Wi-Fi and VPN, and the apps that move the most data. Your public address and its country are optional. |
| **Battery** | Charge, time left, health and power, and the apps that use the most energy. |
| **Bluetooth** | The batteries of AirPods, Magic Mouse, Magic Keyboard and Magic Trackpad. |
| **Clock** | The time, a month calendar, and the time in the cities you choose. |
| **Sound** | Outputs and microphones, the volume and output of each app (macOS 14.2 or later), priority lists and Mic Mute. |
| **Keep Awake** | Keeps your Mac from sleeping for 30 minutes to 5 hours, or until you turn it off. It stops when the battery gets low, and closing the lid still puts the Mac to sleep. |
| **Combined** | Several readings side by side in one menu bar item, to save room next to the notch, and their modules in one dropdown. |

The Welcome window starts with CPU, Memory and Sensors switched on. The rest is your choice, there or later in Settings.

The volume, mute and output you set for an app hold only while Gauge runs. After you quit it, and for the few seconds it takes to restart for an update, the app plays as it does without Gauge.

Clipboard's history is on this Mac only and isn't synced. Of files it keeps where they are, not what is in them, so a file that was deleted can't be pasted again. Files on a slow network drive are waited for, and given up when the drive says nothing for 2 seconds. Link previews are off at first, and a card then shows the link's address. With them on, some sites still give none.

In CPU, Memory, Network and Battery, click an app in the list to see its processes, show it, find it in Finder or quit it. Right-click a menu bar item to change its style, pause monitoring or hide it.

## Settings

Each module has a page with its menu bar items, its dropdown with a live preview, its limits and alerts, and its options.

<table>
  <tr>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-general-dark.png"><img src="docs/images/settings-general.png" alt="General settings: launch at login, update frequency, temperature unit and menu bar order" width="260"></picture><br><sub><b>General</b> · frequency, units, order</sub></td>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-menu-bar-dark.png"><img src="docs/images/settings-menu-bar.png" alt="CPU's settings: the menu bar as it looks, its items, and the styles to choose from" width="260"></picture><br><sub><b>Menu Bar</b> · items and styles</sub></td>
    <td align="center" valign="top" width="33%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/settings-dropdown-dark.png"><img src="docs/images/settings-dropdown.png" alt="The Dropdown tab of CPU's settings: sections, contents and colours beside a live preview" width="260"></picture><br><sub><b>Dropdown</b> · sections and colours</sub></td>
  </tr>
</table>

## Languages

Gauge speaks English, Deutsch, Español, Français, Português (Brasil), हिन्दी, 日本語 and 简体中文. It follows your Mac's language. To choose another one for Gauge alone, open System Settings → General → Language & Region → Applications.

If a word is wrong or sounds odd, click Report beside "Wrong word or translation" in Settings → About, or open [the same form here](https://github.com/kevalgangani/gauge/issues/new?template=translation.yml). It needs a GitHub account. [CONTRIBUTING.md](CONTRIBUTING.md#texts-and-translations) says how to mend it yourself or add a language.

In Hindi, the shortcut fields and the update window stay in English. They come from other projects, which have no Hindi yet.

## Install

1. Download the latest `Gauge-X.Y.Z.dmg` from [Releases](https://github.com/kevalgangani/gauge/releases/latest).
2. Open it and drag **Gauge** into **Applications**.
3. Open Gauge. Choose your menu bar items in the Welcome window, and they appear in the menu bar.

Gauge finds updates with [Sparkle](https://sparkle-project.org) and installs one when you say so. On its second launch it asks whether to check automatically. You can change that, or check at any time, in Settings → About. An update keeps your settings and history.

| | Minimum |
|---|---|
| Mac | Apple Silicon (Intel isn't supported) |
| macOS | 14 Sonoma or later; 14.2 for the volume of single apps |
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
scripts/test-package.sh   # unit tests
scripts/lint.sh           # style, texts and translations
```

Every pull request runs the tests, an app build and lint on GitHub Actions. CodeQL scans the code too.

## Privacy

Gauge has **no telemetry**: no analytics and no crash reporting. Readings and the history of Clipboard stay on your Mac, and logs go only to the macOS unified log on this Mac. Link previews, if you turn them on, open the links you copy.

<details>
<summary><b>The only network requests, each with your consent</b></summary>

- **Update checks** by Sparkle: Gauge asks on its second launch whether to check automatically, and you can change it in Settings → About. A check downloads `appcast.xml` from GitHub and sends no system profile. An update is downloaded from GitHub too.
- **Public address lookup**, off by default: with Settings → Network → Options → "Show public IP address" on, Gauge asks [geojs.io](https://www.geojs.io) (`get.geojs.io`) for your public address, with one request. GeoJS is free and open source, and keeps no access logs.

  The IPv6 address is read from this Mac, which already knows it. Only when that isn't the public one, as on some VPNs, or when the network has no IPv4, does Gauge ask geojs.io over IPv6.

  It asks when the lookup is turned on, every 10 minutes after that, and shortly after your network changes, whether or not the dropdown is open, so the country flag stays current. After failures it asks less often. It doesn't ask while monitoring is paused, or while nothing of Network is on show. The service sees your public address, as any website does. The requests send no User-Agent, cookie or other identifier.

- **Link previews** in Clipboard, off by default: with Settings → Clipboard → Links → "Show previews of links" on, Gauge opens each web link you copy from then on, to get the page's title and image. It also opens a link you edit in Clipboard or whose preview you refresh, and tries again when you open the history if there was no network. The link's site gets the whole address and sees your IP address, as when you visit it. Sites it redirects to, or that the page's image or icon is on, see your IP address too. Your Mac's DNS service is asked for their names.

  The requests use https only. Gauge adds no cookie and nothing that names you or Gauge, but sends the address as you copied it, with any tracking parts in it. Gauge skips links that look like sign-in, password reset or local network links, and those from apps on the never-save list. It can't recognise every link that works only once, so one may be opened. Turning previews off deletes the saved ones.

Links in Settings, such as "What's new", open in your browser. So does a link you open from Clipboard.
</details>

<details>
<summary><b>History stored on this Mac</b></summary>

Gauge keeps up to 30 days of readings of the modules shown in the menu bar, in `~/Library/Application Support/<bundle id>/History.sqlite`. It holds numbers only: no names of apps or networks and no addresses. It is never sent anywhere. Settings → General → "Keep history" turns it off, which deletes the file (and its `-wal` and `-shm` files). "Clear History" replaces the file with an empty one at any time. With history off, Gauge creates no file.
</details>

<details>
<summary><b>What Clipboard saves on this Mac</b></summary>

Clipboard is off until you turn it on. Then it saves what you copy in `~/Library/Application Support/<bundle id>/Clipboard/`: text with its styles, links, images, colours, where copied files are, and the app each item came from. Your collections, the text found in images and saved link previews are there too. Time Machine leaves the folder out. While Gauge reads the text in an image, a copy of the image is in a private temporary folder. It is deleted afterwards, or at the next start.

**Gauge doesn't encrypt it.** Other programs you run can read it, as they can read the clipboard. FileVault, if you have turned it on, protects it while the Mac is off.

- **Not saved:** what an app marks as confidential or temporary, as password managers usually do; what you copy in Passwords, Keychain Access, 1Password and other apps you add; text with words you choose; what you copy on your other devices; and items over 50 MB. You can have copies from other devices saved too, but the list of apps may not keep them out.
- **Saved, but hidden:** text that looks like a password, key or card number. Gauge can't recognise every one, such as a password within a longer text, a link or an image. You can have such text not saved at all.

Items go after a month, or when there are more than 500 MB, the oldest first. You can change both limits. Pinned items and those in collections stay. Clear History deletes everything else. Turning Clipboard off stops saving and keeps what is there, also past these limits, until you clear it or turn Clipboard on again. [SECURITY.md](SECURITY.md#clipboard) has the details.
</details>

<details>
<summary><b>Permissions, each only for what needs it</b></summary>

macOS asks you for each of these when you first use what needs it, except that you allow pasting from Clipboard yourself, from Settings → Clipboard. Gauge works without them.

| Permission | For |
|---|---|
| Notifications | "Notify Me" for an item. Gauge creates the notifications on your Mac. |
| Location | The name of your Wi-Fi network, which macOS gives only to apps with this permission. Gauge never asks your Mac for your location. |
| System audio recording | Changing the volume or output of a single app. The sound passes through Gauge to the output and isn't saved. |
| Accessibility | The App Switcher, finer volume key steps, and pasting from Clipboard into the app you're using. Without it, Clipboard only copies. macOS 27 calls this list "Device Control and Data Access", and from 27.3 "System & App Protection Override". |
| Paste from Other Apps | Clipboard, to read what you copy. Without it, nothing new is saved. Only macOS 15.4 and later have it, and many Macs allow it from the start. |
| Files in Desktop, Documents, Downloads or on other disks | Quick Look in Clipboard, to show a file you copied there. Without it, only the preview is missing. |
| Screen recording | Window previews in the App Switcher, and Copy Text with its screenshots. |
</details>

## Contributing

Contributions are welcome, from sensor labels for your Mac model to whole new features.

- Start with [CONTRIBUTING.md](CONTRIBUTING.md), then read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/ADDING_A_FEATURE.md](docs/ADDING_A_FEATURE.md).
- Please follow the [Code of Conduct](CODE_OF_CONDUCT.md).
- Report security issues as [SECURITY.md](SECURITY.md) describes. [ACCESSIBILITY.md](ACCESSIBILITY.md) covers VoiceOver, keyboard and display support.

## License

Gauge is released under the [MIT License](LICENSE).

Thanks to the people behind these open-source packages. Settings → About lists those in the app with the full text of their licences:

- [Sparkle](https://github.com/sparkle-project/Sparkle) for update checks ([MIT-style licence](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE)).
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) by Sindre Sorhus for the dropdown hotkeys and their shortcut recorder ([MIT](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/license)).
- [swift-collections](https://github.com/apple/swift-collections) and, for the `sensor-probe` tool only, [swift-argument-parser](https://github.com/apple/swift-argument-parser) by Apple (Apache 2.0).
