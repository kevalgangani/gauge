import CoreAudio
import Foundation
import GaugeTestSupport
import SystemKit
import Testing

@testable import SoundFeature

private func device(_ uid: String, _ transport: AudioTransport = .usb, name: String? = nil) -> AudioDevice {
    AudioDevice(id: 0, uid: uid, name: name ?? uid, transport: transport, hasOutput: true, hasInput: false)
}

private let speakers = device("speakers", .builtIn)
private let headset = device("headset", .bluetooth)
private let display = device("display", .hdmi)
private let loopback = device("loopback", .virtual)

struct PriorityListTests {
    private func list(_ devices: AudioDevice...) -> PriorityList { PriorityList(devices.map(PriorityEntry.init)) }

    @Test func theFirstListStartsWithWhatIsInUse() {
        let devices = [loopback, display, speakers, headset]
        let list = PriorityList(connected: devices, inUse: "display")
        #expect(list.entries.map(\.uid) == ["display", "headset", "speakers", "loopback"])
        // Even a virtual device: someone who plays through one keeps doing so.
        #expect(
            PriorityList(connected: devices, inUse: "loopback").best(among: ["loopback", "speakers"]) == "loopback")
        #expect(PriorityList(connected: devices, inUse: nil).entries.first?.uid == "headset")
        #expect(PriorityList(connected: [], inUse: nil).entries.isEmpty)
    }

    @Test func theHighestConnectedDeviceIsBest() {
        let list = list(headset, display, speakers)
        #expect(list.best(among: ["speakers", "display"]) == "display")
        #expect(list.best(among: ["elsewhere"]) == nil)
        #expect(list.best(among: []) == nil)
    }

    @Test func aNewDeviceMacOSChoseIsUsedButPreferredOnesStillWinWhenTheyReturn() {
        var list = list(headset, speakers, loopback)
        list.add(device("new"), macOSChose: true, connected: ["speakers", "loopback", "new"])
        #expect(list.entries.map(\.uid) == ["headset", "new", "speakers", "loopback"])
        #expect(list.best(among: ["speakers", "new"]) == "new")
        #expect(list.best(among: ["speakers", "new", "headset"]) == "headset")
    }

    @Test func aNewDeviceMacOSLeftAloneTakesOverFromNothing() {
        var usual = list(speakers, headset, loopback)
        usual.add(display, macOSChose: false, connected: ["speakers", "display"])
        #expect(usual.entries.map(\.uid) == ["speakers", "headset", "display", "loopback"])
        // Nor from a virtual device the user plays through.
        var virtual = list(loopback)
        virtual.add(display, macOSChose: false, connected: ["loopback", "display"])
        #expect(virtual.best(among: ["loopback", "display"]) == "loopback")
    }

    @Test(arguments: [AudioTransport.virtual, .aggregate], [true, false])
    func aDeviceWithoutSoundOfItsOwnNeverWinsByAppearing(transport: AudioTransport, macOSChose: Bool) {
        var list = list(speakers, loopback)
        list.add(device("new", transport), macOSChose: macOSChose, connected: ["speakers", "loopback", "new"])
        #expect(list.entries.map(\.uid) == ["speakers", "loopback", "new"])
    }

    @Test func aKnownDeviceKeepsItsPlace() {
        var list = list(speakers, headset)
        list.add(headset, macOSChose: true, connected: ["speakers", "headset"])
        #expect(list.entries.map(\.uid) == ["speakers", "headset"])
    }

    @Test func namesFollowConnectedDevicesAndStayForTheOthers() {
        var list = list(speakers, headset)
        list.rename(from: [device("headset", .bluetooth, name: "Studio"), display])
        #expect(list.entries.map(\.name) == ["speakers", "Studio"])
        list.rename(from: [speakers])
        #expect(list.entries.map(\.name) == ["speakers", "Studio"])
    }

    @Test func aFullListDropsTheLowestUnpluggedDevice() {
        let known = (0..<PriorityList.capacity).map { device("\($0)") }
        var list = PriorityList(known.map(PriorityEntry.init))
        let lowest = "\(PriorityList.capacity - 1)"
        list.add(device("new"), macOSChose: false, connected: ["0", lowest, "new"])
        #expect(list.entries.count == PriorityList.capacity)
        #expect(list.contains("new") && list.contains(lowest) && list.contains("0"))
        #expect(!list.contains("\(PriorityList.capacity - 2)"))
        // With everything connected it grows instead.
        var busy = PriorityList(known.map(PriorityEntry.init))
        busy.add(device("new"), macOSChose: false, connected: Set(known.map(\.uid)))
        #expect(busy.entries.count == PriorityList.capacity + 1)
    }
}

