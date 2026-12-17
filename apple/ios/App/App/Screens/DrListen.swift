import SwiftUI
import AVFoundation
import MediaPlayer

// MARK: - The player (recordings only: no speech synthesis anywhere)

@MainActor
final class DrPlayer: ObservableObject {
    static let shared = DrPlayer()

    @Published private(set) var current: DrEpisode?
    @Published private(set) var kuwaiti = false
    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var failed = false

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var lastSaved: Double = 0
    private var remoteReady = false
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var controlObserver: NSKeyValueObservation?
    /// The sound is running now (AVPlayer says `playing`), not only asked for: the card starts and counts from this moment.
    private var audible = false
    private var waitTask: Task<Void, Never>?
    /// The chapter the card shows (read from the recording's text, which is loaded once per recording).
    private var liveChapter = ""

    var source: String? { current.map { $0.source(kuwaiti: kuwaiti) } }

    func play(_ episode: DrEpisode, kuwaiti: Bool, resumeAt: Double?) {
        let src = episode.source(kuwaiti: kuwaiti)
        var resolved = DrFormat.absoluteURL(src, base: DrConfig.baseURL) ?? URL(string: src)
        var allowed = resolved?.scheme == "https"
        #if DEBUG
        // Simulator checks only: a local audio server stands in for the site's recordings (never in a release build).
        if let b = UserDefaults.standard.string(forKey: "DrDebugAudioBase"), src.hasPrefix("/"), let u = URL(string: b + src), u.host == "127.0.0.1" { resolved = u; allowed = true }
        #endif
        guard allowed, let url = resolved else {
            // Say so on screen instead of doing nothing.
            stopObserving(); current = episode; self.kuwaiti = kuwaiti; position = 0; duration = Double(episode.dur)
            failed = true; isPlaying = false; DrLive.shared.end(); return
        }
        stopObserving()
        saveNow()
        failed = false
        // A card of another recording goes now; this one starts when the sound runs.
        if current?.s != episode.s { DrLive.shared.prepare(for: episode.s) }
        current = episode; self.kuwaiti = kuwaiti
        audible = false; liveChapter = ""
        position = resumeAt ?? 0; duration = Double(episode.dur)
        // The page's own audio dock must not talk over this.
        ShellModel.shared.bridge.webView?.evaluateJavaScript("document.querySelectorAll('audio,video').forEach(function(m){try{m.pause()}catch(e){}})", completionHandler: nil)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        player = p
        observeSound(p)
        // The chapters come from the recording's text: read once, and the card learns the chapter name when it arrives.
        Task { [weak self] in
            await DrTranscriptStore.shared.load(episode, kuwaiti: kuwaiti)
            self?.refreshChapter()
        }
        statusObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                if item.status == .failed { self.failed = true; self.isPlaying = false; DrLive.shared.end() }
                if item.status == .readyToPlay {
                    let d = item.duration.seconds
                    if d.isFinite, d > 0 { self.duration = d }
                    self.pushNowPlaying()
                    self.syncLive()
                }
            }
        }
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                self.position = t.seconds.isFinite ? t.seconds : 0
                if abs(self.position - self.lastSaved) >= 10 { self.saveNow() }
                self.pushNowPlaying()
                self.refreshChapter()
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = false; self.position = 0
                if let s = self.source { DrNative.shared.saveAudioPosition(s, seconds: 0) }
                self.pushNowPlaying()
                self.finishLive()
            }
        }
        if let r = resumeAt, r > 0 { p.seek(to: CMTime(seconds: r, preferredTimescale: 600)) }
        p.play(); isPlaying = true
        DrLive.shared.pauseOthers(whenStarting: .listen)
        setupRemote()
        observeInterruptions()
        pushNowPlaying()
        syncLive()
    }

    /// A call or another app took the audio: the screen says paused, and nothing resumes by itself.
    private func observeInterruptions() {
        guard interruptionObserver == nil else { return }
        // Unplugged headphones (or a lost Bluetooth route) pause the audio: the screen and the card must say so too.
        routeObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            let lost = (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            Task { @MainActor in
                guard let self, lost, self.isPlaying else { return }
                self.player?.pause(); self.isPlaying = false; self.saveNow(); self.pushNowPlaying(); self.syncLive()
            }
        }
        interruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in
                guard let self, began, self.isPlaying else { return }
                self.player?.pause(); self.isPlaying = false; self.saveNow(); self.pushNowPlaying(); self.syncLive()
            }
        }
    }

    func toggle() {
        guard let p = player else { return }
        if isPlaying { p.pause(); isPlaying = false; audible = false; saveNow() }
        else {
            // After the end (or a failed load) a tap starts the recording again from the beginning.
            if failed, let e = current { play(e, kuwaiti: kuwaiti, resumeAt: nil); return }
            if duration > 0, position >= duration - 0.5 { p.seek(to: .zero); position = 0 }
            p.play(); isPlaying = true
            // One sound at a time: the page's reader and the radio rest when this recording resumes.
            DrLive.shared.pauseOthers(whenStarting: .listen)
            // The card learns of it when the sound runs (`observeSound`), so it never says «playing» before it is.
            pushNowPlaying()
            return
        }
        pushNowPlaying()
        syncLive()
    }

    func seek(to seconds: Double) {
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        position = target
        player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        pushNowPlaying()
        syncLive()
    }

    func skip(_ delta: Double) { seek(to: position + delta) }

    func stop() {
        saveNow(); stopObserving(); player?.pause(); player = nil
        current = nil; isPlaying = false; position = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        DrLive.shared.end()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func saveNow() {
        guard let s = source else { return }
        lastSaved = position
        DrNative.shared.saveAudioPosition(s, seconds: position)
        if let e = current { DrWatchLink.shared.playerSaved(e, kuwaiti: kuwaiti, position: position, duration: duration, playing: isPlaying) }
    }

    private func stopObserving() {
        if let t = timeObserver { player?.removeTimeObserver(t); timeObserver = nil }
        if let e = endObserver { NotificationCenter.default.removeObserver(e); endObserver = nil }
        statusObserver = nil
        controlObserver = nil
        waitTask?.cancel(); waitTask = nil
    }

    /// The Lock Screen / Dynamic Island card follows the player at the moments the person (or the system) changes it: a start,
    /// a pause, a seek, a wait for sound, a new chapter, an interruption. Its own clock and bar run by themselves in between,
    /// so nothing is sent every half second.
    private func syncLive() {
        guard let e = current, !failed, duration > 0 else { DrLive.shared.end(); return }
        let next = DrEpisodeQueue.next(after: e.s, in: DrNative.shared.cachedSnapshot.listen, kuwaiti: kuwaiti)
        DrLive.shared.sync(DrListenState(title: DrListenState.shortTitle(e.q.isEmpty ? e.t : e.q), kuwaiti: kuwaiti,
                                         duration: duration, position: position, playing: isPlaying, english: KitConfig.english,
                                         chapter: liveChapter, loading: isPlaying && !audible, hasNext: next != nil),
                           episode: e.s)
    }

    /// The recording ran to its end: the card says «انتهى» for a few minutes (never «0:00», never the full length again), then goes.
    private func finishLive() {
        guard let e = current, !failed, duration > 0 else { DrLive.shared.end(); return }
        let state = DrListenState(title: DrListenState.shortTitle(e.q.isEmpty ? e.t : e.q), kuwaiti: kuwaiti, duration: duration,
                                  position: duration, playing: false, english: KitConfig.english, chapter: "", loading: false, hasNext: false)
        DrLive.shared.finish(state, episode: e.s)
    }

    /// Another source (the site's reader or the radio) started its sound, or the sleep timer fired: this player rests.
    func pauseForOtherSource() {
        guard isPlaying, let p = player else { return }
        p.pause(); isPlaying = false; audible = false; saveNow(); pushNowPlaying(); syncLive()
    }

    /// The card is drawn again (the person switched Live Activities back on).
    func resyncLive() { if current != nil { syncLive() } }

    /// Follows what AVPlayer really does: the card starts when the sound runs, rests on «جارٍ التحميل» when it stalls for a
    /// moment, and takes the real position when it runs again, so its clock never runs ahead of the audio.
    private func observeSound(_ p: AVPlayer) {
        controlObserver = p.observe(\.timeControlStatus, options: [.new]) { [weak self, weak p] _, _ in
            Task { @MainActor in
                guard let self, let p, p === self.player else { return }
                switch p.timeControlStatus {
                case .playing:
                    self.waitTask?.cancel(); self.waitTask = nil
                    let t = p.currentTime().seconds
                    if t.isFinite, t >= 0 { self.position = t }
                    self.audible = true
                    if self.isPlaying { self.syncLive() }
                case .waitingToPlayAtSpecifiedRate:
                    self.audible = false
                    // A stall of under a second is not worth a flicker on the card.
                    self.waitTask?.cancel()
                    self.waitTask = Task { [weak self] in
                        do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                        guard let self, self.isPlaying, !self.audible else { return }
                        self.syncLive()
                    }
                default:
                    self.audible = false
                }
            }
        }
    }

    /// The chapter being heard, from the recording's text (empty while it is not read yet, or when it has no chapters).
    private func refreshChapter() {
        guard let t = DrTranscriptStore.shared.transcript, let i = t.activeChapter(at: position) else {
            if !liveChapter.isEmpty { liveChapter = ""; syncLive() }
            return
        }
        let name = DrListenState.shortTitle(t.chapters[i].title)
        guard name != liveChapter else { return }
        liveChapter = name
        syncLive()
    }

    /// A button on the card (or a remote command): the same player the screen uses.
    func perform(_ command: DrLiveCommand) {
        // The app was started only to run the button, or the recording is gone: the card has nothing to control.
        guard current != nil else { DrLive.shared.end(); return }
        switch command {
        case .toggle: toggle()
        case .back: skip(-DrLiveCommand.step)
        case .forward: skip(DrLiveCommand.step)
        case .sleep: DrLive.shared.cycleSleep()
        case .next:
            guard let e = current, let next = DrEpisodeQueue.next(after: e.s, in: DrNative.shared.cachedSnapshot.listen, kuwaiti: kuwaiti) else { return }
            UserDefaults.standard.set(next.s, forKey: "dr.listen.last")
            play(next, kuwaiti: kuwaiti && !next.kw.isEmpty, resumeAt: nil)
        }
    }

    private func pushNowPlaying() {
        guard let e = current else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: e.q.isEmpty ? e.t : e.q,
            MPMediaItemPropertyArtist: "د. أحمد الفيلكاوي",
            MPMediaItemPropertyAlbumTitle: kuwaiti ? "مجلس الفكرة · كويتي" : "مجلس الفكرة · العربية الفصحى",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0]
    }

    private func setupRemote() {
        guard !remoteReady else { return }
        remoteReady = true
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == false { self?.toggle() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in if self?.isPlaying == true { self?.toggle() } }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.skipForwardCommand.preferredIntervals = [15]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(15) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-15) }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { Task { @MainActor in self?.seek(to: e.positionTime) } }
            return .success
        }
    }
}

