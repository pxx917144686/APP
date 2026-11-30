import SwiftUI

extension View {
    @ViewBuilder
    func symbolSwapTransition() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }
}
