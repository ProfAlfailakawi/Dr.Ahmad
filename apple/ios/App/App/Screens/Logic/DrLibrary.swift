import Foundation

// MARK: - Reading on the device: PDF files, article bodies, and where the reader stopped
//
// Pure Foundation (no UIKit, AppKit or SwiftUI): the iPhone app and the Mac app compile this same file,
// and the unit tests run it (apple/NativeTests).

// MARK: PDF files

/// What may be downloaded as a PDF and what a downloaded file must look like before it is shown.
enum DrPDFPolicy {
    /// 30 MB: the largest book on the site is well under it.
    static let maxBytes: Int64 = 30 * 1024 * 1024
    static let magic = Data("%PDF-".utf8)
    /// The content's storage bucket (firebase-applet-config.json `storageBucket`): files added from the control panel live there.
    static let storageBucket = "drahmad-8e9e2.firebasestorage.app"
    static let storageHosts: Set<String> = [storageBucket, "firebasestorage.googleapis.com"]
    /// The site's second address (Firebase Hosting), the same files.
    static let siteAliases: Set<String> = ["dr-alfailakawi.web.app"]

    enum Problem: Error, Equatable { case address, status, type, tooLarge, notPDF, failed }

    /// The site's own hosts and its storage host, nothing else.
    static func allowedHosts(base: URL) -> Set<String> {
        var hosts = siteAliases.union(storageHosts)
        if let h = base.host?.lowercased() {
            hosts.insert(h)
            hosts.insert(h.hasPrefix("www.") ? String(h.dropFirst(4)) : "www." + h)
        }
        return hosts
    }

    /// https on the standard port, no credentials in the address, a host of the site or its storage.
    /// On the shared storage host only this site's bucket is accepted.
    static func isAllowed(_ url: URL, base: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), allowedHosts(base: base).contains(host) else { return false }
        if host == "firebasestorage.googleapis.com" {
            return url.path.hasPrefix("/v0/b/\(storageBucket)/o/")
        }
        return true
    }

    /// The answer's headers, before a byte is kept. `expectedLength` is -1 when the server did not say.
    static func responseProblem(status: Int, finalURL: URL?, mime: String?, expectedLength: Int64, base: URL) -> Problem? {
        guard (200..<300).contains(status) else { return .status }
        guard let finalURL, isAllowed(finalURL, base: base) else { return .address }
        guard ["application/pdf", "application/octet-stream"].contains((mime ?? "").lowercased()) else { return .type }
        if expectedLength > maxBytes { return .tooLarge }
        return nil
    }

    static func hasMagic(_ head: Data) -> Bool { head.starts(with: magic) }

    /// The file itself: within the cap and really a PDF (the first bytes, not the name).
    static func fileProblem(at url: URL) -> Problem? {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value else { return .failed }
        if size > maxBytes { return .tooLarge }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .failed }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: magic.count)) ?? Data()
        return hasMagic(head) ? nil : .notPDF
    }

    /// Where previews are kept while they are open. Emptied at launch, so nothing outlives a crash.
    static var temporaryDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("dr-pdf-preview", isDirectory: true)
    }

    static func newTemporaryFile() -> URL {
        temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("pdf")
    }

    static func purgeTemporary() {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    /// A safe file name for a record's slug (letters, digits, dash and underscore only).
    static func fileName(kind: String, slug: String) -> String {
        let safe = String(slug.unicodeScalars.map { u -> Character in
            (u.isASCII && (CharacterSet.alphanumerics.contains(u) || u == "-" || u == "_")) ? Character(u) : "_"
        }.prefix(80))
        return "\(kind)-\(safe.isEmpty ? "file" : safe).pdf"
    }
}

