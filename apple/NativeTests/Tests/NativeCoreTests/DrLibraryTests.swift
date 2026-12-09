import XCTest
@testable import DrLogic

final class DrLibraryTests: XCTestCase {
    private let base = URL(string: "https://dr-alfailakawi.com")!
    private func url(_ s: String) -> URL { URL(string: s)! }

    // MARK: PDF: which addresses

    func testAllowsOnlyTheSiteAndItsStorage() {
        XCTAssertTrue(DrPDFPolicy.isAllowed(url("https://dr-alfailakawi.com/files/teaching.pdf"), base: base))
        XCTAssertTrue(DrPDFPolicy.isAllowed(url("https://www.dr-alfailakawi.com/files/teaching.pdf"), base: base))
        XCTAssertTrue(DrPDFPolicy.isAllowed(url("https://DR-ALFAILAKAWI.com/files/a.pdf"), base: base))
        XCTAssertTrue(DrPDFPolicy.isAllowed(url("https://dr-alfailakawi.web.app/files/a.pdf"), base: base))
        XCTAssertTrue(DrPDFPolicy.isAllowed(url("https://drahmad-8e9e2.firebasestorage.app/files/a.pdf"), base: base))
        XCTAssertTrue(DrPDFPolicy.isAllowed(url("https://firebasestorage.googleapis.com/v0/b/drahmad-8e9e2.firebasestorage.app/o/a.pdf?alt=media"), base: base))
    }

    func testRefusesEverythingElse() {
        for bad in [
            "http://dr-alfailakawi.com/files/a.pdf",                       // not https
            "https://evil.example/files/a.pdf",                            // another host
            "https://dr-alfailakawi.com.evil.example/a.pdf",               // a look-alike suffix
            "https://evil-dr-alfailakawi.com/a.pdf",                       // a look-alike prefix
            "https://user:pass@dr-alfailakawi.com/a.pdf",                  // credentials in the address
            "https://dr-alfailakawi.com:8443/a.pdf",                       // another port
            "https://firebasestorage.googleapis.com/v0/b/other-bucket/o/a.pdf",   // someone else's bucket
            "https://storage.googleapis.com/drahmad-8e9e2.firebasestorage.app/a.pdf",
            "https://pub-1234.r2.dev/a.pdf",                               // the audio host carries no documents
            "file:///etc/passwd",
            "data:application/pdf;base64,JVBERi0=",
        ] {
            XCTAssertFalse(DrPDFPolicy.isAllowed(url(bad), base: base), bad)
        }
    }

    func testHostListFollowsTheConfiguredSite() {
        let hosts = DrPDFPolicy.allowedHosts(base: url("https://www.example.org"))
        XCTAssertTrue(hosts.contains("www.example.org"))
        XCTAssertTrue(hosts.contains("example.org"))
        XCTAssertFalse(hosts.contains("r2.dev"))
        XCTAssertFalse(hosts.contains("googleapis.com"))
    }

    // MARK: PDF: the answer and the file

    func testResponseChecks() {
        let ok = url("https://dr-alfailakawi.com/files/a.pdf")
        func check(_ status: Int = 200, _ final: URL?, _ mime: String?, _ length: Int64 = 1000) -> DrPDFPolicy.Problem? {
            DrPDFPolicy.responseProblem(status: status, finalURL: final, mime: mime, expectedLength: length, base: base)
        }
        XCTAssertNil(check(200, ok, "application/pdf"))
        XCTAssertNil(check(200, ok, "Application/PDF"))
        XCTAssertNil(check(200, ok, "application/octet-stream"))
        XCTAssertNil(check(200, ok, "application/pdf", -1))                       // length not announced: the cap is enforced while writing
        XCTAssertNil(check(200, ok, "application/pdf", DrPDFPolicy.maxBytes))
        XCTAssertEqual(check(404, ok, "application/pdf"), .status)
        XCTAssertEqual(check(302, ok, "application/pdf"), .status)                // a refused redirect ends here
        XCTAssertEqual(check(200, ok, "text/html"), .type)                        // the site's own «not found» page
        XCTAssertEqual(check(200, ok, nil), .type)
        XCTAssertEqual(check(200, ok, "application/pdf", DrPDFPolicy.maxBytes + 1), .tooLarge)
        XCTAssertEqual(check(200, url("https://evil.example/a.pdf"), "application/pdf"), .address)   // redirected away
        XCTAssertEqual(check(200, url("http://dr-alfailakawi.com/a.pdf"), "application/pdf"), .address)
        XCTAssertEqual(check(200, nil, "application/pdf"), .address)
    }

