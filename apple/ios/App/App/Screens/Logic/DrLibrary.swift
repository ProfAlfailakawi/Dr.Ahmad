import CryptoKit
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

/// What a server said about a file, kept beside the saved copy so the next opening can ask «has it changed?».
struct DrPDFValidators: Codable, Equatable {
    var etag: String?
    var lastModified: String?
    var isEmpty: Bool { (etag ?? "").isEmpty && (lastModified ?? "").isEmpty }
}

/// One PDF download, off the main actor: `URLSession` writes it to disk (nothing is held in memory), the
/// progress is reported as it moves, and cancelling the surrounding task stops it and leaves no file behind.
final class DrPDFDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    /// A new file, or nil-like «the copy you have is still the current one» (HTTP 304 to a conditional request).
    enum Outcome: Equatable { case file(URL, DrPDFValidators), notModified }

    private let base: URL
    private let destination: URL
    private let conditional: Bool
    private let onProgress: @Sendable (Double?) -> Void
    private let lock = NSLock()
    // All four are read and written under `lock`.
    private var continuation: CheckedContinuation<Outcome, Error>?
    private var final: Result<Outcome, Error>?
    private var pending: Result<Outcome, Error>?
    private var cancelled = false
    private var checkedHeaders = false

    private init(base: URL, destination: URL, conditional: Bool, onProgress: @escaping @Sendable (Double?) -> Void) {
        self.base = base; self.destination = destination; self.conditional = conditional; self.onProgress = onProgress
    }

    /// Downloads `url` to `destination` and returns it. Throws `DrPDFPolicy.Problem` or `CancellationError`.
    /// `progress` is called off the main actor with 0...1, or nil while the size is unknown.
    static func fetch(_ url: URL, base: URL, to destination: URL,
                      progress: @escaping @Sendable (Double?) -> Void = { _ in }) async throws -> URL {
        switch try await fetch(url, base: base, to: destination, ifChangedFrom: nil, progress: progress) {
        case .file(let file, _): return file
        case .notModified: throw DrPDFPolicy.Problem.status
        }
    }

    /// The same, as a conditional request when `known` holds what the server said last time: `.notModified`
    /// means nothing was written. The destination is only ever replaced by a complete, checked file.
    static func fetch(_ url: URL, base: URL, to destination: URL, ifChangedFrom known: DrPDFValidators?,
                      progress: @escaping @Sendable (Double?) -> Void = { _ in }) async throws -> Outcome {
        guard DrPDFPolicy.isAllowed(url, base: base) else { throw DrPDFPolicy.Problem.address }
        try Task.checkCancellation()
        let known = known.flatMap { $0.isEmpty ? nil : $0 }
        let worker = DrPDFDownload(base: base, destination: destination, conditional: known != nil, onProgress: progress)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration, delegate: worker, delegateQueue: nil)
        // Whatever happens (a result, an error, a cancellation), the session lets go of its delegate.
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("application/pdf", forHTTPHeaderField: "Accept")
        if let etag = known?.etag, !etag.isEmpty { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        else if let date = known?.lastModified, !date.isEmpty { request.setValue(date, forHTTPHeaderField: "If-Modified-Since") }
        let task = session.downloadTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Outcome, Error>) in
                // A cancellation (or a result) that arrived first is answered here, at once: the continuation is never left waiting.
                if worker.install(c) { task.resume() }
            }
        } onCancel: {
            worker.cancel()
            task.cancel()
        }
    }

    /// True when the continuation was stored and the request should start; false when it was already answered.
    private func install(_ c: CheckedContinuation<Outcome, Error>) -> Bool {
        lock.lock()
        if let final {
            lock.unlock()
            c.resume(with: final)
            return false
        }
        continuation = c
        lock.unlock()
        return true
    }

    /// The one place a result is delivered: the first one wins, and it is delivered exactly once.
    /// Returns false when another result (a cancellation) had already won.
    @discardableResult
    private func finish(_ result: Result<Outcome, Error>) -> Bool {
        lock.lock()
        if final != nil { lock.unlock(); return false }
        final = result
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
        return true
    }

    private func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
        finish(.failure(CancellationError()))
    }

    private var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    /// What the delegate concluded, delivered when the task completes.
    private func settle(_ result: Result<Outcome, Error>) {
        lock.lock(); if pending == nil { pending = result }; lock.unlock()
    }

    private func headerProblem(_ response: URLResponse?) -> DrPDFPolicy.Problem? {
        guard let http = response as? HTTPURLResponse else { return .status }
        return DrPDFPolicy.responseProblem(status: http.statusCode, finalURL: http.url, mime: http.mimeType,
                                           expectedLength: http.expectedContentLength, base: base)
    }

    private func notModified(_ response: URLResponse?) -> Bool {
        conditional && (response as? HTTPURLResponse)?.statusCode == 304
    }

    // A redirect is followed only to another allowed address; otherwise the 3xx answer itself fails the status check.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let u = request.url, DrPDFPolicy.isAllowed(u, base: base) { completionHandler(request) } else { completionHandler(nil) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if notModified(downloadTask.response) { return }
        if !checkedHeaders {
            checkedHeaders = true
            if let problem = headerProblem(downloadTask.response) { settle(.failure(problem)); downloadTask.cancel(); return }
        }
        if totalBytesWritten > DrPDFPolicy.maxBytes { settle(.failure(DrPDFPolicy.Problem.tooLarge)); downloadTask.cancel(); return }
        onProgress(totalBytesExpectedToWrite > 0 ? min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // `location` is removed by the system when this returns: check it, then move it, here.
        if notModified(downloadTask.response) { settle(.success(.notModified)); return }
        if let problem = headerProblem(downloadTask.response) ?? DrPDFPolicy.fileProblem(at: location) {
            settle(.failure(problem)); return
        }
        if isCancelled { return }
        let http = downloadTask.response as? HTTPURLResponse
        let validators = DrPDFValidators(etag: http?.value(forHTTPHeaderField: "ETag"),
                                         lastModified: http?.value(forHTTPHeaderField: "Last-Modified"))
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: destination)
            try fm.moveItem(at: location, to: destination)
            settle(.success(.file(destination, validators)))
        } catch {
            settle(.failure(DrPDFPolicy.Problem.failed))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock(); let result = pending; lock.unlock()
        let delivered: Bool
        switch result {
        case .some(let result): delivered = finish(result)
        case nil: delivered = finish(.failure((error as? URLError)?.code == .cancelled ? CancellationError() : DrPDFPolicy.Problem.failed))
        }
        // The caller was already told «cancelled»: a file that landed in the meantime must not stay.
        if !delivered, case .success(.file(let url, _))? = result { try? FileManager.default.removeItem(at: url) }
    }
}