/// One PDF download, off the main actor: `URLSession` writes it to disk (nothing is held in memory), the
/// progress is reported as it moves, and cancelling the surrounding task stops it and leaves no file behind.
final class DrPDFDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let base: URL
    private let destination: URL
    private let onProgress: @Sendable (Double?) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var outcome: Result<URL, Error>?
    private var checkedHeaders = false

    private init(base: URL, destination: URL, onProgress: @escaping @Sendable (Double?) -> Void) {
        self.base = base; self.destination = destination; self.onProgress = onProgress
    }

    /// Downloads `url` to `destination` and returns it. Throws `DrPDFPolicy.Problem` or `CancellationError`.
    /// `progress` is called off the main actor with 0...1, or nil while the size is unknown.
    static func fetch(_ url: URL, base: URL, to destination: URL,
                      progress: @escaping @Sendable (Double?) -> Void = { _ in }) async throws -> URL {
        guard DrPDFPolicy.isAllowed(url, base: base) else { throw DrPDFPolicy.Problem.address }
        try Task.checkCancellation()
        let worker = DrPDFDownload(base: base, destination: destination, onProgress: progress)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: worker, delegateQueue: nil)
        var request = URLRequest(url: url)
        request.setValue("application/pdf", forHTTPHeaderField: "Accept")
        let task = session.downloadTask(with: request)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<URL, Error>) in
                worker.lock.lock(); worker.continuation = c; worker.lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func settle(_ result: Result<URL, Error>) {
        lock.lock(); if outcome == nil { outcome = result }; lock.unlock()
    }

    private func headerProblem(_ response: URLResponse?) -> DrPDFPolicy.Problem? {
        guard let http = response as? HTTPURLResponse else { return .status }
        return DrPDFPolicy.responseProblem(status: http.statusCode, finalURL: http.url, mime: http.mimeType,
                                           expectedLength: http.expectedContentLength, base: base)
    }

    // A redirect is followed only to another allowed address; otherwise the 3xx answer itself fails the status check.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let u = request.url, DrPDFPolicy.isAllowed(u, base: base) { completionHandler(request) } else { completionHandler(nil) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if !checkedHeaders {
            checkedHeaders = true
            if let problem = headerProblem(downloadTask.response) { settle(.failure(problem)); downloadTask.cancel(); return }
        }
        if totalBytesWritten > DrPDFPolicy.maxBytes { settle(.failure(DrPDFPolicy.Problem.tooLarge)); downloadTask.cancel(); return }
        onProgress(totalBytesExpectedToWrite > 0 ? min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // `location` is removed by the system when this returns: check it, then move it, here.
        if let problem = headerProblem(downloadTask.response) ?? DrPDFPolicy.fileProblem(at: location) {
            settle(.failure(problem)); return
        }
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: destination)
            try fm.moveItem(at: location, to: destination)
            settle(.success(destination))
        } catch {
            settle(.failure(DrPDFPolicy.Problem.failed))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let c = continuation; continuation = nil
        let result = outcome
        lock.unlock()
        guard let c else { return }
        switch result {
        case .success(let url):
            if let error, (error as? URLError)?.code == .cancelled { try? FileManager.default.removeItem(at: url); c.resume(throwing: CancellationError()) }
            else { c.resume(returning: url) }
        case .failure(let problem):
            c.resume(throwing: problem)
        case nil:
            if (error as? URLError)?.code == .cancelled { c.resume(throwing: CancellationError()) }
            else { c.resume(throwing: DrPDFPolicy.Problem.failed) }
        }
    }
}

// MARK: Article bodies (the site's own public shards: src/lib/article-bodies.ts)

/// `/archive/bodies/v1/meta.json`
struct DrBodyMeta: Codable, Equatable {
    var buckets: Int
    var hash: String
    var revision: String?
    var width: Int?
}

enum DrBodyShards {
    /// FNV-1a (32 bit) over UTF-16 code units: the page's `stableHash`, so both pick the same shard.
    static func hash(_ value: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for unit in value.utf16 { h ^= UInt32(unit); h = h &* 16_777_619 }
        return h
    }

    static func metaPath() -> String { "/archive/bodies/v1/meta.json" }

    /// The shard that holds this article's text; nil when the index is one this code does not understand.
    static func shardPath(slug: String, meta: DrBodyMeta) -> String? {
        guard meta.buckets > 0, meta.hash == "fnv1a32" else { return nil }
        let bucket = Int(hash(slug) % UInt32(meta.buckets))
        let width = meta.width ?? String(meta.buckets - 1).count
        let digits = String(bucket)
        let file = String(repeating: "0", count: max(0, width - digits.count)) + digits
        let revision = meta.revision ?? ""
        if revision.isEmpty { return "/archive/bodies/v1/normal/\(file).json" }
        let safe = revision.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? revision
        return "/archive/bodies/v1/shards/\(safe)/normal/\(file).json"
    }