    func testMagicBytes() {
        XCTAssertTrue(DrPDFPolicy.hasMagic(Data("%PDF-1.7\n".utf8)))
        XCTAssertFalse(DrPDFPolicy.hasMagic(Data("<!doctype html>".utf8)))
        XCTAssertFalse(DrPDFPolicy.hasMagic(Data("%PDF".utf8)))
        XCTAssertFalse(DrPDFPolicy.hasMagic(Data()))
    }

    func testFileChecksAndTemporaryCleanup() throws {
        DrPDFPolicy.purgeTemporary()
        let dir = DrPDFPolicy.temporaryDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let good = DrPDFPolicy.newTemporaryFile(), bad = DrPDFPolicy.newTemporaryFile()
        XCTAssertEqual(good.pathExtension, "pdf")
        XCTAssertEqual(good.deletingLastPathComponent().path, dir.path)
        XCTAssertNotEqual(good, bad)
        try Data("%PDF-1.4 body".utf8).write(to: good)
        try Data("<html>not a pdf</html>".utf8).write(to: bad)
        XCTAssertNil(DrPDFPolicy.fileProblem(at: good))
        XCTAssertEqual(DrPDFPolicy.fileProblem(at: bad), .notPDF)
        XCTAssertEqual(DrPDFPolicy.fileProblem(at: dir.appendingPathComponent("missing.pdf")), .failed)
        DrPDFPolicy.purgeTemporary()
        XCTAssertFalse(FileManager.default.fileExists(atPath: good.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
    }

    func testDownloadRefusesAForeignAddressBeforeAnyRequest() async {
        let target = DrPDFPolicy.newTemporaryFile()
        do {
            _ = try await DrPDFDownload.fetch(url("https://evil.example/a.pdf"), base: base, to: target)
            XCTFail("a foreign address must not be fetched")
        } catch {
            XCTAssertEqual(error as? DrPDFPolicy.Problem, .address)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    func testDownloadHonoursCancellationBeforeItStarts() async {
        let target = DrPDFPolicy.newTemporaryFile()
        let task = Task { try await DrPDFDownload.fetch(self.url("https://dr-alfailakawi.com/files/a.pdf"), base: self.base, to: target) }
        task.cancel()
        do { _ = try await task.value; XCTFail("cancelled") } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    /// Cancelling at any moment after the request was made always ends the call (the continuation is resumed
    /// exactly once) and never leaves a file. `.invalid` never resolves, so no request reaches a server.
    func testEarlyCancellationAlwaysReturnsAndLeavesNoFile() async {
        let offline = url("https://pdf-test.invalid")
        for round in 0..<40 {
            let target = DrPDFPolicy.newTemporaryFile()
            let task = Task { try await DrPDFDownload.fetch(self.url("https://pdf-test.invalid/files/a.pdf"), base: offline, to: target) }
            if round % 4 == 1 { await Task.yield() }
            if round % 4 == 2 { try? await Task.sleep(nanoseconds: 200_000) }
            if round % 4 == 3 { try? await Task.sleep(nanoseconds: 3_000_000) }
            task.cancel()
            do { _ = try await task.value; XCTFail("nothing can be downloaded from .invalid") } catch {
                XCTAssertTrue(error is CancellationError || (error as? DrPDFPolicy.Problem) == .failed, "\(error)")
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
        }
    }

    func testConditionalFetchStillRefusesForeignAddresses() async {
        let known = DrPDFValidators(etag: "\"abc\"", lastModified: nil)
        do {
            _ = try await DrPDFDownload.fetch(url("https://evil.example/a.pdf"), base: base, to: DrPDFPolicy.newTemporaryFile(), ifChangedFrom: known)
            XCTFail("a foreign address must not be fetched")
        } catch { XCTAssertEqual(error as? DrPDFPolicy.Problem, .address) }
    }

    // MARK: PDF: the saved copies

    func testCacheNamesNeverCollide() {
        let long = String(repeating: "a", count: 120)
        XCTAssertNotEqual(DrPDFCache.name(kind: "book", slug: long + "-one"), DrPDFCache.name(kind: "book", slug: long + "-two"))
        XCTAssertNotEqual(DrPDFCache.name(kind: "book", slug: "x"), DrPDFCache.name(kind: "paper", slug: "x"))
        XCTAssertNotEqual(DrPDFCache.name(kind: "book", slug: "a/b"), DrPDFCache.name(kind: "book", slug: "a_b"))
        XCTAssertEqual(DrPDFCache.name(kind: "book", slug: "x"), DrPDFCache.name(kind: "book", slug: "x"))
        let name = DrPDFCache.name(kind: "book", slug: "../../كتاب")
        XCTAssertNotNil(name.range(of: #"^book-[0-9a-f]{32}$"#, options: .regularExpression), name)
    }

    func testCacheReplacesOnlyWithACompleteFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dr-cache-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cache = DrPDFCache(directory: dir)
        let file = cache.file(kind: "book", slug: "teaching")
        XCTAssertNil(cache.validators(for: file))

        let first = cache.incoming(for: file)
        XCTAssertEqual(first.deletingLastPathComponent().path, dir.path)
        try Data("%PDF-1.4 first".utf8).write(to: first)
        XCTAssertTrue(cache.install(first, as: file, validators: DrPDFValidators(etag: "\"v1\"", lastModified: "Tue, 08 Dec 2026 03:34:41 GMT")))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "%PDF-1.4 first")
        XCTAssertEqual(cache.validators(for: file)?.etag, "\"v1\"")
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))

        // A download that is not a PDF never touches the saved copy or what is known about it.
        let broken = cache.incoming(for: file)
        try Data("<html>error</html>".utf8).write(to: broken)
        XCTAssertFalse(cache.install(broken, as: file, validators: DrPDFValidators(etag: "\"bad\"", lastModified: nil)))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "%PDF-1.4 first")
        XCTAssertEqual(cache.validators(for: file)?.etag, "\"v1\"")
        XCTAssertFalse(FileManager.default.fileExists(atPath: broken.path))

        let second = cache.incoming(for: file)
        try Data("%PDF-1.7 second".utf8).write(to: second)
        XCTAssertTrue(cache.install(second, as: file, validators: DrPDFValidators(etag: nil, lastModified: nil)))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "%PDF-1.7 second")
        XCTAssertNil(cache.validators(for: file))                                // nothing to ask with next time

        try Data("partial".utf8).write(to: cache.incoming(for: file))
        cache.removeLeftovers()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), [file.lastPathComponent])
    }

