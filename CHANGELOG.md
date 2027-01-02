# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Clipboard, a new tool: it keeps what you copy, on this Mac only. Press ⇧⌘V or click its icon in the menu bar, and the history opens as cards along the bottom of the screen. Search it, also for the text in images, pin items, sort them into collections, edit them and paste them into the app you're using. It is off until you turn it on in Settings, where you also choose how long and how much it keeps. In many apps ⇧⌘V is Paste and Match Style, which Clipboard then takes the place of; you can choose other keys. To read what you copy it may need the permission Paste from Other Apps, and to paste for you it needs Accessibility.
- A paste queue in Clipboard: while it is open, what you copy lines up in it, and ⌃⌥⌘V pastes one item after the other.
- Clipboard doesn't save what apps mark as private, or what is copied in Passwords, Keychain Access and 1Password, and hides text that looks like a password, key or card number. It can't recognise every one, and Gauge doesn't encrypt the history. What you copy on your iPhone, iPad or another Mac is saved only if you turn that on.
- Clipboard can show links with the title and image of their page. This is off until you agree to it, because Gauge then opens each link you copy.

### Changed

- The settings of the App Switcher and of the finer volume key steps call the Accessibility permission what your version of macOS calls it. macOS 27 has new names for it.

### Fixed

- A click on Copy Text's icon in the menu bar closes the dropdown that is open, as a click on another item does.
- VoiceOver announces the notices that Mic Mute and Copy Text show on the screen, but doesn't say the copied text aloud.

## [2.3.2] - 2026-12-30

### Added

- Copy Text can find Japanese, Chinese, Korean, Thai and Arabic words in lines that are mostly English, where they came out as Latin letters. Choose the languages on the Copy Text page in Settings. Those of your Mac are on from the start.

### Fixed

- Copy Text reads Hindi and Marathi words in lines that are mostly English, such as the title of a video. They often came out as Latin letters without any sense: "alușt" for "खोपड़ी".
- Copy Text knows the rupee sign in English text.
- Copy Text no longer finds nothing in some single lines of large letters.

## [2.3.1] - 2026-12-30

### Changed

- Copy Text reads better. Large areas, up to a whole display, are read in full: before, most of their text was missing. Small letters are mistaken less, most of all in Japanese, Chinese and lines that mix Hindi with English. Lines across a wide window are read to their end.

### Fixed

- Turning Copy Text off in Settings takes its icon out of the menu bar. Its place is kept for when it is on again.

## [2.3.0] - 2026-12-28

### Added

- Copy Text has an icon in the menu bar. A click on Copy Text in its menu starts the selection, without a shortcut, and turns the tool on if it was off. Its place is under Menu bar order in General, like that of the other items, and it can be hidden there or on the Copy Text page.
- Screenshots: Capture Area, Capture Window and Capture Full Screen in the same menu put a picture on the clipboard. Full Screen takes the display with the pointer.
- The menu can list the last five texts you copied with Copy Text, to copy one again. This is off until you turn it on in Settings. The texts are never saved, and are forgotten when Gauge quits.

## [2.2.0] - 2026-12-28

### Added

- Copy Text, a new tool: press its shortcut, choose an area of the screen with macOS's own cross, and the text in it is on the clipboard. It works on every display and reads English, German, French, Spanish, Portuguese, Hindi, Japanese, Chinese and more without being told which. An area with a QR code and no text gives what the code says. It can make one line of each paragraph. Everything is read on your Mac. Reading runs in a process of its own that ends right after, so Gauge stays as small as it is. The tool is off until you turn it on in Settings, and needs the Screen Recording permission.

## [2.1.1] - 2026-12-25

### Changed

- Gauge needs much less of your Mac. With a second display, the menu bar takes about a third of the processor time it did: an item is drawn again only when what it shows changes, and its invisible part no longer takes part when macOS draws it for the other display. Gauge uses about a third less memory, gives most of it back ten seconds after Settings is closed, and no longer takes hundreds of megabytes for a moment when a page with colours or a clock face opens.

## [2.1.0] - 2026-12-25

### Changed

- The Bluetooth module has the Bluetooth sign as its icon instead of headphones. In the menu bar and in lists every device still has its own.

### Fixed

- In Settings, the mark of the open tab was drawn too thin and in the wrong place for a moment at every change of tab or page, and stopped on the way while the window changed its height. It now moves from tab to tab.
- Changing tabs in Settings no longer lags. A page used to be built again at every change, and the window waited before it took its new height. Pages are kept now while Settings is open.
- The icons in Settings, the dropdowns and the Welcome window all have the same room around them. Sound, Keep Awake, Disk, GPU, App Switcher, Memory, Battery and a few others were too wide for their tile or not in the middle of it, and are drawn again. The menu bar's icons are as they were.

## [2.0.0] - 2026-12-24

The whole interface is new. Your menu bar, its styles, limits, shortcuts and history stay as they are. "Changed" says where to find what has moved.

As before, the volumes and mutes you set for single apps hold only while Gauge runs. During the few seconds it takes to restart for this update, those apps play at their normal volume, also the muted ones.

### Added

- Clock, a new module: the time in the menu bar, and a dropdown with a clock face or a day ring, a month calendar and the time in the cities you choose, each with its day and night. Find a city by its name, its country or its time zone, also without a connection. A city can have its own menu bar item. It reads no calendars and needs no permission. The module is off until you turn it on in Settings.
- Gauge speaks German, Spanish, French, Brazilian Portuguese, Hindi, Japanese and Simplified Chinese besides English, and follows your Mac's language. If a word is wrong, Settings → About has a Report button for it. In Hindi, the shortcut fields and the update window stay in English.
- Right-click or Control-click a menu bar item for a menu: the module's command, such as Open Activity Monitor, edit its dropdown, change the style, pause monitoring, hide the item, open Settings or quit.
- Click an app in CPU's, Memory's, Network's or Battery's list, and its row opens to the processes behind it, with buttons to show it, find it in Finder, quit it or force it to quit. The right-click menu is still there.
- Settings shows a live preview of a module's dropdown beside its options. It follows each change at once, and the window grows for a long dropdown.
- A history window with all of a module's graphs, from an hour to 30 days. Open it from the menu on a graph, with Open in Window.
- In Combined's dropdown, click a module's name to open its graph and its busiest apps in place. A dropdown opened from Combined has a button that leads back.
- Mic Mute's notice on the screen says which shortcut turns it off again, and also shows over apps in full screen.
- Lists in Settings can be put in order from the keyboard: with macOS's Keyboard Navigation on, press Tab to a row's handle and move it with the arrow keys.
- About lists the open-source packages in Gauge with their licences, has a link to what's new, and says how far a check or an update is.

### Changed