/// Saved copies of PDF files (the Mac's reading shelf). A copy is named by a hash of the whole record, so two
/// long slugs can never share a file; a new download lands beside the old copy and replaces it only when complete.
struct DrPDFCache {
    var directory: URL

    static func name(kind: String, slug: String) -> String {
        let digest = SHA256.hash(data: Data((kind + "\u{0}" + slug).utf8))
        return kind.filter { $0.isASCII && $0.isLetter } + "-" + digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func file(kind: String, slug: String) -> URL {
        directory.appendingPathComponent(Self.name(kind: kind, slug: slug)).appendingPathExtension("pdf")
    }

    /// Where a download is written first (same folder, so the swap is a rename on one volume).
    func incoming(for file: URL) -> URL {
        directory.appendingPathComponent(file.deletingPathExtension().lastPathComponent + ".incoming-" + UUID().uuidString)
    }

    private func sidecar(_ file: URL) -> URL { file.deletingPathExtension().appendingPathExtension("json") }

    func validators(for file: URL) -> DrPDFValidators? {
        guard FileManager.default.fileExists(atPath: file.path), let data = try? Data(contentsOf: sidecar(file)),
              let v = try? JSONDecoder().decode(DrPDFValidators.self, from: data), !v.isEmpty else { return nil }
        return v
    }

    /// Puts a complete, checked download in place of the saved copy. The old copy stays if anything fails.
    @discardableResult
    func install(_ incoming: URL, as file: URL, validators: DrPDFValidators) -> Bool {
        let fm = FileManager.default
        guard DrPDFPolicy.fileProblem(at: incoming) == nil else { try? fm.removeItem(at: incoming); return false }
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            if fm.fileExists(atPath: file.path) { _ = try fm.replaceItemAt(file, withItemAt: incoming) }
            else { try fm.moveItem(at: incoming, to: file) }
        } catch {
            try? fm.removeItem(at: incoming)
            return false
        }
        if validators.isEmpty { try? fm.removeItem(at: sidecar(file)) }
        else if let data = try? JSONEncoder().encode(validators) { try? data.write(to: sidecar(file), options: .atomic) }
        return true
    }

    /// Half-written downloads left by a crash or a forced quit.
    func removeLeftovers() {
        let items = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.contains(".incoming-") { try? FileManager.default.removeItem(at: item) }
    }
}

/// `drahmad://` links and the paths Handoff carries: which shelf, and which record on it.
enum DrDeepLink {
    enum Shelf: String, Equatable { case articles, books, research }
    struct Target: Equatable { var shelf: Shelf; var slug: String? }

    private static let shelves: [String: Shelf] = [
        "articles": .articles, "article": .articles,
        "publications": .books, "publication": .books, "books": .books, "book": .books,
        "research": .research, "papers": .research, "paper": .research]

    /// Both spellings are read: `drahmad://article/<slug>` (the shelf is the host) and `drahmad:///articles/<slug>`.
    static func target(_ url: URL) -> Target? {
        guard url.scheme?.lowercased() == "drahmad" else { return nil }
        var parts = url.path.split(separator: "/").map(String.init)
        if let host = url.host, !host.isEmpty { parts.insert(host, at: 0) }
        return target(parts: parts)
    }

