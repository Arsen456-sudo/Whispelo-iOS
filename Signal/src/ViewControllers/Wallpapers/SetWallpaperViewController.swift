//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import ImageIO
import PhotosUI
import SignalServiceKit
import SignalUI
import UniformTypeIdentifiers

final class SetWallpaperViewController: ColorAndWallpaperSettingsViewController, PHPickerViewControllerDelegate, PreviewWallpaperDelegate {
    override var showsAllWallpapers: Bool { true }
    private let photoButton = UIButton(type: .system)
    private var loading = false

    override func configurePhotoPicker() {
        var config: UIButton.Configuration
        if #available(iOS 26, *) {
            config = .prominentGlass()
        } else {
            config = .filled()
        }
        config.baseBackgroundColor = .systemBlue
        config.baseForegroundColor = .white
        photoButton.tintColor = .systemBlue
        config.title = OWSLocalizedString("SET_WALLPAPER_CHOOSE_PHOTO", comment: "Title for the wallpaper choose from photos option")
        config.image = UIImage(systemName: "photo")
        config.imagePadding = 8
        config.cornerStyle = .capsule
        config.contentInsets = .init(top: 12, leading: 16, bottom: 12, trailing: 16)
        photoButton.configuration = config
        photoButton.addAction(UIAction { [weak self] _ in self?.pickPhoto() }, for: .primaryActionTriggered)
        let dock = UIView()
        dock.translatesAutoresizingMaskIntoConstraints = false
        photoButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dock)
        dock.addSubview(photoButton)
        let safe = view.safeAreaLayoutGuide
        let width = dock.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -32)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            dock.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
            dock.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            dock.widthAnchor.constraint(lessThanOrEqualToConstant: 480),
            dock.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor),
            width,
            photoButton.leadingAnchor.constraint(equalTo: dock.leadingAnchor),
            photoButton.trailingAnchor.constraint(equalTo: dock.trailingAnchor),
            photoButton.topAnchor.constraint(equalTo: dock.topAnchor),
            photoButton.bottomAnchor.constraint(equalTo: dock.bottomAnchor),
            photoButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 52),
        ])
        setContentScrollView(scroll, for: .bottom)
        if #available(iOS 26, *) {
            let edge = UIScrollEdgeElementContainerInteraction()
            edge.edge = .bottom
            edge.scrollView = scroll
            dock.addInteraction(edge)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let space = photoButton.bounds.height + 20
        if scroll.contentInset.bottom != space {
            scroll.contentInset.bottom = space
            scroll.verticalScrollIndicatorInsets.bottom = space
        }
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

    override func openPreset(_ paper: Wallpaper) {
        guard !loading, presentedViewController == nil else { return }
        if paper == .photo {
            pickPhoto()
        } else {
            showPreview(.preset(selectedWallpaper: paper))
        }
    }

    private func showPreview(_ mode: PreviewWallpaperViewController.Mode) {
        let preview = PreviewWallpaperViewController(mode: mode, thread: thread, delegate: self)
        presentFullScreen(UINavigationController(rootViewController: preview), animated: true)
    }

    func previewWallpaperDidCancel(_ vc: PreviewWallpaperViewController) {
        vc.dismiss(animated: true)
    }

    func previewWallpaperDidComplete(_ vc: PreviewWallpaperViewController) {
        vc.dismiss(animated: true) { [weak self] in
            guard let self, self.navigationController?.topViewController === self else { return }
            self.navigationController?.popViewController(animated: true)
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
