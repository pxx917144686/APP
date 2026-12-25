import Foundation
import SwiftUI
import UIKit

@MainActor
final class FileActivityPresenter: NSObject, UIDocumentPickerDelegate {
    static let shared = FileActivityPresenter()

    private static let stagingFolderName = "ShareStaging"
    private static let smallFileCopyLimit: Int64 = 16 * 1024 * 1024

    private var activityController: UIActivityViewController?
    private var exportPicker: UIDocumentPickerViewController?
    private var stagingDirectory: URL?
    private var pendingCompletion: ((Bool) -> Void)?
    private var cleanupWorkItem: DispatchWorkItem?
    private var preparingBannerID: UUID?

    private override init() {
        super.init()
        purgeStagingFolder()
    }

    func presentShare(fileURL: URL, subject: String? = nil, completion: ((Bool) -> Void)? = nil) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            completion?(false)
            return
        }
        guard activityController == nil, exportPicker == nil else {
            completion?(false)
            return
        }

        let shareURL = stagedURL(for: fileURL) ?? fileURL
        pendingCompletion = completion

        let controller = UIActivityViewController(activityItems: [shareURL], applicationActivities: nil)
        if let subject {
            controller.setValue(subject, forKey: "subject")
        }
        controller.completionWithItemsHandler = { [weak self] _, completed, _, _ in
            DispatchQueue.main.async {
                self?.finishShare(completed: completed)
            }
        }

        activityController = controller
        present(controller)
    }

    func presentSaveToFiles(fileURL: URL, completion: ((Bool) -> Void)? = nil) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            completion?(false)
            return
        }
        guard activityController == nil, exportPicker == nil else {
            completion?(false)
            return
        }

        showPreparingBanner()
        let exportURL = stagedURL(for: fileURL) ?? fileURL
        pendingCompletion = completion

        let picker = UIDocumentPickerViewController(forExporting: [exportURL], asCopy: false)
        picker.delegate = self
        picker.shouldShowFileExtensions = true

        exportPicker = picker
        present(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finishSave(success: !urls.isEmpty)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishSave(success: false)
    }

    private func finishShare(completed: Bool) {
        activityController = nil
        let completion = pendingCompletion
        pendingCompletion = nil
        completion?(completed)
        scheduleStagingCleanup(after: 60)
    }

    private func finishSave(success: Bool) {
        exportPicker = nil
        dismissPreparingBanner()
        let completion = pendingCompletion
        pendingCompletion = nil
        completion?(success)
        scheduleStagingCleanup(after: 30)
    }

    private func present(_ controller: UIViewController) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let presenter = Self.topMostViewController(),
                  presenter.presentedViewController == nil else {
                self.resetPresentationState()
                return
            }

            if let popover = controller.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(
                    x: presenter.view.bounds.midX,
                    y: presenter.view.bounds.midY,
                    width: 0,
                    height: 0
                )
                popover.permittedArrowDirections = []
            }

            presenter.present(controller, animated: true)
        }
    }

    private func resetPresentationState() {
        activityController = nil
        dismissPreparingBanner()
        exportPicker = nil
        let completion = pendingCompletion
        pendingCompletion = nil
        completion?(false)
        scheduleStagingCleanup(after: 1)
    }

    private func stagedURL(for source: URL) -> URL? {
        cleanupStagingNow()

        let manager = FileManager.default
        let root = manager.temporaryDirectory
            .appendingPathComponent(Self.stagingFolderName, isDirectory: true)
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)

        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        let destination = directory.appendingPathComponent(Self.exportName(for: source))

        do {
            try manager.linkItem(at: source, to: destination)
        } catch {
            guard isSmallEnoughToCopy(source) else {
                try? manager.removeItem(at: directory)
                return nil
            }
            do {
                try manager.copyItem(at: source, to: destination)
            } catch {
                try? manager.removeItem(at: directory)
                return nil
            }
        }

        stagingDirectory = directory
        return destination
    }

    private static func exportName(for source: URL) -> String {
        let stem = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension.isEmpty ? "ipa" : source.pathExtension
        let base = stem.isEmpty ? "app" : stem
        return "\(base)-export.\(ext)"
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
    }

    private func isSmallEnoughToCopy(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize else { return false }
        return Int64(size) <= Self.smallFileCopyLimit
    }

    private func scheduleStagingCleanup(after delay: TimeInterval) {
        cleanupWorkItem?.cancel()

        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.cleanupStagingNow()
            }
        }
        cleanupWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func showPreparingBanner() {
        dismissPreparingBanner()
        let banner = TopBanner(
            message: "preparing".localized,
            systemImage: "folder.badge.plus",
            tint: .blue
        )
        preparingBannerID = banner.id
        TopBannerPresenter.shared.show(banner, duration: 8)
    }

    private func dismissPreparingBanner() {
        guard let id = preparingBannerID else { return }
        preparingBannerID = nil
        TopBannerPresenter.shared.dismiss(id)
    }

    private func cleanupStagingNow() {
        cleanupWorkItem?.cancel()
        cleanupWorkItem = nil

        guard let directory = stagingDirectory else { return }
        stagingDirectory = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func purgeStagingFolder() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(Self.stagingFolderName, isDirectory: true)
        try? FileManager.default.removeItem(at: root)
    }

    private static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
                ?? scene.windows.first?.rootViewController else {
            return nil
        }

        var current = root
        while let presented = current.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }
}