- New icons, solid like macOS's own, in the menu bar, the dropdowns, Settings and the Welcome window. In the menu bar most of them show their value: the battery is as full as its charge, the chip, the memory and the drive fill up, the thermometer rises, and the needle of Load Average turns. They stand on one line with the text and are about as high. The battery is 11 points wider than before, and Memory, GPU, Disk and Load Average 3. The value now always starts at the same distance from its icon; the room an item keeps for a longer value is behind it. VPN has a lock, closed while connected and open while not.
- Dropdowns look different. A ring with the main reading comes first, with up to three more readings beside it, and sections follow without boxes around them. In CPU's ring each kind of core has its own part, as long as its number of cores and filled by its load.
- The buttons at the bottom of a dropdown have moved. The module's command, such as Open Activity Monitor, is the symbol at the top left, and Gauge Settings the gear at the top right. Pause Monitoring is in the menu of a right click on the menu bar item, and in Settings → General as before. ⌘, and ⌘Q still work in an open dropdown.
- History: resting the pointer on a graph no longer opens it. Click "Last 10 min" above the graph and choose the last hour, 24 hours, 7 days or 30 days, which are drawn in the same place. The live graphs now cover ten minutes at every update frequency.
- The GPU is a module of its own, with its own dropdown and page in Settings. CPU's dropdown keeps a line with its load that leads there. The GPU's menu bar item, style, colour, limit and history are kept. If you show only the GPU in the menu bar, it now opens the GPU's dropdown, and the CPU's history isn't recorded any more; add a CPU item to keep it.
- Bluetooth devices are a module of their own too, with the items, the limit and AirPods as one item that Battery had. Battery's dropdown keeps a line that leads there. On a Mac without a battery, only Bluetooth is listed.
- Sensors shows temperatures and fans in one dropdown, whichever of its items you click. A group of temperatures opens to its sensors with a click, and hidden groups and other sensors are in the last row.
- A module's page in Settings has tabs: Menu Bar, Dropdown, Alerts and Options. The red warning and Notify Me are under Alerts, and what the dropdown lists, such as how many processes, is under Dropdown.
- Edit Dropdown is the Dropdown tab. Changes there apply at once, without Save, and Reset to Standard asks first. A click on a colour opens a small palette instead of the Colours window.
- Menu bar items are a list with an Add Item button, and their styles are pictures to click, in place of dragging tiles. To remove an item, click the trash button in its row, or select it and press Delete. A second copy of an item needs another style than the first; copies you already have stay.
- A gap in the menu bar is added in Settings → General only, where its width is chosen in its row. It was called a spacer.
- Shortcuts are edited in their own rows and saved at once: a module's own on its Dropdown or Options tab, all of them in Settings → General → Edit Shortcuts.
- Checking for updates moved from General to About.
- "Show cores" is now the switch of the Cores section on CPU's Dropdown tab. If you had it off, the section is off.
- Processes in Memory's list always show their memory footprint, as in Activity Monitor. The choice of Real memory is gone.
- Network: "Add up all interfaces" and "Primary interface" are one menu, "Count speed on", on the Options tab. Adapters always show their short name, such as en0, so "Show BSD names" is gone.
- Disk's switches for network disks, removable disks and disks that aren't mounted are those sections' switches on the Dropdown tab.
- Activity Dots, and Memory's Used and Free, are listed among the styles of the item they belong to, not as items of their own. Yours keep their place and look.
- App Switcher: "Move the highlight without animation" is gone. The highlight follows Reduce Motion in macOS's Accessibility settings. Its page has tabs for shortcuts, appearance, windows and apps.
- A click on a module's name in Combined's dropdown opens its block there. Its whole dropdown is one click further, with the button at the end of the block. A block always starts with the module's main readings, whichever section comes first in its own dropdown.
- If Combined has a GPU or Bluetooth reading, its dropdown keeps the modules it has now. A reading you add later doesn't bring its module along; turn that on under "Modules in the dropdown".
- The sections of CPU, Sensors and Network have a new order. If you arranged them yourself, yours is kept.
- Battery's graph opens at the last 24 hours once they are recorded, and the uptime in CPU is given in its two largest units.
- Welcome has a card for every module and shows the menu bar as it will look, with live values. Fans are part of Sensors' card; their own item is added on Sensors' page.
- Gauge names the kinds of cores as macOS does, however many a chip has, such as Super and Performance on the M5 family.
- Mic Mute watches more, so that it keeps what it says. It covers microphones that were already silent when you turned it on, in case an app opens them later. It holds from the moment Gauge starts, as long as Sound is on or Mic Mute has a shortcut, and says so if it had to silence one then. The notice says "Microphones muted" only when all of them read as silent.
- With "Let call apps turn off Mic Mute" on, a call app does so with the microphone's mute switch only. Changing the input volume is no longer enough, unless the microphone has no such switch.
- A disk image that is nearly full no longer turns red, since nobody can free space on one.
- In Sound's priority lists and microphones, a device that isn't connected is removed with the trash button in its row. A list you used before can be seen and put in order while it is off.

### Fixed

- Quitting Gauge no longer sometimes starts it again. macOS could do that when an app ended with several items in the menu bar.
- VoiceOver can press the switches beside the modules in Settings and those of a dropdown's sections. Before, it could only read them.
- Mic Mute keeps watching a microphone that disconnects and comes back, such as a headset. Before, it was muted when it came back, but an app could open it again and nothing said so.
- With "Let call apps turn off Mic Mute" on, a headset that comes back during a call no longer turns Mic Mute off by itself.
- A microphone that was unplugged when you turned Mic Mute off gets its level back when it returns, also while nothing of Sound is in the menu bar.
- The Mic Mute shortcut changes nothing else. While nothing of Sound was in the menu bar, it could also switch the microphone to the one you prefer.
- Turning Sound on no longer lowers the volume for headphones that were unplugged while it was off.
- When macOS can't list the audio devices for a moment, Gauge no longer takes them all for unplugged, which could switch the output or the microphone.
- Clicking an app's volume in percent and leaving it again changes nothing. Before, that set the same volume once more, and at 100% took the app's sound out of Gauge.
- Sound's options are listed once in Settings. They were there twice, once for each of its menu bar items.
- CPU, Network and Disk's activity keep their last value when a single reading fails right after a pause, instead of showing "—".
- On Macs with an Ultra chip, each core has the colour of its kind. Gauge took the slower cores to come first, but there they alternate.
- The batteries of AirPods keep being updated. macOS reports them through a command, and about once in 700 times Gauge missed that it had ended. From then on it never asked again, and they stood still until Gauge was restarted. AirPods also stay in the list when the command fails once.
- The batteries of AirPods show in Turkish, where macOS writes %61 for 61%.
- After your Mac slept, speeds and loads are measured anew. Before, the first reading was an average over the whole sleep, and Network's total of the session could grow by up to 4 GB that never went through.
- A module that is off keeps its place in Combined's dropdown. Before, any change to the list took it out.
- A disk you show in Combined is there again after a restart. Before, it stayed missing if you had taken Disk out of Combined's dropdown and nothing else of Disk was in the menu bar.
- The App Switcher's lists of apps no longer say "Safari.app" when Finder shows all filename extensions.

