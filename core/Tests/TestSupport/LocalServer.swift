#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif os(Windows)
import WinSDK
#endif

/// Listens on this computer for one connection, with the system's own calls: the other end of what is tested.
struct LocalServer {
    struct Failed: Error {}

    #if os(Windows)
    typealias Handle = SOCKET
    #else
    typealias Handle = Int32
    #endif

    struct Client {
        let handle: Handle

        func read(_ count: Int) -> [UInt8] {
            var buffer = [CChar](repeating: 0, count: count)
            let got = recv(handle, &buffer, .init(count), 0)
            return buffer.prefix(max(0, Int(got))).map { UInt8(bitPattern: $0) }
        }

        func write(_ bytes: [UInt8]) -> Int {
            Int(send(handle, bytes.map { CChar(bitPattern: $0) }, .init(bytes.count), 0))
        }

        func close() { LocalServer.end(handle) }
    }

    private let handle: Handle
    let port: UInt16

    init() throws {
        var address = sockaddr_in()
        #if os(Windows)
        var data = WSADATA()
        guard WSAStartup(0x0202, &data) == 0 else { throw Failed() }
        let handle = socket(AF_INET, SOCK_STREAM, Int32(IPPROTO_TCP.rawValue))
        address.sin_family = ADDRESS_FAMILY(AF_INET)
        address.sin_addr.S_un.S_addr = inet_addr("127.0.0.1")
        #else
        #if canImport(Darwin)
        let handle = socket(AF_INET, SOCK_STREAM, 0)
        #else
        let handle = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        #endif
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isReady = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(handle, $0, length) == 0 && getsockname(handle, $0, &length) == 0 && listen(handle, 1) == 0
            }
        }
        guard isReady else { throw Failed() }
        (self.handle, port) = (handle, UInt16(bigEndian: address.sin_port))
    }

    /// Waits for the connection, and then listens for no other.
    func accept() -> Client {
        #if canImport(Darwin)
        let client = Darwin.accept(handle, nil, nil)
        #elseif canImport(Glibc)
        let client = Glibc.accept(handle, nil, nil)
        #else
        let client = WinSDK.accept(handle, nil, nil)
        #endif
        Self.end(handle)
        return Client(handle: client)
    }

    private static func end(_ handle: Handle) {
        #if canImport(Darwin)
        _ = Darwin.close(handle)
        #elseif canImport(Glibc)
        _ = Glibc.close(handle)
        #else
        _ = closesocket(handle)
        #endif
    }
}
