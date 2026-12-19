// The analog package store: bounded download, SHA-256 + zip security checks, atomic unpack, per-file
// verification before every run, keep-installed protection and cleanup (1.7.1 spec A0).
// Ported from gui/analog_channel.py (`PackageStore`). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public struct PreparedPackage: Equatable, Sendable {
    public let sha256: String
    public let version: String?
    public let folder: URL
    public let entry: URL

    public init(sha256: String, version: String?, folder: URL, entry: URL) {
        self.sha256 = sha256
        self.version = version
        self.folder = folder
        self.entry = entry
    }
}

public struct InstalledPackageRecord: Equatable, Sendable {
    public let sha256: String
    public let version: String?
    public let zipSize: Int64
    public let entry: ChannelEntryRef
    public let writes: [String]
    public let adbVersion: String?
    public let key: String?
    public let at: Double
}

/// Downloads, verifies and unpacks signed analog packages.
public final class PackageStore: Sendable {
    /// Streams chunks of `url` into `onChunk`. Returns cleanly on EOF or throws on network error.
    public typealias Downloader = @Sendable (
        _ url: String,
        _ timeout: Double,
        _ maxBytes: Int64,
        _ onChunk: (Data) throws -> Void
    ) throws -> Void

    public static let timeoutSeconds = 60.0

    public let directory: URL
    private let downloader: Downloader
    private let logLines = Locked<[String]>([])

    public var log: [String] { logLines.value }

