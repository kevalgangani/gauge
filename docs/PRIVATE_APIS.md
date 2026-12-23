# Private and undocumented APIs

Gauge reads hardware sensors, and Apple provides no public API for some of them. This file lists every private or undocumented interface the project uses. A pull request that adds another one must add an entry here (the PR checklist asks for it).

Rules for any such API:

- Isolate it in `SystemKit`, and look private symbols up with `dlsym` so a macOS without them still launches. No other module may import `IOKit` or `CPrivateHID`.
- It must fail gracefully: return an empty result or throw a typed error, never crash.
- Prefer a public API whenever one exists.

## IOHIDEventSystem temperature events (partly private)

**What.** Four functions exported by `IOKit.framework` but missing from the public SDK headers:

| Symbol | Status | Used for |
|---|---|---|
| `IOHIDEventSystemClientCreate` | private | creating a full event system client |
| `IOHIDEventSystemClientSetMatching` | private | limiting services to temperature sensors |
| `IOHIDServiceClientCopyEvent`, `IOHIDEventRef` | private | reading a sensor's current event |
| `IOHIDEventGetFloatValue` | private | reading the temperature from the event |

Everything else is public SDK API from `<IOKit/hidsystem/IOHIDEventSystemClient.h>` and `<IOKit/hidsystem/IOHIDServiceClient.h>`: the `IOHIDEventSystemClientRef` and `IOHIDServiceClientRef` types, `IOHIDEventSystemClientCopyServices` and `IOHIDServiceClientCopyProperty`.

The public `IOHIDEventSystemClientCreateSimpleClient` was tried as a replacement for the private create (December 2026, macOS 27.2.1, M4 Max): it lists 46 temperature services (`IOHIDServiceClientConformsTo(service, 0xff00, 5)`), but `IOHIDServiceClientCopyEvent` returns no event for any of them, so `sensor-probe --hid` printed 0 sensors instead of 45. Gauge therefore keeps the private create.

**Why.** On Apple Silicon, die and board temperatures are exposed as HID temperature services (usage page `0xff00`, usage `5`). No public API or maintained library provides their values.

**Where.**

- `Packages/GaugeKit/Sources/SystemKit/HID/HIDSensors.swift` (`HIDSensors.temperatures()`) looks the private symbols up with `dlsym` at first use (`HIDCalls`) and is the only caller. The created client and copied events are taken as retained, so Swift ARC releases them. `IOHIDEventSystemClientSetMatching` reports no result.
- `Packages/GaugeKit/Sources/CPrivateHID/include/CPrivateHID.h` declares nothing any more; it only pins the build to Apple Silicon.

**If Apple removes or changes it.** If a symbol disappears, `dlsym` finds nothing and `HIDSensors.temperatures()` returns an empty array; the app still launches. If the API merely stops returning data, `HIDSensors.temperatures()` returns an empty array (no client, no services, or no events) and temperature sensors are hidden. Nothing crashes. Features that depend on temperatures must treat an empty list as "no sensors".

## AppleSMC user client (undocumented)

**What.** The System Management Controller, reached by opening the `AppleSMC` IOKit service and calling its struct method with key-info and read-key commands. The interface is undocumented but has been stable for many years and is widely used by monitoring tools.

