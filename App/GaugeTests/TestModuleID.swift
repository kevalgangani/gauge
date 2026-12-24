import GaugeCore

/// The id of a made-up module. A type of its own, as each module's class says its id itself: one generic
/// class such as ``CombinedTestFeature`` then stands for any number of modules.
protocol TestModuleID {
    static var id: FeatureID { get }
}

// Two modules Gauge doesn't have.
enum AlphaID: TestModuleID { static let id: FeatureID = "alpha" }
enum BetaID: TestModuleID { static let id: FeatureID = "beta" }

// Gauge's own.
enum CPUID: TestModuleID { static let id: FeatureID = "cpu" }
enum GPUID: TestModuleID { static let id: FeatureID = "gpu" }
enum MemoryID: TestModuleID { static let id: FeatureID = "memory" }
enum DiskID: TestModuleID { static let id: FeatureID = "disk" }
enum SensorsID: TestModuleID { static let id: FeatureID = "sensors" }
enum NetworkID: TestModuleID { static let id: FeatureID = "network" }
enum BatteryID: TestModuleID { static let id: FeatureID = "battery" }
enum BluetoothID: TestModuleID { static let id: FeatureID = "bluetooth" }
enum SoundID: TestModuleID { static let id: FeatureID = "sound" }
enum KeepAwakeID: TestModuleID { static let id: FeatureID = "keepAwake" }
enum ClockID: TestModuleID { static let id: FeatureID = "clock" }
