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
            guard step == .done else { return }
            AccessibilityNotification.Announcement(String(localized: "Gauge now saves what you copy", bundle: .module))
                .post()
        }
    }

    private var icon: some View {
        let isDone = access.step == .done
        return Image(systemName: isDone ? "checkmark.circle.fill" : "clipboard")
            .font(.system(size: 34))
            .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
            .frame(width: 44)
            .accessibilityHidden(true)
    }

    private var title: Text {
        switch access.step {
        case .explaining, .waiting: Text("Gauge needs to read what you copy", bundle: .module)
        case .allowing: Text("Allow Gauge in System Settings", bundle: .module)
        case .done: Text("Gauge now saves what you copy", bundle: .module)
        }
    }

    private var detail: Text {
        switch access.step {
        case .explaining:
            Text(
                "macOS will ask you whether it may. After that, one switch in System Settings is needed.",
                bundle: .module)
        case .waiting:
            Text("macOS hasn't asked yet. Copy something in any app, and it will.", bundle: .module)
        case .allowing:
            Text(
                "Choose **Allow** for Gauge under Paste from Other Apps. Until then, nothing is saved.",
                bundle: .module)
        case .done:
            Text("What you copy from now on is kept on this Mac.", bundle: .module)
        }
    }

    private var buttons: some View {
        HStack {
            Spacer()
            if access.step == .done {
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