**Why.** Fan speeds, many temperatures and what the whole Mac draws right now (key `PSTR`, see [Whole-Mac power](#whole-mac-power-undocumented-smc-key-and-registry-key)) are only available through SMC keys.

**Where.** `Packages/GaugeKit/Sources/SystemKit/SMC/` (`SMCConnection`, `SMCParam`, `SMCKey`, `SMCValue`, `SMCValueDecoder`). It uses the public IOKit calls `IOServiceOpen` and `IOConnectCallStructMethod` with an undocumented struct layout.

**Read-only.** Gauge only reads keys (key count, key at index, key info, read). It never writes SMC keys.

**If it changes.** Opening the connection or reading a key throws a `SystemKitError`; callers keep their last good value and report `.unavailable`.

## Bluetooth accessory batteries (undocumented)

**What.** Two undocumented sources, read without any private symbol or Bluetooth permission:

- The IORegistry properties `BatteryPercent`, `DeviceAddress` and `Product` of `AppleDeviceManagementHIDEventService` services, read with the public `IOServiceGetMatchingServices` and `IORegistryEntryCreateCFProperties`. Apple keyboards, mice and trackpads report their level there while connected.
- The JSON printed by `/usr/sbin/system_profiler SPBluetoothDataType -json`: the `device_connected` list, each device's `device_address` and `device_minorType`, and for AirPods `device_batteryLevelLeft`, `…Right`, `…Case` and `…Main` as strings such as `"61%"`.

**Why.** No public API reports Bluetooth accessory batteries. `IOBluetooth` and Core Bluetooth would need Bluetooth permission, which Gauge doesn't ask for.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Bluetooth/AccessoryBatteries.swift` (IORegistry) and `BluetoothReport.swift` (runs `system_profiler` with a 5 s timeout, at most every 30 s, never on the main actor or the sampler's tick). `Packages/GaugeKit/Sources/BatteryFeature/Reader/DeviceBatteryParser.swift` merges the two by address and ignores unknown keys. `Packages/GaugeKit/Sources/SoundFeature/Reader/BluetoothOutputKinds.swift` reads `device_minorType`, from `device_connected` and `device_not_connected`, once for each Bluetooth output that is played through, to tell headphones from speakers; without it, Sound goes by the device's name.

**If it changes.** A missing property skips that accessory. A report that fails, times out or doesn't parse is dropped: accessories stay, with their remembered names, and AirPods disappear until a report works. Nothing crashes.

## Battery maximum capacity (undocumented report key)

**What.** `sppower_battery_health_info` → `sppower_battery_health_maximum_capacity`, a string such as `"89%"`, in the JSON printed by `/usr/sbin/system_profiler SPPowerDataType -json`. The tool is documented (`man system_profiler`); its keys are not. It takes about 0.15 s and needs no permission (checked December 2026, macOS 27.3, M4 Max).

**Why.** It is the Maximum Capacity System Settings shows, and no public API gives it. It can't be worked out from the battery's registry record: macOS smooths its figure, so this Mac showed 89% both at `NominalChargeCapacity` ÷ `DesignCapacity` = 88.9% and, 16 days later, at 90.0%.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Power/PowerReport.swift` runs it with `BluetoothReport`'s runner (5 s timeout) when Battery starts and when its dropdown opens, at most once an hour, never on the main actor or the sampler's tick. The report also holds the battery's serial number, which Gauge doesn't read or log.

**If it changes.** The Health tile shows the quotient above, rounded down, as before macOS's figure is first read. Nothing crashes.

## Whole-Mac power (undocumented SMC key and registry key)

**What.** What the whole Mac draws, whether from the adapter or the battery. No private symbol and no permission are involved. Two sources, checked in December 2026 on macOS 27.3, M4 Max:

- The SMC key `PSTR`, in watts (type `flt `, 4 bytes), read with every battery sample. The SMC gives a new figure about once a second and follows a change in load after 2 to 3 seconds. It is restless: under a steady load of four busy cores, single seconds ranged from 24 to 34 W. The Power tile therefore shows the average of the last 5 seconds (`BatteryModel.systemWattsWindow`, which says why). One read takes 0.2 ms, of which 0.02 ms is processor time.
- `PowerTelemetryData` → `SystemLoad` in the `AppleSmartBattery` entry of the IOKit registry, in milliwatts, the fallback when `PSTR` is missing or implausible. It is read with the public `IORegistryEntryCreateCFProperties` along with the battery's other properties. It is one momentary reading that macOS replaces about once a minute, so it can be up to a minute old.

The two are the same measurement: when the record changed, `SystemLoad` equalled `PSTR` at that second (13,430 mW against 13.4 W and 16,774 mW against 16.8 W). What it covers was worked out from the record:

- On the adapter with the battery idle, `SystemLoad` equals `SystemPowerIn` in the same dictionary.
- While the battery charges, or the Mac runs on it, it still counts only what the Mac itself uses. The running totals in the dictionary show it: `AccumulatedSystemLoad` was exactly `AccumulatedSystemPowerIn` − `AccumulatedBatteryPower` (into the battery) − `AccumulatedBatteryDischarge` (out of it, negative), over 69,000 readings of which 183 were taken while charging and 2 on battery. It has not been watched live on battery.

**Why.** No public API reports the Mac's power use. The battery's own voltage and current give it only on battery power.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Power/SmartBattery.swift` (`SmartBattery.smcSystemWatts(_:)` and `SmartBatteryProperties.systemWatts`), shown as This Mac in the Battery dropdown's Power tile.

**If it changes.** A missing value, one that isn't a number, or one outside 0.5 to 300 W (`SmartBattery.plausibleSystemWatts`, which says why) counts as no reading. Without `PSTR` the row shows `SystemLoad`; without either it is hidden. Nothing crashes.

## Process energy counters (undocumented meaning)

**What.** `ri_energy_nj` in `rusage_info_v6`, from `proc_pid_rusage`. The call and the field are in the public headers (`libproc.h`, `sys/resource.h`, the macOS 14 SDK included, at the same place in the structure), but nothing says what the number covers. Measured in December 2026 on macOS 27.3, M4 Max, with processes started for the purpose:

| Process | `ri_energy_nj` | `ri_billed_energy` | Whole Mac (`PSTR`), extra |
|---|---|---|---|
| 1 busy thread | 3.8 W | 0 | 10.6 W |
| 2 busy threads | 6.9 W | 0 | 12.3 W |
| 4 busy threads | 10.2 W | 0 | 12.8 W |
| 8 busy threads | 18.7 W | 0 | 23.6 W |
| 4 threads at background priority | 4.0 W | 0 | 8.7 W |
| Graphics processor kept busy through Metal | 0.006 W | 0 | not measured |

- `ri_energy_nj` is the energy the processor cores used for the process since it started, in nanojoules. It leaves out graphics, and the memory and shared parts of the chip that a busy core also wakes, so it is always less than what the process costs the whole Mac. The energy used by child processes is counted only in their own counters. The Neural Engine and the video engines were not measured.
- `ri_billed_energy`, which `rusage_info_v4` has too, is what other processes used on this one's behalf: it grows for apps that ask system services for work, while `ri_serviced_energy` grows for those services. It leaves out the process's own work, so it can't rank processes.

**Why.** No public API reports the energy a process uses in a documented unit.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Mach/ProcessEnergy.swift` (`Processes.energy()`), called by `SystemEnergyReader` in `BatteryFeature` while the Battery dropdown is open, never on the main actor. Without privileges it answers only for the user's own processes; the Energy Use tile says so, and that it covers the processor only.

**If it changes.** If the call fails or every counter reads 0, as it may in a virtual machine, the tile shows "—". Nothing crashes.

## GPU utilisation (undocumented registry keys)

**What.** The `PerformanceStatistics` dictionary property of `IOAccelerator` services in the IOKit registry, read with the public `IOServiceGetMatchingServices`, `IOServiceMatching("IOAccelerator")` and `IORegistryEntryCreateCFProperty`. Gauge reads its `Device Utilization %` value (required) and `Renderer Utilization %` and `Tiler Utilization %` (when present), plus the accelerator's `model` (for example "Apple M4 Max") and `gpu-core-count` properties. No private symbol and no permission are involved. On an M4 Max (December 2026, macOS 27.2) all of them sit on the one `AGXAcceleratorG16X` entry; `Device Utilization %` read 0 at idle and 98–99 under a Metal compute load (renderer 88–89, tiler 7–9), and fell back to 0 when it ended.

**Why.** No public API reports how busy the GPU is. Metal exposes per-command-buffer timings of the app's own work, not system-wide utilisation.

**Where.** `Packages/GaugeKit/Sources/SystemKit/GPU/GPUStatistics.swift` (`GPURegistry.read()`), called by `SystemGPUReader` in `CPUFeature`. Parsing is a pure function (`GPURegistry.statistics(from:)`) that ignores values of the wrong type, rejects non-finite numbers, clamps percentages to 0…100, and, if several accelerators report statistics, takes the busiest (the first of equally busy ones).

**If it changes.** If no accelerator has a numeric `Device Utilization %`, `GPURegistry.read()` returns `nil`: the GPU item, the CPU dropdown's GPU tile and the GPU history chart are not offered (the CPU feature asks once, when its items are first built). A missing model or core count only shortens the tile's context line. Nothing crashes.

## Per-process network traffic (nettop output)

**What.** The CSV printed by `/usr/bin/nettop -P -n -L 2 -J bytes_in,bytes_out -x -t external -d -s 1`. The flags are documented in `man nettop`; the CSV layout is not: a header line `,bytes_in,bytes_out,` before each sample, then one `name.pid,bytes_in,bytes_out,` row per process, the name cut to 15 characters by the kernel. With `-d` the second sample holds the change over one second. It needs no privilege and lists every user's processes (checked December 2026, macOS 27.2).

**Why.** No public API reports network traffic per process; the kernel's socket statistics behind nettop are reached through a private framework, which Gauge doesn't use.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Network/NetworkProcessReport.swift` runs it with `BluetoothReport`'s runner (5 s timeout, then terminate and, a second later, SIGKILL), only while the Network dropdown is open, never on the main actor. `Packages/GaugeKit/Sources/NetworkFeature/Reader/NetworkProcessReading.swift` (`NettopParser`) reads the last sample, taking the two numbers from the right and the pid after the last dot, so names with commas or dots survive.

**If it changes.** Rows that don't parse are skipped; output that doesn't parse gives an empty list ("No network activity"). A run that fails or times out keeps the last list, dimmed, then shows "—". Nothing crashes.

## APFS volume roles (undocumented registry key)

**What.** The `Role` property of an APFS volume's `IOMedia` entry in the IOKit registry, an array of strings such as `("System")`, `("Data")`, `("Preboot")`, `("Recovery")`, `("VM")`, `("Update")`, `("xART")` or `("Hardware")`, read with the public `DADiskCopyIOMedia` and `IORegistryEntryCreateCFProperty`. Volumes the user creates have none. No private symbol and no permission are involved (checked December 2026, macOS 27.2, M4 Max).

**Why.** Disk Arbitration lists the system's own APFS volumes (the sealed System volume, Recovery, Update…) as mountable but unmounted. The Disk dropdown's Not Mounted section would otherwise list them; no public API says which volumes macOS keeps unmounted on purpose.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Storage/DiskArbitrationInventory.swift` reads it in the Disk Arbitration callbacks into `DiskDescription.apfsRoles`; `VolumeList.unmounted(_:)` in `DiskFeature` leaves out volumes with any role.

**If it changes.** A missing or unreadable property reads as no role, so system volumes would show under Not Mounted (off by default). Nothing crashes.

## Probing

`swift run --package-path Packages/GaugeKit sensor-probe` lists SMC keys with their type and value, and `--hid` lists the HID temperature sensors.

## responsibility_get_pid_responsible_for_pid (private)

**What.** A `libsystem` function that returns the process macOS holds responsible for another one: the app for its helpers and XPC services. Activity Monitor groups processes the same way.

**Why.** The Sound mixer lists apps playing audio, but much audio plays from helpers: Chrome's audio service, and the WebKit processes that work for Safari, Mail or an app's web view. Some of these aren't running applications and don't sit inside their app's bundle, so neither `NSRunningApplication` nor the executable's path says whose they are.

The process lists in CPU, Memory, Network and Battery add an app's helpers to its row, and have the same problem with WebKit processes and macOS's other XPC services. They also use the answer the other way round: a tool inside an app's bundle that another app is responsible for, such as Xcode's compiler run from Terminal, isn't counted as that app.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Audio/ProcessOwner.swift` (`ProcessOwner.responsiblePID(for:)`) looks the symbol up with `dlsym` at first use. It has three callers: `SystemAppAudio.identity(of:)` in the Sound module; `DiskUser.find(_:)` in the Disk module, which names the app using a disk that couldn't be ejected; and `SystemProcessInspector` (`SystemKit/Processes`), which `ProcessDirectory` asks once per process, off the main thread and only while a dropdown with a process list is open. The process lists ask only about XPC services under `/System` and executables inside an app's bundle.

**If Apple removes or changes it.** `dlsym` finds nothing and `responsiblePID(for:)` returns nil, so the mixer finds an app only among a process's parents. Chrome's helpers still resolve that way; WebKit's processes, which `launchd` starts, are then counted under Other Audio. In the process lists, helpers inside an app's bundle are still added to it, WebKit processes get their own rows, and Xcode's tools always count as Xcode. The Disk dropdown would name some helpers by their own name instead of their app's.

## IOAVServiceCreateWithService, IOAVServiceReadI2C, IOAVServiceWriteI2C (private)

**What.** IOKit functions that open an external display's DisplayPort/HDMI link (its `DCPAVServiceProxy` registry entry) on Apple silicon and send DDC/CI messages over its I2C channel. The display's product name comes from the public `DisplayAttributes` property of its `AppleCLCD2` entry.

**Why.** Many monitors play sound through their own speakers, but macOS has no volume control for them, so the Sound dropdown's slider and the menu bar volume would be stuck. DDC/CI's "Audio speaker volume" (VCP 0x62) sets the monitor's own level. No public API reaches the display's DDC channel on Apple silicon.

**Where.** `Packages/GaugeKit/Sources/SystemKit/Display/DisplaySpeakers.swift` looks the symbols up with `dlsym` at first use; `SystemSoundHardware.displayVolume(_:)` and `setDisplayVolume(_:_:)` in the Sound module are the only callers, and only for an HDMI, DisplayPort or Thunderbolt output that has no volume control of its own.

**If Apple removes or changes them.** `dlsym` finds nothing and no display speakers are found, so such an output shows no volume, as before. A display that doesn't answer DDC is treated the same way. Nothing crashes.

## Window server calls for the App Switcher (private)

**What.** `CGSMainConnectionID`, `CGSCopySpacesForWindows`, `CGSCopyManagedDisplaySpaces`, `_SLPSSetFrontProcessWithOptions`, `SLPSPostEventRecordTo`, `GetProcessForPID`, `CGSSetSymbolicHotKeyEnabled`, `CGSIsSymbolicHotKeyEnabled`, `CGSGetSymbolicHotKeyValue` and `CGSHWCaptureWindowList` from SkyLight and CoreGraphics, and `_AXUIElementGetWindow` from the Accessibility framework.

**Why.**
- `_AXUIElementGetWindow` matches an app's Accessibility windows to the window server's list, so dialogs, sheets and panels can be told from real windows.
- The Spaces calls tell which windows are on another desktop or a fullscreen app's Space, and how far away that Space is.
- `_SLPSSetFrontProcessWithOptions` and `SLPSPostEventRecordTo` bring one window forward, as a click on it does, without bringing the app's other windows along. The public `activate` calls only raise a whole app.
- The symbolic hotkey calls turn macOS's own ⌘Tab and ⌘` off while Gauge's switcher uses those keys (macOS handles them before any app sees them), give them back when it stops, and read the person's "Move left/right a space" shortcuts, which Gauge presses (`SpaceTraveller`) to reach a window's Space when macOS doesn't go there by itself.
- `CGSHWCaptureWindowList` takes pictures of windows that are minimized, covered or on another Space, which the public capture calls can't.

**Where.** `Packages/GaugeKit/Sources/SwitcherFeature/System/WindowServer.swift` looks every symbol up with `dlsym` at first use. Only the App Switcher calls it, and only while it is turned on in Settings. Which macOS shortcuts were turned off is saved before they are, and any a crash left off are turned back on at the next launch.

**If Apple removes or changes them.** `dlsym` finds nothing and each call reports that it can't help: windows are matched by the window server's list alone, Space marks are skipped, reaching a window on another Space is left to macOS, windows come forward through the public activation calls (with their app's other windows), cards show app icons instead of pictures, and macOS's own ⌘Tab stays on. Nothing crashes.

