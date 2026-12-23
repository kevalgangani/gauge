import GaugeUI
import SwiftUI

/// The Options tab: the world clocks, with the search that fills them, and the calendar's week.
struct ClockWorldClocksSettings: View {
    /// Where the search stands; tests look into it.
    @State var finder = CityFinder()
    let model: ClockModel
    @Bindable var preferences: ClockPreferences
    let place: ClockPlace
    var load: CityLoad = { CitySearch.load(locale: $0, now: $1) }

    var body: some View {
        let cities = ClockCity.known(preferences.cities, locale: place.locale)
        Section {
            if !cities.isEmpty { list(cities) }
            addButton
                // Read as soon as the list is in view, and given up with it.
                .task { await finder.load(with: load, locale: place.locale, now: model.now) }
        } header: {
            Text("World clocks", bundle: .module)
        } footer: {
            if !cities.isEmpty {
                Text("Click a city to change it. Drag to change their order in the dropdown.", bundle: .module)
                    .foregroundStyle(.secondary)
            }
        }
        Section {
            weekStart
        } header: {
            Text("Calendar", bundle: .module)
        }
    }

    private func list(_ cities: [ClockCity]) -> some View {
        let byID = Dictionary(cities.map { ($0.id, $0) }) { first, _ in first }
        return ReorderableList(
            ids: cities.map(\.id), onMove: preferences.move(city:to:), onRemove: preferences.remove(city:),
            name: { Text(verbatim: byID[$0]?.name ?? "") },
            row: { id in
                if let city = byID[id] { row(city) }
            })
    }

    private func row(_ city: ClockCity) -> some View {
        HStack(spacing: 8) {
            Button {
                open(.replacing(city.id))
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: city.name)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(Text("Change City", bundle: .module))
            .popover(isPresented: isOpen(.replacing(city.id)), arrowEdge: .bottom) { search }
            // By the minute also while the clock is off and nothing ticks.
            TimelineView(.everyMinute) { _ in
                HStack(spacing: 8) {
                    Text(
                        verbatim: WorldClock.offsetText(
                            of: city.timeZone, from: place.timeZone, at: model.now, locale: place.locale))
                    Spacer(minLength: 0)
                    Text(
                        verbatim: WorldClock.timeText(
                            model.now, timeZone: city.timeZone, calendar: place.calendar, locale: place.locale)
                    )
                    .monospacedDigit()
                    .fixedSize()
                }
                .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
    }

    private var addButton: some View {
        Button {
            open(.end)
        } label: {
            Label {
                Text("Add City", bundle: .module)
            } icon: {
                Image(systemName: "plus")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .popover(isPresented: isOpen(.end), arrowEdge: .bottom) { search }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What both popovers show.
    var search: some View {
        CitySearchView(
            finder: finder, model: model, place: place, pick: { finder.pick($0, into: preferences) },
            close: finder.close)
    }

    private var weekStart: some View {
        var calendar = place.calendar
        calendar.locale = place.locale
        let names = calendar.standaloneWeekdaySymbols
        let day = Binding(
            get: { preferences.chosenFirstWeekday(in: place.calendar) },
            set: { preferences.chooseFirstWeekday($0, in: place.calendar) })
        return SettingsPicker(selection: day) {
            ForEach(Array(names.enumerated()), id: \.offset) { index, name in
                Text(verbatim: name.prefix(1).uppercased(with: place.locale) + name.dropFirst()).tag(index + 1)
            }
        } label: {
            Text("First day of the week", bundle: .module)
        }
    }

    private func isOpen(_ wanted: CityTarget) -> Binding<Bool> {
        Binding(
            get: { finder.target == wanted },
            set: { if !$0, finder.target == wanted { finder.close() } })
    }

    private func open(_ target: CityTarget) {
        finder.open(target, added: preferences.cities)
    }
}
