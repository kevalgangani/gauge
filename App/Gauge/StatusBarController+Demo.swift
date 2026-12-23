import AppKit
import GaugeUI

#if DEBUG
    extension StatusBarController {
        /// `-dropdown.demoItem <item id>` (DEBUG builds only) opens that menu bar item's dropdown
        /// shortly after launch, for screenshots where nothing can click it.
        func openDemoDropdownIfAsked() {
            guard !didOpenDemoDropdown, let itemID = UserDefaults.standard.string(forKey: "dropdown.demoItem") else {
                return
            }
            didOpenDemoDropdown = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.toggleDropdown(itemID: itemID)
            }
        }
    }
#endif
