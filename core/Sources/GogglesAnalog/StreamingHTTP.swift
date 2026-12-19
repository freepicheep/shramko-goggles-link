// Bounded, cancellable streaming HTTP client backed by URLSessionDataDelegate.
// Enforces byte limits and cancellation on the wire instead of buffering the whole response first.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum StreamingHTTP {
    private final class Delegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let maxBytes: Int64
        let onChunk: (Data) throws -> Void
        let done = DispatchSemaphore(value: 0)
        private let state = Locked<(got: Int64, error: Error?, statusBad: Bool)>((0, nil, false))

        var error: Error? { state.value.error }

        init(maxBytes: Int64, onChunk: @escaping (Data) throws -> Void) {
            self.maxBytes = maxBytes
            self.onChunk = onChunk
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                state.with { $0.error = URLError(.badServerResponse); $0.statusBad = true }
                completionHandler(.cancel)
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !data.isEmpty else { return }
            let (alreadyFailed, room): (Bool, Int64) = state.with { s in
                if s.error != nil { return (true, 0) }
                return (false, max(0, maxBytes - s.got))
            }
            if alreadyFailed {
                dataTask.cancel()
                return
            }
            let slice = Int64(data.count) <= room ? data : data.prefix(Int(room))
            do {
                if !slice.isEmpty {
                    try onChunk(slice)
                    let over: Bool = state.with { s in
                        s.got += Int64(slice.count)
                        return s.got >= maxBytes
                    }
                    if over {
                        dataTask.cancel()
                    }
                } else {
                    dataTask.cancel()
                }
            } catch {
                state.with { if $0.error == nil { $0.error = error } }
                dataTask.cancel()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                state.with { s in
                    if s.error == nil {
                        // A self-initiated cancel once maxBytes arrived is not a network error.
                        if (error as NSError).code == NSURLErrorCancelled && s.got >= maxBytes {
                            return
                        }
                        s.error = error
                    }
                }
            }
            done.signal()
        }
    }

    static func stream(
        url urlString: String,
        timeout: Double,
        maxBytes: Int64,
        onChunk: (Data) throws -> Void
    ) throws {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        try withoutActuallyEscaping(onChunk) { escapingChunk in
            let delegate = Delegate(maxBytes: maxBytes, onChunk: escapingChunk)
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = timeout
            config.timeoutIntervalForResource = max(timeout * 3, 60)
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            let task = session.dataTask(with: request)
            task.resume()
            let waited = delegate.done.wait(timeout: .now() + max(timeout * 3, timeout + 5))
            if waited == .timedOut {
                task.cancel()
                throw URLError(.timedOut)
            }
            if let err = delegate.error { throw err }
        }
    }

    static func fetch(url: String, timeout: Double, maxBytes: Int64) throws -> Data {
        let collected = Locked(Data())
        try stream(url: url, timeout: timeout, maxBytes: maxBytes) { chunk in
            collected.with { $0.append(chunk) }
        }
        return collected.value
    }
}
