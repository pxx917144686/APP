import Foundation
import SwiftUI

@MainActor
@Observable
final class TabRouter {
    static let shared = TabRouter()

    var requested: TabEnum?

    func select(_ tab: TabEnum) {
        requested = tab
    }
}

@MainActor
@Observable
final class SigningHandoff {
    static let shared = SigningHandoff()

    var pendingIPA: URL?

    func send(_ url: URL) {
        pendingIPA = url
    }
}
