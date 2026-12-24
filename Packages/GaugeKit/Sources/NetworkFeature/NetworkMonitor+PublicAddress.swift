import Foundation

extension NetworkMonitor {
    /// Lets the public addresses notice a network change; they refetch only while open.
    func snapshotDidArrive(_ snapshot: NetworkSnapshot) {
        guard preferences.showPublicAddress else { return }
        publicAddresses.observe(network: NetworkIdentity(snapshot), isOpen: isDetailOpen && !isPaused)
    }

    /// Refreshes in the background only while the feature runs with the option on.
    func updateRefresher() {
        refresher.setActive(subscription != nil && preferences.showPublicAddress)
    }

    /// Looks up the public addresses when the option is turned on (in the background while
    /// running, or with the dropdown open), and forgets them when it is turned off.
    func publicAddressOptionDidChange() {
        guard preferences.showPublicAddress != showedPublicAddress else { return }
        showedPublicAddress = preferences.showPublicAddress
        let hadCountry = refresher.countryCode != nil
        updateRefresher()
        if !showedPublicAddress {
            refresher.forget()
        } else if isDetailOpen, !isPaused {
            publicAddresses.open(network: model.latest.map(NetworkIdentity.init))
        }
        // The Country item's words follow the option. A country that was forgotten has told already.
        if showedPublicAddress || !hadCountry { refresher.onCountryPresenceChange?() }
    }
}
