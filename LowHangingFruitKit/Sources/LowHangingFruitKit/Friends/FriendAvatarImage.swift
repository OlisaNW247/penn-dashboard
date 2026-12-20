import Foundation
#if canImport(ImageIO)
import ImageIO
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// Turns a picked photo into the small square JPEG a friends profile picture is.
///
/// Why it rebuilds the picture from its pixels: a camera photo carries GPS,
/// timestamps and the device model, and a friend's picture is shown to people
/// the student has never told where they were. The new JPEG is encoded with
/// only a quality setting, so no source property can ride along, and the
/// orientation flag is applied to the pixels first (the thumbnail step does
/// it) because the flag itself is thrown away. The crop is the student's window
/// (`FriendAvatarCrop`), the centre square when they did not place one.
///
/// ImageIO and CoreGraphics only, so the macOS slice that `swift test` builds
/// compiles it like the phone does.
public enum FriendAvatarImage {
    public static let side = 256
    public static let maxBytes = 60_000

    /// JPEG bytes of the centre square at `side` pixels, no larger than
    /// `maxBytes`, or nil when `data` is not a picture or will not fit (quality
    /// steps down until it does).
    public static func prepared(_ data: Data) -> Data? {
        prepared(data, crop: .centered)
    }

    /// The same, cut where the student put the window. The orientation flag is
    /// applied to the pixels first (the thumbnail step does it), so `crop` is
    /// read against the picture as the student saw it, not as the sensor
    /// stored it.
    public static func prepared(_ data: Data, crop: FriendAvatarCrop) -> Data? {
        guard !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        // Ask for a thumbnail whose cut window is the target size, so the crop
        // below keeps full detail even zoomed in; capped so a hostile 1:1000
        // strip cannot ask for a gigantic bitmap. ImageIO never returns more
        // than the picture holds.
        let short = min(width, height), long = max(width, height)
        let zoom = crop.clamped().scale
        let wanted = min(4096, max(side, Int((Double(long) * Double(side) * zoom / Double(short)).rounded(.up))))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(wanted, long),
        ]
        guard let full = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let square = squared(full, crop: crop) else { return nil }
        for quality in [0.85, 0.7, 0.55, 0.4, 0.3, 0.2, 0.1] {
            if let jpeg = encode(square, quality: quality), jpeg.count <= maxBytes { return jpeg }
        }
        return nil
    }

    /// The window of `image` drawn at `side` by `side` (up or down).
    private static func squared(_ image: CGImage, crop: FriendAvatarCrop) -> CGImage? {
        let rect = FriendAvatarCrop.rect(imageSize: CGSize(width: image.width, height: image.height), crop: crop)
            .integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard rect.width >= 1, rect.height >= 1,
              let cropped = image.cropping(to: rect),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }

    private static func encode(_ image: CGImage, quality: Double) -> Data? {
        let output = NSMutableData()
        let type: CFString
        #if canImport(UniformTypeIdentifiers)
        type = UTType.jpeg.identifier as CFString
        #else
        type = "public.jpeg" as CFString
        #endif
        guard let destination = CGImageDestinationCreateWithData(output, type, 1, nil) else { return nil }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
#endif