/// Runs a model's delayed actions when told how much time has passed.
@MainActor
private final class ManualClock {
    private var waiting: [(due: TimeInterval, action: @MainActor () -> Void)] = []
    private var now: TimeInterval = 0

    func after(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        waiting.append((now + delay, action))
    }

    func advance(_ time: TimeInterval) {
        let end = now + time
        while let next = waiting.indices.filter({ waiting[$0].due <= end }).min(by: {
            waiting[$0].due < waiting[$1].due
        }) {
            let (due, action) = waiting.remove(at: next)
            now = due
            action()
        }
        now = end
    }
}

@MainActor
struct DevicePriorityModelTests {
    private let clock = ManualClock()
    private let defaults = TestDefaults().defaults
    /// Long enough for a new device to settle and the switch after it.
    private let aWhile = DevicePriorityModel.settleDelay + DevicePriorityModel.switchDelay

    private final class Selection {
        var uids: [String] = []
    }

    /// A model with `known` in its list, turned on, that has read `connected` with the first in use.
    private func model(known: [AudioDevice], connected: [AudioDevice], isEnabled: Bool = true) -> (
        DevicePriorityModel, Selection
    ) {
        defaults.set(isEnabled, forKey: "sound.priority.output.enabled")
        defaults.set(try? JSONEncoder().encode(known.map(PriorityEntry.init)), forKey: "sound.priority.output.list")
        return started(connected)
    }

    private func started(_ connected: [AudioDevice]) -> (DevicePriorityModel, Selection) {
        let selection = Selection()
        let model = DevicePriorityModel(
            scope: .output, defaults: defaults, after: { [clock] in clock.after($0, $1) },
            select: { selection.uids.append($0) })
        model.devicesRead(connected, currentUID: connected.first?.uid)
        return (model, selection)
    }

    // MARK: Only looking

    /// A page of Settings shows what is connected. It neither switches nor writes the list.
    @Test func aLookOnlySaysWhatIsConnected() {
        let (model, selection) = model(known: [headset, speakers], connected: [speakers])
        let saved = defaults.data(forKey: "sound.priority.output.list")
        model.devicesRead([speakers, headset, display], currentUID: "speakers", onlyToLook: true)
        clock.advance(aWhile)
        #expect(model.connected == ["speakers", "headset", "display"] && model.currentUID == "speakers")
        #expect(model.entries.map(\.uid) == ["headset", "speakers"])
        #expect(selection.uids.isEmpty && defaults.data(forKey: "sound.priority.output.list") == saved)
        // Moving a row while the module is off orders the list, no more.
        model.move("speakers", to: 0)
        #expect(model.entries.map(\.uid) == ["speakers", "headset"])
        model.move("headset", to: 0)
        clock.advance(aWhile)
        #expect(model.entries.map(\.uid) == ["headset", "speakers"] && selection.uids.isEmpty)
    }

    /// The headset came while the module was off. Read for real, it still counts as new.
    @Test func aLookDoesNotMakeADeviceKnown() {
        let (model, selection) = model(known: [headset, speakers], connected: [speakers])
        model.devicesRead([speakers, headset], currentUID: "speakers", onlyToLook: true)
        model.devicesRead([speakers, headset], currentUID: "speakers")
        clock.advance(aWhile)
        #expect(selection.uids == ["headset"])
    }

