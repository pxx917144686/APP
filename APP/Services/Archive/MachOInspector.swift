import Foundation
import MachOKit

enum MachOInspector {
    struct Result {
        var architectures: [String] = []
        var libraries: [String] = []
        var minimumOS: String?
    }

    static func inspect(url: URL) -> Result {
        var result = Result()
        for machO in MachOBinary.slices(url: url) {
            if let name = MachOBinary.architectureName(machO) {
                result.architectures.append(name)
            }
            if result.minimumOS == nil {
                result.minimumOS = MachOBinary.minimumOS(machO)
            }
            if result.libraries.isEmpty {
                result.libraries = MachOBinary.linkedLibraries(machO)
            }
        }
        return result
    }
}
