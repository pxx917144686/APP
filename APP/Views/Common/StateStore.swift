import Foundation
import Combine

protocol BindableState {
    associatedtype BindStateType = Void
    var bindings: BindStateType { get set }
}

extension BindableState where BindStateType == Void {
    var bindings: Void {
        get {}
        set {}
    }
}

@MainActor
class StateStoreViewModel<State: BindableState, ViewAction>: ObservableObject {
    var context: Context
    private var contextSubscription: AnyCancellable?

    var state: State {
        get { context.viewState }
        set { context.viewState = newValue }
    }

    init(initialViewState: State) {
        context = Context(initialViewState: initialViewState)
        context.viewModel = self
        // 把内部 Context 的 @Published 变化转发出去，视图通过
        // @StateObject/@ObservedObject 持有 ViewModel 才能收到刷新通知。
        contextSubscription = context.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    func process(viewAction: ViewAction) {
    }

    func send(viewAction: ViewAction) {
        process(viewAction: viewAction)
    }

    @dynamicMemberLookup
    @MainActor
    final class Context: ObservableObject {
        fileprivate weak var viewModel: StateStoreViewModel?

        @Published fileprivate(set) var viewState: State

        subscript<T>(dynamicMember keyPath: WritableKeyPath<State.BindStateType, T>) -> T {
            get { viewState.bindings[keyPath: keyPath] }
            set { viewState.bindings[keyPath: keyPath] = newValue }
        }

        func send(viewAction: ViewAction) {
            viewModel?.process(viewAction: viewAction)
        }

        fileprivate init(initialViewState: State) {
            viewState = initialViewState
        }
    }
}
