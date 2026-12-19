#if os(macOS)
import Foundation
import IOKit
import Testing
@testable import GogglesUSB

@Suite("USB on a Mac")
struct MacUSBTests {
    @Test func interfacesOfAConfiguration() {
        // Interface 3 (vendor, bulk 0x04 / 0x85), adb's interface 2, an interface class descriptor in between.
        let bytes: [UInt8] = [9, 2, 55, 0, 2, 1, 0, 0x80, 250,
                              9, 4, 3, 0, 2, 0xFF, 0x43, 1, 0,
                              5, 0x24, 0, 0x10, 1,
                              7, 5, 0x04, 2, 0, 2, 0,
                              7, 5, 0x85, 2, 0, 2, 0,
                              9, 4, 2, 0, 0, 0xFF, 0x42, 1, 0]
        let interfaces = MacUSB.interfaces(inConfiguration: bytes)
        #expect(interfaces == [
            USBInterface(number: 3, class: 0xFF, subclass: 0x43, protocol: 1, endpoints: [0x04, 0x85]),
            USBInterface(number: 2, class: 0xFF, subclass: 0x42, protocol: 1, endpoints: []),
        ])
        // Cut short anywhere: no crash, nothing made up.
        for end in bytes.indices { #expect(MacUSB.interfaces(inConfiguration: Array(bytes[..<end])).count <= 2) }
        #expect(MacUSB.interfaces(inConfiguration: [0, 4, 0, 4]).isEmpty)
    }

    @Test func whatErrorsMean() {
        func problem(_ code: UInt32, whileOpening: Bool = false) -> USBError {
            MacUSB.Link.problem(NSError(domain: "IOUSBHostErrorDomain", code: Int(Int32(bitPattern: code))), whileOpening: whileOpening)
        }
        #expect(problem(0xE000_4051) == .writeTimedOut)         // kIOUSBTransactionTimeout
        #expect(problem(0xE000_02C0) == .gone("0xe00002c0"))    // kIOReturnNoDevice
        #expect(problem(0xE000_02C0, whileOpening: true) == .unusable("0xe00002c0"))
        guard case .busy = problem(0xE000_02C5, whileOpening: true) else {  // kIOReturnExclusiveAccess
            Issue.record("held by another program")
            return
        }
    }
}
#endif
