// Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// H.264 as the goggles' decoder takes it.
public enum H264 {
    /// A picture above this is never sent: the goggles cannot take it.
    public static let largestPicture = 1 << 20

    private static let startCode: [UInt8] = [0, 0, 0, 1]
    /// Type 9, "any slice type": the decoder wants one in front of every picture.
    private static let delimiter: [UInt8] = [0, 0, 0, 1, 0x09, 0xF0]
    private static let filler: UInt8 = 12, accessUnitDelimiter: UInt8 = 9

    /// Turns one picture as a hardware encoder returns it (every unit behind its big-endian length) into one the
    /// goggles take (every unit behind a start code). Leaves out the filler that constant bitrate adds.
    /// - Parameter parameterSets: SPS and PPS for a key picture, else nothing.
    /// - Returns: nil when the lengths do not add up.
    public static func accessUnit(lengthPrefixed data: UnsafeRawBufferPointer, lengthSize: Int,
                                  parameterSets: [[UInt8]]) -> [UInt8]? {
        guard (1...4).contains(lengthSize) else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(data.count + 64)
        out += delimiter
        for set in parameterSets { out += startCode + set }
        var at = 0
        while at < data.count {
            guard at + lengthSize <= data.count else { return nil }
            let length = data[at..<(at + lengthSize)].reduce(0) { $0 << 8 | Int($1) }
            at += lengthSize
            guard length > 0, at + length <= data.count else { return nil }
            if ![filler, accessUnitDelimiter].contains(data[at] & 0x1F) {
                out += startCode
                out += data[at..<(at + length)]
            }
            at += length
        }
        return out
    }
}
