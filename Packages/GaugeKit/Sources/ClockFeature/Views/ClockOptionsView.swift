import GaugeUI
import SwiftUI

/// The local time's options: what the menu bar shows of it, and seconds.
struct ClockOptionsView: View {
    let model: ClockModel
    @Bindable var preferences: ClockPreferences
    let place: ClockPlace

    var body: some View {
        SettingsPicker(selection: $preferences.format) {
            ForEach(ClockFormat.allCases, id: \.self) { format in
                Text(verbatim: example(format)).tag(format)
            }
        } label: {
            Text("Format", bundle: .module)
        }
        Toggle(isOn: $preferences.showsSeconds) {
            Text("Show seconds", bundle: .module)
        }
    }

    /// The time now in `format`, as the menu bar would show it.
    private func example(_ format: ClockFormat) -> String {
        WorldClock.timeText(
            model.now, format: format, showsSeconds: preferences.showsSeconds, timeZone: place.timeZone,
            calendar: place.calendar, locale: place.locale)
    }
}
