import AppKit
import GaugeUI
import SwiftUI

/// The search for a city: a field and what it finds, each with its country, zone and time.
struct CitySearchView: View {
    let finder: CityFinder
    let model: ClockModel
    let place: ClockPlace
    /// Called with the zone of the chosen city.
    let pick: (String) -> Void
    let close: () -> Void
    /// Speaks through VoiceOver, which stays on the field while the arrows go down the list.
    var announce: @MainActor (String) -> Void = { AccessibilityNotification.Announcement($0).post() }

    @State private var listHeight: CGFloat = 0

    private static let width: CGFloat = 390
    /// The list scrolls beyond this.
    private static let maxListHeight: CGFloat = 340

    var body: some View {
        @Bindable var finder = finder
        VStack(spacing: 8) {
            CitySearchField(
                text: $finder.query, move: move(by:),
                submit: { if let result = finder.selected { pick(result.id) } }, cancel: close)
            if !finder.results.isEmpty {
                list
            } else if finder.isStillLoading {
                LoadingIndicator().frame(height: 16)
            } else if finder.saysNothingFound {
                Text(CitySearch.noResultText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }
        }
        .padding(10)
        .frame(width: Self.width)
        .onChange(of: finder.saysNothingFound) { _, nothing in
            if nothing { announce(String(localized: CitySearch.noResultText)) }
        }
    }

    private func move(by step: Int) {
        guard let result = finder.move(by: step) else { return }
        guard let country = result.country else { return announce(result.name) }
        announce(String(localized: "\(result.name), \(country)", bundle: .module, locale: place.locale))
    }

    private var list: some View {
        let firstOfMore = finder.results.first { $0.isMore }?.id
        return ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(finder.results) { result in
                        if result.id == firstOfMore { moreTitle }
                        row(result).id(result.id)
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
            }
            // As tall as the results, so there is no empty space under them.
            .frame(height: min(listHeight, Self.maxListHeight))
            .onChange(of: finder.keyboardMoves) {
                if let id = finder.selected?.id { scroll.scrollTo(id) }
            }
            .onChange(of: finder.query) {
                if let id = finder.results.first?.id { scroll.scrollTo(id, anchor: .top) }
            }
        }
    }

    private var moreTitle: some View {
        Text(CitySearch.moreCitiesTitle)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 8, leading: 8, bottom: 2, trailing: 8))
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ result: CitySearchResult) -> some View {
        let isSelected = result.id == finder.selected?.id
        let selectedText = Color(nsColor: .alternateSelectedControlTextColor)
        return Button {
            pick(result.id)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: result.name).font(.body.weight(.semibold))
                    Text(verbatim: placeLine(result)).font(.subheadline).opacity(0.75)
                }
                Spacer(minLength: 8)
                if result.isAdded {
                    Image(systemName: "checkmark")
                        .accessibilityLabel(Text("Added", bundle: .module))
                }
                VStack(alignment: .trailing, spacing: 1) {
                    Text(verbatim: time(in: result.timeZone)).monospacedDigit()
                    Text(verbatim: difference(of: result.timeZone)).font(.subheadline).opacity(0.75)
                }
                .fixedSize()
            }
            .lineLimit(1)
            .foregroundStyle(isSelected ? selectedText : .primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .selectedContentBackgroundColor))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(result.isAdded)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        // The whole line, as a long zone name is cut off.
        .help(Text(verbatim: placeLine(result)))
        // Or VoiceOver reads the line twice, as part of the name and again as the help.
        .accessibilityHint(Text(verbatim: ""))
        .onContinuousHover { phase in
            if case .active = phase { finder.hover(result, at: NSEvent.mouseLocation) }
        }
    }

    /// The country and the zone's name. A name that only repeats the city or country, as "New
    /// Zealand Time" does, is left out.
    private func placeLine(_ result: CitySearchResult) -> String {
        let zone = result.zoneName
        guard let country = result.country else { return zone == result.name ? "" : zone }
        guard !repeats(zone, city: result.name, country: country) else { return country }
        return String(
            localized: "search.countryAndZone", defaultValue: "\(country), \(zone)", bundle: .module,
            locale: place.locale)
    }

    private func repeats(_ zone: String, city: String, country: String) -> Bool {
        if zone.contains(country) || zone.contains(city) { return true }
        // "Chatham Time" for the Chatham Islands. Not a short word such as "New" or "San".
        let first = city.prefix { $0 != " " }
        return first.count > 4 && zone.hasPrefix(first + " ")
    }

    private func time(in zone: TimeZone) -> String {
        WorldClock.timeText(model.now, timeZone: zone, calendar: place.calendar, locale: place.locale)
    }

    private func difference(of zone: TimeZone) -> String {
        WorldClock.offsetAndDayText(of: zone, from: place.timeZone, at: model.now, locale: place.locale)
    }
}
