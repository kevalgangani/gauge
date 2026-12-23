import CoreGraphics
import Darwin

/// Undocumented calls that act on one window instead of a whole app.
extension WindowServer {
    private typealias ProcessNumber = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> Int32
    private typealias PostRecord =
        @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutableRawPointer) -> Int32
    private typealias RecordLength = @convention(c) () -> Int
    private typealias NewConnection = @convention(c) (UnsafeRawPointer?, UnsafeMutablePointer<Connection>) -> CGError
    private typealias CapturePictures =
        @convention(c) (Connection, UnsafeMutablePointer<CGWindowID>, UInt32, UInt32) -> Unmanaged<CFArray>?

    private static let processNumber = function("GetProcessForPID", as: ProcessNumber.self)
    private static let setFront = function("_SLPSSetFrontProcessWithOptions", as: SetFront.self)
    private static let postRecord = function("SLPSPostEventRecordTo", as: PostRecord.self)
    private static let recordLength = function("SLSEventRecordLength", as: RecordLength.self)
    private static let capturePictures = function("CGSHWCaptureWindowList", as: CapturePictures.self)

    private static func serialNumber(of process: pid_t) -> ProcessSerialNumber? {
        var number = ProcessSerialNumber()
        guard let processNumber, processNumber(process, &number) == noErr else { return nil }
        return number
    }

    // MARK: - Bringing forward

    /// Makes `process` the active app without moving its windows ahead of other apps'. Given a
    /// `window`, that is all: which window gets the keyboard is still to be said with
    /// ``focus(_:of:)``. Without one, the app's main window comes forward with it and gets it.
    static func activate(_ process: pid_t, for window: CGWindowID? = nil) -> Bool {
        // Found with test apps of my own: with this option an app that isn't active itself may do
        // it, and only the one window moves. Without it, nothing or every window did.
        let onBehalfOfTheUser: UInt32 = 0x200
        guard let setFront, var number = serialNumber(of: process) else { return false }
        return setFront(&number, window ?? 0, onBehalfOfTheUser) == 0
    }

    /// Tells the active app `process` to put `window` in front of its others and to give it the
    /// keyboard, out of the Dock if it is there. This is the message AppKit itself gets from macOS
    /// for that, not a click, so nothing in the window is touched.
    static func focus(_ window: CGWindowID, of process: pid_t) -> Bool {
        guard let postRecord, var number = serialNumber(of: process),
            // The fields below are where they are in records of this length only.
            recordLength?() == EventRecord.length
        else { return false }
        var record = EventRecord(focusing: window)
        return record.withBytes { postRecord(&number, $0) } == 0
    }

    /// An event as the window server hands it to an app. The places of the fields were found by
    /// comparing the records of events made with public calls.
    private struct EventRecord {
        static let length = 288
        /// `NSEvent.EventType.appKitDefined`.
        private static let appKitDefined: UInt32 = 13
        /// Which of AppKit's own messages it is: focus this window. Seen when an app is clicked.
        private static let focusWindow: UInt16 = 19

        private var bytes = [UInt8](repeating: 0, count: length)

        init(focusing window: CGWindowID) {
            bytes.withUnsafeMutableBytes { bytes in
                bytes.storeBytes(of: UInt32(Self.length), toByteOffset: 0x04, as: UInt32.self)
                bytes.storeBytes(of: Self.appKitDefined, toByteOffset: 0x08, as: UInt32.self)
                bytes.storeBytes(of: window, toByteOffset: 0x3C, as: CGWindowID.self)
                bytes.storeBytes(of: Self.focusWindow, toByteOffset: 0x8A, as: UInt16.self)
            }
        }

        mutating func withBytes(_ body: (UnsafeMutableRawPointer) -> Int32) -> Int32 {
            bytes.withUnsafeMutableBytes { $0.baseAddress.map(body) ?? -1 }
        }
    }

    // MARK: - Pictures

    /// A connection to the window server only for pictures. While one is being taken, everything
    /// else on the same connection waits: moving a window of Gauge's own took up to half a second
    /// on the main one, and no longer than usual with this.
    private static let pictureConnection: Connection? = {
        var connection: Connection = 0
        let connect = function("CGSNewConnection", as: NewConnection.self)
        return connect?(nil, &connection) == .success && connection != 0 ? connection : nil
    }()

    /// A picture of `window` in full resolution, without its shadow, even while it is minimised,
    /// covered or on another Space. Nil without Screen Recording permission. It takes hundredths of
    /// a second, or much longer on a busy Mac, so never call it on the main thread.
    static func picture(of window: CGWindowID) -> CGImage? {
        guard let connection = pictureConnection, let capturePictures else { return nil }
        var window = window
        let pictures = capturePictures(connection, &window, 1, 0)?.takeRetainedValue() as? [CGImage]
        return pictures?.first
    }
}
