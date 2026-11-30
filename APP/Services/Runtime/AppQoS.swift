import Foundation
import os

enum AppQoS {
    static let interactive = DispatchQoS.userInteractive
    static let userInitiated = DispatchQoS.userInitiated
    static let utility = DispatchQoS.utility

    static func interactiveQueue(_ label: String) -> DispatchQueue {
        DispatchQueue(label: label, qos: .userInteractive)
    }

    static func workQueue(_ label: String, concurrent: Bool = false) -> DispatchQueue {
        DispatchQueue(
            label: label,
            qos: .userInitiated,
            attributes: concurrent ? .concurrent : []
        )
    }

    static func backgroundQueue(_ label: String, concurrent: Bool = false) -> DispatchQueue {
        DispatchQueue(
            label: label,
            qos: .utility,
            attributes: concurrent ? .concurrent : []
        )
    }
}