    // MARK: Links

    func testDeepLinks() {
        func t(_ s: String) -> DrDeepLink.Target? { DrDeepLink.target(url(s)) }
        XCTAssertEqual(t("drahmad://article/my-slug_1"), .init(shelf: .articles, slug: "my-slug_1"))   // the shelf as the host
        XCTAssertEqual(t("drahmad://articles/my-slug"), .init(shelf: .articles, slug: "my-slug"))
        XCTAssertEqual(t("drahmad:///articles/my-slug"), .init(shelf: .articles, slug: "my-slug"))    // the shelf in the path
        XCTAssertEqual(t("drahmad://x")?.shelf, nil)
        XCTAssertEqual(t("drahmad://articles"), .init(shelf: .articles, slug: nil))
        XCTAssertEqual(t("drahmad:///publications"), .init(shelf: .books, slug: nil))
        XCTAssertEqual(t("drahmad://book/teaching"), .init(shelf: .books, slug: "teaching"))
        XCTAssertEqual(t("drahmad://research/p1"), .init(shelf: .research, slug: "p1"))
        XCTAssertEqual(t("DRAHMAD://Paper/p1"), .init(shelf: .research, slug: "p1"))
        XCTAssertNil(t("drahmad://admin"))
        XCTAssertNil(t("drahmad://article/a/b"))
        XCTAssertNil(t("drahmad://article/..%2F..%2Fadmin"))
        XCTAssertNil(t("drahmad://article/a%20b"))
        XCTAssertNil(t("https://articles/x"))
        XCTAssertEqual(DrDeepLink.target(path: "/research/p1"), .init(shelf: .research, slug: "p1"))
        XCTAssertNil(DrDeepLink.target(path: "/mihwar"))
    }

