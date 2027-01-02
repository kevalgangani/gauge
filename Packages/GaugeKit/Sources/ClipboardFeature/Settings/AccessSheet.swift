import SwiftUI

/// Says what macOS wants before Gauge may read what is copied, one step at a time. It goes on and closes by itself.
struct AccessSheet: View {
    let access: AccessSetup

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 16) {
                icon
                VStack(alignment: .leading, spacing: 6) {
                    title.font(.headline)
                    detail.foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            buttons
        }
        .padding(20)
        .frame(width: 440, alignment: .leading)
        // VoiceOver is somewhere else when this happens.
        .onChange(of: access.step) { _, step in
            let text: String
            switch step {
            case .done: text = String(localized: "Gauge now saves what you copy", bundle: .module)
            case .cannotSave: text = String(localized: "Gauge can't save right now", bundle: .module)
            case .explaining, .waiting, .allowing: return
            }
            AccessibilityNotification.Announcement(text).post()
        }
    }

    private var icon: some View {
        let (symbol, style): (String, AnyShapeStyle) =
            switch access.step {
            case .explaining, .waiting, .allowing: ("clipboard", AnyShapeStyle(.tint))
            case .done: ("checkmark.circle.fill", AnyShapeStyle(.green))
            case .cannotSave: ("exclamationmark.triangle.fill", AnyShapeStyle(.orange))
            }
        return Image(systemName: symbol)
            .font(.system(size: 34))
            .foregroundStyle(style)
            .frame(width: 44)
            .accessibilityHidden(true)
    }

    private var title: Text {
        switch access.step {
        case .explaining, .waiting: Text("Gauge needs to read what you copy", bundle: .module)
        case .allowing: Text("Allow Gauge in System Settings", bundle: .module)
        case .done: Text("Gauge now saves what you copy", bundle: .module)
        case .cannotSave: Text("Gauge can't save right now", bundle: .module)
        }
    }

    private var detail: Text {
        switch access.step {
        case .explaining:
            Text(
                "macOS will ask you whether it may. After that, choose **Allow** for Gauge in System Settings.",
                bundle: .module)
        case .waiting:
            Text("macOS hasn't asked yet. Copy something in any app, and it will.", bundle: .module)
        case .allowing:
            Text(
                "Choose **Allow** for Gauge under Paste from Other Apps. Until then, nothing is saved.",
                bundle: .module)
        case .done:
            Text("What you copy from now on is kept on this Mac.", bundle: .module)
        case .cannotSave:
            Text(
                "It may read what you copy, but can't write its history. It tries again each time you copy.",
                bundle: .module)
        }
    }

    private var buttons: some View {
        HStack {
            Spacer()
            if access.step == .done || access.step == .cannotSave {
                Button(action: access.close) { Text("Done", bundle: .module) }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button(action: access.close) { Text("Not Now", bundle: .module) }
                    .keyboardShortcut(.cancelAction)
                if access.step == .allowing {
                    Button(action: access.openSystemSettings) { Text("Open System Settings", bundle: .module) }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(action: access.proceed) { Text("Continue", bundle: .module) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(access.step == .waiting)
                }
            }
        }
    }
}
