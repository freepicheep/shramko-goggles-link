import CoreMedia
import CoreText
import Foundation
import GogglesLinkCore

/// Pictures in the stream's own format: 1920x1080, NV12, video range.
enum Picture {
    static let format = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    static let width = Int(PictureFrame.gogglesSize.width), height = Int(PictureFrame.gogglesSize.height)
    static let black: UInt8 = 16, noColour: UInt8 = 128

    static func now() -> CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    static func blank() -> CVPixelBuffer? {
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        var created: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, width, height, format, attributes, &created) == kCVReturnSuccess,
              let created else { return nil }
        let isDone = write(to: created) { luma, chroma in
            luma.bytes.initialize(repeating: black, count: luma.bytesPerRow * luma.rows)
            chroma.bytes.initialize(repeating: noColour, count: chroma.bytesPerRow * chroma.rows)
        }
        return isDone ? created : nil
    }

    /// Gives the memory of both planes; false when the picture cannot be opened.
    @discardableResult
    static func write(to picture: CVPixelBuffer, _ body: (FrameStamp.Plane, FrameStamp.Plane) -> Void) -> Bool {
        access(picture, []) { body($0, $1) } != nil
    }

    private static func access<T>(_ picture: CVPixelBuffer, _ flags: CVPixelBufferLockFlags,
                                  _ body: (FrameStamp.Plane, FrameStamp.Plane) -> T) -> T? {
        guard CVPixelBufferGetPlaneCount(picture) == 2,
              CVPixelBufferLockBaseAddress(picture, flags) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(picture, flags) }
        func plane(_ index: Int) -> FrameStamp.Plane? {
            CVPixelBufferGetBaseAddressOfPlane(picture, index).map {
                .init(bytes: $0.assumingMemoryBound(to: UInt8.self),
                      bytesPerRow: CVPixelBufferGetBytesPerRowOfPlane(picture, index),
                      rows: CVPixelBufferGetHeightOfPlane(picture, index))
            }
        }
        guard let luma = plane(0), let chroma = plane(1) else { return nil }
        return body(luma, chroma)
    }

    /// 64 x 36 grey values, each the average of 4 x 4 points of its part of the picture.
    static func thumbnail(of picture: CVPixelBuffer) -> [UInt8]? {
        let (columns, rows, points) = (64, 36, 4)
        return access(picture, .readOnly) { luma, _ in
            let (w, h) = (CVPixelBufferGetWidth(picture) / columns, luma.rows / rows)
            return (0..<(columns * rows)).map { cell in
                let (left, top) = (cell % columns * w, cell / columns * h)
                var sum = 0
                for y in 0..<points {
                    let row = (top + (2 * y + 1) * h / (2 * points)) * luma.bytesPerRow
                    for x in 0..<points { sum += Int(luma.bytes[row + left + (2 * x + 1) * w / (2 * points)]) }
                }
                return UInt8(sum / (points * points))
            }
        }
    }

    /// A black picture with one dim line of text in the middle.
    static func dark(saying text: String) -> CVPixelBuffer? {
        guard let picture = blank() else { return nil }
        write(to: picture) { luma, _ in
            guard let context = CGContext(data: luma.bytes, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: luma.bytesPerRow, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 44, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.42, alpha: 1),
            ]))
            context.textPosition = CGPoint(x: (Double(width) - CTLineGetTypographicBounds(line, nil, nil, nil)) / 2,
                                           y: Double(height) / 2)
            CTLineDraw(line, context)
        }
        return picture
    }
}