    func testFileNamesAreSafe() {
        XCTAssertEqual(DrPDFPolicy.fileName(kind: "book", slug: "teaching"), "book-teaching.pdf")
        XCTAssertEqual(DrPDFPolicy.fileName(kind: "paper", slug: "../../etc/passwd"), "paper-______etc_passwd.pdf")
        XCTAssertEqual(DrPDFPolicy.fileName(kind: "book", slug: ""), "book-file.pdf")
        XCTAssertFalse(DrPDFPolicy.fileName(kind: "book", slug: "كتاب/عربي").contains("/"))
    }

    // MARK: Article bodies

    func testHashMatchesThePage() {
        // Values from the page's own `stableHash` (src/lib/article-bodies.ts).
        XCTAssertEqual(DrBodyShards.hash(""), 2_166_136_261)
        XCTAssertEqual(DrBodyShards.hash("a"), 0xE40C292C)
        XCTAssertEqual(DrBodyShards.hash("success-that-does-not-bring-joy-to-its-ownerarabic") % 2048, 1489)
    }

    func testShardPaths() {
        let meta = DrBodyMeta(buckets: 2048, hash: "fnv1a32", revision: "6c1144aeccb3c800", width: 4)
        XCTAssertEqual(DrBodyShards.shardPath(slug: "success-that-does-not-bring-joy-to-its-ownerarabic", meta: meta),
                       "/archive/bodies/v1/shards/6c1144aeccb3c800/normal/1489.json")
        let legacy = DrBodyMeta(buckets: 16, hash: "fnv1a32", revision: nil, width: nil)
        let path = DrBodyShards.shardPath(slug: "a", meta: legacy)
        XCTAssertEqual(path, "/archive/bodies/v1/normal/12.json")          // 0xE40C292C % 16 = 12, two digits wide
        XCTAssertNil(DrBodyShards.shardPath(slug: "a", meta: DrBodyMeta(buckets: 0, hash: "fnv1a32", revision: nil, width: nil)))
        XCTAssertNil(DrBodyShards.shardPath(slug: "a", meta: DrBodyMeta(buckets: 8, hash: "sha1", revision: nil, width: nil)))
        // A revision can never walk out of its folder.
        let odd = DrBodyMeta(buckets: 8, hash: "fnv1a32", revision: "../x", width: 1)
        XCTAssertEqual(DrBodyShards.shardPath(slug: "a", meta: odd)?.contains(".."), false)
    }

