import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - The article reader (the text comes from the site's own public body shards)

struct DrMacArticleReader: View {
    @ObservedObject var model: DrMacModel
    let article: DrArticle

    private enum Phase: Equatable { case loading, ready([DrArticleBody.Block], Int), missing, offline }
    @State private var phase: Phase = .loading
    @State private var top: Int?
    @State private var attempt = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scale: CGFloat { CGFloat(model.textScale) }
    private var webPath: String { DrFormat.articlePath(article.s) }
    private var progress: Double {
        guard case .ready(let blocks, _) = phase, blocks.count > 1 else { return 0 }
        return min(1, Double(top ?? 0) / Double(blocks.count - 1))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                switch phase {
                case .loading:
                    DrState(kind: .loading, title: "يُحضَّر المقال", message: "لحظة واحدة.")
                case .missing:
                    DrState(kind: .empty, title: "نص هذا المقال في الموقع", message: "لم يُنشر نصه بعد في أرشيف القراءة. افتحه في الموقع داخل هذه النافذة.",
                            actionTitle: "افتح المقال في الموقع") { model.openWeb(webPath) }
                case .offline:
                    DrState(kind: .failed, title: "تعذّر تحميل المقال", message: "تحقق من اتصال الإنترنت. المقالات التي فتحتها من قبل تبقى متاحة بلا اتصال.",
                            actionTitle: "إعادة المحاولة") { attempt += 1 }
                case .ready(let blocks, _):
                    VStack(alignment: .leading, spacing: 24 * scale) {
                        ForEach(blocks) { block in blockView(block).id(block.id) }
                    }
                    .scrollTargetLayout()
                    ending(blocks.count)
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(.horizontal, 48).padding(.top, 34).padding(.bottom, 70)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition(id: $top, anchor: .top)
        .background(DrInk.canvas)
        .overlay(alignment: .top) { DrProgressLine(progress: progress).opacity(progress > 0 ? 1 : 0) }
        .navigationTitle(article.t)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.textScale = max(0.8, model.textScale - 0.1) } label: { Label("تصغير النص", systemImage: "textformat.size.smaller") }
                    .help("تصغير النص (⌘-)")
                Button { model.textScale = min(1.6, model.textScale + 0.1) } label: { Label("تكبير النص", systemImage: "textformat.size.larger") }
                    .help("تكبير النص (⌘+)")
                if let url = URL(string: webPath, relativeTo: DrMacModel.home)?.absoluteURL {
                    ShareLink(item: url) { Label("مشاركة", systemImage: "square.and.arrow.up") }.help("مشاركة رابط المقال")
                }
                Button { model.openWeb(webPath) } label: { Label("في الموقع", systemImage: "globe") }
                    .help("صفحة المقال في الموقع: الاستماع والمراجع وما يتصل به")
            }
        }
        .task(id: "\(article.s)#\(attempt)") { await load() }
        .onChange(of: top) { _, new in
            guard let new, case .ready(let blocks, _) = phase else { return }
            model.recordReading(.article, slug: article.s, title: article.t, position: new, total: blocks.count)
            model.offerReading(.article, slug: article.s, title: article.t, position: new, total: blocks.count, document: false)
        }
        // Handoff: the iPhone or another Mac can pick this article up.
        .onAppear {
            let saved = DrReading.entry(.article, slug: article.s, in: model.reading)
            model.offerReading(.article, slug: article.s, title: article.t, position: saved?.position ?? 0, total: saved?.total ?? 0, document: false)
        }
        .onDisappear { model.endOffer(slug: article.s) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            DrEyebrow(text: [article.c, article.dt].filter { !$0.isEmpty }.joined(separator: " · "), tint: DrInk.ember)
            Text(article.t).font(DrType.display(38)).foregroundStyle(DrInk.ink).lineSpacing(8).textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            if !article.e.isEmpty {
                Text(article.e).font(.system(size: 17 * scale, weight: .light)).foregroundStyle(DrInk.soft).lineSpacing(9 * scale)
                    .textSelection(.enabled)
            }
            HStack(spacing: 12) {
                Rectangle().fill(DrInk.accent).frame(width: 44, height: 2)
                if case .ready(_, let minutes) = phase {
                    Text(verbatim: "\(minutes) د قراءة").font(.system(size: 12).monospacedDigit()).foregroundStyle(DrInk.soft)
                }
                Rectangle().fill(DrInk.hair).frame(height: 1)
            }
            .padding(.top, 4)
        }
        .padding(.bottom, 30)
    }

    @ViewBuilder private func blockView(_ block: DrArticleBody.Block) -> some View {
        switch block.kind {
        case .paragraph:
            Text(block.text).font(.system(size: 18 * scale)).foregroundStyle(DrInk.ink).lineSpacing(12 * scale)
                .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
        case .quote:
            HStack(alignment: .top, spacing: 18) {
                Rectangle().fill(DrInk.accent).frame(width: 3).clipShape(Capsule())
                Text(block.text).font(DrType.display(21 * scale)).foregroundStyle(DrInk.accentDeep).lineSpacing(10 * scale)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .padding(.vertical, 6)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Circle().fill(DrInk.accent).frame(width: 5, height: 5).offset(y: -4)
                Text(block.text).font(.system(size: 18 * scale)).foregroundStyle(DrInk.ink).lineSpacing(12 * scale)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .padding(.leading, 6)
        }
    }

    private func ending(_ count: Int) -> some View {
        let ordered = model.snapshot.articles.sorted { $0.d != $1.d ? $0.d > $1.d : $0.t < $1.t }
        let index = ordered.firstIndex { $0.s == article.s }
        let newer = index.flatMap { $0 > 0 ? ordered[$0 - 1] : nil }
        let older = index.flatMap { $0 + 1 < ordered.count ? ordered[$0 + 1] : nil }
        return VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 14) {
                Rectangle().fill(DrInk.hair).frame(height: 1)
                Image(systemName: "seal").font(.system(size: 13, weight: .light)).foregroundStyle(DrInk.ember).accessibilityHidden(true)
                Rectangle().fill(DrInk.hair).frame(height: 1)
            }
            // Drawn only when the end really scrolls into view: that is what «read» means.
            LazyVStack { Color.clear.frame(height: 1).onAppear { model.recordReading(.article, slug: article.s, title: article.t, position: max(0, count - 1), total: count) } }
            HStack(alignment: .top, spacing: 16) {
                if let older { neighbour("المقال الأقدم", older) }
                if let newer { neighbour("المقال الأحدث", newer) }
            }
        }
        .padding(.top, 44)
    }

    private func neighbour(_ label: String, _ other: DrArticle) -> some View {
        Button {
            if model.path.isEmpty { model.open(.article(other)) } else { model.path[model.path.count - 1] = .article(other) }
        } label: {
            DrPaperCard(padding: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    DrEyebrow(text: label)
                    Text(other.t).font(DrType.display(16)).foregroundStyle(DrInk.ink).lineLimit(2).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        phase = .loading
        top = nil
        do {
            let text = try await DrMacBodies.shared.body(slug: article.s)
            if Task.isCancelled { return }
            let blocks = DrArticleBody.blocks(text)
            guard !blocks.isEmpty else { phase = .missing; return }
            phase = .ready(blocks, DrArticleBody.minutes(text))
            // Back to where the reader stopped (never for a finished piece: that opens from its start).
            if let saved = DrReading.entry(.article, slug: article.s, in: model.reading), saved.position > 0,
               saved.progress < DrReading.finished, saved.position < blocks.count {
                try? await Task.sleep(nanoseconds: 150_000_000)
                if Task.isCancelled { return }
                withAnimation(DrMotion.calm(reduceMotion)) { top = saved.position }
            }
        } catch DrMacBodies.Failure.offline {
            phase = .offline
        } catch {
            if !Task.isCancelled { phase = .missing }
        }
    }
}

// MARK: - The PDF reader (PDFKit): books and research papers

@MainActor
final class DrPDFController: ObservableObject {
    let view = PDFView()
    @Published var page = 0
    @Published var count = 0
    private var observer: NSObjectProtocol?
    private var matches: [PDFSelection] = []
    private var matchIndex = 0
    private var lastQuery = ""

    init() {
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displaysPageBreaks = true
        view.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.09, alpha: 1) : NSColor(white: 0.93, alpha: 1)
        }
        observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.syncPage() }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func show(_ document: PDFDocument, startAt index: Int) {
        view.document = document
        count = document.pageCount
        matches = []; lastQuery = ""
        if index > 0, index < document.pageCount, let target = document.page(at: index) {
            DispatchQueue.main.async { [weak self] in self?.view.go(to: target); self?.syncPage() }
        }
        syncPage()
    }

    private func syncPage() {
        guard let document = view.document, let current = view.currentPage else { return }
        let index = document.index(for: current)
        if index != NSNotFound, index != page { page = index }
    }

    func next() { if view.canGoToNextPage { view.goToNextPage(nil) } }
    func previous() { if view.canGoToPreviousPage { view.goToPreviousPage(nil) } }
    func zoomIn() { view.zoomIn(nil) }
    func zoomOut() { view.zoomOut(nil) }
    func fit() { view.autoScales = true }
    func printDocument() { view.print(with: NSPrintInfo.shared, autoRotate: true) }

    /// Finds the words in the file and walks through the matches on each call. False when there are none.
    func find(_ text: String) -> Bool {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, let document = view.document else { view.highlightedSelections = nil; return true }
        if query != lastQuery {
            lastQuery = query
            matches = document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
            matchIndex = 0
            matches.forEach { $0.color = NSColor.systemYellow.withAlphaComponent(0.45) }
            view.highlightedSelections = matches.isEmpty ? nil : matches
        } else if !matches.isEmpty {
            matchIndex = (matchIndex + 1) % matches.count
        }
        guard !matches.isEmpty else { return false }
        view.setCurrentSelection(matches[matchIndex], animate: false)
        view.go(to: matches[matchIndex])
        return true
    }
}