## [1.7.0] - 2026-12-23

### Added

- Keep Awake, a new module that stops your Mac from sleeping for 30 minutes, 1, 2 or 5 hours, or until you turn it off. While it's on, a cup in the menu bar shows the time left. It can keep the display on too, and you can give it a shortcut. On battery it stops at 20% unless you choose another limit. Closing the lid still puts the Mac to sleep. The module is off until you turn it on in Settings.
- Notify Me: under each item's warning in Settings, a switch sends a notification when the value stays past your limit for 30 seconds, such as "CPU at 96%". It is off by default, works with the red warning off or the item hidden, and repeats only after the value was back to normal and 30 minutes passed, also when Gauge or your Mac restarts in between. Clicking it opens the module's dropdown, or its Settings page when the menu bar doesn't show it.
- Right-click an app in CPU's, Memory's or Network's process list to show it, find it in Finder, quit it or force it to quit. Force Quit asks first, and so does Quit when it would end more than one process. Gauge itself, other users' processes and those macOS needs to keep you logged in can't be quit from there.
- The Battery dropdown has an Energy Use tile: the apps using the most energy right now, in watts, each with its helpers added in. Right-click one to show it, find it in Finder or quit it. It covers the processor energy of your own processes, not the display, graphics or system processes, so it doesn't add up to what the whole Mac uses. It is measured only while the dropdown is open. Battery's options set how many rows it lists and whether they are grouped by app, and Edit Dropdown can hide or move it.
- Battery's Power tile shows what the whole Mac draws, as This Mac, on Macs that report it.
- The Disk dropdown can eject external disks and disk images, disconnect network volumes and mount volumes that aren't mounted. It never forces a disk out: if one is in use, it says so, and names the app when macOS tells. If other volumes are on the same disk, it asks first.
- The menu bar can show the battery's time remaining instead of the charge, and a disk's free space instead of how full it is. Choose it under "Menu bar shows" in each module's options.
- Network's rates can be shown in bits, such as Mbps, as internet providers advertise them.

### Changed

- The process lists in CPU, Memory and Network show each app once, with its helpers added in, so a browser is one row instead of a dozen. Turn off "Group by app" in the module's options to list every process again.
- Combined's settings list only the readings you show, each with a menu for its style, its options and a remove button, and an Add Reading menu for the rest. Before, every reading was listed once for each of its styles, over sixty switches in all. Your readings, their order and their look are kept, and changing a reading's style now keeps its place and its look. To show one reading in two styles, right-click it and choose Add in Another Style.
- Network: "Show public IP address" now sends one request to one service instead of two or three to two services. Gauge asks geojs.io, which is open source and keeps no access logs, in place of freeipapi.com and api64.ipify.org, and reads the IPv6 address from your Mac, which already knows it. It asks over IPv6 as well only on some VPNs, whose address isn't the public one, and on networks without IPv4. The Service menu is gone from Network Options, and with it ipinfo.io and ipify.org: if you had chosen one of them, Gauge now asks geojs.io.
- Sound has a new limiter, the part that keeps an app boosted above 100% from distorting. It holds steady through deep bass, gives a quiet passage its full boost back within half a second of a loud one, and delays the app's sound by 126 samples (2.6 ms at 48 kHz).
- Sound tells headphones from speakers by what the device reports: its jack, its connection type and, new, the kind a Bluetooth device says it is. So a headset with a name of your own gets the headphones symbol and lowers the volume when it disconnects, and a Bluetooth speaker doesn't, whatever it is called. Only a device that reports nothing is judged by its name, in English or any other language of macOS.
- Sound's mixer has a new list of the music apps it never touches, because a delay would be felt while playing: recording programs (Logic Pro, GarageBand, Pro Tools, Cubase, Ableton Live, REAPER and others), live instruments, DJ apps and show control. Zoom is still left alone too. A volume, mute or output you set in Gauge for an app that is new on the list, such as djay, Traktor, Serato, Mixxx, VirtualDJ, rekordbox, QLab or Max, no longer applies: it plays as it does without Gauge. Sound editors such as Audacity can have their volume and output changed.
- Sound's mixer names the app that started a process before the one macOS holds responsible for it. So a browser opened from a terminal is listed as itself, and changing the terminal's volume no longer changes the browser's.
- With fine volume steps, volume wheels and knobs on keyboards are evened out in a new way: turned quickly, they move the volume at the pace of a held key instead of skipping, and a single press the wrong way is ignored. Turning back takes effect from the second notch, and pressing or holding the keys is never held back.
- Sound's priority lists have new rules. The first time you turn one on, its list starts with the device in use; a list you have used before keeps its order. Turning one on never changes what you are hearing: only a device that connects or disconnects, or dragging one, makes Gauge switch. A new device macOS switches to is used now, but devices you prefer still come first when you plug them back in. Virtual devices always join at the end. A list remembers 30 devices and forgets the lowest unplugged one after that.
- The App Switcher is rebuilt: its list of windows, its panel, the way it brings a window forward and its settings page are new. It has the same shortcuts, layouts and options, and your settings are kept. ⌘Tab also goes back to macOS when macOS stops passing keys to Gauge although Accessibility reads as allowed; Settings says so, and Gauge keeps trying until it works again. If another switcher turns macOS's ⌘Tab back on, for example when it quits, Gauge takes over again.
- The App Switcher has a new way to reach a window on another Space when macOS doesn't go there by itself. It presses your "Move left/right a space" shortcut, waits until macOS says the Space changed, and presses again only if that brought it nearer. It presses nothing if you turned the shortcuts off, or if the pointer is on another display that has its own Spaces, where the shortcut would move the wrong one.

### Fixed

- An app whose volume, mute or output Gauge couldn't apply, for example because an output wasn't ready yet, is tried again: once after half a second, when the outputs change, and when the Mac wakes. Before, it played at full volume until you changed it again.
- An output picked with Next Sound Output, or an output or microphone picked in the dropdown, is no longer switched away from a moment later by the priority list. It stays until the next device connects or disconnects.
- Reordering Combined's readings no longer moves those of a module that is off to the end.
- A Combined reading for a disk that isn't connected can be removed in Settings, where it says it isn't available.
- A red warning no longer flickers when the value hovers around its limit. It turns off once the value is clearly back inside, such as 85% for a 90% CPU limit.
- Battery's maximum capacity is the one System Settings shows. Gauge worked it out itself before, which could be a percent off.

## [1.6.6] - 2026-12-23

Tagged but never published. Its change comes with 1.7.0.

