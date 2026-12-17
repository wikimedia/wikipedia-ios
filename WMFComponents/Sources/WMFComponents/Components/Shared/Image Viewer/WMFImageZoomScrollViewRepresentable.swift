import SwiftUI
import UIKit

struct WMFImageZoomScrollViewRepresentable: UIViewRepresentable {
    let image: UIImage?
    
    let zoomResetToken: Int
    
    let didTapEdge: (Int) -> Void

    func makeUIView(context: Context) -> WMFImageZoomScrollView {
        WMFImageZoomScrollView(image: image)
    }

    func updateUIView(_ uiView: WMFImageZoomScrollView, context: Context) {
        uiView.setImage(image)
        uiView.applyZoomResetToken(zoomResetToken)
        uiView.didTapEdge = didTapEdge
    }
}

final class WMFImageZoomScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {

    let imageView: UIImageView
    private var lastBoundsSize: CGSize = .zero
    private var lastZoomResetToken = 0

    private lazy var doubleTapGestureRecognizer: UITapGestureRecognizer = {
        let gestureRecognizer = UITapGestureRecognizer(target: self, action: #selector(didDoubleTap(_:)))
        gestureRecognizer.numberOfTapsRequired = 2
        gestureRecognizer.delegate = self
        return gestureRecognizer
    }()

    private lazy var singleTapGestureRecognizer: UITapGestureRecognizer = {
        let gestureRecognizer = UITapGestureRecognizer(target: self, action: #selector(didSingleTap(_:)))
        gestureRecognizer.delegate = self
        // A single tap waits to see whether it becomes a double tap.
        gestureRecognizer.require(toFail: doubleTapGestureRecognizer)
        return gestureRecognizer
    }()

    /// Called with -1 for a tap on the previous-image edge and 1 for the next-image edge. Not called while zoomed in.
    var didTapEdge: ((Int) -> Void)?

    init(image: UIImage?) {
        imageView = UIImageView(image: image)
        super.init(frame: .zero)
        delegate = self
        addSubview(imageView)

        minimumZoomScale = 1
        maximumZoomScale = 2

        bounces = false
        alwaysBounceHorizontal = false
        alwaysBounceVertical = false

        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never

        addGestureRecognizer(doubleTapGestureRecognizer)
        addGestureRecognizer(singleTapGestureRecognizer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Swaps the image in place, so a page can exist before its image has loaded without its view being replaced.
    func setImage(_ image: UIImage?) {
        guard imageView.image !== image else { return }
        imageView.image = image
        fitImage()
    }

    func applyZoomResetToken(_ token: Int) {
        guard token != lastZoomResetToken else { return }
        lastZoomResetToken = token
        resetZoom()
    }

    private func resetZoom() {
        guard zoomScale != 1 else { return }
        setZoomScale(1, animated: false)
        contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        guard bounds.size != lastBoundsSize else { return }
        lastBoundsSize = bounds.size
        fitImage()
    }

    // MARK: - Private

    @objc private func didSingleTap(_ gestureRecognizer: UITapGestureRecognizer) {
        guard zoomScale == minimumZoomScale else { return }

        guard let direction = edgeDirection(of: gestureRecognizer.location(in: self)) else { return }
        didTapEdge?(effectiveUserInterfaceLayoutDirection == .rightToLeft ? -direction : direction)
    }

    /// -1 for the left edge, 1 for the right edge, nil elsewhere.
    private func edgeDirection(of point: CGPoint) -> Int? {
        // bounds.minX is the scroll offset, so subtract it to get a position within the page.
        let x = point.x - bounds.minX
        let edgeWidth = bounds.width * 0.2
        if x < edgeWidth {
            return -1
        } else if x > bounds.width - edgeWidth {
            return 1
        }
        return nil
    }

    // MARK: - UIGestureRecognizerDelegate

    /// The double tap ignores touches at the edges, so an edge tap can fire without waiting for a second tap.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === doubleTapGestureRecognizer else { return true }
        return zoomScale > minimumZoomScale || edgeDirection(of: touch.location(in: self)) == nil
    }

    @objc private func didDoubleTap(_ gestureRecognizer: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale {
            setZoomScale(minimumZoomScale, animated: true)
        } else {
            // Zoom in on a rect centered on the tap, sized so that it fills the screen at max zoom.
            let tapPoint = gestureRecognizer.location(in: imageView)
            let size = CGSize(width: bounds.width / maximumZoomScale, height: bounds.height / maximumZoomScale)
            let rect = CGRect(x: tapPoint.x - size.width / 2, y: tapPoint.y - size.height / 2, width: size.width, height: size.height)
            zoom(to: rect, animated: true)
        }
    }

    private func fitImage() {
        guard let image = imageView.image,
              image.size.width > 0, image.size.height > 0,
              bounds.width > 0, bounds.height > 0 else { return }

        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let fitSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)

        zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: fitSize)
        contentSize = fitSize
        centerImage()
        contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
    }

    private func centerImage() {
        let horizontalInset = max((bounds.width - contentSize.width) / 2, 0)
        let verticalInset = max((bounds.height - contentSize.height) / 2, 0)
        let inset = UIEdgeInsets(top: verticalInset, left: horizontalInset, bottom: verticalInset, right: horizontalInset)

        if contentInset != inset {
            contentInset = inset
        }
    }
}
