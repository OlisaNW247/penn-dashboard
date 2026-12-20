#if os(iOS)
import SwiftUI
import UIKit
import ImageIO
import LowHangingFruitKit

/// A photo the student just picked, waiting to be placed.
struct PickedPhoto: Identifiable {
    let id = UUID()
    let data: Data
}

/// Place the photo under the profile picture's window before it is sent: drag
/// to move, pinch to zoom, the window drawn as the squircle the picture will
/// wear and the rest dimmed.
///
/// Why the sheet shows a downsampled copy: a 48 MP photo decoded whole would
/// stall the sheet and gain nothing at 256 px output. The picked bytes go back
/// to the upload untouched and the Kit cuts the full-size photo from the same
/// fractions (`FriendAvatarCrop`), so what is seen here is what is cut. The
/// copy is decoded once, in `.task`, with the orientation applied, never in
/// `body`.
struct FriendAvatarCropSheet: View {
    @Environment(\.dismiss) private var dismiss

    let data: Data
    let onUse: (FriendAvatarCrop) -> Void

    @State private var picture: CGImage?
    @State private var crop = FriendAvatarCrop.centered
    /// The crop when the current gesture began; nil between gestures.
    @State private var panStart: FriendAvatarCrop?
    @State private var zoomStart: Double?

    nonisolated static let displayLongSide = 1500

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(FriendsCopy.cancel) { dismiss() }
                Spacer()
                Button(FriendsCopy.usePhoto) {
                    onUse(crop)
                    dismiss()
                }
                .disabled(picture == nil)
                .fontWeight(.bold)
            }
            .font(.lhfSans(17, weight: .semibold))
            .foregroundStyle(Color.smoothInk)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            GeometryReader { proxy in
                let side = min(proxy.size.width - 40, proxy.size.height - 40)
                ZStack {
                    if let picture {
                        let size = CGSize(width: picture.width, height: picture.height)
                        let half = crop.halfOverflow(imageSize: size, windowSide: side)
                        let fill = side / min(size.width, size.height) * CGFloat(crop.scale)
                        Image(decorative: picture, scale: 1)
                            .resizable()
                            .frame(width: size.width * fill, height: size.height * fill)
                            .offset(x: -crop.offset.x * half.width, y: -crop.offset.y * half.height)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                        window(side: side)
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .contentShape(Rectangle())
                .gesture(gesture(side: side))
            }
        }
        .background(Color.smoothPaper)
        .presentationDetents([.large])
        .task {
            let bytes = data
            picture = await Task.detached { Self.decode(bytes) }.value
        }
    }

    /// The dim layer with the squircle cut out of it, and its outline.
    private func window(side: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.32, style: .continuous)
        return ZStack {
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .mask(
                    Rectangle()
                        .overlay(shape.frame(width: side, height: side).blendMode(.destinationOut))
                        .compositingGroup()
                )
            shape.stroke(Color.white, lineWidth: 2).frame(width: side, height: side)
        }
        .allowsHitTesting(false)
    }

    private func gesture(side: CGFloat) -> some Gesture {
        let size = picture.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
        let drag = DragGesture()
            .onChanged { value in
                let start = panStart ?? crop
                panStart = start
                var next = start.panned(by: value.translation, imageSize: size, windowSide: side)
                next.scale = crop.scale
                crop = next.clamped()
            }
            .onEnded { _ in panStart = nil }
        let pinch = MagnificationGesture()
            .onChanged { value in
                let start = zoomStart ?? crop.scale
                zoomStart = start
                crop = crop.zoomed(to: start * Double(value))
            }
            .onEnded { _ in zoomStart = nil }
        return drag.simultaneously(with: pinch)
    }

    /// The picture at most `displayLongSide` on its long side, orientation
    /// applied. Nil when the bytes are not an image.
    nonisolated static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: displayLongSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
#endif
