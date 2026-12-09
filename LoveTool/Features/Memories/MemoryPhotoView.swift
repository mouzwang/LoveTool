import SwiftUI
import ImageIO

struct MemoryPhotoView: View {
    let url: URL?
    var edge: Int = 1000
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                AppTheme.memoryPanel
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else if failed {
                    VStack(spacing: 6) { Image(systemName: "photo.badge.exclamationmark"); Text("照片暂时无法读取").font(.caption) }.foregroundStyle(AppTheme.memoryMuted)
                } else { ProgressView().tint(AppTheme.memoryMuted) }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
        }
        .clipped()
        .task(id: url) {
            image = nil; failed = false
            guard let url else { failed = true; return }
            let size = edge
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: size] as CFDictionary) else { return nil }
                return UIImage(cgImage: cg)
            }.value
            guard !Task.isCancelled else { return }
            image = loaded; failed = loaded == nil
        }
    }
}

struct MemoryZoomPhoto: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView(); scroll.minimumZoomScale = 1; scroll.maximumZoomScale = 5
        scroll.delegate = context.coordinator; scroll.backgroundColor = .black
        let image = UIImageView(); image.contentMode = .scaleAspectFit; image.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(image); context.coordinator.image = image
        NSLayoutConstraint.activate([image.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor), image.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor), image.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), image.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor), image.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor), image.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)])
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:))); doubleTap.numberOfTapsRequired = 2; scroll.addGestureRecognizer(doubleTap)
        return scroll
    }
    func updateUIView(_ view: UIScrollView, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url; view.setZoomScale(1, animated: false)
        context.coordinator.loading?.cancel()
        context.coordinator.loading = Task { @MainActor in
            let sourceURL = url
            let result = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 4096] as CFDictionary) else { return nil }
                return UIImage(cgImage: cg)
            }.value
            if !Task.isCancelled { context.coordinator.image?.image = result }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    static func dismantleUIView(_ uiView: UIScrollView, coordinator: Coordinator) { coordinator.loading?.cancel() }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        var image: UIImageView?
        var url: URL?
        var loading: Task<Void, Never>?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }
        @objc func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll = gesture.view as? UIScrollView else { return }
            scroll.setZoomScale(scroll.zoomScale > 1 ? 1 : 2.5, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }
}
