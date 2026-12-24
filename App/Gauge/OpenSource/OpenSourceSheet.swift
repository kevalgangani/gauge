import SwiftUI

/// What is in the app by others, over the About page: each package with what Gauge uses it for, its page
/// and its licence, whose whole text a button shows.
struct OpenSourceSheet: View {
    @Environment(\.dismiss) private var dismiss

    /// Licences have lines of 80 characters, which fit in this width.
    private static let leastSize = CGSize(width: 560, height: 360)

    var body: some View {
        Form {
            Section {
            } header: {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Open-source packages")
                        .font(.title3.bold())
                        .foregroundStyle(.primary)
                    Text("Gauge is built with these, each under its own licence.")
                        .font(.callout)
                        .fontWeight(.regular)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(OpenSourcePackage.all) { package in
                Section { OpenSourcePackageRows(package: package) }
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        // The window behind it can be as low as 640 points.
        .frame(
            minWidth: Self.leastSize.width, maxWidth: .infinity, minHeight: Self.leastSize.height, idealHeight: 540,
            maxHeight: .infinity
        )
        .background(ResizableWindow(leastSize: Self.leastSize))
    }
}

/// Behind the content of a sheet: lets the user resize it, down to `leastSize` for the content. SwiftUI's
/// sheets have a fixed size.
private struct ResizableWindow: NSViewRepresentable {
    let leastSize: CGSize

    func makeNSView(context: Context) -> NSView { ResizableView(leastSize: leastSize) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ResizableView: NSView {
        private let leastSize: CGSize

        init(leastSize: CGSize) {
            self.leastSize = leastSize
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.styleMask.insert(.resizable)
        }

        override func layout() {
            super.layout()
            setLeastSize()
        }

        override func viewWillStartLiveResize() {
            super.viewWillStartLiveResize()
            setLeastSize()
        }

        /// SwiftUI sets the window's limits itself as it shows the sheet, and the bar with Done, which isn't
        /// part of the content, has its height only then.
        private func setLeastSize() {
            guard let window, let whole = window.contentView?.bounds.height else { return }
            let bar = max(0, whole - bounds.height)
            window.contentMinSize = CGSize(width: leastSize.width, height: leastSize.height + bar)
        }

        /// Never the target of a click.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// A package's name, purpose and page, and its licence.
struct OpenSourcePackageRows: View {
    let package: OpenSourcePackage
    @State private var isLicenceOpen = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        LabeledContent {
            if let page = package.page {
                Button("Open Page") { openURL(page) }
                    .accessibilityLabel("Open the page of \(package.name)")
            }
        } label: {
            Text(verbatim: package.name)
            Text(package.purpose)
        }
        LabeledContent("Licence") {
            HStack(spacing: 10) {
                Text(verbatim: licences)
                licenceButton
            }
        }
        if isLicenceOpen {
            // As the file has it, so in English and from left to right, with its own line breaks.
            Text(verbatim: package.licenceText)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
                .environment(\.locale, Locale(identifier: "en"))
        }
    }

    /// No `DisclosureGroup`: in a form on macOS 27.3 it stayed shut when pressed as VoiceOver does.
    private var licenceButton: some View {
        Button(isLicenceOpen ? "Hide" : "Show") { isLicenceOpen.toggle() }
            .accessibilityLabel(
                isLicenceOpen ? "Hide the licence of \(package.name)" : "Show the licence of \(package.name)")
    }

    private var licences: String { package.licences.formatted(.list(type: .and, width: .narrow)) }
}
