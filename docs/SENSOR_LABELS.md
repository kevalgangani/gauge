# Sensor labels

The Sensors dropdown names each temperature sensor ("CPU Die 3", "Battery 2", "SSD 1") and sorts it into a group (CPU, GPU, SoC, Memory, Storage, Battery). Apple publishes no list of sensor names, so the names come from a small table, `Packages/GaugeKit/Sources/SensorsFeature/Resources/SensorLabels.json`, which contributors extend one Mac model at a time.

This page explains the file's format, how to find and verify the keys on your own Mac, and the one rule that every entry must follow.

## The rule: only what you measured yourself

Every rule in `SensorLabels.json` must come from your own observation on real hardware, using the method below. **Do not copy labels, key lists or groupings from any other app**, from its bundles, preferences or decrypted data, or from tables published by such apps. Do not decrypt any app's sensor recipes. A pull request that adds labels must say which Mac model you measured and how you loaded each subsystem. Entries that can't be traced to a measurement will be removed.

## How the table is used

Gauge reads two kinds of sensors:

- **HID sensors** (`source: "hid"`), such as `PMU tdie1`, `PMU tdev3`, `gas gauge battery` and `NAND CH0 temp`. Their names are already readable and mostly the same across Apple Silicon Macs.
- **SMC keys** (`source: "smc"`), four-character codes such as `TB0T`. Gauge discovers every SMC key that starts with `T` and has a numeric type (`flt `, `ioft`, `sp78`). What each key measures differs between models.

For each raw name, Gauge tries the rules for the Mac's model identifier (`hw.model`, for example `Mac16,5`) first, then the generic rules. The first rule that matches wins. Then:

- A sensor no rule matches keeps its raw name and is listed under "Other", shown only in the row below the groups that lists the other sensors ("8 more sensors").
- **A model's entry is authoritative for SMC keys.** Once your model has an entry, SMC keys that none of its rules (or the generic rules) match are hidden. Without an entry, every SMC temperature key is listed under "Other". So add a model entry only once you have verified its keys, and list every key you want shown.
- Readings outside 1–150 °C are dropped. Duplicate HID names merge into the hottest reading.
- The menu bar's Temperature item shows the hottest sensor in the CPU, GPU and SoC groups.

## File format

```json
{
  "version": 1,
  "generic": [
    { "source": "hid", "match": "prefix", "pattern": "PMU tdie", "label": "CPU Die {n}", "category": "cpu" },
    { "source": "hid", "match": "exact", "pattern": "PMU tcal", "label": "", "category": "ignore" },
    { "source": "hid", "match": "prefix", "pattern": "NAND CH", "label": "SSD {n}", "category": "storage", "numberOffset": 1 }
  ],
  "models": {
    "Mac16,5": [
      { "source": "smc", "match": "exact", "pattern": "TB0T", "label": "Battery 1", "category": "battery" }
    ]
  }
}
```

| Field | Meaning |
|---|---|
| `version` | Always `1` for now. |
| `generic` | Rules for every Mac. Change these only when the rule holds across models. |
| `models` | Rules per model identifier, tried before the generic rules. |
| `source` | `"hid"` or `"smc"`. |
| `match` | `"exact"` (the raw name equals `pattern`) or `"prefix"` (the raw name starts with `pattern`). |
| `pattern` | The HID name or SMC key, or its start. |
| `label` | The name shown in the dropdown. It is a String Catalog key: add the same text to `Sources/SensorsFeature/Resources/Localizable.xcstrings`. `{n}` becomes the first run of digits after the pattern (plus `numberOffset`); with no digits, `{n}` and the space before it are dropped. |
| `category` | `cpu`, `gpu`, `soc`, `memory`, `storage`, `battery` or `other`, or `ignore` to hide the sensor. |
| `numberOffset` | Optional. Added to the number, for example `1` so that `NAND CH0` reads "SSD 1". |

## Finding and verifying keys on your Mac

You need the repository checked out and Xcode installed. The `sensor-probe` tool is part of the package.

1. **Find your model identifier.**
   ```sh
   sysctl -n hw.model
   ```
2. **List the HID sensors**, refreshing every 2 seconds:
   ```sh
   swift run --package-path Packages/GaugeKit sensor-probe -t -w 2
   ```
   HID names are usually self-explanatory. Check that each one behaves as its name says before you add or change a generic rule.
3. **List the SMC temperature keys** in a second Terminal window, also every 2 seconds:
   ```sh
   swift run --package-path Packages/GaugeKit sensor-probe -p T -w 2
   ```
   Add `-c` for CSV output, which is easier to save and compare. Let the Mac sit idle for a few minutes first and save a baseline.
4. **Load one subsystem at a time** and watch which keys rise and fall with the load. Let the Mac cool back to the baseline between subsystems.
   - **CPU:** run `yes > /dev/null` once per core (stop with `killall yes`). CPU die keys climb within seconds and drop when you stop.
   - **GPU:** run something GPU-bound and nothing else: a Metal benchmark, a 3D game, or a WebGL demo in Safari. Watch for keys that climb with the GPU load while the CPU stays mostly idle. GPU keys are the ones Gauge most needs and has not verified yet on most models.
   - **Memory:** memory temperature follows overall load and is hard to isolate. Add a memory key only if it clearly tracks a memory-heavy workload more than the CPU and GPU keys do.
   - **Storage:** copy a large file to and from the internal SSD (for example with `dd`). The HID `NAND CH` sensors should warm; look for SMC keys that move with them.
   - **Battery:** compare candidate keys with the HID `gas gauge battery` reading. They should agree within a degree or two and change together while charging.
5. **Keep a key only if it tracks the load you applied**, and does so again when you repeat the test. Leave out keys you can't explain; Gauge hides them once your model has an entry.
6. **Add the rules** under your model identifier in `SensorLabels.json`, and any new label text to the String Catalog, with a comment for translators. The checks also ask for its translations; leave them to us if you can't write them.
7. **Check the result.** Run `scripts/test-package.sh --filter SensorsFeatureTests`, then build Gauge and open the Sensors dropdown. The Temperatures section shows one average per group; in the group rows and the row of other sensors, every sensor should have a name and sit in the right group, and nothing you meant to hide should appear.
8. **Open a pull request** that states the model identifier, the macOS version, and which load you used to verify each key.
