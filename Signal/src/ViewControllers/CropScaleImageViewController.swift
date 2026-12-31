//
// Copyright 2017 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import MediaPlayer
import SignalServiceKit
import SignalUI

// This kind of view is tricky.  I've tried to organize things in the
// simplest possible way.
//
// I've tried to avoid the following sources of confusion:
//
// * Points vs. pixels. All variables should have names that
//   reflect the units.  Pretty much everything is done in points
//   except rendering of the output image which is done in pixels.
// * Coordinate systems.  You have a) the src image coordinates
//   b) the image view coordinates c) the output image coordinates.
//   Wherever possible, I've tried to use src image coordinates.
// * Translation & scaling vs. crop region.  The crop region is
//   implicit.  We represent the crop state using the translation
//   and scaling of the "default" crop region (the largest possible
//   crop region, at the origin (upper left) of the source image.
//   Given the translation & scaling, we can determine a) the crop
//   region b) the rectangle at which the src image should be rendered
//   given a dst view or output context that will yield the
//   appropriate cropping.

class CropScaleImageViewController: OWSViewController {

    // MARK: Properties

    let srcImage: UIImage

    let successCompletion: (UIImage, UIImage?) -> Void

    var imageView: UIView!

    // We use a CALayer to render the image for performance reasons.
    var imageLayer: CALayer!

    let dstSizePixels: CGSize
    private let usesRectangularFrame: Bool

    var dstAspectRatio: CGFloat {
        return dstSizePixels.width / dstSizePixels.height
    }

    // The size of the src image in points.
    var srcImageSizePoints: CGSize = CGSize.zero
    // The size of the default crop region, which is the
    // largest crop region with the correct dst aspect ratio
    // that fits in the src image's aspect ratio,
    // in src image point coordinates.
    var srcDefaultCropSizePoints: CGSize = CGSize.zero

    // N = Scaled, zoomed in.
    let kMaxImageScale: CGFloat = 4.0
    // 1.0 = Unscaled, cropped to fill crop rect.
    let kMinImageScale: CGFloat = 1.0
    // This represents the current scaling of the src image.
    var imageScale: CGFloat = 1.0

    // This represents the current translation from the
    // upper-left corner of the src image to the upper-left
    // corner of the crop region in src image point coordinates.
    var srcTranslation: CGPoint = CGPoint.zero

    // space between the cropping circle and the outside edge of the view
    let maskMargin = CGFloat(20)

    // MARK: Initializers

    convenience init(srcImage: UIImage, successCompletion: @escaping (UIImage) -> Void) {
        self.init(srcImage: srcImage, rectangularCropSize: nil) { image, _ in successCompletion(image) }
    }

    init(srcImage: UIImage, rectangularCropSize: CGSize?, successCompletion: @escaping (UIImage, UIImage?) -> Void) {
        // normalized() can be slightly expensive but in practice this is fine.
        self.srcImage = srcImage.normalized()
        self.successCompletion = successCompletion
        self.dstSizePixels = rectangularCropSize ?? .square(CGFloat(OWSProfileManager.maxAvatarDiameterPixels))
        self.usesRectangularFrame = rectangularCropSize != nil
        super.init()

        configureCropAndScale()
    }

    // MARK: Cropping and Scaling

