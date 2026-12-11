import Foundation

final class ForegroundTransfer {
    let downloadId: String
    var task: URLSessionDataTask?
    var fileHandle: FileHandle?
    var tempFileURL: URL?
    var expectedSize: Int64 = 0
    var written: Int64 = 0
    var responseError: NSError?
    var isSuspended = false
    var disposables = CompositeDisposable()

    init(downloadId: String) {
        self.downloadId = downloadId
    }

    func dispose() {
        disposables.dispose()
        if let fileHandle {
            try? fileHandle.close()
            self.fileHandle = nil
        }
        task?.cancel()
        task = nil
    }
}