    public static func defaultDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        defaultAnalogBase(environment: environment).appendingPathComponent("packages")
    }

    public init(baseDirectory: URL? = nil, downloader: Downloader? = nil) {
        self.directory = baseDirectory ?? Self.defaultDirectory()
        self.downloader = downloader ?? Self.defaultDownload
    }

    private func zipURL(_ sha: String) -> URL { directory.appendingPathComponent("zips/\(sha).zip") }
    private func folderURL(_ sha: String) -> URL { directory.appendingPathComponent(sha) }
    private func partialURL(_ sha: String) -> URL { directory.appendingPathComponent("\(sha).partial") }
    private func listURL(_ sha: String) -> URL { directory.appendingPathComponent("\(sha).files.json") }
    private var installedURL: URL { directory.appendingPathComponent("installed.json") }

    // MARK: - Offer validation

    public static func checkOffer(_ offer: ChannelOffer, view: ChannelView?) throws(PackageError) {
        guard offer.runnable else {
            throw PackageError(.notAllowed, "this version may not run on this program")
        }
        let sha = offer.version.zipSHA256
        guard sha.wholeMatch(of: /[0-9a-f]{64}/) != nil else {
            throw PackageError(.notAllowed, "no sha256")
        }
        if let view, !view.downloadsAllowed || view.withdrawn.contains(sha) {
            throw PackageError(.notAllowed, "withdrawn, or a list that allows no download")
        }
        if ZipArchive.memberProblem(offer.version.entry.path) != nil {
            throw PackageError(.entry, "entry path")
        }
    }

    // MARK: - Download

    @discardableResult
    public func download(
        _ offer: ChannelOffer,
        progress: ((_ done: Int64, _ total: Int64) -> Void)? = nil,
        cancel: (() -> Bool)? = nil
    ) throws(PackageError) -> URL {
        let url = offer.version.zipURL
        let size = offer.version.zipSize
        let sha = offer.version.zipSHA256
        guard AnalogChannel.zipURLOK(url) else {
            throw PackageError(.url, "not under the analog releases")
        }
        guard size > 0, size <= AnalogChannelConstants.maxZipSize else {
            throw PackageError(.size, "zip_size")
        }
        let target = zipURL(sha)
        let part = target.deletingLastPathComponent().appendingPathComponent(target.lastPathComponent + ".part")
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: part)
            guard fm.createFile(atPath: part.path, contents: nil) else {
                throw PackageError(.unpack, "could not create download file")
            }
        } catch let e as PackageError {
            throw e
        } catch {
            throw PackageError(.unpack, "\(error)")
        }
        defer { try? fm.removeItem(at: part) }

        var hasher = SHA256()
        var got: Int64 = 0
        do {
            let handle = try FileHandle(forWritingTo: part)
            defer { try? handle.close() }
            try downloader(url, Self.timeoutSeconds, size + 1) { chunk in
                if cancel?() == true { throw PackageError(.cancelled, "by the person") }
                guard !chunk.isEmpty else { return }
                let room = size + 1 - got
                let take = room > 0 ? chunk.prefix(Int(min(Int64(chunk.count), room))) : Data()
                if !take.isEmpty {
                    try handle.write(contentsOf: take)
                    hasher.update(data: take)
                    got += Int64(take.count)
                    progress?(min(got, size), size)
                }
            }
            if cancel?() == true { throw PackageError(.cancelled, "by the person") }
            try handle.synchronize()
        } catch let e as PackageError {
            throw e
        } catch {
            throw PackageError(.network, "\(type(of: error))")
        }

        if got != size {
            throw PackageError(.size, "\(got > size ? "more" : "\(got)") bytes, the channel says \(size)")
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        if digest != sha {
            throw PackageError(.sha256, "the download differs from the channel")
        }
        _ = try ZipArchive.check(url: part, size: size, entryPath: offer.version.entry.path)
        do {
            _ = try fm.replaceItemAt(target, withItemAt: part)
        } catch {
            throw PackageError(.unpack, "\(error)")
        }
        return target
    }

    // MARK: - Unpack & verify

    private func zipOK(sha: String, size: Int64) -> Bool {
        let z = zipURL(sha)
        guard !isLink(z),
              let attrs = try? FileManager.default.attributesOfItem(atPath: z.path),
              (attrs[.type] as? FileAttributeType) == .typeRegular,
              (attrs[.size] as? NSNumber)?.int64Value == size,
              let digest = try? sha256File(z) else { return false }
        return digest == sha
    }

    private func unpack(sha: String, size: Int64, entryPath: String) throws(PackageError) {
        let z = zipURL(sha)
        let archiveData: Data
        do {
            archiveData = try Data(contentsOf: z)
        } catch {
            throw PackageError(.zip, "\(error)")
        }
        let members = try ZipArchive.check(data: archiveData, size: size, entryPath: entryPath)
        let partial = partialURL(sha), folder = folderURL(sha)
        let fm = FileManager.default
        removeUnfollowed(partial)
        do {
            try fm.createDirectory(at: partial, withIntermediateDirectories: true)
        } catch {
            throw PackageError(.unpack, "\(error)")
        }

        var files: [String: JSONValue] = [:]
        var dirs: Set<String> = []
        for entry in members {
            let parts = entry.relativePath.split(separator: "/").map(String.init)
            let dirCount = entry.isDirectory ? parts.count : (parts.count - 1)
            if dirCount > 0 {
                for i in 1...dirCount {
                    dirs.insert(parts[0..<i].joined(separator: "/"))
                }
            }
            let dest = parts.reduce(partial) { $0.appendingPathComponent($1) }
            if entry.isDirectory {
                do { try fm.createDirectory(at: dest, withIntermediateDirectories: true) } catch {
                    throw PackageError(.unpack, "\(error)")
                }
                continue
            }
            let content = try ZipArchive.extract(entry, from: archiveData)
            do {
                try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: dest.path) {
                    throw PackageError(.unpack, "file already exists: \(entry.relativePath)")
                }
                try content.write(to: dest, options: .withoutOverwriting)
            } catch let e as PackageError {
                throw e
            } catch {
                throw PackageError(.unpack, "\(error)")
            }
            files[entry.relativePath] = .string(sha256Hex(content))
        }

        let manifest: JSONValue = .object([
            "zip_sha256": .string(sha),
            "files": .object(files),
            "dirs": .array(dirs.sorted().map(JSONValue.string)),
        ])
        do {
            try writeAtomic(data: StrictJSON.encode(manifest, pretty: true, asciiOnly: true), to: listURL(sha))
            removeUnfollowed(folder)
            try fm.moveItem(at: partial, to: folder)
        } catch {
            throw PackageError(.unpack, "\(error)")
        }
    }

    public func verify(sha: String) throws(PackageError) {
        let folder = folderURL(sha)
        let fm = FileManager.default
        guard let listData = try? Data(contentsOf: listURL(sha)),
              let doc = try? StrictJSON.parse(listData, asciiOnly: true),
              let obj = doc.objectValue,
              obj["zip_sha256"]?.stringValue == sha,
              let wantFilesObj = obj["files"]?.objectValue,
              let wantDirsArr = obj["dirs"]?.arrayValue,
              !isLink(folder),
              let attrs = try? fm.attributesOfItem(atPath: folder.path),
              (attrs[.type] as? FileAttributeType) == .typeDirectory else {
            throw PackageError(.missing, "no unpacked folder with its list")
        }
        var wantFiles: [String: String] = [:]
        for (k, v) in wantFilesObj {
            guard let h = v.stringValue else { throw PackageError(.missing, "bad file list") }
            wantFiles[k] = h
        }
        let wantDirs = Set(wantDirsArr.compactMap(\.stringValue))

        var seenFiles: Set<String> = []
        var seenDirs: Set<String> = []
        try walk(folder: folder, prefix: "", seenFiles: &seenFiles, seenDirs: &seenDirs)

        if seenFiles != Set(wantFiles.keys) || seenDirs != wantDirs {
            let odd = seenFiles.symmetricDifference(wantFiles.keys).union(seenDirs.symmetricDifference(wantDirs)).sorted()
            throw PackageError(.hash, "files added or missing: \(odd.prefix(5).joined(separator: ", "))")
        }
        for rel in wantFiles.keys.sorted() {
            let target = rel.split(separator: "/").reduce(folder) { $0.appendingPathComponent(String($1)) }
            guard let digest = try? sha256File(target), digest == wantFiles[rel] else {
                throw PackageError(.hash, "changed: \(rel)")
            }
        }
    }

    private func walk(folder: URL, prefix: String, seenFiles: inout Set<String>, seenDirs: inout Set<String>) throws(PackageError) {
        let fm = FileManager.default
        let items: [String]
        do {
            items = try fm.contentsOfDirectory(atPath: folder.path)
        } catch {
            throw PackageError(.hash, "\(error)")
        }
        for name in items {
            let child = folder.appendingPathComponent(name)
            let rel = prefix.isEmpty ? name : "\(prefix)/\(name)"
            if isLink(child) {
                throw PackageError(.hash, "a link in the package: \(rel)")
            }
            guard let attrs = try? fm.attributesOfItem(atPath: child.path),
                  let type = attrs[.type] as? FileAttributeType else {
                throw PackageError(.hash, "unreadable entry: \(rel)")
            }
            if type == .typeDirectory {
                seenDirs.insert(rel)
                try walk(folder: child, prefix: rel, seenFiles: &seenFiles, seenDirs: &seenDirs)
            } else if type == .typeRegular {
                seenFiles.insert(rel)
            } else {
                throw PackageError(.hash, "not a regular file or folder: \(rel)")
            }
        }
    }

    private func ready(sha: String, size: Int64, entryPath: String, version: String?) throws(PackageError) -> PreparedPackage {
        do {
            try verify(sha: sha)
        } catch let e {
            logLines.with { $0.append("package \(sha.prefix(12)): \(e.why.rawValue): \(e.detail); unpacking it again from the kept zip") }
            try unpack(sha: sha, size: size, entryPath: entryPath)
            try verify(sha: sha)
        }
        let folder = folderURL(sha)
        let entry = entryPath.split(separator: "/").reduce(folder) { $0.appendingPathComponent(String($1)) }
        return PreparedPackage(sha256: sha, version: version, folder: folder, entry: entry)
    }

    public func prepare(
        _ offer: ChannelOffer,
        view: ChannelView? = nil,
        progress: ((_ done: Int64, _ total: Int64) -> Void)? = nil,
        cancel: (() -> Bool)? = nil
    ) throws(PackageError) -> PreparedPackage {
        try Self.checkOffer(offer, view: view)
        let sha = offer.version.zipSHA256
        let size = offer.version.zipSize
        if !zipOK(sha: sha, size: size) {
            removeUnfollowed(zipURL(sha))
            try download(offer, progress: progress, cancel: cancel)
        }
        return try ready(sha: sha, size: size, entryPath: offer.version.entry.path, version: offer.version.version)
    }

    // MARK: - Keep-installed protection

    public func installed() -> [String: InstalledPackageRecord] {
        guard let data = try? Data(contentsOf: installedURL),
              let doc = try? StrictJSON.parse(data, asciiOnly: false),
              let pkgs = doc["packages"]?.objectValue else { return [:] }
        var out: [String: InstalledPackageRecord] = [:]
        for (sha, val) in pkgs {
            guard sha.wholeMatch(of: /[0-9a-f]{64}/) != nil,
                  let obj = val.objectValue,
                  let zipSize = obj["zip_size"]?.intValue,
                  let entryObj = obj["entry"]?.objectValue,
                  let kind = entryObj["kind"]?.stringValue,
                  let path = entryObj["path"]?.stringValue,
                  let proto = entryObj["protocol"]?.stringValue else { continue }
            let writes = obj["writes"]?.arrayValue?.compactMap(\.stringValue) ?? []
            out[sha] = InstalledPackageRecord(
                sha256: sha,
                version: obj["version"]?.stringValue,
                zipSize: zipSize,
                entry: ChannelEntryRef(kind: kind, path: path, protocol: proto),
                writes: writes,
                adbVersion: obj["adb_version"]?.stringValue,
                key: obj["key"]?.stringValue,
                at: obj["at"]?.doubleValue ?? 0
            )
        }
        return out
    }

    public func markInstalled(_ offer: ChannelOffer, when: Double = Date().timeIntervalSince1970) throws {
        var recs = installed()
        let sha = offer.version.zipSHA256
        recs[sha] = InstalledPackageRecord(
            sha256: sha,
            version: offer.version.version,
            zipSize: offer.version.zipSize,
            entry: offer.version.entry,
            writes: offer.version.writes,
            adbVersion: offer.version.adbVersion,
            key: offer.key,
            at: when
        )
        var map: [String: JSONValue] = [:]
        for (k, r) in recs {
            map[k] = .object([
                "version": r.version.map(JSONValue.string) ?? .null,
                "zip_size": .int(r.zipSize),
                "entry": .object([
                    "kind": .string(r.entry.kind),
                    "path": .string(r.entry.path),
                    "protocol": .string(r.entry.protocol),
                ]),
                "writes": .array(r.writes.map(JSONValue.string)),
                "adb_version": r.adbVersion.map(JSONValue.string) ?? .null,
                "key": r.key.map(JSONValue.string) ?? .null,
                "at": .double(r.at),
            ])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeAtomic(data: StrictJSON.encode(.object(["packages": .object(map)]), pretty: true, asciiOnly: true),
                        to: installedURL)
    }

    public func prepareInstalled(sha: String) throws(PackageError) -> PreparedPackage {
        guard let rec = installed()[sha], ZipArchive.memberProblem(rec.entry.path) == nil else {
            throw PackageError(.missing, "no install was made with this package on this PC")
        }
        guard zipOK(sha: sha, size: rec.zipSize) else {
            throw PackageError(.sha256, "the kept zip of the installing package is missing or changed")
        }
        return try ready(sha: sha, size: rec.zipSize, entryPath: rec.entry.path, version: rec.version)
    }

    @discardableResult
    public func cleanup(keep: Set<String> = []) -> [String] {
        let protect = keep.union(installed().keys)
        var removed: [String] = []
        let fm = FileManager.default
        for base in [directory, directory.appendingPathComponent("zips")] {
            guard let items = try? fm.contentsOfDirectory(atPath: base.path) else { continue }
            for name in items.sorted() {
                guard name.count >= 64 else { continue }
                let sha = String(name.prefix(64))
                let suffix = String(name.dropFirst(64))
                guard sha.wholeMatch(of: /[0-9a-f]{64}/) != nil,
                      ["", ".partial", ".files.json", ".zip", ".zip.part"].contains(suffix) else { continue }
                if suffix.hasSuffix(".part") || suffix.hasSuffix(".partial") || !protect.contains(sha) {
                    removeUnfollowed(base.appendingPathComponent(name))
                    removed.append(name)
                }
            }
        }
        return removed
    }

    // MARK: - Filesystem & default network

    private func isLink(_ url: URL) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return false }
        return (attrs[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    private func removeUnfollowed(_ url: URL) {
        let fm = FileManager.default
        if isLink(url) {
            try? fm.removeItem(at: url)
        } else if fm.fileExists(atPath: url.path) {
            try? fm.removeItem(at: url)
        }
    }

    private static func defaultDownload(
        _ urlString: String,
        timeout: Double,
        maxBytes: Int64,
        onChunk: (Data) throws -> Void
    ) throws {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        let semaphore = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var result: Result<Data, Error>? }
        let box = Box()
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error { box.result = .failure(error); return }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                box.result = .failure(URLError(.badServerResponse)); return
            }
            box.result = .success(data ?? Data())
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + timeout + 1)
        guard let result = box.result else { task.cancel(); throw URLError(.timedOut) }
        let data = try result.get()
        var offset = 0
        let step = 1 << 16
        while offset < data.count && Int64(offset) < maxBytes {
            let end = min(data.count, offset + step)
            try onChunk(data.subdata(in: offset..<end))
            offset = end
        }
    }
}