    // MARK: Switching

    @Test func turningItOnChangesNothingTheUserHears() {
        let (model, selection) = model(known: [], connected: [display, speakers], isEnabled: false)
        #expect(model.entries.isEmpty)
        model.devicesRead([display, speakers, headset], currentUID: "headset")
        clock.advance(aWhile)
        model.isEnabled = true
        clock.advance(aWhile)
        #expect(model.entries.map(\.uid) == ["headset", "speakers", "display"])
        #expect(selection.uids.isEmpty)
    }

    /// Gauge 1.6.6 saved a list for everybody, in an order nobody chose.
    private func saveListFrom166(_ devices: [AudioDevice]) {
        defaults.removeObject(forKey: "sound.priority.output.enabled")
        defaults.set(try? JSONEncoder().encode(devices.map(PriorityEntry.init)), forKey: "sound.priority.output.list")
    }

    @Test func aListFromBeforeTheFirstTimeIsNotUsed() {
        saveListFrom166([display, speakers, headset])
        let (model, selection) = started([headset, speakers])
        #expect(model.entries.isEmpty)
        model.isEnabled = true
        #expect(model.entries.map(\.uid) == ["headset", "speakers"])
        // The display the old list had on top connects, and doesn't take over.
        model.devicesRead([headset, speakers, display], currentUID: "headset")
        clock.advance(aWhile * 2)
        #expect(selection.uids.isEmpty)
        #expect(started([headset, speakers]).0.entries.map(\.uid) == ["headset", "speakers", "display"])
    }

    @Test func anOldListDoesNotReturnAfterTurningOnWithNothingRead() {
        saveListFrom166([display, speakers, headset])
        let unread = DevicePriorityModel(scope: .output, defaults: defaults, after: { _, _ in }, select: { _ in })
        unread.isEnabled = true
        #expect(started([headset, speakers]).0.entries.map(\.uid) == ["headset", "speakers"])
    }

    @Test func aListUsedBeforeIsKeptWhileOff() {
        let (model, _) = model(known: [display, speakers], connected: [speakers], isEnabled: false)
        #expect(model.entries.map(\.uid) == ["display", "speakers"])
    }

    @Test func turningItOnAgainKeepsTheOrderAndTheSound() {
        let (model, selection) = model(known: [headset, speakers], connected: [speakers, headset], isEnabled: false)
        model.isEnabled = true
        clock.advance(aWhile)
        #expect(model.entries.map(\.uid) == ["headset", "speakers"])
        #expect(selection.uids.isEmpty)
    }

    @Test func aKnownDeviceThatConnectsIsSwitchedTo() {
        let (model, selection) = model(known: [headset, speakers], connected: [speakers])
        clock.advance(aWhile)
        #expect(selection.uids.isEmpty)
        model.devicesRead([speakers, headset], currentUID: "speakers")
        clock.advance(DevicePriorityModel.switchDelay)
        #expect(selection.uids == ["headset"])
    }

    @Test func severalChangesTogetherSwitchOnce() {
        let (model, selection) = model(known: [headset, display, speakers], connected: [speakers])
        model.devicesRead([speakers, display], currentUID: "speakers")
        clock.advance(DevicePriorityModel.switchDelay / 2)
        model.devicesRead([speakers, display, headset], currentUID: "speakers")
        clock.advance(aWhile)
        #expect(selection.uids == ["headset"])
    }

    @Test func pickingByHandStaysUntilTheNextDeviceComesOrGoes() {
        let (model, selection) = model(known: [headset, speakers, display], connected: [headset, speakers])
        model.devicesRead([headset, speakers], currentUID: "speakers")
        clock.advance(aWhile)
        #expect(selection.uids.isEmpty)
        model.devicesRead([headset, speakers, display], currentUID: "speakers")
        clock.advance(aWhile)
        #expect(selection.uids == ["headset"])
    }

