import SwiftUI
import AVFoundation
import MediaPlayer
#if canImport(ActivityKit)
import ActivityKit
#endif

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
        current = episode; self.kuwaiti = kuwaiti
        position = resumeAt ?? 0; duration = Double(episode.dur)
        // The page's own audio dock must not talk over this.
        ShellModel.shared.bridge.webView?.evaluateJavaScript("document.querySelectorAll('audio,video').forEach(function(m){try{m.pause()}catch(e){}})", completionHandler: nil)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        player = p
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
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = false; self.position = 0
                if let s = self.source { DrNative.shared.saveAudioPosition(s, seconds: 0) }
                self.pushNowPlaying()
                DrLive.shared.end()
            }
        }
        if let r = resumeAt, r > 0 { p.seek(to: CMTime(seconds: r, preferredTimescale: 600)) }
        p.play(); isPlaying = true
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
        if isPlaying { p.pause(); isPlaying = false; saveNow() }
        else {
            // After the end (or a failed load) a tap starts the recording again from the beginning.
            if failed, let e = current { play(e, kuwaiti: kuwaiti, resumeAt: nil); return }
            if duration > 0, position >= duration - 0.5 { p.seek(to: .zero); position = 0 }
            p.play(); isPlaying = true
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
    }

    private func stopObserving() {
        if let t = timeObserver { player?.removeTimeObserver(t); timeObserver = nil }
        if let e = endObserver { NotificationCenter.default.removeObserver(e); endObserver = nil }
        statusObserver = nil
    }

    /// The Lock Screen / Dynamic Island card follows the player at the moments the person (or the system) changes it: a start,
    /// a pause, a seek, an interruption. Its own clock and bar run by themselves in between, so nothing is sent every half second.
    private func syncLive() {
        guard let e = current, !failed, duration > 0 else { DrLive.shared.end(); return }
        DrLive.shared.sync(DrListenState(title: DrListenState.shortTitle(e.q.isEmpty ? e.t : e.q), kuwaiti: kuwaiti,
                                         duration: duration, position: position, playing: isPlaying, english: KitConfig.english),
                           episode: e.s)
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
                    ForEach(DrFilter.categories(snap.listen), id: \.self) { c in chip(c, selected: category == c) { category = (category == c) ? nil : c } }
                }.padding(.horizontal, KitTheme.Space.l).padding(.vertical, 6)
            }
        List {
            if let e = cued, player.current?.s != e.s {
                CuedEpisodeCard(episode: e, onPlay: { KitHaptics.tap(); cued = nil; play(e, at: nil) }, onDismiss: { cued = nil })
                    .listRowBackground(DrConfig.ember.opacity(0.10))
            }
            if let r = resume, player.current == nil {
                Button { KitHaptics.tap(); play(r.episode, at: r.at) } label: {
                    Label("تابع من حيث توقفت: \(r.episode.q.isEmpty ? r.episode.t : r.episode.q)", systemImage: "arrow.uturn.forward.circle.fill")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(DrConfig.ember).lineLimit(2).multilineTextAlignment(.leading)
                }
                .listRowBackground(DrConfig.ember.opacity(0.10))
            }
            if snap.listen.isEmpty {
                KitEmptyView(symbol: "headphones", title: "المجلس لم يُفتح بعد", message: "يظهر هنا حين تكتمل الحلقات.", actionTitle: "افتح الصفحة في الويب") { openWeb("/listen") }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else if shown.isEmpty {
                KitEmptyView(symbol: "magnifyingglass", title: "لا نتائج مطابقة.", message: "جرّب كلمة أخرى أو أزل التصفية.", actionTitle: "مسح البحث والتصفية") { query = ""; category = nil }
                    .listRowSeparator(.hidden).listRowBackground(Color.clear)
            } else {
                Section { ForEach(shown) { e in
                    Button { KitHaptics.tap(); play(e, at: nil) } label: { EpisodeRow(episode: e, playing: player.current?.s == e.s && player.isPlaying, active: player.current?.s == e.s) }
                        .buttonStyle(.plain)
                } } header: { Text("\(shown.count) حلقة").font(.footnote) }
            }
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
                    if !episode.c.isEmpty { Text(episode.c).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.accent) }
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

struct NowPlayingSheet: View {
    @ObservedObject private var player = DrPlayer.shared
    @Environment(\.dismiss) private var dismiss
    @State private var scrubbing = false
    @State private var scrub: Double = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer(minLength: 0)
                Image(systemName: "headphones").font(.system(size: 64)).foregroundStyle(DrConfig.ember)
                VStack(spacing: 8) {
                    Text(player.current.map { $0.q.isEmpty ? $0.t : $0.q } ?? "").font(.title3.weight(.bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    if let e = player.current, !e.q.isEmpty { Text(e.t).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
                    Text(player.kuwaiti ? "مجلس الفكرة · كويتي" : "مجلس الفكرة · العربية الفصحى").font(.footnote).foregroundStyle(DrConfig.ember)
                }
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { scrubbing ? scrub : player.position }, set: { scrub = $0 }),
                           in: 0...max(player.duration, 1), onEditingChanged: { editing in
                        scrubbing = editing
                        if !editing { player.seek(to: scrub) }
                    }).tint(DrConfig.ember).environment(\.layoutDirection, .leftToRight)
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
                Spacer(minLength: 0)
            }
            .padding(KitTheme.Space.xl).frame(maxWidth: 520).frame(maxWidth: .infinity)
            .background(KitTheme.background.ignoresSafeArea())
            .navigationTitle("يُشغَّل الآن").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("تم") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Live Activity (Lock Screen and Dynamic Island)

/// Starts, updates and ends the one Live Activity of the listening player, locally (no push, no server, no App Group).
/// It exists only while a recording is loaded and has not ended; it carries the episode's public title and the progress, never speech.
@MainActor
final class DrLive {
    static let shared = DrLive()

    /// The person's own switch is the system's (Settings > this app > Live Activities); `areActivitiesEnabled` reads it.
    #if canImport(ActivityKit)
    func sync(_ state: DrListenState, episode: String) {
        guard #available(iOS 16.2, *) else { return }
        guard state.isLive(), ActivityAuthorizationInfo().areActivitiesEnabled else { end(); return }
        let content = ActivityContent(state: state, staleDate: state.staleDate)
        let all = Activity<DrLiveAttributes>.activities
        // A different recording replaces the old card instead of stacking a second one.
        let same = all.first { $0.attributes.episode == episode && $0.activityState == .active }
        // A pause or a seek never starts a card by itself (after the end, or once the person dismissed it): only playing does.
        guard same != nil || state.playing else { return }
        for other in all where other.id != same?.id { Task { await other.end(nil, dismissalPolicy: .immediate) } }
        if let same { Task { await same.update(content) } }
        else { _ = try? Activity.request(attributes: DrLiveAttributes(episode: episode), content: content, pushType: nil) }
    }

    func end() {
        guard #available(iOS 16.2, *) else { return }
        for a in Activity<DrLiveAttributes>.activities { Task { await a.end(nil, dismissalPolicy: .immediate) } }
    }
    #else
    func sync(_ state: DrListenState, episode: String) {}
    func end() {}
    #endif
}