    private func configureCropAndScale() {
        // We use a "unit" view size (long dimension of length 1, short dimension reflects
        // the dst aspect ratio) since we want to be able to perform this logic before we
        // know the actual size of the cropped image view.
        let unitSquareHeight: CGFloat = (dstAspectRatio >= 1.0 ? 1.0 : 1.0 / dstAspectRatio)
        let unitSquareWidth: CGFloat = (dstAspectRatio >= 1.0 ? dstAspectRatio * unitSquareHeight : 1.0)
        let unitSquareSize = CGSize(width: unitSquareWidth, height: unitSquareHeight)

        srcImageSizePoints = srcImage.size
        guard
            srcImageSizePoints.width > 0, srcImageSizePoints.height > 0
        else {
            return
        }

        // Default

        // The "default" (no scaling, no translation) crop frame, expressed in
        // srcImage's coordinate system.
        srcDefaultCropSizePoints = defaultCropSizePoints(dstSizePoints: unitSquareSize)
        assert(srcImageSizePoints.width >= srcDefaultCropSizePoints.width)
        assert(srcImageSizePoints.height >= srcDefaultCropSizePoints.height)

        // By default, center the crop region in the src image.
        srcTranslation = CGPoint(
            x: (srcImageSizePoints.width - srcDefaultCropSizePoints.width) * 0.5,
            y: (srcImageSizePoints.height - srcDefaultCropSizePoints.height) * 0.5,
        )
    }

    // Given a dst size, find the size of the largest crop region
    // that fits in the src image.
    private func defaultCropSizePoints(dstSizePoints: CGSize) -> (CGSize) {
        assert(srcImageSizePoints.width > 0)
        assert(srcImageSizePoints.height > 0)

        let imageAspectRatio = srcImageSizePoints.width / srcImageSizePoints.height
        let dstAspectRatio = dstSizePoints.width / dstSizePoints.height

        var dstCropSizePoints = CGSize.zero
        if imageAspectRatio > dstAspectRatio {
            dstCropSizePoints = CGSize(width: dstSizePoints.width / dstSizePoints.height * srcImageSizePoints.height, height: srcImageSizePoints.height)
        } else {
            dstCropSizePoints = CGSize(width: srcImageSizePoints.width, height: dstSizePoints.height / dstSizePoints.width * srcImageSizePoints.width)
        }
        return dstCropSizePoints
    }

