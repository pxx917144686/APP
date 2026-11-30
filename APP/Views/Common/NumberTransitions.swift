import SwiftUI

extension View {
    @ViewBuilder
    func numericTextTransition(_ value: Double) -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.numericText(value: value))
        } else {
            self
        }
    }

    @ViewBuilder
    func numericTextTransition<Value: Equatable & Numeric>(_ value: Value) -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.numericText())
        } else {
            self
        }
    }
}