### Changed

- The Memory graph is stacked like CPU's: App, Wired and Compressed memory, each in its breakdown colour, with their percentages and what's free under it. Its top is the memory used shown in the menu bar, and the percentages always add up to it. "Pressure: Normal" is under the graph; at Warning or Critical it gets a yellow or red dot. Edit Dropdown's App, Wired and Compressed colours now colour the graph too, in place of the separate Used colour.

## [1.6.5] - 2026-12-23

### Changed

- The Memory graph shows memory used, the same number as the menu bar and the dropdown's header, in the Memory and Combined dropdowns and in the history. Before, it showed a separate pressure percentage that never matched, such as 22% under a header of 64%. Memory pressure is now a word beside the graph, "Pressure: Normal", as macOS reports it, and still turns the graph yellow or red when memory runs short. A changed colour or place of the graph is kept.

## [1.6.4] - 2026-12-22

### Changed

- The website is rebuilt with Astro and Tailwind CSS in a clean, light style. The home page shows Gauge's real dropdowns. The Features page has screenshots and covers Sound and the App Switcher. Pages still read the README, CHANGELOG and policy docs, so they stay current.

### Fixed

- Gauge uses about 200 MB less memory while its menu bar items change. They are now drawn without the graphics processor, which kept that much memory reserved.
- Network's Processes list no longer comes up empty on a slow or busy connection. Gauge had macOS look up the name of every remote address, which could take longer than Gauge waits and sent DNS queries. It no longer asks for names. A process whose name is cut in the middle of a character no longer empties the list either.
- Page-outs, in Memory's Pages tile and Page Activity item, include memory written to the swap file. Before, heavy swapping could show as no page-outs.
- Gauge stops listening for audio changes when it no longer needs them. Before, listeners piled up each time the Sound dropdown was opened.
- Turning the App Switcher or fine volume steps off, or a password field pausing the switcher, no longer leaves an unused keyboard watcher registered with macOS each time.
- Recording an App Switcher shortcut ends when Settings loses focus or closes, and Esc cancels it fully. Before, clicking another app while recording left Gauge taking every key typed anywhere.
- ⌘Tab goes back to macOS if Gauge loses its Accessibility permission while running, and the App Switcher starts again by itself once the permission is back. Before, ⌘Tab did nothing.
- An app's saved volume, mute or output applies when the app starts after Gauge. Before, it was ignored until the Sound dropdown was opened.
- Mic Mute warns about a microphone it can't mute that is connected, becomes the default or starts recording while it is on. Before, it only checked when it was turned on.
- Closing a dropdown always stops the work done for it, such as listing processes, even if the menu bar is rebuilt at that moment.
- The public address and country flag keep refreshing after a network change that interrupts a lookup.

## [1.6.3] - 2026-12-18

### Fixed

- The Combined dropdown shows each module's reading beside its name, the same one its own dropdown and the menu bar show. Before, it showed only the module's first tile, so Memory read 56% in the menu bar but its Pressure tile said 16%, which looked like a contradiction.

## [1.6.2] - 2026-12-18

### Fixed

- An app whose only change is its volume is routed through Gauge only while it plays. After 15 seconds of quiet its audio goes back to macOS, and it is routed again when it plays. Before, a route stayed for as long as the app was open, which kept the output running, the recording indicator on and the Mac awake, and could stop AirPods from moving to another device. Muted apps and apps sent to another output keep their route, so they never play a moment where they shouldn't.
- Mic Mute no longer keeps re-muting a microphone that ignores it, such as some call apps' virtual microphones. Each attempt made the driver report another change, so Gauge and the system audio service could stay busy indefinitely. After three tries that don't hold, that microphone is named in the warning and left alone. Mic Mute also saves its state only when it changes.
- Mic Mute no longer warns about an idle microphone it has no controls for, such as an iPhone's microphone over Continuity. It still warns when something records from it or it is the default input.

## [1.6.1] - 2026-12-17

### Fixed

- Saved settings survive a field added or removed by another version, and one unreadable entry no longer wipes the rest. Anything that can't be read is kept under the same key with `.unreadable` added, instead of being overwritten. This covers Mic Mute's saved levels, so a muted microphone is always given back, as well as per-app sound, device priority lists, remembered Bluetooth devices and disk names.
- The App Switcher forgets which macOS shortcuts it turned off only once macOS confirms they are back on, so a refused restore is tried again at the next launch. A damaged saved value can no longer crash Gauge at launch.
- CPU, Memory, Battery, Network and Sensors take one reading at a time: opening a dropdown during a reading runs one more right after it, instead of alongside it, where it could finish out of order.
- Temperatures, fans and the battery temperature come back on their own when the sensor connection fails, tried again after 10 seconds and then less often, up to every 10 minutes, instead of staying blank until Gauge is relaunched.
- A disk whose free space can't be read no longer shows as 100% used, and a battery whose maximum charge can't be read no longer shows 0%: the last reading stays, marked as out of date.
- Mic Mute no longer reports the microphones muted when it couldn't read them; it tries again, then says so.
- Gauge no longer links the private temperature sensor calls directly: if a macOS release removes them, temperatures go missing instead of Gauge failing to launch.

### Changed

- The README and SECURITY privacy notes now describe the public address lookup accurately: all three services you can choose from, refreshes every 10 minutes while it is on (dropdown open or not), and no User-Agent sent.
- `.gitignore` now covers signing keys and certificates.

## [1.6.0] - 2026-12-17

### Added