    // MARK: View Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        createViews()
    }

    // MARK: - Create Views

    private func createViews() {

        view.backgroundColor = UIColor.black

        let contentView = UIView()
        contentView.backgroundColor = UIColor.black
        self.view.addSubview(contentView)
        if usesRectangularFrame {
            contentView.autoPinWidthToSuperview()
            contentView.autoPinEdge(toSuperviewSafeArea: .top, withInset: 56)
            contentView.autoPinEdge(toSuperviewSafeArea: .bottom)
        } else {
            contentView.autoPinEdgesToSuperviewEdges()
        }

        let imageView = OWSLayerView(frame: CGRect.zero, layoutCallback: { [weak self] _ in
            guard let strongSelf = self else { return }
            strongSelf.updateImageLayout()
        })
        imageView.clipsToBounds = true
        self.imageView = imageView
        contentView.addSubview(imageView)
        imageView.autoPinEdgesToSuperviewEdges()

        let imageLayer = CALayer()
        self.imageLayer = imageLayer
        imageLayer.contents = srcImage.cgImage
        imageView.layer.addSublayer(imageLayer)

        let maskingView = BezierPathView { [weak self] layer, bounds in
            guard let self else { return }

            let path = UIBezierPath(rect: bounds)
            let frame = self.cropFrame(forBounds: bounds)
            path.append(UIBezierPath(roundedRect: frame, cornerRadius: self.usesRectangularFrame ? 0 : frame.width / 2))
            path.usesEvenOddFillRule = true

            layer.path = path.cgPath
            layer.fillRule = .evenOdd
            layer.fillColor = UIColor.black.cgColor
            layer.opacity = 0.7
        }
        contentView.addSubview(maskingView)
        maskingView.autoPinEdgesToSuperviewEdges()

        if usesRectangularFrame {
            let frameOutline = BezierPathView { [weak self] layer, bounds in
                guard let self else { return }
                layer.path = UIBezierPath(rect: self.cropFrame(forBounds: bounds)).cgPath
                layer.fillColor = UIColor.clear.cgColor
                layer.strokeColor = UIColor.white.cgColor
                layer.lineWidth = 1.5
            }
            frameOutline.isUserInteractionEnabled = false
            contentView.addSubview(frameOutline)
            frameOutline.autoPinEdgesToSuperviewEdges()

            let cancel = createButton(title: CommonStrings.cancelButton, action: UIAction { [weak self] _ in self?.cancelPressed() })
            let save = createButton(title: CommonStrings.saveButton, action: UIAction { [weak self] _ in self?.donePressed() })
            view.addSubview(cancel)
            view.addSubview(save)
            for button in [cancel, save] {
                button.autoPinEdge(toSuperviewSafeArea: .top, withInset: 6)
            }
            cancel.autoPinEdge(toSuperviewSafeArea: .leading)
            save.autoPinEdge(toSuperviewSafeArea: .trailing)
        } else {
            createLegacyControls(in: contentView)
        }

        contentView.isUserInteractionEnabled = true
        contentView.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(sender:))))
        contentView.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan(sender:))))
    }

    private func createLegacyControls(in contentView: UIView) {
        let titleLabel = UILabel()
        titleLabel.textColor = UIColor.white
        titleLabel.textAlignment = .center
        titleLabel.font = UIFont.semiboldFont(ofSize: .scaleFromIPhone5(16))
        titleLabel.text = OWSLocalizedString(
            "CROP_SCALE_IMAGE_VIEW_TITLE",
            comment: "Title for the 'crop/scale image' dialog.",
        )
        contentView.addSubview(titleLabel)
        titleLabel.autoPinWidthToSuperview()
        let titleLabelMargin = CGFloat.scaleFromIPhone5(16)
        titleLabel.autoPinEdge(toSuperviewSafeArea: .top, withInset: titleLabelMargin)

        createButtonRow(contentView: contentView)

    }

    // Given the current bounds for the image view, return the frame of the
    // crop region within that view.
    private func cropFrame(forBounds bounds: CGRect) -> CGRect {
        if usesRectangularFrame {
            let width = max(0, min(bounds.width - 2 * maskMargin, (bounds.height - 2 * maskMargin) * dstAspectRatio))
            let height = width / dstAspectRatio
            return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
        }
        let radius = min(bounds.size.width, bounds.size.height) * 0.5 - self.maskMargin
        // Center the circle's bounding rectangle
        let circleRect = CGRect(x: bounds.size.width * 0.5 - radius, y: bounds.size.height * 0.5 - radius, width: radius * 2, height: radius * 2)
        return circleRect
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        updateImageLayout()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        view.layoutIfNeeded()
        updateImageLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        updateImageLayout()
    }

    // Given a src image size and a dst view size, this finds the bounds
    // of the largest rectangular crop region with the correct dst aspect
    // ratio that fits in the src image's aspect ratio, in src image point
    // coordinates.
    private func defaultCropFramePoints(imageSizePoints: CGSize, viewSizePoints: CGSize) -> (CGRect) {
        let imageAspectRatio = imageSizePoints.width / imageSizePoints.height
        let viewAspectRatio = viewSizePoints.width / viewSizePoints.height

        var defaultCropSizePoints = CGSize.zero
        if imageAspectRatio > viewAspectRatio {
            defaultCropSizePoints = CGSize(width: viewSizePoints.width / viewSizePoints.height * imageSizePoints.height, height: imageSizePoints.height)
        } else {
            defaultCropSizePoints = CGSize(width: imageSizePoints.width, height: viewSizePoints.height / viewSizePoints.width * imageSizePoints.width)
        }

        let defaultCropOriginPoints = CGPoint(
            x: (imageSizePoints.width - defaultCropSizePoints.width) * 0.5,
            y: (imageSizePoints.height - defaultCropSizePoints.height) * 0.5,
        )
        assert(defaultCropOriginPoints.x >= 0)
        assert(defaultCropOriginPoints.y >= 0)
        assert(defaultCropOriginPoints.x <= imageSizePoints.width - defaultCropSizePoints.width)
        assert(defaultCropOriginPoints.y <= imageSizePoints.height - defaultCropSizePoints.height)
        return CGRect(origin: defaultCropOriginPoints, size: defaultCropSizePoints)
    }

    // Updates the image view _AND_ normalizes the current scale/translate state.
    private func updateImageLayout() {
        guard let imageView = self.imageView else {
            return
        }
        guard srcImageSizePoints.width > 0, srcImageSizePoints.height > 0 else {
            return
        }
        guard srcDefaultCropSizePoints.width > 0, srcDefaultCropSizePoints.height > 0 else {
            return
        }

        // The size of the image view (should be full screen).
        let imageViewSizePoints = imageView.frame.size
        guard
            imageViewSizePoints.width > 0, imageViewSizePoints.height > 0
        else {
            return
        }
        // The frame of the crop circle within the image view.
        let cropFrame = self.cropFrame(forBounds: CGRect(origin: CGPoint.zero, size: imageViewSizePoints))

        // Normalize the scaling property.
        imageScale = max(kMinImageScale, min(kMaxImageScale, imageScale))

        let srcCropSizePoints = CGSize(
            width: srcDefaultCropSizePoints.width / imageScale,
            height: srcDefaultCropSizePoints.height / imageScale,
        )

        let minSrcTranslationPoints = CGPoint.zero

        // Prevent panning outside of image area.
        let maxSrcTranslationPoints = CGPoint(
            x: srcImageSizePoints.width - srcCropSizePoints.width,
            y: srcImageSizePoints.height - srcCropSizePoints.height,
        )

        // Normalize the translation property
        srcTranslation = CGPoint(
            x: max(minSrcTranslationPoints.x, min(maxSrcTranslationPoints.x, srcTranslation.x)),
            y: max(minSrcTranslationPoints.y, min(maxSrcTranslationPoints.y, srcTranslation.y)),
        )

        // The frame of the image layer in crop frame coordinates.
        let rawImageLayerFrame = imageRenderRect(forDstSize: cropFrame.size)
        // The frame of the image layer in image view coordinates.
        let imageLayerFrame = CGRect(
            x: rawImageLayerFrame.origin.x + cropFrame.origin.x,
            y: rawImageLayerFrame.origin.y + cropFrame.origin.y,
            width: rawImageLayerFrame.size.width,
            height: rawImageLayerFrame.size.height,
        )

        // Disable implicit animations for snappier panning/zooming.
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        imageLayer.frame = imageLayerFrame

        CATransaction.commit()
    }

    // Give the size of a given view or image context into which we
    // will render the source image, return the frame (in that
    // view/context's coordinate system) to render the source image.
    //
    // Gathering this logic in a single function ensures that the
    // output will be WYSIWYG with the view state.
    private func imageRenderRect(forDstSize dstSize: CGSize) -> CGRect {

        let srcCropSizePoints = CGSize(
            width: srcDefaultCropSizePoints.width / imageScale,
            height: srcDefaultCropSizePoints.height / imageScale,
        )

        let srcToViewRatio = dstSize.width / srcCropSizePoints.width

        return CGRect(
            origin: CGPoint(
                x: srcTranslation.x * -srcToViewRatio,
                y: srcTranslation.y * -srcToViewRatio,
            ),
            size: CGSize(
                width: srcImageSizePoints.width * +srcToViewRatio,
                height: srcImageSizePoints.height * +srcToViewRatio,
            ),
        )
    }

    var srcTranslationAtPinchStart: CGPoint = CGPoint.zero
    var imageScaleAtPinchStart: CGFloat = 0
    var lastPinchLocation: CGPoint = CGPoint.zero
    var lastPinchScale: CGFloat = 1.0

    @objc
    private func handlePinch(sender: UIPinchGestureRecognizer) {
        switch sender.state {
        case .possible:
            break
        case .began:
            srcTranslationAtPinchStart = srcTranslation
            imageScaleAtPinchStart = imageScale

            lastPinchLocation =
                sender.location(in: sender.view)
            lastPinchScale = sender.scale
        case .changed, .ended:
            if sender.numberOfTouches > 1 {
                let location =
                    sender.location(in: sender.view)
                guard lastPinchScale > 0 else { return }
                let scaleDiff = sender.scale / lastPinchScale

                // Keep the source pixel under the fingertips fixed while scaling
                // and moving, even when the pinch starts away from the center.
                let frame = cropFrame(forBounds: imageView.bounds)
                guard frame.width > 0 else { return }
                let before = srcDefaultCropSizePoints.width / (imageScale * frame.width)
                imageScale = max(kMinImageScale, min(kMaxImageScale, imageScale * scaleDiff))
                let after = srcDefaultCropSizePoints.width / (imageScale * frame.width)
                srcTranslation.x += (lastPinchLocation.x - frame.minX) * before - (location.x - frame.minX) * after
                srcTranslation.y += (lastPinchLocation.y - frame.minY) * before - (location.y - frame.minY) * after

                lastPinchLocation = location
                lastPinchScale = sender.scale
            }
        case .cancelled, .failed:
            srcTranslation = srcTranslationAtPinchStart
            imageScale = imageScaleAtPinchStart
        @unknown default:
            owsFailDebug("Unexpected enum value.")
            srcTranslation = srcTranslationAtPinchStart
            imageScale = imageScaleAtPinchStart
        }

        updateImageLayout()
    }

    var srcTranslationAtPanStart: CGPoint = CGPoint.zero

    @objc
    private func handlePan(sender: UIPanGestureRecognizer) {
        switch sender.state {
        case .possible:
            break
        case .began:
            srcTranslationAtPanStart = srcTranslation
        case .changed, .ended:
            let width = cropFrame(forBounds: imageView.bounds).width
            guard width > 0 else { return }
            let srcCropSizePoints = CGSize(
                width: srcDefaultCropSizePoints.width / imageScale,
                height: srcDefaultCropSizePoints.height / imageScale,
            )

            let viewToSrcRatio = srcCropSizePoints.width / width

            let gestureTranslation =
                sender.translation(in: sender.view)

            // Update translation.
            srcTranslation = CGPoint(
                x: srcTranslationAtPanStart.x + gestureTranslation.x * -viewToSrcRatio,
                y: srcTranslationAtPanStart.y + gestureTranslation.y * -viewToSrcRatio,
            )
        case .cancelled, .failed:
            srcTranslation
                = srcTranslationAtPanStart
        @unknown default:
            owsFailDebug("Unexpected enum value.")
            srcTranslation
                = srcTranslationAtPanStart
        }

        updateImageLayout()
    }

    private func createButtonRow(contentView: UIView) {
        let buttonTopMargin = CGFloat.scaleFromIPhone5To7Plus(30, 40)
        let buttonBottomMargin = CGFloat.scaleFromIPhone5To7Plus(25, 40)

        let buttonRow = UIView()
        self.view.addSubview(buttonRow)
        buttonRow.autoPinWidthToSuperview()
        buttonRow.autoPinEdge(toSuperviewEdge: .bottom, withInset: buttonBottomMargin)
        buttonRow.autoPinEdge(.top, to: .bottom, of: contentView, withOffset: buttonTopMargin)

        let cancelButton = createButton(
            title: CommonStrings.cancelButton,
            action: UIAction { [weak self] _ in self?.cancelPressed() },
        )
        buttonRow.addSubview(cancelButton)
        cancelButton.autoPinEdge(toSuperviewEdge: .top)
        cancelButton.autoPinEdge(toSuperviewEdge: .bottom)
        cancelButton.autoPinEdge(toSuperviewEdge: .left)

        let doneButton = createButton(
            title: CommonStrings.doneButton,
            action: UIAction { [weak self] _ in self?.donePressed() },
        )
        buttonRow.addSubview(doneButton)
        doneButton.autoPinEdge(toSuperviewEdge: .top)
        doneButton.autoPinEdge(toSuperviewEdge: .bottom)
        doneButton.autoPinEdge(toSuperviewEdge: .right)
    }

    private func createButton(title: String, action: UIAction) -> UIButton {
        let buttonFont = UIFont.semiboldFont(ofSize: .scaleFromIPhone5To7Plus(18, 22))
        let buttonWidth = CGFloat.scaleFromIPhone5To7Plus(110, 140)
        let buttonHeight = max(44, CGFloat.scaleFromIPhone5To7Plus(35, 45))

        let button = UIButton()
        button.setTitle(title, for: .normal)
        button.setTitleColor(UIColor.white, for: .normal)
        button.titleLabel!.font = buttonFont
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.75
        button.addAction(action, for: .primaryActionTriggered)
        button.autoSetDimension(.width, toSize: buttonWidth)
        button.autoSetDimension(.height, toSize: buttonHeight)
        return button
    }

    // MARK: - Event Handlers

    private func cancelPressed() {
        dismiss(animated: true, completion: nil)
    }

    private var finishingCrop = false

    private func donePressed() {
        guard !finishingCrop, !isBeingDismissed, presentedViewController == nil else { return }
        finishingCrop = true
        guard let image = generateDstImage() else {
            finishingCrop = false
            OWSActionSheets.showErrorAlert(message: OWSLocalizedString("CHAT_APPEARANCE_WALLPAPER_ERROR", comment: "Photo could not be rendered."))
            return
        }
        let surroundings = usesRectangularFrame ? autoreleasepool { generateSurroundingImage() } : nil
        let callback = successCompletion
        dismiss(animated: true) {
            callback(image, surroundings)
        }
    }

    // MARK: - Output

    private func generateSurroundingImage() -> UIImage? {
        guard let pixels = srcImage.cgImage, srcImageSizePoints.width > 0,
              imageScale.isFinite, imageScale > 0 else { return nil }
        let scale = CGFloat(pixels.width) / srcImageSizePoints.width
        let bounds = CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height)
        let visible = CGRect(
            x: srcTranslation.x * scale,
            y: srcTranslation.y * scale,
            width: srcDefaultCropSizePoints.width * scale / imageScale,
            height: srcDefaultCropSizePoints.height * scale / imageScale,
        ).intersection(bounds)
        guard !visible.isEmpty else { return nil }
        let below = CGRect(x: visible.minX, y: visible.maxY, width: visible.width, height: bounds.maxY - visible.maxY)
        let sides = [
            CGRect(x: 0, y: visible.minY, width: visible.minX, height: visible.height),
            CGRect(x: visible.maxX, y: visible.minY, width: bounds.maxX - visible.maxX, height: visible.height),
            CGRect(x: visible.minX, y: 0, width: visible.width, height: visible.minY),
        ]
        let region = below.height >= 3 ? below : sides.max { $0.width * $0.height < $1.width * $1.height }
        guard let region, region.width >= 3, region.height >= 3,
              let crop = pixels.cropping(to: region.integral.intersection(bounds)) else { return nil }
        // Only a blurred texture is needed outside the saved crop.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 144, height: 96)
        let texture = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIImage(cgImage: crop).draw(in: CGRect(origin: .zero, size: size))
        }
        return try? texture.withGaussianBlur(radius: 12)
    }

    func generateDstImage() -> UIImage? {
        guard imageScale.isFinite, imageScale > 0,
              srcDefaultCropSizePoints.width > 0, srcDefaultCropSizePoints.height > 0,
              dstSizePixels.width.isFinite, dstSizePixels.height.isFinite,
              dstSizePixels.width >= 1, dstSizePixels.height >= 1 else { return nil }
        let target = imageRenderRect(forDstSize: dstSizePixels)
        guard target.origin.x.isFinite, target.origin.y.isFinite, target.width.isFinite,
              target.height.isFinite, !target.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: dstSizePixels, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            srcImage.draw(in: target)
        }
    }
}
