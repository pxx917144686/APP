import Foundation

@MainActor
final class WebStateViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var title: String?
    @Published var progress: Double = 0
    @Published var currentURL: URL?
    @Published var canGoBack = false
    @Published var canGoForward = false

    private weak var webState: WebState?

    func attach(_ webState: WebState) {
        guard self.webState !== webState else { return }
        if let previous = self.webState {
            previous.removeObserver(self)
        }
        self.webState = webState
        webState.addObserver(self)
        isLoading = webState.isLoading
        title = webState.title
        currentURL = webState.url
        progress = webState.estimatedProgress
        refreshNavigationState()
    }

    func detach() {
        webState?.removeObserver(self)
        webState = nil
    }

    func refreshNavigationState() {
        guard let webState else {
            canGoBack = false
            canGoForward = false
            return
        }
        canGoBack = webState.canGoBack
        canGoForward = webState.canGoForward
    }
}

extension WebStateViewModel: WebStateObserver {
    func webStateDidStartLoading(_ webState: WebState) {
        isLoading = true
        errorMessage = nil
        refreshNavigationState()
    }

    func webStateDidFinishNavigation(_ webState: WebState) {
        isLoading = false
        title = webState.title
        currentURL = webState.url
        refreshNavigationState()
    }

    func webState(_ webState: WebState, didFailNavigation error: Error) {
        isLoading = false
        if webState.lastFailureWasProvisional {
            errorMessage = "web_cannot_connect".localized(error.localizedDescription)
        } else {
            errorMessage = "web_load_failed".localized(error.localizedDescription)
        }
        refreshNavigationState()
    }

    func webStateDidChangeProgress(_ webState: WebState, progress: Double) {
        self.progress = progress
    }

    func webState(_ webState: WebState, didUpdateTitle title: String?) {
        self.title = title
    }

    func webState(_ webState: WebState, didUpdateURL url: URL?) {
        currentURL = url
        refreshNavigationState()
    }

    func webStateWebProcessDidTerminate(_ webState: WebState) {
        isLoading = true
        errorMessage = nil
    }
}