- App Switcher, under Tools in Settings. Hold ⌘Tab to see your apps and windows, release to switch. It is off until you turn it on.
- Three layouts: window previews, large icons with the selected app's windows above, and a simple list of titles that needs no Screen Recording permission.
- Only the chosen window comes forward, on its own desktop. Minimized windows are restored, hidden apps are shown, and an app with no window opens one.
- While it's open: Tab, ⇧Tab, the arrow keys or scrolling move; typing filters by title or app; W closes a window, Q quits its app, Esc or a click outside cancels. A quick ⌘Tab switches straight back without showing the panel.
- ⌘` lists the front app's windows, and an optional All windows shortcut lists every window.
- Settings for the appearance delay, columns, preview size, one entry per app, minimized windows, apps with no window, which display it shows on, this desktop or display only, rules by app, and apps in front of which no previews are taken.
- macOS's own ⌘Tab comes back in password fields, while a game owns the display, when the switcher is off and if Gauge quits.

### Changed

- Buttons no longer end in "…", such as Edit, Edit Dropdown, Gauge Settings and Open Activity Monitor.

### Fixed

- Lists in Settings, such as Combined's In the Dropdown, no longer have extra space above their first row and below their last.
- Buttons in one-line Settings rows, such as Hotkey's Edit, sit in the middle of the row instead of 2 points high.

## [1.5.1] - 2026-12-17

### Fixed

- In Menu Bar Items, each tile lines up with the left edge of its name. Before, a tile with a long name, such as Symbol & Value, sat indented.

## [1.5.0] - 2026-12-16

### Added

- App Volume lists every app with audio, not only ones playing. A Sound setting hides apps that aren't playing. Right-click an app to pin it or hide it; hidden apps can be shown again in Sound settings. Drag apps into your own order. An Other Audio row shows sound that no app owns.
- Click an app's percent to type its volume. Scroll or swipe up and down over a volume slider to change it.
- Discord and Teams are left alone unless you turn on Allow Volume Control on their page.
- Next Sound Output can move only between the outputs you tick in Sound settings.
- Priority lists for outputs and microphones: when a device connects or disconnects, the first connected one in the list is used.
- Sound effects, such as alerts, can play through a different output.
- Clicking a microphone makes it preferred, and Gauge switches back to it when macOS changes the input.
- Mic Mute shows Mic Mute On or Off on screen, stays on after a relaunch, and warns when an input won't go silent. An option lets a call app's own unmute button turn it off.
- Finer volume key steps (needs Accessibility permission).
- A volume slider for monitor speakers that macOS can't control, on Apple silicon.

### Changed

- App volume follows a curve that sounds even: 50% is clearly quieter, and 200% is a real boost. Boosted audio is kept clean by turning down only the loud peaks.
- Outputs with more than two channels keep every channel, and apps no longer play quieter on them. A one-channel output gets both sides.
- The app list follows changes as they happen. Reset only shows when an app has been changed.
- Setting the output to 0% also mutes it. When headphones reconnect, the speakers get their volume back.

### Fixed

- An app's audio is rebuilt after sleep, a format change or a stuck stream. If that keeps failing, the app plays untouched rather than going silent.
- Dragging an app's volume through 100% no longer cuts the sound.
- If an app's chosen output is unplugged, its page says it plays through the default until that output is back.

## [1.4.0] - 2026-12-16

### Added

- A Sound module. Its menu bar item shows the output volume, and a second item shows whether the microphone is muted. Both are off until you turn them on.
- Output: the Sound dropdown lists your speakers and headphones. Click one to play through it, and set its volume or mute it from the same tile. The Next Sound Output hotkey moves to the next device.
- App Volume: every app playing sound is listed with its level. Click one to set its volume from 0% to 200%, mute it, pin it to the list, or play it through a different output than the rest of the Mac. Reset puts it back to normal. Apps that play from a helper process, such as YouTube in Chrome, are listed under their app. Apps that handle their own audio, such as some call apps, are listed but left alone. Changing an app's volume asks once for System Audio Recording permission.
- Microphone: pick the input device, see its level, and set its volume. Mic Mute, from the button or its hotkey, mutes every input and restores them when turned off.
- Gauge can lower the volume when headphones are unplugged, so the speakers don't play loudly. Turn it on and set the level in the Sound settings.

## [1.3.0] - 2026-12-15

### Changed

- Edit Dropdown, on every module's page, shows or hides each section with a switch instead of a checkbox. A section that is off is dimmed.
- Sections in Edit Dropdown, and the readings and modules on the Combined page, are reordered the same way as Menu Bar Order in General: drag a row anywhere along it (each has a handle), it follows the pointer, and the other rows make room.

### Fixed

- In Edit Dropdown's Apps Row, the + and − buttons are the same size. The − button is dimmed until you select an app, and says so when you point at it.
- A tile in Menu Bar Items no longer gets a coloured outline after you click or drag it.

## [1.2.3] - 2026-12-15

### Fixed

- The Copy Address menu beside an address row in the Network dropdown no longer gets stuck open. Only one such menu shows at a time, and clicking anywhere outside it closes it. Before, moving between rows could leave two open that wouldn't close.

## [1.2.2] - 2026-12-15

### Changed

- On the Combined page, readings and dropdown modules are turned on and off with switches instead of checkboxes.
- The Settings window can be made taller by dragging its edge, so long pages show more at once. It keeps its width and can't be made shorter than it opens.

## [1.2.1] - 2026-12-15

### Fixed

- Turning on Combined now puts it in the menu bar. Before, it started with no readings, so nothing appeared. It now starts with one reading from each module that is on, up to three. Settings saved with Combined on and no readings get the same readings at launch. If you untick every reading, its page says why Combined isn't in the menu bar.
- In General → Hotkeys, Edit… opens the Edit Hotkey sheet again. Before, it opened a small empty sheet with no buttons, which blocked the Settings window.

## [1.2.0] - 2026-12-11

### Fixed

- On a Mac with more than one display, Gauge no longer uses a full processor core all the time. In 1.1.0, drawing a menu bar item for the other display's menu bar made Gauge draw it again, without end.

## [1.1.0] - 2026-12-11

### Fixed

- Menu bar items keep the same width as their values change, so items next to them no longer shift. Each value is right-aligned in room for its widest text, for example 100%, 100°C or 8,888 rpm, and Used and Free has room for amounts like 26.96 GB.
- On a Mac with more than one display, Gauge's menu bar items now dim in the menu bar of the display that isn't active, like other icons.

## [1.0.0] - 2026-12-11

The first stable release. It has everything in the 1.0.0 betas below.

### Fixed

- A timing test that sometimes failed on a busy machine now waits for the sampler instead of a fixed delay.

### Added

- An accessibility statement (ACCESSIBILITY.md) describing VoiceOver, keyboard and display support.

## [1.0.0-beta.7] - 2026-12-10

### Changed

- New line icons for every module and menu bar item, the Settings sidebar and the Welcome window, from the Lucide icon set. They are drawn in the menu bar's text colour like system icons and are sized to match them. Page Activity, Disk read and write, and other volumes get their own icons (a memory module and a drive with in-and-out arrows, and a drive with an eject mark). Bluetooth devices keep their system icons.
- The battery item shows a charging battery while charging and a plug while plugged in but not charging; on battery it shows a full, half or low battery.

## [1.0.0-beta.6] - 2026-12-10

### Changed

- Menu Bar Items is easier to use. Click a style under Available to add it to the end of Shown; a + shows on hover, and styles already in the menu bar have a check. Hover an item in Shown and click its × to remove it, or select it and press Delete. Dragging still works both ways, and while you drag an item out of Shown, Available turns into a "Drop here to remove" zone.

### Fixed

- Dragging an item in Shown no longer gets stuck. The dragged tile used to stay on screen and the item couldn't be moved or removed.

## [1.0.0-beta.5] - 2026-12-10

### Added

- A Histogram menu bar style: the item's symbol, then its recent history as a row of thin bars in a small frame, newest on the right. Like Graph, it can show the value too, and it turns red when the item's warning triggers.
- Settings has one page per module (CPU, Memory, Sensors, Network, Disk, Battery), each with a switch in the sidebar. Turning a module off takes all its items out of the menu bar and stops it; turning it on again brings them back as they were.
- Several menu bar items per module. On a module's page, Menu Bar Items shows the items in the menu bar (Shown) and every style each one can take (Available). Drag a style to Shown to add it, as often as you like; drag within Shown to reorder, and out of Shown to remove. Removing an item's last copy turns it off and keeps its options, so it comes back as it was. VoiceOver reads the extra copies with their style, for example "CPU, Graph", and users have Add, Remove, Move Left and Move Right actions.
- Click an item in Shown for its own options: show the value, a custom colour (red still wins when it warns) and a narrow, regular or wide graph; or, for text styles, a custom colour, a smaller size and a heavier weight. Reset puts them back.
- Spacers: a blank gap of 8, 16 or 24 points between menu bar items. Add one from Menu Bar Order in General, or drag it from a module's Available items.
- CPU: "Group cores as Performance and Efficiency" names the two groups above the Cores tile's bars.
- CPU: a Load Average menu bar item, off until you add it, showing the 1-minute load average ("2.41") as a value, label and value, graph or histogram. Its graph reaches the number of cores, or higher when the load does. It can turn red above a load you choose, 1.5 × the core count by default.
- The CPU dropdown has a Load Average tile with the 1, 5 and 15 minute averages as three lines and their latest values, and how long the Mac has been up. The 1-minute average is kept in history too.
- CPU: a GPU menu bar item, off until you add it, showing how busy the graphics processor is ("23%") as a value, label and value, graph, histogram, ring or bar. It can turn red above a level you choose, 90% by default. The GPU is read only while something shows it: this item, a GPU reading in the Combined item, or the CPU dropdown.
- The CPU dropdown has a GPU tile under the graph, with the GPU's name and core count, its current use with a bar, and a history line. GPU use is kept in history too, with its own chart.
- Memory: two menu bar items, off until you add them. Page Activity shows two small dots: the top one fills while memory is being read in from disk, the bottom one while it is written out. Used and Free shows memory used over memory free on two lines, like Network's download and upload.
- The Memory dropdown has a Pages tile with page-ins and page-outs per second.
- Memory options: "Count inactive memory as free" leaves app memory macOS hasn't used recently out of used memory (off by default, as before). "App memory" picks what Top Processes shows: Memory footprint, as before, or Real memory, as in Activity Monitor.
- The Network dropdown has an Addresses tile: the active interface (for example "Wi-Fi (en0)"), its local IPv4 and IPv6 addresses, the routers, the DNS servers, and whether a VPN is connected. Click an address to copy it, or Control-click for Copy Address. All of it is read on your Mac; nothing is sent.
- Network: with "Show public IP address" on, Gauge now keeps the public address current every 10 minutes and soon after your network changes, even with the dropdown closed. Pick the Service it asks in Network Options: freeipapi.com (as before), ipinfo.io, or ipify.org (address only); the country stays shown until the new service answers. If no address can be found it waits 30 seconds before trying again, then longer each time, up to 30 minutes.
- Network: a Country menu bar item, off until you add it, showing the flag of the country your public IP address is in (VoiceOver reads the country's name). It needs "Show public IP address" and steps out of the menu bar, keeping its place, while the country isn't known.
- The Public Address tile ends with which service answered and how long ago, and a Refresh link.
- Network: a VPN menu bar item, off until you add it: a closed lock while a VPN is connected, an open one, dimmed, while not. VoiceOver says "VPN connected" or "VPN not connected".
- Network options for the rates: turn off "Add up all interfaces" to count only the primary interface (Automatic, or an adapter you pick); choose the Units (Automatic, kB/s or MB/s) and Decimal places (Automatic, 0, 1 or 2) for the menu bar and the dropdown; show BSD names such as "Wi-Fi (en0)" in the Interfaces tile; and draw the traffic graph Centred (upload below download, as before) or Overlaid.
- The Network dropdown has a Processes tile: the five apps and processes moving the most data right now, with their download and upload rates. It is measured only while the dropdown is open.
- The Disk dropdown lists volumes in sections: Disks, Network Disks, Removable, and Not Mounted (attached volumes that aren't mounted, by name and size). Disk Options can hide removable and network disks and show those not mounted (hidden by default).
- Disk options: "Count purgeable space as free" (on, as before) can be turned off to count space macOS could clear as used; and Activity can show the read and write rates of each physical disk, named after its volumes, under the graph.
- Disk: Disks in the Menu Bar, on the Disk page, lists the startup disk and your other volumes with a switch each. Turn one on to give it its own menu bar item showing how full it is, in any style. A chosen disk that isn't connected keeps its name and its place, and comes back when it mounts.
- Disk: two menu bar items, off until you add them. Read and Write shows the read rate over the write rate on two lines, like Network's download and upload. Disk Activity shows two small dots: the top one fills while the disk is being read, the bottom one while it is written (VoiceOver says, for example, "Reading, not writing").
- Battery: Devices on the Battery page is now Batteries in the Menu Bar, one list with the Mac's own battery first (on a Mac with one), then your Bluetooth devices, each with a switch. Turning the Mac battery off takes all its menu bar items out; turning it on brings them back as they were.
- Battery: "Different look per power state" in Battery Options gives the Battery item a style each for Charging, On battery and Charged, for example a ring while charging and the value on battery. It is off by default.
- Battery: "AirPods as one item" in Battery Options shows an AirPods item's earbuds over its case on two lines (VoiceOver says, for example, "Earbuds 75%, case 40%"). While the case level isn't known it shows the lower earbud, as before, which is also what it shows with the option off, the default.
- Edit Dropdown… on each module's page: tick the sections the dropdown shows and drag them into the order you like (VoiceOver users have Move Up and Move Down), pick your own colours for its graphs and section titles, and choose the apps in its new Apps row. Changes apply when you click Save, to open dropdowns too; Reset puts back the standard layout. Disk's "Show removable disks", "Show network disks" and "Show disks not mounted" are the same switches as those sections.
- An Apps row at the bottom of the dropdowns: click an icon to open the app. CPU and Memory start with Activity Monitor and Disk with Disk Utility; add any app from Applications in Edit Dropdown.
- Pause monitoring: in Settings → General, or Pause Monitoring at the bottom of any dropdown. Values stop updating and no history is recorded; menu bar items keep their last values, dimmed, and dropdowns say "Paused". Nothing is sent or watched either: no public IP lookups, no watching for network changes, no process list in an open Network dropdown, and a module turned on while paused waits for resume. Resume the same way: everything carries on where it left off, keeping the public address and its country, with rates measured from the moment you resume. Gauge always starts monitoring when it opens.
- Hotkeys for the dropdowns: Edit Hotkey… on each module's page, or Settings → General → Hotkeys, records a shortcut that opens and closes that module's dropdown from any app (from its first item in the menu bar). While none of its items is shown the shortcut is left free for other apps. Shortcuts need ⌘, ⌃ or ⌥, or a function key. Gauge won't let two modules share one, and asks before taking a shortcut macOS already uses. None is set until you choose one, and a change applies when you click Save. Hotkeys work while monitoring is paused too, showing the last values.
- A Combined menu bar item, off until you switch it on under Combined in the Settings sidebar: one item that shows several readings side by side, to save room next to the notch. On its page, tick the readings to show (any style of any item, each with its own colour, width and text options), drag them into order and see a live preview. Its readings don't replace the modules' own items, and a module that is off is left out. Its dropdown stacks the first section of each module you choose (by default those it shows); click a module's name for its full dropdown. It can have its own hotkey, set on its page or in General → Hotkeys, which works while the item is shown.

### Changed

- The update interval is now an Update Frequency with four speeds: Very Slow (every 5 s), Slow (3 s), Medium (2 s) and Fast (1 s). Your earlier choice carries over: 1 s becomes Fast, 2 s Medium and 5 s Very Slow.
- The public address lookup no longer sends a User-Agent naming Gauge: the request carries nothing beyond what it needs.
- A module's warning, dropdown and device settings now sit under Options on its page. Menu Bar Order lists every item with its style, and items of a module that is off stay in it, dimmed.

## [1.0.0-beta.4] - 2026-12-08

### Added

- Settings → General lists every menu bar item under Menu Bar Order. Drag an item up or down: it follows the pointer, the others slide aside, and it settles where you let go. The menu bar and the Settings sidebar follow. Items that are off stay in the list, dimmed, and keep their place for when they are turned on. VoiceOver users can use the Move Left and Move Right actions.
- Bluetooth device batteries: AirPods, Magic Mouse, Magic Keyboard and Magic Trackpad. On the Battery page in Settings, turn a device's switch on to give it its own menu bar item, which shows its level (the lower earbud for AirPods) and disappears while the device is disconnected. Clicking it lists each earbud and the case. The Battery dropdown lists every connected device with its level. Devices turn red below a level you set, 20 % by default. Reading them needs no Bluetooth permission. On a Mac without a battery, the Battery page holds only the devices.

### Fixed

- Graphs no longer make Gauge's memory jump by about 200 MB on every update. A menu bar item in the Graph style did this all the time, and every dropdown did while open; they now stay near 30 MB and 45 MB. The menu bar graph, the dropdown graphs and the CPU core bars are drawn directly instead of with Swift Charts.
- The history popover no longer makes memory jump by about 200 MB each time its charts reload (every 10 seconds on 1 Hour, every minute on the longer ranges) or the range changes. Its charts are drawn directly too, so Gauge no longer uses Swift Charts anywhere. Time labels now fall on round times: quarter hours, every six hours, midnights.
- The Cores tile in the CPU dropdown shows each core as a bar rising from the bottom, as designed, instead of a small block floating at the core's load.
- Memory no longer creeps up in rare cases over a long run: history waiting for a disk write that never finishes is capped at 10 minutes, at most 32 Bluetooth devices are remembered (ones you chose or that are connected are always kept), and a hover popover removed while shown stops watching the keyboard.
- Opening a Gauge dropdown closes the one already open, so two are never open at once.
- The Settings window no longer leaves an empty band under the page name: its toolbar is 52 pt high, as in System Settings, instead of 66 pt. A line now always divides the toolbar from the page, and the first card sits 20 pt below it, the same as its side margins.

## [1.0.0-beta.3] - 2026-12-08

### Changed

- Releases are now signed with the Developer ID of WEED POS LLC and notarized by Apple. The first launch asks only whether to open an app downloaded from the internet, instead of needing Open Anyway in System Settings. macOS shows WEED POS LLC as Gauge's developer. After updating from an unsigned release, macOS may ask for Location access again.

### Security

- Release builds keep library validation on: the app and Sparkle are signed by the same team, so the `disable-library-validation` exception is now used only by local development builds.

## [1.0.0-beta.2] - 2026-12-08

### Changed

- The installer (`.dmg`) window now says "Drag Gauge to Applications", with an arrow from the Gauge icon to the Applications folder and a note on allowing Gauge on first launch.

### Fixed

- Releases: beta tags are now published as normal releases marked "latest", like 1.0.0-beta.1 after its fix, instead of as GitHub prereleases. The update feed only sees the latest release, so a prerelease made "Check for Updates" fail or miss the beta.

## [1.0.0-beta.1] - 2026-12-08

### Added

- Welcome window on first launch: choose which items go in the menu bar (CPU, Memory and Temperature are on to start with) and whether Gauge launches at login. Items this Mac can't read are greyed out. Settings → General → "Show Welcome window again" reopens it.
- Long-term history: every shown item records in the background, locally, at 2 s / 1 min / 5 min / 30 min resolution for 1 h / 24 h / 7 d / 30 d, keeping min, average and max. Rest the pointer on a dropdown's graph to show its history in a popover beside the dropdown (1 Hour, 24 Hours, 7 Days, 30 Days, with hover readouts and VoiceOver audio graphs). Settings → General → Keep history and Clear History. History is stored only on this Mac and adds no network access.
- Network: optional public IPv4 and IPv6 addresses with location and provider in the dropdown (Settings → Network → "Show public IP address", off by default). When on, opening the dropdown asks freeipapi.com, and api64.ipify.org for the IPv6 address only when freeipapi.com can't answer, and nothing else; clicking an address copies it, and its menu offers Copy Address and Refresh.
- Brand identity: app icon (layered Liquid Glass `.icon` for macOS 26 and later, asset-catalog icon as the macOS 14 and 15 fallback), README banner and a single-colour menu bar mark for the fallback status item.
- Repository foundation: MIT license, `GaugeKit` Swift package (Swift 6 mode, macOS 14+, Apple Silicon only) and an Xcode app target.
- `GaugeCore`: ring buffer, Foundation-based formatters, shared `Sampler`, `UserDefaults`-backed `SettingsStore`, `FeatureID`, `MenuBarStyle`, `SampleStatus`, `Log` and the `PrivilegedOperations` seam.
- `SystemKit`: SMC connection and value decoding, Apple Silicon HID temperature sensors (via `CPrivateHID`), per-core CPU ticks and per-process CPU times, and the `sensor-probe` command-line tool.
- `GaugeUI`: `Feature` protocol, `MenuBarItem`, sparkline, ring and bar meters.
- `CPUFeature` (`CPUMonitor`): CPU load, per-core load and top processes (the user's own processes; the popover says so), the reference feature template. Data appears as soon as an item or popover is shown.
- `GaugeFeatures`: the feature registry as a package product. The app links only `GaugeCore`, `GaugeUI` and `GaugeFeatures`, so adding a feature never edits the Xcode project; tests check that feature and menu bar item ids are unique.
- Menu bar app shell: one status item per enabled item, popover detail views and a System Settings-style settings window.
- No lockout: with every item hidden, a single Gauge menu bar icon offers Settings and Quit, and reopening the app from Finder or Spotlight opens Settings.
- String Catalogs per module (`GaugeUI`, `CPUFeature`), looked up with `bundle: .module`, including accessibility and chart labels.
- Lint configuration (`swift format`, SwiftLint with required doc comments on public symbols), `scripts/bootstrap.sh`, `scripts/lint.sh`, a GitHub Actions workflow (test, build, lint) and Dependabot for GitHub Actions and Swift packages.
- Native UI: the shared `MenuBarLabel` renders every menu bar item in five styles (Symbol & Value, Label & Value, Graph, Ring, Bar) in a fixed-width slot, and turns system red past an optional per-item `WarningRule` threshold.
- Native UI: shared dropdown parts in `GaugeUI` (`DropdownContainer`, `DropdownHeader`, `Tile`, `HistoryChart`, `MirroredChart`, `LegendRow`, `ProcessRow`, `MenuItemRow`, `GaugeColor`); dropdowns fit their content and scroll on small screens.
- Feature contract: `MenuBarItem` gains `summary`, `widestValueText`, `warningRule` and `formatThreshold`; `Feature` gains `menuItems`, and `settingsView` now supplies rows for the page's "Dropdown" group.
- CPU dropdown rebuilt as the reference feature, with chip name, user/system history, per-core bars, top processes, "Open Activity Monitor…" and options (`CPUPreferences`).
- Settings window follows System Settings: a page per item with a picture-tile Menu Bar Style picker, "Show in Menu Bar" and warning controls.
- Settings window drawn by the system on every supported macOS: a `NavigationSplitView` with the standard sidebar ("Off" badges on hidden items), a unified toolbar showing the page name, and grouped `Form` pages that start with an icon, name and one-line description, like System Settings.
- Settings parts in `GaugeUI`: `SettingsPicker` lays out a pop-up button row the same on every macOS. A feature's `settingsView` returns bare rows, which the app places in the page's "Dropdown" section.
- Loading spinners: while the first data is on its way (for example the first CPU sample, which is only a baseline), the dropdown header, tiles and legend show a small `LoadingIndicator` or stay empty instead of "—", derived with `LoadState`.
- The Ring menu bar style is 15 pt across, matching the neighbouring status bar icons.
- Contributor documentation: README, contributing guide, code of conduct, security policy, architecture, "adding a feature" and private API notes, and GitHub issue and pull request templates.
- Memory: used memory in the menu bar (red at critical pressure), and a Memory dropdown with a pressure graph, the App/Wired/Compressed breakdown, swap used and the top processes by memory.
- Sensors: hottest temperature and fan speed in the menu bar, and a Sensors dropdown.
- Network: download and upload rates in the menu bar, and a Network dropdown with a download/upload history, each Wi-Fi and Ethernet adapter (address, Wi-Fi signal, rate and channel) and this session's totals. The Wi-Fi network name is shown only after you turn on "Show Wi-Fi network name", which asks for Location permission.
- Disk menu bar item and dropdown (off by default).
- Battery: charge in the menu bar (red when low and not on power), and a Battery dropdown with a charge history, health, cycle count, temperature and power details. Shown by default only on Macs with a battery.
- Temperature unit (Celsius or Fahrenheit) in Settings → General.
- Added: Sparkle 2.10.1 update checks with consent on second launch; Settings → General → Updates; release workflow producing an unsigned .dmg and an EdDSA-signed appcast.

[Unreleased]: https://github.com/kevalgangani/gauge/compare/v2.3.2...HEAD
[2.3.2]: https://github.com/kevalgangani/gauge/compare/v2.3.1...v2.3.2
[2.3.1]: https://github.com/kevalgangani/gauge/compare/v2.3.0...v2.3.1
[2.3.0]: https://github.com/kevalgangani/gauge/compare/v2.2.0...v2.3.0
[2.2.0]: https://github.com/kevalgangani/gauge/compare/v2.1.1...v2.2.0
[2.1.1]: https://github.com/kevalgangani/gauge/compare/v2.1.0...v2.1.1
[2.1.0]: https://github.com/kevalgangani/gauge/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/kevalgangani/gauge/compare/v1.7.0...v2.0.0
[1.7.0]: https://github.com/kevalgangani/gauge/compare/v1.6.6...v1.7.0
[1.6.6]: https://github.com/kevalgangani/gauge/compare/v1.6.5...v1.6.6
[1.6.5]: https://github.com/kevalgangani/gauge/compare/v1.6.4...v1.6.5
[1.6.4]: https://github.com/kevalgangani/gauge/compare/v1.6.3...v1.6.4
[1.6.3]: https://github.com/kevalgangani/gauge/compare/v1.6.2...v1.6.3
[1.6.2]: https://github.com/kevalgangani/gauge/compare/v1.6.1...v1.6.2
[1.6.1]: https://github.com/kevalgangani/gauge/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/kevalgangani/gauge/compare/v1.5.1...v1.6.0
[1.5.1]: https://github.com/kevalgangani/gauge/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/kevalgangani/gauge/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/kevalgangani/gauge/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/kevalgangani/gauge/compare/v1.2.3...v1.3.0
[1.2.3]: https://github.com/kevalgangani/gauge/compare/v1.2.2...v1.2.3
[1.2.2]: https://github.com/kevalgangani/gauge/compare/v1.2.1...v1.2.2
[1.2.1]: https://github.com/kevalgangani/gauge/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/kevalgangani/gauge/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/kevalgangani/gauge/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/kevalgangani/gauge/compare/v1.0.0-beta.7...v1.0.0
[1.0.0-beta.7]: https://github.com/kevalgangani/gauge/compare/v1.0.0-beta.6...v1.0.0-beta.7
[1.0.0-beta.6]: https://github.com/kevalgangani/gauge/compare/v1.0.0-beta.5...v1.0.0-beta.6
[1.0.0-beta.5]: https://github.com/kevalgangani/gauge/compare/v1.0.0-beta.4...v1.0.0-beta.5
[1.0.0-beta.4]: https://github.com/kevalgangani/gauge/compare/v1.0.0-beta.3...v1.0.0-beta.4
[1.0.0-beta.3]: https://github.com/kevalgangani/gauge/compare/v1.0.0-beta.2...v1.0.0-beta.3
[1.0.0-beta.2]: https://github.com/kevalgangani/gauge/compare/v1.0.0-beta.1...v1.0.0-beta.2
[1.0.0-beta.1]: https://github.com/kevalgangani/gauge/releases/tag/v1.0.0-beta.1