// MARK: - استمع (مجلس الفكرة)

struct ListenScreen: View {
    let openWeb: (String) -> Void
    var embedded: Bool
    @ObservedObject private var native = DrNative.shared
    @ObservedObject private var player = DrPlayer.shared
    @State private var query = ""
    @State private var category: String?
    @State private var kuwaiti = false
    @State private var resume: (episode: DrEpisode, at: Double)?
    /// An episode asked for from Shortcuts or Spotlight: shown ready and paused. Nothing plays until the person presses play.
    @State private var cued: DrEpisode?
    @AppStorage("dr.listen.last") private var lastSlug = ""

    var body: some View {
        DrNav(embedded: embedded) {
            KitResourceView(resource: native.feed, retry: { Task { await native.refresh() } }) { snap in
                list(snap)
            }
            .navigationTitle("استمع")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, prompt: "ابحث في أسئلة المجلس")
            .toolbar { DrToolbar(openWeb: { openWeb("/listen") }, refresh: { Task { await native.refresh() } }) }
        }
        .task { await native.refresh(force: false); takeCue(); await loadResume() }
        .onAppear(perform: takeCue)
        .onChange(of: native.cuedEpisode) { _ in takeCue() }
        .onChange(of: native.revision) { _ in takeCue() }
    }

    private func takeCue() {
        guard let slug = native.cuedEpisode, let e = native.cachedSnapshot.listen.first(where: { $0.s == slug }) else { return }
        native.cuedEpisode = nil
        query = ""; category = nil
        if kuwaiti && e.kw.isEmpty { kuwaiti = false }
        cued = e
    }

    private func loadResume() async {
        guard !lastSlug.isEmpty, let e = native.snapshot.listen.first(where: { $0.s == lastSlug }) else { return }
        let at = await native.audioPosition(of: e.source(kuwaiti: kuwaiti))
        if let p = DrListening.resumePoint(position: at, duration: Double(e.dur)) { resume = (e, p) }
    }

    @ViewBuilder
    private func list(_ snap: DrSnapshot) -> some View {
        let hasKuwaiti = snap.listen.contains { !$0.kw.isEmpty }
        let shown = DrFilter.episodes(snap.listen, query: query, category: category, kuwaitiOnly: kuwaiti)
        VStack(spacing: 0) {
            if hasKuwaiti {
                Picker("اللهجة", selection: $kuwaiti) {
                    Text("العربية الفصحى").tag(false)
                    Text("كويتي").tag(true)
                }.pickerStyle(.segmented)
                .padding(.horizontal, KitTheme.Space.l).padding(.vertical, 6)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(DrFilter.all, selected: category == nil) { category = nil }
                    ForEach(DrFilter.categories(snap.listen), id: \.self) { c in chip(DrFilter.categoryLabel(c), selected: category == c) { category = (category == c) ? nil : c } }
                }.padding(.horizontal, KitTheme.Space.l).padding(.vertical, 6)
            }
        List {
            if query.isEmpty && category == nil {
                DrPageHead(label: "استمع", title: "مجلس الفكرة.")
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            if let e = cued, player.current?.s != e.s {
                CuedEpisodeCard(episode: e, onPlay: { KitHaptics.tap(); cued = nil; play(e, at: nil) }, onDismiss: { cued = nil })
                    .listRowBackground(DrConfig.ember.opacity(0.10))
            }
            // «افتح المجلس»: carries on from where the person stopped, else starts the newest episode. Pressed, never automatic.
            if let open = resume?.episode ?? snap.listen.first(where: { !kuwaiti || !$0.kw.isEmpty }), player.current == nil {
                Button { KitHaptics.tap(); play(open, at: resume?.episode.s == open.s ? resume?.at : nil) } label: {
                    MajlisButton(subtitle: resume?.episode.s == open.s ? "يكمل: \(open.q.isEmpty ? open.t : open.q)" : (open.q.isEmpty ? open.t : open.q))
                }
                .buttonStyle(KitPress())
                .listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            if query.isEmpty && category == nil && !DrPlatforms.all.isEmpty {
                PlatformLinks().listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            if snap.listen.isEmpty {
                KitEmptyView(symbol: "headphones", title: "المجلس لم يُفتح بعد", message: "يظهر هنا حين تكتمل الحلقات.", actionTitle: "افتح الصفحة في الويب") { openWeb("/listen") }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else if shown.isEmpty {
                KitEmptyView(symbol: "magnifyingglass", title: "لا نتائج مطابقة.", message: "جرّب كلمة أخرى أو أزل التصفية.", actionTitle: "مسح البحث والتصفية") { query = ""; category = nil }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else {
                let eras = DrFilter.eras(shown)
                ForEach(Array(eras.enumerated()), id: \.offset) { i, era in
                    Section {
                        ForEach(era.items) { e in
                            Button { KitHaptics.tap(); play(e, at: nil) } label: { EpisodeRow(episode: e, playing: player.current?.s == e.s && player.isPlaying, active: player.current?.s == e.s) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        if era.label.isEmpty || eras.count == 1 { Text(i == 0 ? "\(shown.count) حلقة" : "").font(.footnote) }
                        else {
                            HStack(spacing: 8) {
                                Text(era.label).font(.footnote.weight(.semibold)).foregroundStyle(DrConfig.ember).environment(\.layoutDirection, .leftToRight)
                                Rectangle().fill(KitTheme.separator).frame(height: 0.5)
                                Text("\(era.items.count) حلقة").font(.footnote)
                            }
                        }
                    }
                }
            }
            // The one entry to the listening-card settings: at the end of the list, and not while a search or a filter is on.
            if query.isEmpty && category == nil { DrLiveSettingsRow() }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await native.refresh() }
        }
    }

    private func chip(_ title: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button { KitHaptics.select(); action() } label: { KitChip(text: title, tint: KitTheme.accent, filled: selected) }
            .buttonStyle(KitPress()).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func play(_ e: DrEpisode, at: Double?) {
        lastSlug = e.s
        resume = nil
        player.play(e, kuwaiti: kuwaiti && !e.kw.isEmpty, resumeAt: at)
    }
}

/// The episode Shortcuts or Spotlight asked for, waiting: its question, its length, and one play button.
private struct CuedEpisodeCard: View {
    let episode: DrEpisode
    let onPlay: () -> Void
    let onDismiss: () -> Void
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Button(action: onPlay) {
                Image(systemName: "play.circle.fill").font(.system(size: 44)).foregroundStyle(DrConfig.ember)
            }
            .buttonStyle(KitPress())
            .accessibilityLabel("تشغيل")
            VStack(alignment: .leading, spacing: 4) {
                Text("جاهزة للاستماع").font(.caption.weight(.semibold)).foregroundStyle(DrConfig.ember)
                Text(episode.q.isEmpty ? episode.t : episode.q).font(.headline).foregroundStyle(KitTheme.textPrimary)
                    .lineLimit(3).multilineTextAlignment(.leading)
                if episode.dur > 0 { Text(DrFormat.minutes(episode.dur)).font(.caption).foregroundStyle(KitTheme.textSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) { Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary) }
                .buttonStyle(.plain)
                .accessibilityLabel("إخفاء")
        }
        .padding(.vertical, 6)
    }
}

/// «افتح المجلس» with the page's ember waveform.
private struct MajlisButton: View {
    let subtitle: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "play.fill").font(.callout).foregroundStyle(KitTheme.background)
                .frame(width: 40, height: 40).background(DrConfig.ember, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("افتح المجلس").font(.subheadline.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                Text(subtitle).font(.caption).foregroundStyle(KitTheme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            DrWaveform(heights: [6, 12, 20, 14, 26, 18, 10, 22, 28, 16, 8, 20, 12, 24, 14, 6], animating: false)
                .frame(width: 84, height: 30)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(KitTheme.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}

/// Ember bars like the page's: still, or breathing softly while a recording plays (never under Reduce Motion).
struct DrWaveform: View {
    let heights: [CGFloat]
    var animating: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animating || reduceMotion)) { t in
            Canvas { ctx, size in
                let step = size.width / CGFloat(max(1, heights.count))
                let phase = t.date.timeIntervalSinceReferenceDate
                for (i, h) in heights.enumerated() {
                    let wobble = animating && !reduceMotion ? 0.65 + 0.35 * sin(phase * 3 + Double(i) * 0.7) : 1
                    let bar = max(3, min(size.height, size.height * h / 28 * CGFloat(wobble)))
                    let x = step * (CGFloat(i) + 0.5)
                    var p = Path(); p.move(to: CGPoint(x: x, y: (size.height - bar) / 2)); p.addLine(to: CGPoint(x: x, y: (size.height + bar) / 2))
                    ctx.stroke(p, with: .color(DrConfig.ember), style: StrokeStyle(lineWidth: max(2, step * 0.42), lineCap: .round))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// «استمع على»: the platforms with a confirmed link.
private struct PlatformLinks: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("استمع على").font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
            HStack(spacing: 8) {
                ForEach(DrPlatforms.all, id: \.name) { p in
                    if let url = URL(string: p.url) {
                        Link(destination: url) {
                            Label(p.name, systemImage: p.symbol).font(.footnote).foregroundStyle(KitTheme.textPrimary)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(KitTheme.surface.opacity(0.55), in: Capsule())
                                .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                        }
                    }
                }
            }
        }
    }
}

private struct EpisodeRow: View {
    let episode: DrEpisode
    let playing: Bool
    let active: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: playing ? "waveform" : active ? "pause.circle" : "play.circle.fill")
                .font(.title3).foregroundStyle(active ? DrConfig.ember : KitTheme.accent).frame(width: 30).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(episode.q.isEmpty ? episode.t : episode.q).font(.headline).foregroundStyle(active ? DrConfig.ember : KitTheme.textPrimary).multilineTextAlignment(.leading)
                if !episode.q.isEmpty { Text(episode.t).font(.footnote).foregroundStyle(KitTheme.textSecondary).lineLimit(1) }
                DrAdaptiveStack(spacing: 8) {
                    if !episode.c.isEmpty { Text(DrFilter.categoryLabel(episode.c)).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.accent) }
                    if !episode.dt.isEmpty { Text(episode.dt).font(.caption).foregroundStyle(KitTheme.textSecondary) }
                    if episode.dur > 0 { Text(DrFormat.minutes(episode.dur)).font(.caption).foregroundStyle(KitTheme.textSecondary) }
                    if !episode.kw.isEmpty { Text("كويتي").font(.caption2).foregroundStyle(KitTheme.textSecondary) }
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(playing ? "تشغيل الآن" : "يشغّل الحلقة")
    }
}

struct MiniPlayer: View {
    let open: () -> Void
    @ObservedObject private var player = DrPlayer.shared
    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.current.map { $0.q.isEmpty ? $0.t : $0.q } ?? "").font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(KitTheme.textPrimary)
                    Text(player.failed ? "تعذّر تشغيل الحلقة" : DrFormat.clock(player.position) + " / " + DrFormat.clock(player.duration))
                        .font(.caption.monospacedDigit()).foregroundStyle(player.failed ? KitTheme.danger : KitTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Button { KitHaptics.tap(); player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 44, height: 44) }
                .accessibilityLabel(player.isPlaying ? "إيقاف مؤقت" : "تشغيل")
            Button { KitHaptics.tap(); player.stop() } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).frame(width: 36, height: 44) }
                .accessibilityLabel("إغلاق المشغّل")
        }
        .foregroundStyle(DrConfig.ember)
        .padding(.horizontal, KitTheme.Space.l).padding(.vertical, 4)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// The episode's text and chapters, read once per recording and kept for the launch. Read only: nothing is spoken.
@MainActor
final class DrTranscriptStore: ObservableObject {
    static let shared = DrTranscriptStore()
    @Published private(set) var transcript: DrTranscript?
    @Published private(set) var loading = false
    private var key: String?
    private var cache: [String: DrTranscript] = [:]

    func load(_ episode: DrEpisode?, kuwaiti: Bool) async {
        guard let episode else { key = nil; transcript = nil; return }
        let src = episode.source(kuwaiti: kuwaiti)
        guard key != src else { return }
        key = src
        if let hit = cache[src] { transcript = hit; return }
        transcript = nil
        loading = true
        defer { if key == src { loading = false } }
        var candidates: [String] = []
        if let a = DrTranscript.address(forAudio: src) { candidates.append(a) }
        if !kuwaiti || episode.kw.isEmpty { candidates.append(DrTranscript.fallbackAddress(slug: episode.s)) }
        for raw in candidates {
            guard let url = DrFormat.absoluteURL(raw, base: DrConfig.baseURL) else { continue }
            var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000,
                  let t = DrTranscript.decode(data) else { continue }
            cache[src] = t
            if key == src { transcript = t }
            return
        }
    }
}

/// The chapters as one segmented bar: each segment as long as its chapter, filled up to where the recording is.
private struct ChapterBar: View {
    let chapters: [DrTranscript.Chapter]
    let duration: Double
    let position: Double
    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 3
            let total = max(duration, 1)
            let usable = geo.size.width - gap * CGFloat(max(0, chapters.count - 1))
            HStack(spacing: gap) {
                ForEach(Array(chapters.enumerated()), id: \.offset) { i, c in
                    let end = i + 1 < chapters.count ? chapters[i + 1].start : total
                    let length = max(0, end - c.start)
                    let filled = min(1, max(0, (position - c.start) / max(length, 0.1)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(KitTheme.separator)
                        Capsule().fill(DrConfig.ember).frame(width: max(0, usable * CGFloat(length / total) * CGFloat(filled)))
                    }
                    .frame(width: max(2, usable * CGFloat(length / total)))
                }
            }
        }
        .frame(height: 5)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

struct NowPlayingSheet: View {
    @ObservedObject private var player = DrPlayer.shared
    @ObservedObject private var texts = DrTranscriptStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrubbing = false
    @State private var scrub: Double = 0
    /// The reader scrolled the text by hand: following the voice pauses for six seconds (the page's own manners).
    @State private var followPausedUntil = Date.distantPast

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 22) {
                        DrWaveform(heights: [6, 12, 20, 14, 26, 18, 10, 22, 28, 16, 8, 20, 12, 24, 14, 6, 12, 20], animating: player.isPlaying)
                            .frame(width: 180, height: 56).padding(.top, 8)
                            .accessibilityHidden(true)
                        VStack(spacing: 8) {
                            Text(player.current.map { $0.q.isEmpty ? $0.t : $0.q } ?? "").font(.title3.weight(.bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            if let e = player.current, !e.q.isEmpty { Text(e.t).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
                            Text(player.kuwaiti ? "مجلس الفكرة · كويتي" : "مجلس الفكرة · العربية الفصحى").font(.footnote).foregroundStyle(DrConfig.ember)
                        }
                        VStack(spacing: 6) {
                            Slider(value: Binding(get: { scrubbing ? scrub : player.position }, set: { scrub = $0 }),
                                   in: 0...max(player.duration, 1), onEditingChanged: { editing in
                                scrubbing = editing
                                if !editing { player.seek(to: scrub) }
                            }).tint(DrConfig.ember).environment(\.layoutDirection, .leftToRight)
                            if let t = texts.transcript, t.chapters.count > 1 {
                                ChapterBar(chapters: t.chapters, duration: player.duration, position: scrubbing ? scrub : player.position)
                            }
                            HStack {
                                Text(DrFormat.clock(scrubbing ? scrub : player.position))
                                Spacer()
                                Text(DrFormat.clock(player.duration))
                            }.font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary).environment(\.layoutDirection, .leftToRight)
                        }
                        HStack(spacing: 34) {
                            Button { KitHaptics.tap(); player.skip(-15) } label: { Image(systemName: "gobackward.15").font(.title) }.accessibilityLabel("رجوع 15 ثانية")
                            Button { KitHaptics.tap(); player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 64)) }
                                .accessibilityLabel(player.isPlaying ? "إيقاف مؤقت" : "تشغيل")
                            Button { KitHaptics.tap(); player.skip(15) } label: { Image(systemName: "goforward.15").font(.title) }.accessibilityLabel("تقدم 15 ثانية")
                        }
                        .foregroundStyle(DrConfig.ember)
                        if player.failed { Label("تعذّر تشغيل الحلقة. تحقق من الاتصال وأعد المحاولة.", systemImage: "wifi.exclamationmark").font(.footnote).foregroundStyle(KitTheme.danger) }
                        if let t = texts.transcript { script(t) }
                        else if texts.loading { ProgressView().padding(.top, 8).accessibilityLabel("يُقرأ نص الحلقة") }
                    }
                    .padding(KitTheme.Space.xl).frame(maxWidth: 560).frame(maxWidth: .infinity)
                }
                .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in followPausedUntil = Date().addingTimeInterval(6) })
                .onChange(of: texts.transcript?.activeLine(at: player.position)) { line in
                    guard let line, Date() > followPausedUntil else { return }
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo("line-\(line)", anchor: .center) }
                }
            }
            .background(KitTheme.background.ignoresSafeArea())
            .navigationTitle("يُشغَّل الآن").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("تم") { dismiss() } } }
        }
        .presentationDetents([.large])
        .task(id: player.current.map { $0.source(kuwaiti: player.kuwaiti) }) { await texts.load(player.current, kuwaiti: player.kuwaiti) }
    }

    /// «محاور الحلقة» (tap to jump) and «نص الحلقة», the line being heard lit; a line with a time jumps there when tapped.
    @ViewBuilder
    private func script(_ t: DrTranscript) -> some View {
        let at = scrubbing ? scrub : player.position
        let activeLine = t.activeLine(at: at)
        let activeChapter = t.activeChapter(at: at)
        VStack(alignment: .leading, spacing: 12) {
            if t.chapters.count > 1 {
                Text("محاور الحلقة").font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(t.chapters.enumerated()), id: \.offset) { i, c in
                            Button { KitHaptics.select(); player.seek(to: c.start) } label: {
                                HStack(spacing: 6) {
                                    Text(String(format: "%02d", c.index)).font(.caption2.monospacedDigit()).opacity(0.7)
                                    Text(c.title).font(.caption).lineLimit(1)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .foregroundStyle(i == activeChapter ? DrConfig.ember : KitTheme.textSecondary)
                                .background(i == activeChapter ? DrConfig.ember.opacity(0.10) : KitTheme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(i == activeChapter ? DrConfig.ember : KitTheme.separator, lineWidth: 0.8))
                            }
                            .buttonStyle(KitPress())
                            .accessibilityAddTraits(i == activeChapter ? .isSelected : [])
                            .accessibilityHint("ينتقل إلى هذا المحور")
                        }
                    }
                }
            }
            Text("نص الحلقة").font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textSecondary).padding(.top, 4)
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(Array(t.lines.enumerated()), id: \.offset) { i, line in
                    Button { if let s = line.start { KitHaptics.select(); player.seek(to: s) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            if !line.speaker.isEmpty {
                                Text(line.speaker).font(.caption2.weight(.semibold)).foregroundStyle(i == activeLine ? DrConfig.ember : KitTheme.textSecondary)
                            }
                            Text(line.text).font(.callout).foregroundStyle(i == activeLine ? KitTheme.textPrimary : KitTheme.textSecondary)
                                .multilineTextAlignment(.leading).lineSpacing(3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(i == activeLine ? DrConfig.ember.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(line.start == nil)
                    .id("line-\(i)")
                    .accessibilityAddTraits(i == activeLine ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