private struct DrPDFSurface: NSViewRepresentable {
    let view: PDFView
    func makeNSView(context: Context) -> PDFView { view }
    func updateNSView(_ nsView: PDFView, context: Context) {}
}

private struct DrPDFThumbnails: NSViewRepresentable {
    let view: PDFView
    func makeNSView(context: Context) -> PDFThumbnailView {
        let thumbs = PDFThumbnailView()
        thumbs.pdfView = view
        thumbs.thumbnailSize = CGSize(width: 96, height: 132)
        thumbs.backgroundColor = .clear
        return thumbs
    }
    func updateNSView(_ nsView: PDFThumbnailView, context: Context) {}
}

struct DrMacPDFReader: View {
    @ObservedObject var model: DrMacModel
    let document: DrMacDocument

    private enum Phase: Equatable { case downloading(Double?), ready, failed(String) }
    @State private var phase: Phase = .downloading(nil)
    @StateObject private var controller = DrPDFController()
    @AppStorage("dr.mac.pdf.thumbnails") private var showThumbnails = true
    @State private var attempt = 0
    @State private var findText = ""
    @FocusState private var findFocused: Bool

    var body: some View {
        Group {
            switch phase {
            case .downloading(let value):
                VStack(spacing: 16) {
                    Image(systemName: "arrow.down.doc").font(.system(size: 34, weight: .light)).foregroundStyle(DrInk.accent)
                    Text("يُنزَّل الملف").font(DrType.display(22)).foregroundStyle(DrInk.ink)
                    Text(document.title).font(.system(size: 13.5)).foregroundStyle(DrInk.soft).lineLimit(2).multilineTextAlignment(.center)
                    if let value {
                        ProgressView(value: value).tint(DrInk.accent).frame(width: 280)
                            .accessibilityLabel("تنزيل الملف").accessibilityValue(DrReading.percent(value))
                        Text(verbatim: DrReading.percent(value)).font(DrType.numeral(13)).foregroundStyle(DrInk.soft)
                    } else {
                        ProgressView().progressViewStyle(.linear).tint(DrInk.accent).frame(width: 280).accessibilityLabel("تنزيل الملف")
                    }
                    Button("إلغاء التنزيل") { model.goBack() }.keyboardShortcut(.cancelAction)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                DrState(kind: .failed, title: "تعذّر فتح الملف", message: message, actionTitle: "إعادة المحاولة") { attempt += 1 }
            case .ready:
                HStack(spacing: 0) {
                    if showThumbnails {
                        DrPDFThumbnails(view: controller.view).frame(width: 132).background(DrInk.wash)
                        Rectangle().fill(DrInk.hair).frame(width: 1)
                    }
                    DrPDFSurface(view: controller.view)
                }
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .background(DrInk.canvas)
        .navigationTitle(document.title)
        .toolbar { if phase == .ready { toolbar } }
        .task(id: attempt) { await load(force: attempt > 0) }
        .onChange(of: controller.page) { _, new in
            guard phase == .ready else { return }
            model.recordReading(document.kind, slug: document.slug, title: document.title, position: new, total: controller.count)
            model.offerReading(document.kind, slug: document.slug, title: document.title, position: new, total: controller.count, document: true)
        }
        .onAppear {
            // Handoff: the iPhone opens the same file; another Mac opens it at this page.
            let saved = DrReading.entry(document.kind, slug: document.slug, in: model.reading)
            model.offerReading(document.kind, slug: document.slug, title: document.title,
                               position: saved?.position ?? 0, total: saved?.total ?? 0, document: true)
            let pdf = controller
            model.printDocument = { [weak pdf] in pdf?.printDocument() }
            model.findInDocument = { findFocused = true }
        }
        .onDisappear { model.printDocument = nil; model.findInDocument = nil; model.endOffer(slug: document.slug) }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { showThumbnails.toggle() } label: { Label("الصفحات المصغّرة", systemImage: "sidebar.squares.leading") }
                .help("إظهار الصفحات المصغّرة أو إخفاؤها")
            Button { controller.previous() } label: { Label("الصفحة السابقة", systemImage: "chevron.up") }.help("الصفحة السابقة")
            Text(verbatim: "\(controller.page + 1) / \(controller.count)").font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                .frame(minWidth: 64).accessibilityLabel("الصفحة \(controller.page + 1) من \(controller.count)")
            Button { controller.next() } label: { Label("الصفحة التالية", systemImage: "chevron.down") }.help("الصفحة التالية")
            Button { controller.zoomOut() } label: { Label("تصغير", systemImage: "minus.magnifyingglass") }.help("تصغير")
            Button { controller.zoomIn() } label: { Label("تكبير", systemImage: "plus.magnifyingglass") }.help("تكبير")
            Button { controller.fit() } label: { Label("ملء العرض", systemImage: "arrow.left.and.right.square") }.help("ملء عرض النافذة")
            TextField("ابحث في الملف", text: $findText)
                .textFieldStyle(.roundedBorder).frame(width: 150).focused($findFocused)
                .onSubmit { if !controller.find(findText) { model.say("لا توجد «\(findText)» في هذا الملف.") } }
                .help("اكتب ثم اضغط Return؛ كرّر الضغط للانتقال إلى الموضع التالي")
            Menu {
                Button("حفظ نسخة…") { saveCopy() }
                Button("طباعة…") { controller.printDocument() }
                Button("إعادة تنزيل الملف") { attempt += 1 }
            } label: { Label("المزيد", systemImage: "ellipsis.circle") }
        }
    }

    /// A saved copy opens at once (and works offline); the server is then asked, with the copy's ETag or date,
    /// whether the file changed. A new file is written beside the copy and takes its place only when it is
    /// complete and checked, so a failed or cancelled download never costs the reader the copy they had.
    private func load(force: Bool) async {
        let cache = DrMacFiles.pdfCache
        let file = DrMacFiles.pdf(document)
        let hasCopy = DrPDFPolicy.fileProblem(at: file) == nil && (phase == .ready || open(file))
        if hasCopy {
            let known = force ? nil : cache.validators(for: file)
            // Nothing to ask with: keep the copy (the menu's «إعادة تنزيل الملف» still fetches a fresh one).
            if !force, known == nil { return }
            if force { model.say("يُعاد تنزيل الملف…") }
            let updated = await download(to: file, ifChangedFrom: known, showsProgress: false)
            if Task.isCancelled { return }
            switch updated {
            case .some(true):
                let page = controller.page
                if let pdf = PDFDocument(url: file), !pdf.isLocked, pdf.pageCount > 0 {
                    controller.show(pdf, startAt: min(page, pdf.pageCount - 1))
                    model.say(force ? "نُزّلت نسخة جديدة من الملف." : "حُدّث الملف إلى أحدث نسخة.")
                }
            case .some(false):
                if force { model.say("الملف المحفوظ هو أحدث نسخة.") }
            case nil:
                if force { model.say("تعذّر تنزيل الملف. بقيت النسخة المحفوظة كما هي.") }
            }
            return
        }
        phase = .downloading(nil)
        let fetched = await download(to: file, ifChangedFrom: nil, showsProgress: true)
        if Task.isCancelled { return }
        if fetched == true {
            if !open(file) { phase = .failed("الملف لا يُفتح هنا. افتح صفحته في الموقع من الشاشة السابقة.") }
        } else if case .downloading = phase {
            phase = .failed("تحقق من اتصال الإنترنت ثم أعد المحاولة.")
        }
    }

    /// true: a new file is in place. false: the saved copy is still current. nil: it failed (the copy, if any, is untouched).
    private func download(to file: URL, ifChangedFrom known: DrPDFValidators?, showsProgress: Bool) async -> Bool? {
        let cache = DrMacFiles.pdfCache
        let incoming = cache.incoming(for: file)
        defer { try? FileManager.default.removeItem(at: incoming) }
        do {
            let outcome = try await DrPDFDownload.fetch(document.url, base: DrMacModel.home, to: incoming, ifChangedFrom: known) { value in
                guard showsProgress else { return }
                Task { @MainActor in if case .downloading = phase { phase = .downloading(value) } }
            }
            if Task.isCancelled { return nil }
            switch outcome {
            case .notModified: return false
            case .file(let downloaded, let validators): return cache.install(downloaded, as: file, validators: validators) ? true : nil
            }
        } catch DrPDFPolicy.Problem.tooLarge {
            if showsProgress { phase = .failed("الملف أكبر من أن يُفتح داخل التطبيق. افتح صفحته في الموقع من الشاشة السابقة.") }
            return nil
        } catch {
            return nil
        }
    }

    private func open(_ file: URL) -> Bool {
        guard let pdf = PDFDocument(url: file), !pdf.isLocked, pdf.pageCount > 0 else { return false }
        let saved = DrReading.entry(document.kind, slug: document.slug, in: model.reading)
        let start = (saved?.progress ?? 0) < DrReading.finished ? (saved?.position ?? 0) : 0
        controller.show(pdf, startAt: start)
        phase = .ready
        return true
    }

    private func saveCopy() {
        let source = DrMacFiles.pdf(document)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = document.title.replacingOccurrences(of: "/", with: "-") + ".pdf"
        panel.allowedContentTypes = [.pdf]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.prompt = "حفظ"
        let finish: (NSApplication.ModalResponse) -> Void = { result in
            guard result == .OK, let target = panel.url else { return }
            do {
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.copyItem(at: source, to: target)
                model.say("حُفظت نسخة: \(target.lastPathComponent)")
            } catch { model.say("تعذّر حفظ النسخة.") }
        }
        if let window = controller.view.window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }
}
