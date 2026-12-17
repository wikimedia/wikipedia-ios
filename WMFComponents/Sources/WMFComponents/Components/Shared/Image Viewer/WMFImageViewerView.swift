import SwiftUI

public struct WMFImageViewerView: View {
    @ObservedObject var appEnvironment = WMFAppEnvironment.current
    @ObservedObject var viewModel: WMFImageViewerViewModel
    
    public init(viewModel: WMFImageViewerViewModel) {
        self.viewModel = viewModel
    }
    
    public var body: some View {
        TabView(selection: $viewModel.currentImageID) {
            ForEach(viewModel.images) { image in
                WMFImageViewerPageView(image: viewModel.loadedImages[image.id], hasFailed: viewModel.failedImageIDs.contains(image.id), altText: image.altText, didTapEdge: { offset in
                    withAnimation { viewModel.advance(by: offset) }
                })
                    .tag(Optional(image.id))
            }
        }
        .task(id: viewModel.currentImageID) { await viewModel.loadCurrentAndNextImages() }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .background(Color(uiColor: appEnvironment.theme.paperBackground).ignoresSafeArea())
    }
}

private struct WMFImageViewerPageView: View {
    let image: UIImage?
    let hasFailed: Bool
    let altText: String?
    let didTapEdge: (Int) -> Void
    
    @State private var zoomResetToken = 0
    
    var body: some View {
        ZStack {
            WMFImageZoomScrollViewRepresentable(image: image, zoomResetToken: zoomResetToken, didTapEdge: didTapEdge)
                .onDisappear { zoomResetToken += 1 }
            
            if image == nil && !hasFailed {
                ProgressView()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(altText ?? "")
        .accessibilityAddTraits(.isImage)
    }
}

#Preview {
    WMFImageViewerView(viewModel: WMFImageViewerViewModel(images: [
        WMFImageViewerViewModel.Image(id: "A", url: URL(string: "https://en.wikipedia.org/wiki/Cat")!, altText: "A cat"),
        WMFImageViewerViewModel.Image(id: "B", url: URL(string: "https://en.wikipedia.org/wiki/Dog")!),
        WMFImageViewerViewModel.Image(id: "C", url: URL(string: "https://en.wikipedia.org/wiki/Bird")!)
    ], initialImageID: "B", localizedStrings: .init(title: "Title", subtitle: "Subtitle", closeAccessibilityLabel: "Close"), fetchImageData: { url in
        try? await Task.sleep(for: .seconds(1))
        return previewImageData(for: url)
    }))
}

private nonisolated func previewImageData(for url: URL) -> Data {
    let size = CGSize(width: 600, height: 900)
    let number = NSAttributedString(
        string: url.lastPathComponent,
        attributes: [.font: UIFont.systemFont(ofSize: 300, weight: .heavy)]
    )
    let image = UIGraphicsImageRenderer(size: size).image { context in
        UIColor.lightGray.setFill()
        context.fill(CGRect(origin: .zero, size: size))
        let numberSize = number.size()
        number.draw(at: CGPoint(x: (size.width - numberSize.width) / 2,
                                y: (size.height - numberSize.height) / 2))
    }
    return image.pngData()!
}
