import Foundation
import SystemKit

/// A device in a priority list, remembered while it is unplugged.
struct PriorityEntry: Codable, Equatable, Sendable, Identifiable {
    /// The device's persistent uid.
    let uid: String
    /// Its name when last seen.
    var name: String
    /// Whether it is virtual or an aggregate, ranked below real devices when it first appears.
    var isVirtual: Bool

    var id: String { uid }

    init(uid: String, name: String, isVirtual: Bool) {
        self.uid = uid
        self.name = name
        self.isVirtual = isVirtual
    }

    /// Reads a saved entry; a missing name or kind takes a default, so a save from another
    /// version still reads.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = try container.decode(String.self, forKey: .uid)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? uid
        isVirtual = try container.decodeIfPresent(Bool.self, forKey: .isVirtual) ?? false
    }
}
