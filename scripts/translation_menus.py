"""The menus, pickers and lists whose choices must not share a name in any language.

Each entry is a name and its choices as (catalog, key), with the catalog's short name from
translations.module(). A test fails when a key here isn't in its catalog any more; add the choices of a
new menu here.
"""


def _of(module, *keys):
    return [(module, key) for key in keys]


MENUS = [
    ("the sidebar", _of("App", "General", "Combined", "App Switcher", "About") + [
        ("CPUFeature", "CPU"), ("GPUFeature", "GPU"), ("MemoryFeature", "Memory"), ("DiskFeature", "Disk"),
        ("BatteryFeature", "Battery"), ("NetworkFeature", "Network"), ("BluetoothFeature", "Bluetooth"),
        ("SensorsFeature", "Sensors"), ("SoundFeature", "Sound"), ("ClockFeature", "Clock"),
        ("KeepAwakeFeature", "Keep Awake"), ("App", "Clipboard")]),
    ("a page's tabs", _of("App", "Menu Bar", "Dropdown", "Alerts", "Options")),
    ("the menu of a menu bar item", _of(
        "App", "Edit Dropdown", "Change Style", "Pause Monitoring", "Resume Monitoring", "Gauge Settings",
        "Quit Gauge")),
    ("Colour", _of("App", "Automatic", "Custom")),
    ("Text size", _of("App", "Small", "text.size.regular")),
    ("Weight", _of("App", "text.weight.regular", "text.weight.medium", "Semibold")),
    ("a graph's Width", _of("App", "graph.width.narrow", "graph.width.regular", "graph.width.wide")),
    ("a gap's Width", _of("App", "gap.width.narrow", "gap.width.regular", "gap.width.wide")),
    ("Temperature unit", _of("App", "Celsius", "Fahrenheit")),
    ("Update frequency", _of("App", "Fast", "frequency.medium", "Slow", "Very Slow")),
    ("menu bar styles", _of(
        "GaugeUI", "Text", "Ring", "Bar", "Graph", "Histogram", "Stack", "Symbol & Value", "Label & Value")),
    ("Time range", _of("GaugeUI", "Last hour", "Last 24 hours", "Last 7 days", "Last 30 days")),
    ("a process's menu", _of("GaugeUI", "Quit…", "Force Quit…", "Open Activity Monitor", "Show in Finder")),
    ("the groups of temperature sensors", _of(
        "SensorsFeature", "CPU", "GPU", "SoC", "Memory", "Storage", "Battery", "Other")),
    ("Disks show", _of("DiskFeature", "Used", "Free Space")),
    ("Activity", _of("DiskFeature", "Total", "Per Disk")),
    ("Battery's Menu bar shows", _of("BatteryFeature", "Charge", "Time Remaining")),
    ("Count speed on", _of("NetworkFeature", "speedScope.automatic", "All adapters")),
    ("the network's Units", _of("NetworkFeature", "units.automatic", "Automatic (bits)")),
    ("the network's Graph", _of("NetworkFeature", "Centred", "Overlaid")),
    ("a clock's Look", _of("ClockFeature", "Day Ring", "Day and Night", "Clock Face")),
    ("Minimized windows", _of("SwitcherFeature", "By Last Use", "At the End", "Not at All")),
    ("Apps without a window", _of("SwitcherFeature", "windowlessApps.none", "Finder", "All")),
    ("Open on the display", _of(
        "SwitcherFeature", "With the pointer", "Main display", "With the window in use")),
    ("the switcher's Size", _of("SwitcherFeature", "Small", "Normal", "Large", "Extra Large")),
    ("a single app's rule", _of("SwitcherFeature", "Always listed", "Only with a window", "Never listed")),
    ("the switcher's Layout", _of(
        "SwitcherFeature", "Pictures of Windows", "App Icons and Pictures", "App Icons and Titles")),
    ("an app's sound menu", _of(
        "SoundFeature", "Pin to Top", "Unpin", "Hide from List", "Reset to 100% and Default Output")),
    ("Copy Text's menu", _of(
        "CopyTextFeature", "Copy Text", "Capture Area", "Capture Window", "Capture Full Screen", "Clear")),
    ("Keep Awake's times", _of(
        "KeepAwakeFeature", "30 Minutes", "1 Hour", "2 Hours", "5 Hours", "Until I Turn It Off")),
    ("Clipboard's tabs", _of("ClipboardFeature", "General", "Links", "Collections", "Privacy")),
    ("Clipboard's lists", _of("ClipboardFeature", "History", "Pinned", "Queue")),
    ("Clipboard's kinds", _of("ClipboardFeature", "All Types", "Text", "Links", "Images", "Files", "Colors")),
    ("Keep items for", _of("ClipboardFeature", "1 day", "1 week", "1 month", "3 months", "Forever")),
    ("Between several items, put", _of("ClipboardFeature", "A new line", "A space", "A comma", "Nothing")),
    ("Text that looks like a password", _of("ClipboardFeature", "Hide in history", "Don't save", "Save as usual")),
    ("a collection's Color", _of(
        "ClipboardFeature", "Blue", "Green", "Yellow", "Orange", "Red", "Pink", "Purple", "Mint")),
]