    func testReadsABodyFromItsShard() {
        let shard = Data(#"{"one":"  نص المقال  ","empty":"   "}"#.utf8)
        XCTAssertEqual(DrBodyShards.body(slug: "one", shard: shard), "نص المقال")
        XCTAssertNil(DrBodyShards.body(slug: "empty", shard: shard))
        XCTAssertNil(DrBodyShards.body(slug: "missing", shard: shard))
        XCTAssertNil(DrBodyShards.body(slug: "one", shard: Data("<html>".utf8)))
    }

    func testBodyBlocks() {
        let body = "الفقرة الأولى\nتكملتها.\n\n> اقتباس أول\n> وتكملته\n\n- بند\n- بند آخر\n\n• نقطة\n\n\n\nالخاتمة."
        let blocks = DrArticleBody.blocks(body)
        XCTAssertEqual(blocks.map(\.kind), [.paragraph, .quote, .bullet, .bullet, .bullet, .paragraph])
        XCTAssertEqual(blocks[0].text, "الفقرة الأولى تكملتها.")
        XCTAssertEqual(blocks[1].text, "اقتباس أول وتكملته")
        XCTAssertEqual(blocks[2].text, "بند")
        XCTAssertEqual(blocks[4].text, "نقطة")
        XCTAssertEqual(blocks.map(\.id), Array(0..<6))
        XCTAssertTrue(DrArticleBody.blocks("  \n\n \n").isEmpty)
        XCTAssertEqual(DrArticleBody.minutes("كلمة"), 1)
        XCTAssertEqual(DrArticleBody.minutes(Array(repeating: "كلمة", count: 900).joined(separator: " ")), 5)
    }

    // MARK: Continue reading

    func testReadingShelf() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        func e(_ kind: DrReadingEntry.Kind, _ slug: String, _ pos: Int, _ total: Int, _ dt: TimeInterval) -> DrReadingEntry {
            DrReadingEntry(kind: kind, slug: slug, title: slug, position: pos, total: total, at: t0.addingTimeInterval(dt))
        }
        var list: [DrReadingEntry] = []
        list = DrReading.record(e(.article, "a", 3, 11, 0), in: list)
        list = DrReading.record(e(.book, "b", 40, 200, 10), in: list)
        list = DrReading.record(e(.article, "a", 5, 11, 20), in: list)          // the same piece again: one entry, the newest
        XCTAssertEqual(list.map(\.id), ["article:a", "book:b"])
        XCTAssertEqual(list[0].progress, 0.5, accuracy: 0.001)
        XCTAssertEqual(DrReading.entry(.article, slug: "a", in: list)?.position, 5)
        XCTAssertNil(DrReading.entry(.paper, slug: "a", in: list))               // a paper and an article may share a slug

        list = DrReading.record(e(.paper, "done", 9, 10, 30), in: list)          // finished
        list = DrReading.record(e(.paper, "unopened", 0, 10, 40), in: list)      // never moved
        XCTAssertEqual(DrReading.shelf(list).map(\.id), ["article:a", "book:b"])

        XCTAssertEqual(DrReading.remove(id: "book:b", from: list).contains { $0.id == "book:b" }, false)
        XCTAssertEqual(e(.book, "x", 0, 1, 0).progress, 0)                       // one page: no division by zero
        XCTAssertEqual(e(.book, "x", 99, 10, 0).progress, 1)                     // never above 1
        XCTAssertEqual(DrReading.percent(0.366), "37%")
        XCTAssertEqual(DrReading.percent(7), "100%")

        var many: [DrReadingEntry] = []
        for i in 0..<40 { many = DrReading.record(e(.article, "s\(i)", 1, 9, Double(i)), in: many) }
        XCTAssertEqual(many.count, DrReading.limit)
        XCTAssertEqual(many.first?.slug, "s39")

        XCTAssertEqual(DrReading.decode(DrReading.encode(list)), list)
        XCTAssertTrue(DrReading.decode(Data("garbage".utf8)).isEmpty)
        XCTAssertTrue(DrReading.decode(nil).isEmpty)
    }
}
