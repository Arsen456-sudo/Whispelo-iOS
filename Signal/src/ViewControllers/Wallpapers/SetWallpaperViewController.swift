//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import ImageIO
import PhotosUI
import SignalServiceKit
import SignalUI
import UniformTypeIdentifiers

final class SetWallpaperViewController: ColorAndWallpaperSettingsViewController, PHPickerViewControllerDelegate {
    override var showsAllWallpapers: Bool { true }
    private let photoButton = UIButton(type: .system)
    private var loading = false

    override var photoPickerCard: UIButton? { photoButton }

    override func viewDidLoad() {
        super.viewDidLoad()
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = UIColor(white: 0.12, alpha: 1)
        config.baseForegroundColor = .white
        config.title = OWSLocalizedString("SET_WALLPAPER_CHOOSE_PHOTO", comment: "Choose a photo.")
        config.image = UIImage(systemName: "plus")
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 26, weight: .medium)
        config.imagePlacement = .top
        config.imagePadding = 10
        config.titleAlignment = .center
        config.titleLineBreakMode = .byWordWrapping
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes
            result.font = .preferredFont(forTextStyle: .caption1).semibold()
            return result
        }
        config.contentInsets = .init(top: 6, leading: 5, bottom: 6, trailing: 5)
        config.cornerStyle = .fixed
        config.background.cornerRadius = 16
        config.background.strokeColor = .systemGray
        config.background.strokeWidth = 1
        photoButton.configuration = config
        photoButton.heightAnchor.constraint(equalTo: photoButton.widthAnchor, multiplier: 1.34).isActive = true
        photoButton.addAction(UIAction { [weak self] _ in self?.pickPhoto() }, for: .primaryActionTriggered)
    }

    private func pickPhoto() {
        guard !loading, presentedViewController == nil else { return }
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            guard let self, let provider = results.first?.itemProvider else { return }
            self.loading = true
            self.photoButton.isEnabled = false
            self.photoButton.configuration?.showsActivityIndicator = true
            PickedPhotoLoader.loadPreview(provider) { [weak self] image in
                guard let self else { return }
                self.loading = false
                self.photoButton.isEnabled = true
                self.photoButton.configuration?.showsActivityIndicator = false
                guard self.viewIfLoaded?.window != nil, self.presentedViewController == nil else { return }
                guard let image else {
                    OWSActionSheets.showErrorAlert(message: OWSLocalizedString("CHAT_APPEARANCE_WALLPAPER_ERROR", comment: "Wallpaper snapshot failed."))
                    return
                }
                self.showPreview(.photo(selectedPhoto: image))
            }
        }
    }

}

enum PickedPhotoLoader {
    // The provider owns this temporary URL only for the duration of the callback.
    // Decode an oriented, bounded image here before UIKit or the blur pipeline sees it.
    nonisolated static func loadPreview(
        _ provider: NSItemProvider,
        completion: @escaping @MainActor @Sendable (UIImage?) -> Void,
    ) {
        provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, _ in
            let image = autoreleasepool { () -> UIImage? in
                guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 3072,
                    kCGImageSourceShouldCacheImmediately: true,
                ]
                guard let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                      pixels.width > 0, pixels.height > 0 else { return nil }
                return UIImage(cgImage: pixels)
            }
            Task { @MainActor in completion(image) }
        }
    }
}
