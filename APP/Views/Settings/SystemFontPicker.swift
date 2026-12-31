import SwiftUI
import UIKit

struct SystemFontPicker: UIViewControllerRepresentable {
    var onPick: (String) -> Void
    var onCancel: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let configuration = UIFontPickerViewController.Configuration()
        configuration.includeFaces = false
        configuration.displayUsingSystemFont = false

        let picker = UIFontPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        picker.navigationItem.title = "system_font".localized
        picker.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "cancel".localized,
            style: .plain,
            target: context.coordinator,
            action: #selector(Coordinator.cancel)
        )

        let navigation = UINavigationController(rootViewController: picker)
        navigation.navigationBar.prefersLargeTitles = false
        return navigation
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        private let onPick: (String) -> Void
        private let onCancel: () -> Void

        init(onPick: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        @objc func cancel() {
            onCancel()
        }

        func fontPickerViewControllerDidPickFont(_ viewController: UIFontPickerViewController) {
            guard let descriptor = viewController.selectedFontDescriptor else {
                onCancel()
                return
            }
            let family = descriptor.object(forKey: .family) as? String
            let postScript = descriptor.object(forKey: .name) as? String
            if let family, !family.isEmpty {
                onPick(family)
            } else if let postScript, !postScript.isEmpty {
                onPick(postScript)
            } else {
                onCancel()
            }
        }

        func fontPickerViewControllerDidCancel(_ viewController: UIFontPickerViewController) {
            onCancel()
        }
    }
}