    static func target(path: String) -> Target? { target(parts: path.split(separator: "/").map(String.init)) }

    private static func target(parts: [String]) -> Target? {
        guard let first = parts.first, parts.count <= 2, let shelf = shelves[first.lowercased()] else { return nil }
        guard parts.count == 2 else { return Target(shelf: shelf, slug: nil) }
        let slug = parts[1]
        guard slug.range(of: #"^[A-Za-z0-9_-]{1,200}$"#, options: .regularExpression) != nil else { return nil }
        return Target(shelf: shelf, slug: slug)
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

// MARK: Continue reading on the other device (Handoff between the iPhone, the iPad and the Mac)

/// One reading travels as the site's own address (so Safari on a device without the app opens the same page) plus a
/// small, checked note: which piece, its public title, and where the reader is (a paragraph or a page, from zero).
/// Nothing about the person: the site has no visitor accounts and the pieces are public. Both apps use the
/// `browsing` type they already declare, so an older build on the other device still opens the address.
enum DrHandoff {
    static let activityType = "com.dralfailakawi.library.browsing"
    static let version = 1
    /// A page number or a paragraph index past this is not a reading this app makes.
    static let maxPosition = 100_000
    static let titleLimit = 200

    enum Key {
        static let version = "dr.v", kind = "dr.kind", slug = "dr.slug", title = "dr.title"
        static let position = "dr.position", total = "dr.total", document = "dr.document"
    }

    /// What arrived: the piece and where it was, and whether its file (the PDF) was open rather than its page.
    struct Reading: Equatable {
        var entry: DrReadingEntry
        var document: Bool
    }

    static func shelf(for kind: DrReadingEntry.Kind) -> DrDeepLink.Shelf {
        switch kind { case .article: return .articles; case .book: return .books; case .paper: return .research }
    }

    /// The site's page for the piece (`/articles/<slug>`, `/publications/<slug>`, `/research/<slug>`).
    static func sitePath(kind: DrReadingEntry.Kind, slug: String) -> String? {
        guard isSlug(slug) else { return nil }
        switch kind {
        case .article: return "/articles/" + slug
        case .book: return "/publications/" + slug
        case .paper: return "/research/" + slug
        }
    }

    static func isSlug(_ slug: String) -> Bool {
        slug.range(of: #"^[A-Za-z0-9_-]{1,200}$"#, options: .regularExpression) != nil
    }

    /// The note an activity carries (property-list types only).
    static func userInfo(_ entry: DrReadingEntry, document: Bool) -> [String: Any] {
        [Key.version: version, Key.kind: entry.kind.rawValue, Key.slug: entry.slug,
         Key.title: String(entry.title.prefix(titleLimit)),
         Key.position: max(0, min(entry.position, maxPosition)), Key.total: max(0, min(entry.total, maxPosition)),
         Key.document: document]
    }

    /// The address and the note together, checked: the address must name the same piece the note names, so a note
    /// can never send the reader anywhere the address would not. Nil when anything is missing or out of range.
    static func reading(userInfo: [AnyHashable: Any]?, url: URL?, base: URL, now: Date = Date()) -> Reading? {
        guard let info = userInfo, (info[Key.version] as? Int) == version,
              let raw = info[Key.kind] as? String, let kind = DrReadingEntry.Kind(rawValue: raw),
              let slug = info[Key.slug] as? String, isSlug(slug),
              let url, url.scheme?.lowercased() == "https", url.query == nil, url.user == nil, url.password == nil,
              let host = url.host?.lowercased(), let baseHost = base.host?.lowercased(),
              host == baseHost || host == "www." + baseHost || "www." + host == baseHost,
              let target = DrDeepLink.target(path: url.path), target.shelf == shelf(for: kind), target.slug == slug
        else { return nil }
        let total = (info[Key.total] as? Int) ?? 0
        let position = (info[Key.position] as? Int) ?? 0
        guard (0...maxPosition).contains(total), (0...maxPosition).contains(position), total == 0 || position < total else { return nil }
        let title = String(((info[Key.title] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(titleLimit))
        let entry = DrReadingEntry(kind: kind, slug: slug, title: title, position: position, total: total, at: now)
        return Reading(entry: entry, document: (info[Key.document] as? Bool) ?? false)
    }

    /// «الصفحة 48 من 210» / «الفقرة 12 من 40» (counted from one, Western digits); nil when nothing was read yet.
    static func whereLine(_ entry: DrReadingEntry) -> String? {
        guard entry.position > 0 else { return nil }
        let unit = entry.kind == .article ? "الفقرة" : "الصفحة"
        return entry.total > 0 ? "\(unit) \(entry.position + 1) من \(entry.total)" : "\(unit) \(entry.position + 1)"
    }
}
