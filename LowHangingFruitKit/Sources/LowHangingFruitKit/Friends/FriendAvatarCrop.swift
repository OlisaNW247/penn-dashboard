import Foundation
import CoreGraphics

/// Where the student put the square window over their photo.
///
/// Why it is a fraction and not pixels: the crop sheet shows a downsampled copy
/// of the photo and the upload cuts the full-size one, so the only thing both
/// can share is a position that does not mention a unit. `scale` is relative to
/// aspect-fill (1 means the window shows the photo's whole short side), and
/// `offset` runs from -1 to 1 along each axis through the photo's overflow
/// (0 centred, -1 flush with the left or top, 1 flush with the right or
/// bottom). Both are clamped here, so a window can never show outside the
/// photo whatever a gesture hands in. The math lives in the Kit so the sheet
/// holds only gesture state.
public struct FriendAvatarCrop: Equatable, Sendable {
    public static let maxScale = 4.0

    public var scale: Double
    public var offset: CGPoint

    public init(scale: Double = 1, offset: CGPoint = .zero) {
        self.scale = scale
        self.offset = offset
        self = clamped()
    }

    /// The centre square, which is what `FriendAvatarImage.prepared(_:)` cuts.
    public static let centered = FriendAvatarCrop()

    /// The same crop with scale in 1...`maxScale` and each offset in -1...1.
    /// Non-finite input falls back to the default for that field.
    public func clamped() -> FriendAvatarCrop {
        func unit(_ v: CGFloat) -> CGFloat { v.isFinite ? min(1, max(-1, v)) : 0 }
        var copy = self
        copy.scale = scale.isFinite ? min(Self.maxScale, max(1, scale)) : 1
        copy.offset = CGPoint(x: unit(offset.x), y: unit(offset.y))
        return copy
    }

    /// The pixel rectangle to cut from an image of `imageSize`: always square
    /// and always inside it. An empty image gives `.zero`.
    public static func rect(imageSize: CGSize, crop: FriendAvatarCrop) -> CGRect {
        let w = imageSize.width, h = imageSize.height
        guard w.isFinite, h.isFinite, w > 0, h > 0 else { return .zero }
        let c = crop.clamped()
        let edge = min(w, h) / CGFloat(c.scale)
        let x = (w - edge) / 2 * (1 + c.offset.x)
        let y = (h - edge) / 2 * (1 + c.offset.y)
        return CGRect(x: min(max(0, x), w - edge), y: min(max(0, y), h - edge), width: edge, height: edge)
    }

    /// Half the photo's overflow past a window of `windowSide` points, per axis,
    /// when the photo is drawn aspect-fill at this crop's scale. It is how far
    /// the photo can shift each way from centre on screen.
    public func halfOverflow(imageSize: CGSize, windowSide: CGFloat) -> CGSize {
        let short = min(imageSize.width, imageSize.height)
        guard short > 0, windowSide > 0 else { return .zero }
        let factor = windowSide / short * CGFloat(clamped().scale)
        return CGSize(width: max(0, (imageSize.width * factor - windowSide) / 2),
                      height: max(0, (imageSize.height * factor - windowSide) / 2))
    }

    /// This crop after the photo is dragged by `translation` points from where
    /// it was when the drag began. The photo follows the finger, so the window
    /// moves the other way over it.
    public func panned(by translation: CGSize, imageSize: CGSize, windowSide: CGFloat) -> FriendAvatarCrop {
        let half = halfOverflow(imageSize: imageSize, windowSide: windowSide)
        var next = self
        if half.width > 0 { next.offset.x = offset.x - translation.width / half.width }
        if half.height > 0 { next.offset.y = offset.y - translation.height / half.height }
        return next.clamped()
    }

    /// This crop at `scale`, with the offsets re-clamped.
    public func zoomed(to scale: Double) -> FriendAvatarCrop {
        var next = self
        next.scale = scale
        return next.clamped()
    }
}
