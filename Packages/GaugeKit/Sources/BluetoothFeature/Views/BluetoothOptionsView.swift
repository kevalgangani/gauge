import SwiftUI

/// The Bluetooth options of a device's Settings page.
struct BluetoothOptionsView: View {
    @Bindable var preferences: BluetoothPreferences

    var body: some View {
        Toggle(isOn: $preferences.airPodsAsOneItem) {
            Text("AirPods as one item", bundle: .module)
            Text("AirPods show their earbuds and their case on two lines.", bundle: .module)
        }
    }
}
