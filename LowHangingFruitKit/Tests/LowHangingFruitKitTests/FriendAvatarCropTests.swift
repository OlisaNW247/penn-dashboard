import Foundation
import Testing
import ImageIO
import UniformTypeIdentifiers
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// The crop step of a friends profile picture: the window math (pure), the cut
// applied to real pixels, and the screens' wiring (source scans).

private func src(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

/// Left half red, right half blue, `width` by `height`, with an EXIF orientation
/// and a GPS dictionary.
private func twoTone(width: Int, height: Int, orientation: Int = 1) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
    let out = NSMutableData()
    let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
    let props: [CFString: Any] = [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 39.95, kCGImagePropertyGPSLongitude: 75.19],
    ]
    CGImageDestinationAddImage(destination, context.makeImage()!, props as CFDictionary)
    precondition(CGImageDestinationFinalize(destination))
    return out as Data
}

/// Mean red and blue of the left and right quarter of a JPEG's centre row.
private func sides(_ jpeg: Data) -> (left: (r: Int, b: Int), right: (r: Int, b: Int)) {
    let source = CGImageSourceCreateWithData(jpeg as CFData, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: image.width * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    func at(_ x: Int) -> (r: Int, b: Int) {
        let i = ((image.height / 2) * image.width + x) * 4
        return (Int(pixels[i]), Int(pixels[i + 2]))
    }
    return (at(image.width / 8), at(image.width * 7 / 8))
}

@Suite("Friend avatar crop")
struct FriendAvatarCropTests {
    @Test("scale 1 cuts the short side, flush at each offset extreme")
    func scaleOne() {
        let land = CGSize(width: 400, height: 200)
        #expect(FriendAvatarCrop.rect(imageSize: land, crop: .centered) == CGRect(x: 100, y: 0, width: 200, height: 200))
        #expect(FriendAvatarCrop.rect(imageSize: land, crop: .init(scale: 1, offset: CGPoint(x: -1, y: 0))).minX == 0)
        #expect(FriendAvatarCrop.rect(imageSize: land, crop: .init(scale: 1, offset: CGPoint(x: 1, y: 0))).maxX == 400)
        let port = CGSize(width: 200, height: 400)
        #expect(FriendAvatarCrop.rect(imageSize: port, crop: .init(scale: 1, offset: CGPoint(x: 0, y: -1))).minY == 0)
        #expect(FriendAvatarCrop.rect(imageSize: port, crop: .init(scale: 1, offset: CGPoint(x: 0, y: 1))).maxY == 400)
        let square = CGSize(width: 300, height: 300)
        #expect(FriendAvatarCrop.rect(imageSize: square, crop: .init(scale: 1, offset: CGPoint(x: 1, y: -1)))
                == CGRect(x: 0, y: 0, width: 300, height: 300))
    }

    @Test("scale 2 halves the window and moves it through the overflow")
    func scaleTwo() {
        let land = CGSize(width: 400, height: 200)
        #expect(FriendAvatarCrop.rect(imageSize: land, crop: .init(scale: 2, offset: .zero))
                == CGRect(x: 150, y: 50, width: 100, height: 100))
        #expect(FriendAvatarCrop.rect(imageSize: land, crop: .init(scale: 2, offset: CGPoint(x: -1, y: -1)))
                == CGRect(x: 0, y: 0, width: 100, height: 100))
        #expect(FriendAvatarCrop.rect(imageSize: land, crop: .init(scale: 2, offset: CGPoint(x: 1, y: 1)))
                == CGRect(x: 300, y: 100, width: 100, height: 100))
        let square = CGSize(width: 300, height: 300)
        #expect(FriendAvatarCrop.rect(imageSize: square, crop: .init(scale: 2, offset: CGPoint(x: 1, y: 1)))
                == CGRect(x: 150, y: 150, width: 150, height: 150))
    }

    @Test("clamping keeps scale in 1...4 and offsets in -1...1, and the rect inside")
    func clamping() {
        let wild = FriendAvatarCrop(scale: 99, offset: CGPoint(x: 9, y: -9))
        #expect(wild.scale == 4 && wild.offset == CGPoint(x: 1, y: -1))
        #expect(FriendAvatarCrop(scale: 0.2).scale == 1)
        #expect(FriendAvatarCrop(scale: .nan, offset: CGPoint(x: CGFloat.infinity, y: CGFloat.nan)) == .centered)
        for size in [CGSize(width: 4000, height: 3000), CGSize(width: 10, height: 900), CGSize(width: 64, height: 64)] {
            for s in [1.0, 1.7, 4.0] {
                for o in [-1.0, 0.3, 1.0] {
                    let r = FriendAvatarCrop.rect(imageSize: size, crop: .init(scale: s, offset: CGPoint(x: o, y: -o)))
                    #expect(r.width == r.height)
                    #expect(r.minX >= 0 && r.minY >= 0 && r.maxX <= size.width + 1e-9 && r.maxY <= size.height + 1e-9)
                }
            }
        }
        #expect(FriendAvatarCrop.rect(imageSize: .zero, crop: .centered) == .zero)
    }

    @Test("dragging the photo right moves the window left, clamped")
    func panning() {
        let size = CGSize(width: 400, height: 200)
        let half = FriendAvatarCrop.centered.halfOverflow(imageSize: size, windowSide: 100)
        #expect(half == CGSize(width: 50, height: 0))
        let moved = FriendAvatarCrop.centered.panned(by: CGSize(width: 25, height: 40), imageSize: size, windowSide: 100)
        #expect(moved.offset == CGPoint(x: -0.5, y: 0))
        #expect(FriendAvatarCrop.centered.panned(by: CGSize(width: -900, height: 0), imageSize: size, windowSide: 100)
                .offset.x == 1)
    }

    @Test("output is 256 square, under the cap, with no EXIF or GPS")
    func output() throws {
        let jpeg = try #require(FriendAvatarImage.prepared(twoTone(width: 600, height: 300),
                                                           crop: .init(scale: 2, offset: CGPoint(x: 1, y: 0))))
        #expect(jpeg.count <= FriendAvatarImage.maxBytes)
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 256)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 256)
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        #expect(props[kCGImagePropertyTIFFDictionary] == nil)
    }

    @Test("the offset picks the part of the photo that is cut")
    func cutsWhereTold() throws {
        let data = twoTone(width: 600, height: 300)
        let left = try #require(FriendAvatarImage.prepared(data, crop: .init(scale: 1, offset: CGPoint(x: -1, y: 0))))
        let right = try #require(FriendAvatarImage.prepared(data, crop: .init(scale: 1, offset: CGPoint(x: 1, y: 0))))
        #expect(sides(left).left.r > 200 && sides(left).right.r > 200)
        #expect(sides(right).left.b > 200 && sides(right).right.b > 200)
        let middle = try #require(FriendAvatarImage.prepared(data))
        #expect(sides(middle).left.r > 200 && sides(middle).right.b > 200)
    }

    @Test("a rotated source is cropped as the student saw it")
    func orientation() throws {
        // Stored 600 x 300, left red and right blue; orientation 6 shows it
        // turned a quarter clockwise, 300 x 600, red on top. The student saw a
        // portrait, so the top-flush window must be the red half.
        let data = twoTone(width: 600, height: 300, orientation: 6)
        let top = try #require(FriendAvatarImage.prepared(data, crop: .init(scale: 1, offset: CGPoint(x: 0, y: -1))))
        let bottom = try #require(FriendAvatarImage.prepared(data, crop: .init(scale: 1, offset: CGPoint(x: 0, y: 1))))
        #expect(sides(top).left.r > 200 && sides(top).right.r > 200)
        #expect(sides(bottom).left.b > 200 && sides(bottom).right.b > 200)
    }

    @Test("the default call is the centred crop; junk is nil")
    func defaults() throws {
        let data = twoTone(width: 500, height: 300)
        #expect(FriendAvatarImage.prepared(data) == FriendAvatarImage.prepared(data, crop: .centered))
        #expect(FriendAvatarImage.prepared(Data([1, 2, 3]), crop: .centered) == nil)
    }

    @Test("the page opens the crop sheet after the picker and no longer uploads from it")
    func wiring() throws {
        let page = try src("FriendsPage.swift")
        let save = try #require(page.range(of: "private func savePhoto")).lowerBound
        let tail = String(page[save...])
        let body = String(tail[..<(tail.range(of: "private func removePhoto")?.lowerBound ?? tail.endIndex)])
        #expect(body.contains("cropping = PickedPhoto(data: data)"))
        #expect(page.contains("FriendAvatarCropSheet(data: photo.data)"))
        #expect(page.contains("friendsSetAvatar(photo.data, crop: crop)"))
        // The only no-crop call left is the macOS branch, after the iOS one.
        let ios = try #require(body.range(of: "#if os(iOS)"))
        let other = try #require(body.range(of: "#else"))
        #expect(!body[ios.upperBound..<other.lowerBound].contains("friendsSetAvatar"))
        let sheet = try src("FriendAvatarCropSheet.swift")
        #expect(sheet.hasPrefix("#if os(iOS)"))
        #expect(sheet.contains("MagnificationGesture") && sheet.contains(".simultaneously(with:"))
        #expect(sheet.contains("kCGImageSourceThumbnailMaxPixelSize"))
        #expect(!sheet.contains("var body: some View {\n        let picture"))
        let appState = try src("AppState+FriendsAvatar.swift")
        #expect(appState.contains("func friendsSetAvatar(_ data: Data, crop: FriendAvatarCrop)"))
        #expect(appState.contains("func friendsSetAvatar(_ data: Data) async"))
    }

    @Test("the new strings are lowercase and short")
    func copy() {
        #expect(FriendsCopy.usePhoto == "use photo")
        #expect(FriendsCopy.allStrings.contains("use photo"))
    }
}
