import Foundation
import GogglesProtocol
import Testing
@testable import GogglesStream
#if canImport(VideoToolbox)
import VideoToolbox
#endif

@Suite("The pause picture")
struct StillPictureTests {
    @Test(arguments: [Streamer.hotText, Streamer.idleText]) func textsFitAndHaveAllTheirLetters(text: String) {
        #expect(text.allSatisfy { Letters.shapes[$0] != nil })
        #expect(Letters.shapes.allSatisfy { $0.key == " " || ($0.value.count == 9 && $0.value.allSatisfy { $0.count == 5 }) })
        let lines = StillPicture.wrap(text, at: 40)
        #expect(lines.count <= 2 && lines.allSatisfy { $0.count <= 40 } && lines.joined(separator: " ") == text)
        let picture = StillPicture(saying: text)
        // In the middle, where the goggles' lenses are sharp.
        for (i, pixel) in picture.pixels.enumerated() where pixel != StillPicture.background {
            let (x, y) = (i % StillPicture.width, i / StillPicture.width)
            guard (200..<1720).contains(x), (400..<680).contains(y) else { Issue.record("ink at \(x), \(y)"); return }
        }
        #expect(picture.accessUnit.count < H264.largestPicture / 4)
    }

    @Test func letters() {
        let picture = StillPicture(saying: "P"), left = (1920 - 36) / 2, top = (1080 - 84) / 2
        let drawn = (0..<7).map { row in
            (0..<5).map { picture.pixels[(top + row * 6 + 3) * 1920 + left + $0 * 6 + 3] == StillPicture.ink ? "#" : "." }.joined()
        }
        #expect(drawn == ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."])
    }

    /// What the goggles look for: the delimiter, then the parameters, then the picture.
    @Test func unitsInTheirOrder() {
        #expect(Self.units(of: H264.stillPicture(saying: "Paused")).map { $0[0] & 0x1F } == [9, 7, 8, 5])
    }

    static func units(of stream: [UInt8]) -> [[UInt8]] {
        var units: [[UInt8]] = [], zeros = 0
        for byte in stream {
            if zeros >= 3, byte == 1 {
                if !units.isEmpty { units[units.count - 1].removeLast(3) }
                units.append([])
            } else if !units.isEmpty {
                units[units.count - 1].append(byte)
            }
            zeros = byte == 0 ? zeros + 1 : 0
        }
        return units
    }

    #if canImport(VideoToolbox)
    /// Apple's decoders, the one on the graphics chip and the one in software, show exactly what was drawn.
    @Test(arguments: [true, false], ["", "Paused", Streamer.hotText, Streamer.idleText])
    func aDecoderShowsIt(onTheChip: Bool, text: String) throws {
        let picture = StillPicture(saying: text), units = Self.units(of: picture.accessUnit)
        var format: CMFormatDescription?
        let status = units[1].withUnsafeBufferPointer { one in
            units[2].withUnsafeBufferPointer { two in
                CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2, parameterSetPointers: [one.baseAddress!, two.baseAddress!],
                    parameterSetSizes: [one.count, two.count], nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        let described = try #require(status == noErr ? format : nil)
        #expect(CMVideoFormatDescriptionGetDimensions(described).width == 1920)
        #expect(CMVideoFormatDescriptionGetDimensions(described).height == 1080)

        var session: VTDecompressionSession?
        let decoder = [kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder: onTheChip] as CFDictionary
        let pixels = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] as CFDictionary
        #expect(VTDecompressionSessionCreate(allocator: nil, formatDescription: described, decoderSpecification: decoder,
                                             imageBufferAttributes: pixels, outputCallback: nil, decompressionSessionOut: &session) == noErr)
        let running = try #require(session)
        defer { VTDecompressionSessionInvalidate(running) }

        let slice = units[3], bytes = withUnsafeBytes(of: UInt32(slice.count).bigEndian) { Array($0) } + slice
        var block: CMBlockBuffer?, sample: CMSampleBuffer?, size = bytes.count
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil,
                                           offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        CMBlockBufferReplaceDataBytes(with: bytes, blockBuffer: block!, offsetIntoDestination: 0, dataLength: size)
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: described, sampleCount: 1, sampleTimingEntryCount: 0,
                                  sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)

        let different = Locked<Int?>(nil), result = Locked<OSStatus>(-1)
        VTDecompressionSessionDecodeFrame(running, sampleBuffer: sample!, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
            result.value = status
            guard let image else { return }
            CVPixelBufferLockBaseAddress(image, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
            var count = 0
            let luma = CVPixelBufferGetBaseAddressOfPlane(image, 0)!, lumaRow = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
            let colour = CVPixelBufferGetBaseAddressOfPlane(image, 1)!, colourRow = CVPixelBufferGetBytesPerRowOfPlane(image, 1)
            for y in 0..<1080 {
                let row = UnsafeRawBufferPointer(start: luma + y * lumaRow, count: 1920)
                picture.pixels[(y * 1920)..<((y + 1) * 1920)].withUnsafeBytes { if !$0.elementsEqual(row) { count += 1 } }
                if y < 540, UnsafeRawBufferPointer(start: colour + y * colourRow, count: 1920).contains(where: { $0 != 128 }) { count += 1 }
            }
            different.value = count
        }
        VTDecompressionSessionWaitForAsynchronousFrames(running)
        #expect(result.value == noErr && different.value == 0)
    }
    #endif
}