    static func body(slug: String, shard: Data) -> String? {
        guard let map = try? JSONDecoder().decode([String: String].self, from: shard),
              let text = map[slug]?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

/// An article's text as the reader draws it: paragraphs, with the few quotes and lists the bodies use.
enum DrArticleBody {
    enum Kind: String, Equatable { case paragraph, quote, bullet }
    struct Block: Equatable, Identifiable { var id: Int; var kind: Kind; var text: String }

    static func blocks(_ body: String) -> [Block] {
        var out: [Block] = []
        let unified = body.replacingOccurrences(of: "\r\n", with: "\n")
        for chunk in unified.components(separatedBy: "\n\n") {
            let lines = chunk.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            if lines.isEmpty { continue }
            if lines.allSatisfy({ $0.hasPrefix(">") }) {
                let text = lines.map { String($0.dropFirst()).trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                if !text.isEmpty { out.append(Block(id: out.count, kind: .quote, text: text)) }
            } else if lines.allSatisfy({ $0.hasPrefix("- ") || $0.hasPrefix("•") }) {
                for line in lines {
                    let text = String(line.dropFirst(line.hasPrefix("- ") ? 2 : 1)).trimmingCharacters(in: .whitespaces)
                    if !text.isEmpty { out.append(Block(id: out.count, kind: .bullet, text: text)) }
                }
            } else {
                out.append(Block(id: out.count, kind: .paragraph, text: lines.joined(separator: " ")))
            }
        }
        return out
    }

    /// Whole minutes at a calm Arabic reading pace (200 words a minute), at least one.
    static func minutes(_ body: String) -> Int {
        let words = body.split(whereSeparator: { $0.isWhitespace }).count
        return max(1, Int((Double(words) / 200).rounded()))
    }
}

// MARK: Where the reader stopped («تابع القراءة»)

struct DrReadingEntry: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case article, book, paper }
    var kind: Kind
    var slug: String
    var title: String
    /// A paragraph for an article, a page for a PDF (both from zero).
    var position: Int
    var total: Int
    var at: Date
    var id: String { kind.rawValue + ":" + slug }

    /// 0...1; a one-page file or an unknown length counts as nothing read.
    var progress: Double {
        guard total > 1 else { return 0 }
        return min(1, max(0, Double(position) / Double(total - 1)))
    }
}

enum DrReading {
    static let limit = 24
    /// Past this the piece is read: it leaves the shelf.
    static let finished = 0.97

    /// The newest reading of a piece replaces its older one and goes first.
    static func record(_ entry: DrReadingEntry, in list: [DrReadingEntry]) -> [DrReadingEntry] {
        Array(([entry] + list.filter { $0.id != entry.id }).prefix(limit))
    }

    static func remove(id: String, from list: [DrReadingEntry]) -> [DrReadingEntry] { list.filter { $0.id != id } }

    /// What is worth going back to: started, not finished, newest first.
    static func shelf(_ list: [DrReadingEntry]) -> [DrReadingEntry] {
        list.filter { $0.position > 0 && $0.progress < finished }.sorted { $0.at > $1.at }
    }

    static func entry(_ kind: DrReadingEntry.Kind, slug: String, in list: [DrReadingEntry]) -> DrReadingEntry? {
        list.first { $0.kind == kind && $0.slug == slug }
    }

    static func decode(_ data: Data?) -> [DrReadingEntry] {
        guard let data, let list = try? JSONDecoder().decode([DrReadingEntry].self, from: data) else { return [] }
        return list
    }

    static func encode(_ list: [DrReadingEntry]) -> Data? { try? JSONEncoder().encode(list) }

    /// «37%» with Western digits.
    static func percent(_ progress: Double) -> String { "\(Int((min(1, max(0, progress)) * 100).rounded()))%" }
}