    @Test func aPickInGaugeCallsOffASwitchThatWasWaiting() {
        let (model, selection) = model(known: [headset, speakers, display], connected: [speakers, display])
        model.devicesRead([headset, speakers, display], currentUID: "speakers")
        model.devicesRead([headset, speakers, display], currentUID: "display")
        model.pickedByHand()
        clock.advance(aWhile)
        #expect(selection.uids.isEmpty)
        // The next device to go puts the list back in charge.
        model.devicesRead([headset, display], currentUID: "display")
        clock.advance(aWhile)
        #expect(selection.uids == ["headset"])
    }

    @Test func aPickStaysWhenANewDeviceHasSettled() {
        let (model, selection) = model(known: [headset, speakers], connected: [headset, speakers])
        model.devicesRead([headset, speakers, display], currentUID: "headset")
        model.devicesRead([headset, speakers, display], currentUID: "speakers")
        model.pickedByHand()
        clock.advance(aWhile * 2)
        #expect(model.entries.map(\.uid) == ["headset", "speakers", "display"])
        #expect(selection.uids.isEmpty)
        // Dragging is asking for the list.
        model.move("display", to: 0)
        clock.advance(aWhile)
        #expect(selection.uids == ["display"])
    }

    @Test func aNewDeviceMacOSSwitchesToKeepsPlaying() {
        let (model, selection) = model(known: [speakers], connected: [speakers])
        model.devicesRead([speakers, headset], currentUID: "speakers")
        model.devicesRead([speakers, headset], currentUID: "headset")
        clock.advance(aWhile * 2)
        #expect(model.entries.map(\.uid) == ["headset", "speakers"])
        #expect(selection.uids.isEmpty)
    }

    @Test func aNewDeviceMacOSLeavesAloneIsOnlyListed() {
        let (model, selection) = model(known: [speakers], connected: [speakers])
        model.devicesRead([speakers, display], currentUID: "speakers")
        clock.advance(aWhile * 2)
        #expect(model.entries.map(\.uid) == ["speakers", "display"])
        #expect(selection.uids.isEmpty)
    }

    @Test func aVirtualDeviceThatTakesOverIsSwitchedAwayFrom() {
        let (model, selection) = model(known: [speakers], connected: [speakers])
        model.devicesRead([speakers, loopback], currentUID: "loopback")
        clock.advance(aWhile)
        #expect(model.entries.map(\.uid) == ["speakers", "loopback"])
        #expect(selection.uids == ["speakers"])
    }

    @Test func aNewDeviceGoneBeforeItSettlesIsForgotten() {
        let (model, _) = model(known: [speakers], connected: [speakers])
        model.devicesRead([speakers, headset], currentUID: "headset")
        model.devicesRead([speakers], currentUID: "speakers")
        clock.advance(aWhile)
        #expect(model.entries.map(\.uid) == ["speakers"])
    }

    @Test func unpluggedDevicesAndNewNamesAreRememberedAcrossLaunches() {
        let (model, _) = model(known: [headset, speakers], connected: [headset, speakers])
        model.devicesRead([device("headset", .bluetooth, name: "Studio"), speakers], currentUID: "headset")
        model.devicesRead([speakers], currentUID: "speakers")
        let (next, _) = started([speakers, display])
        #expect(next.entries.map(\.name) == ["Studio", "speakers", "display"])
        next.remove("speakers")
        next.remove("headset")
        #expect(next.entries.map(\.uid) == ["speakers", "display"])
    }

    @Test func draggingADeviceToTheTopSwitchesToIt() {
        let (model, selection) = model(known: [speakers, display], connected: [speakers, display])
        model.move("display", to: 0)
        clock.advance(aWhile)
        #expect(model.entries.map(\.uid) == ["display", "speakers"])
        #expect(selection.uids == ["display"])
    }
}
