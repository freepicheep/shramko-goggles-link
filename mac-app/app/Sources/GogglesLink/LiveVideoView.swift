import AppKit
import AVFoundation
import CoreMedia
import GogglesLinkCore
import SwiftUI

/// The goggles' picture: an AVSampleBufferDisplayLayer decodes the H.264 with VideoToolbox. A unit is only re-wrapped
/// (start codes become lengths) into one compressed sample that is shown at once; nothing is re-encoded.
///
/// Not mac-app/player-recorder's StreamPlayer: that package is a separate SwiftPM package whose targets use
/// unsafeFlags, and its receive session refuses pictures outside a strict subset (B-frames, parameter set changes,
/// an unknown rate). What DJI's live view carries is not known yet; a live view shows whatever VideoToolbox decodes.
@MainActor
final class LiveVideoFeeder {
    let layer = AVSampleBufferDisplayLayer()
    private var format: CMVideoFormatDescription?
    private var sequenceParameterSet: Data?
    private var pictureParameterSet: Data?
    /// Samples handed to the layer in this run.
    private(set) var samplesShown = 0

    init() {
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
    }

    func feed(_ unit: Data) {
        var picture: [Data] = []
        for nal in H264Units.nalUnits(unit) {
            switch H264Units.type(of: nal) {
            case H264Units.sequenceParameterSet:
                if nal != sequenceParameterSet {
                    sequenceParameterSet = nal
                    format = nil
                }
            case H264Units.pictureParameterSet:
                if nal != pictureParameterSet {
                    pictureParameterSet = nal
                    format = nil
                }
            case H264Units.accessUnitDelimiter:
                continue
            default:
                picture.append(nal)
            }
        }
        if format == nil, let sps = sequenceParameterSet, let pps = pictureParameterSet {
            format = Self.makeFormat(sets: [sps, pps])
        }
        guard let format, !picture.isEmpty,
              let sample = Self.makeSample(avcc: H264Units.lengthPrefixed(picture), format: format)
        else { return }
        if layer.status == .failed {
            layer.flush()
        }
        layer.enqueue(sample)
        samplesShown += 1
    }

    /// A new run starts black, with no parameter sets from the last one.
    func reset() {
        layer.flushAndRemoveImage()
        format = nil
        sequenceParameterSet = nil
        pictureParameterSet = nil
        samplesShown = 0
    }

    private static func makeFormat(sets: [Data]) -> CMVideoFormatDescription? {
        var description: CMVideoFormatDescription?
        var status: OSStatus = -1
        let bytes = sets.map { [UInt8]($0) }
        let flat: [UInt8] = bytes.flatMap { $0 }
        var offsets: [Int] = []
        var run = 0
        for set in bytes {
            offsets.append(run)
            run += set.count
        }
        let sizes = bytes.map { $0.count }
        flat.withUnsafeBufferPointer { flatBuffer in
            guard let base = flatBuffer.baseAddress else { return }
            var pointers: [UnsafePointer<UInt8>] = offsets.map { base + $0 }
            pointers.withUnsafeMutableBufferPointer { pointersBuffer in
                sizes.withUnsafeBufferPointer { sizesBuffer in
                    guard let pointerBase = pointersBuffer.baseAddress,
                          let sizeBase = sizesBuffer.baseAddress else { return }
                    status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: nil,
                        parameterSetCount: sets.count,
                        parameterSetPointers: pointerBase,
                        parameterSetSizes: UnsafeMutablePointer(mutating: sizeBase),
                        nalUnitHeaderLength: 4,
                        formatDescriptionOut: &description)
                }
            }
        }
        guard status == noErr, let description else { return nil }
        return description
    }

    private static func makeSample(avcc: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        guard !avcc.isEmpty else { return nil }
        let copy: UnsafeMutableRawPointer? = malloc(avcc.count)
        guard let copy else { return nil }
        avcc.copyBytes(to: copy.assumingMemoryBound(to: UInt8.self), count: avcc.count)
        var block: CMBlockBuffer?
        let blockStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: copy, blockLength: avcc.count,
            blockAllocator: kCFAllocatorMalloc, customBlockSource: nil,
            offsetToData: 0, dataLength: avcc.count, flags: 0, blockBufferOut: &block)
        guard blockStatus == kCMBlockBufferNoErr, let dataBuffer = block else {
            free(copy)
            return nil
        }
        let singleSize = avcc.count
        var sample: CMSampleBuffer?
        var sampleStatus: OSStatus = -1
        withUnsafePointer(to: singleSize) { sizePointer in
            sampleStatus = CMSampleBufferCreateReady(
                allocator: nil, dataBuffer: dataBuffer, formatDescription: format,
                sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
                sampleSizeEntryCount: 1,
                sampleSizeArray: sizePointer,
                sampleBufferOut: &sample)
        }
        guard sampleStatus == noErr, let sample else { return nil }
        // No clock: each picture is shown the moment it is decoded.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0,
           let attachment = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary?.self) {
            CFDictionarySetValue(
                attachment,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}

/// Puts the feeder's layer into the SwiftUI window.
struct LiveVideoView: NSViewRepresentable {
    let feeder: LiveVideoFeeder

    func makeNSView(context: Context) -> LiveVideoHost {
        LiveVideoHost(videoLayer: feeder.layer)
    }

    func updateNSView(_ nsView: LiveVideoHost, context: Context) {}
}

/// A layer-backed view that keeps the video layer as large as itself.
final class LiveVideoHost: NSView {
    private let videoLayer: AVSampleBufferDisplayLayer

    init(videoLayer: AVSampleBufferDisplayLayer) {
        self.videoLayer = videoLayer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(videoLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.frame = bounds
        CATransaction.commit()
    }
}
