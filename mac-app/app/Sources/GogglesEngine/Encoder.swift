import CoreMedia
import Foundation
import GogglesLinkCore
import GogglesProtocol
import GogglesStream
import VideoToolbox

/// Apple's hardware H.264 encoder, set up the way the goggles' decoder wants it: High profile, no B-frames, one
/// reference picture, a key picture on a fixed period, constant bitrate, low delay. (As in gl-capture.)
final class Encoder: @unchecked Sendable {      // the session is thread-safe; the rest is immutable
    static let name = "h264_videotoolbox"

    struct Settings {
        var fps: Int, megabits: Double, keyframeSeconds: Int
    }

    private let session: VTCompressionSession
    private let wantsKey = Locked(false)
    private let deliver: @Sendable ([UInt8], Bool) -> Void

    /// - Parameter deliver: gets every encoded picture, on a thread of the encoder.
    init(_ settings: Settings, deliver: @escaping @Sendable ([UInt8], Bool) -> Void) throws {
        var created: VTCompressionSession?
        let size = PictureFrame.gogglesSize
        let status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(size.width), height: Int32(size.height), codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil, imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &created)
        guard status == noErr, let created else { throw Self.failure("VTCompressionSessionCreate \(status)") }
        (session, self.deliver) = (created, deliver)
        try configure(settings)
    }

    deinit { VTCompressionSessionInvalidate(session) }

    func requestKeyPicture() { wantsKey.value = true }

    func encode(_ picture: CVPixelBuffer, at time: CMTime) throws {
        let isKeyWanted = wantsKey.with { wants in
            defer { wants = false }
            return wants
        }
        let key = isKeyWanted ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: picture, presentationTimeStamp: time, duration: .invalid,
            frameProperties: key, infoFlagsOut: nil) { [deliver] status, _, sample in
                // A picture the encoder dropped: the next one follows.
                guard status == noErr, let sample, let (unit, isKey) = Self.accessUnit(of: sample) else { return }
                deliver(unit, isKey)
            }
        guard status == noErr else { throw SourceFailure("encoding failed (\(status))") }
    }

    /// Returns when everything handed in has been delivered.
    func finish() { VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) }

    private static func failure(_ text: String) -> SourceFailure { SourceFailure("the encoder did not start: \(text)") }

    private func configure(_ settings: Settings) throws {
        func set(_ key: CFString, _ value: CFTypeRef) -> OSStatus { VTSessionSetProperty(session, key: key, value: value) }
        let (fps, seconds) = (settings.fps, settings.keyframeSeconds)
        let required: [(CFString, CFTypeRef)] = [
            (kVTCompressionPropertyKey_RealTime, kCFBooleanTrue),
            (kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_High_AutoLevel),
            (kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse),
            (kVTCompressionPropertyKey_MaxKeyFrameInterval, (fps * seconds) as CFNumber),
            (kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, seconds as CFNumber),
            (kVTCompressionPropertyKey_ExpectedFrameRate, fps as CFNumber),
        ]
        for (key, value) in required {
            let status = set(key, value)
            guard status == noErr else { throw Self.failure("\(key) refused (\(status))") }
        }
        // Constant bitrate where the encoder has it; else an average with a hard limit per second.
        let bits = Int(settings.megabits * 1_000_000)
        if set(kVTCompressionPropertyKey_ConstantBitRate, bits as CFNumber) != noErr {
            let average = set(kVTCompressionPropertyKey_AverageBitRate, bits as CFNumber)
            guard average == noErr else { throw Self.failure("bitrate refused (\(average))") }
            _ = set(kVTCompressionPropertyKey_DataRateLimits, [bits / 8, 1] as CFArray)
        }
        // Wishes: encoders that do not know them still work.
        _ = set(kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, kCFBooleanTrue)
        _ = set(kVTCompressionPropertyKey_ReferenceBufferCount, 1 as CFNumber)
        let ready = VTCompressionSessionPrepareToEncodeFrames(session)
        guard ready == noErr else { throw Self.failure("prepare failed (\(ready))") }
    }

    private static func accessUnit(of sample: CMSampleBuffer) -> ([UInt8], isKey: Bool)? {
        guard let format = sample.formatDescription, let data = try? sample.dataBuffer?.dataBytes(),
              let lengthSize = format.nalUnitHeaderLength else { return nil }
        let isKey = !(sample.sampleAttachments.first?[.notSync] as? Bool ?? false)
        let sets = isKey ? format.parameterSets.map { [UInt8]($0) } : []
        return data.withUnsafeBytes { H264.accessUnit(lengthPrefixed: $0, lengthSize: Int(lengthSize), parameterSets: sets) }
            .map { ($0, isKey) }
    }
}
