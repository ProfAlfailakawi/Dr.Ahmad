import SwiftUI
import StoreKit
import PassKit

/*
 App Clip «البطاقة الرقمية»: يفتح بلا تثبيت من رابط dr-alfailakawi.com/card،
 أو من كود App Clip، أو من شريحة NFC. يعرض بطاقة د. أحمد بهوية الموقع نفسها:
 الصورة، الاسم، الصفة، زر حفظ جهة الاتصال، بطاقة Wallet، والروابط الرسمية.
 */

enum Brand {
    static let site = URL(string: "https://dr-alfailakawi.com")!
    static let vcard = URL(string: "https://dr-alfailakawi.com/card.vcf")!
    static let pass = URL(string: "https://dr-alfailakawi.com/card.pkpass")!
    /* الروابط والنصوص تُقرأ من الموقع؛ أي تعديل يُنشر عبر GitHub بلا مراجعة Apple. */
    static let config = URL(string: "https://dr-alfailakawi.com/card-links.json")!

    // هوية Wallet: كحلي + ذهبي + عاجي.
    static let navyTop = Color(UIColor(hex: 0x232A3A))
    static let navy = Color(UIColor(hex: 0x14161D))
    static let navyDeep = Color(UIColor(hex: 0x0C0D11))
    static let gold = Color(UIColor(hex: 0xD6B87C))
    static let goldHi = Color(UIColor(hex: 0xF3E2B6))
    static let goldLo = Color(UIColor(hex: 0xA8803F))
    static let ivory = Color(UIColor(hex: 0xF1EDE4))
    static let mist = Color(UIColor(hex: 0xA9BFD6))
    static let goldGradient = LinearGradient(colors: [goldHi, gold, goldLo], startPoint: .top, endPoint: .bottom)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

struct CardLink: Codable, Hashable {
    let title: String
    let symbol: String?
    let url: URL
}

struct CardConfig: Codable {
    var name: String
    var role: String
    var kicker: String?
    var links: [CardLink]
    var booking: CardLink
    var cv: CardLink

    static let cacheKey = "card-config-v1"

    /* نسخة احتياطية مضمّنة حين لا يتوفر اتصال ولا نسخة محفوظة. */
    static let fallback = CardConfig(
        name: "د. أحمد حسين الفيلكاوي",
        role: "أستاذ تكنولوجيا التعليم والذكاء الاصطناعي",
        kicker: "أستاذ",
        links: [
            CardLink(title: "الموقع الرسمي", symbol: "globe", url: Brand.site),
            CardLink(title: "LinkedIn", symbol: "person.crop.square", url: URL(string: "https://www.linkedin.com/in/dr-ahmad-alfailakawi")!),
            CardLink(title: "X", symbol: "xmark", url: URL(string: "https://x.com/drahmadkw")!),
            CardLink(title: "Instagram", symbol: "camera", url: URL(string: "https://www.instagram.com/drahmadkw/")!),
            CardLink(title: "YouTube", symbol: "play.rectangle", url: URL(string: "https://youtube.com/@drahmadalfailakawi")!),
            CardLink(title: "Google Scholar", symbol: "graduationcap", url: URL(string: "https://scholar.google.com/citations?user=WVAtInIAAAAJ&hl=en")!),
        ],
        booking: CardLink(title: "احجز لقاءً", symbol: nil, url: URL(string: "https://dr-alfailakawi.com/contact#booking-form")!),
        cv: CardLink(title: "السيرة الذاتية", symbol: nil, url: URL(string: "https://dr-alfailakawi.com/cv")!)
    )

    static func cached() -> CardConfig {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let config = try? JSONDecoder().decode(CardConfig.self, from: data) else { return fallback }
        return config
    }

    static func fetch() async -> CardConfig? {
        var request = URLRequest(url: Brand.config, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let config = try? JSONDecoder().decode(CardConfig.self, from: data),
              !config.links.isEmpty else { return nil }
        UserDefaults.standard.set(data, forKey: cacheKey)
        return config
    }
}

@main
struct CardClipApp: App {
    var body: some Scene {
        WindowGroup {
            CardView()
                .environment(\.layoutDirection, .rightToLeft)
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { _ in }
        }
    }
}

struct CardView: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var config = CardConfig.cached()
    @State private var appeared = false
    @State private var spin = false
    @State private var shine = false
    @State private var saved = false
    @State private var passData: Data?
    @State private var showOverlay = false

    var body: some View {
        ZStack {
            background
            ScrollView {
                VStack(spacing: 0) {
                    portrait
                        .padding(.top, 28)

                    if let kicker = config.kicker, !kicker.isEmpty {
                        Text(kicker)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Brand.gold)
                            .padding(.top, 26)
                            .reveal(appeared, delay: 0.3)
                    }

                    Text(config.name)
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(nameGradient)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.top, 6)
                        .reveal(appeared, delay: 0.38)

                    Capsule()
                        .fill(LinearGradient(colors: [.clear, Brand.gold, .clear], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 84, height: 2)
                        .padding(.top, 14)
                        .reveal(appeared, delay: 0.45)

                    Text(config.role)
                        .font(.system(size: 15))
                        .foregroundStyle(Brand.mist)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                        .reveal(appeared, delay: 0.5)

                    Button(action: saveContact) {
                        Label(saved ? "حُفظت جهة الاتصال" : "احفظ جهة الاتصال",
                              systemImage: saved ? "checkmark" : "person.crop.circle.badge.plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color(UIColor(hex: 0x17130B)))
                            .padding(.horizontal, 32)
                            .frame(height: 54)
                            .background(Capsule().fill(Brand.goldGradient))
                            .overlay(sheen.clipShape(Capsule()))
                            .shadow(color: Brand.gold.opacity(0.45), radius: 18, y: 10)
                    }
                    .buttonStyle(Pressable())
                    .padding(.top, 32)
                    .reveal(appeared, delay: 0.6)

                    Text("تُضاف إلى جهات اتصالك مع الصورة والروابط.")
                        .font(.system(size: 12))
                        .foregroundStyle(Brand.mist.opacity(0.7))
                        .padding(.top, 10)
                        .reveal(appeared, delay: 0.65)

                    if let passData {
                        WalletButton(data: passData)
                            .frame(height: 48)
                            .padding(.top, 18)
                            .padding(.horizontal, 40)
                            .transition(.opacity)
                    }

                    VStack(spacing: 10) {
                        ForEach(Array(config.links.enumerated()), id: \.element) { index, item in
                            LinkRow(item: item) { openURL(item.url) }
                                .reveal(appeared, delay: 0.75 + Double(index) * 0.06)
                        }
                    }
                    .padding(.top, 34)

                    HStack(spacing: 12) {
                        Chip(title: config.booking.title, filled: true) { openURL(config.booking.url) }
                        Chip(title: config.cv.title, filled: false) { openURL(config.cv.url) }
                    }
                    .padding(.top, 26)
                    .reveal(appeared, delay: 1.15)

                    Text("DR-ALFAILAKAWI.COM")
                        .font(.system(size: 11, weight: .medium))
                        .tracking(2.4)
                        .foregroundStyle(Brand.gold.opacity(0.55))
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(.vertical, 36)
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 22)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .appStoreOverlay(isPresented: $showOverlay) {
            SKOverlay.AppClipConfiguration(position: .bottom)
        }
        .task {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            withAnimation(.easeOut(duration: 0.6)) { appeared = true }
            if !reduceMotion {
                withAnimation(.linear(duration: 60).repeatForever(autoreverses: false)) { spin = true }
                withAnimation(.easeInOut(duration: 2.2).delay(1.4).repeatForever(autoreverses: false)) { shine = true }
            }
            async let fresh = CardConfig.fetch()
            await loadPass()
            if let fresh = await fresh { withAnimation(.easeOut(duration: 0.3)) { config = fresh } }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            showOverlay = true
        }
    }

    private var nameGradient: LinearGradient {
        LinearGradient(colors: [Color(UIColor(hex: 0xFBF7EE)), Color(UIColor(hex: 0xD9D2C3))], startPoint: .top, endPoint: .bottom)
    }

    private var background: some View {
        ZStack {
            RadialGradient(colors: [Brand.navyTop, Brand.navy, Brand.navyDeep], center: .top, startRadius: 0, endRadius: 720)
            RadialGradient(colors: [Brand.gold.opacity(0.18), .clear], center: UnitPoint(x: 0.5, y: 0.14), startRadius: 0, endRadius: 220)
        }
        .ignoresSafeArea()
    }

    private var sheen: some View {
        GeometryReader { geo in
            LinearGradient(colors: [.clear, .white.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: geo.size.width * 0.45)
                .offset(x: shine ? geo.size.width * 1.2 : -geo.size.width * 0.6)
        }
        .allowsHitTesting(false)
    }

    private var portrait: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle()
                    .stroke(Brand.gold.opacity(0.32), style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                                                       dash: [[38, 9, 12, 9, 70, 9], [16, 8, 44, 8], [56, 9, 14, 9]][i]))
                    .frame(width: CGFloat(196 + i * 36), height: CGFloat(196 + i * 36))
                    .rotationEffect(.degrees(spin ? (i == 1 ? -360 : 360) : 0))
            }
            Circle()
                .fill(AngularGradient(colors: [Brand.goldHi, Brand.goldLo, Brand.goldHi, Brand.goldLo, Brand.goldHi], center: .center))
                .frame(width: 150, height: 150)
                .shadow(color: Brand.gold.opacity(0.45), radius: 24, y: 12)
            Image("Portrait")
                .resizable()
                .scaledToFill()
                .frame(width: 140, height: 140)
                .clipShape(Circle())
                .overlay(Circle().stroke(Brand.navyDeep, lineWidth: 4))
        }
        .frame(height: 280)
        .scaleEffect(appeared ? 1 : 0.86)
        .opacity(appeared ? 1 : 0)
        .animation(.spring(response: 0.7, dampingFraction: 0.78), value: appeared)
        .accessibilityHidden(true)
    }

    private func saveContact() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        openURL(Brand.vcard)
        withAnimation { saved = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { withAnimation { saved = false } }
    }

    private func loadPass() async {
        guard PKAddPassesViewController.canAddPasses() else { return }
        guard let (data, response) = try? await URLSession.shared.data(from: Brand.pass),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              (try? PKPass(data: data)) != nil else { return }
        withAnimation(.easeOut(duration: 0.4)) { passData = data }
    }
}

struct LinkRow: View {
    let item: CardLink
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: item.symbol ?? "link")
                    .font(.system(size: 14))
                    .foregroundStyle(Brand.gold)
                    .frame(width: 34, height: 34)
                    .overlay(Circle().stroke(Brand.gold.opacity(0.3), lineWidth: 1))
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Brand.ivory)
                Spacer()
                Image(systemName: "arrow.left")
                    .font(.system(size: 13))
                    .foregroundStyle(Brand.gold.opacity(0.7))
            }
            .padding(.horizontal, 18)
            .frame(height: 60)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }
}

struct Chip: View {
    let title: String
    let filled: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(filled ? Brand.goldHi : Brand.mist)
                .padding(.horizontal, 20)
                .frame(height: 40)
                .overlay(Capsule().stroke(filled ? Brand.gold : Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(Pressable())
    }
}

struct Pressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct WalletButton: UIViewRepresentable {
    let data: Data
    func makeCoordinator() -> Coordinator { Coordinator(data: data) }
    func makeUIView(context: Context) -> PKAddPassButton {
        let button = PKAddPassButton(addPassButtonStyle: .black)
        button.addTarget(context.coordinator, action: #selector(Coordinator.add), for: .touchUpInside)
        return button
    }
    func updateUIView(_ uiView: PKAddPassButton, context: Context) {}

    final class Coordinator: NSObject {
        let data: Data
        init(data: Data) { self.data = data }
        @objc func add() {
            guard let pass = try? PKPass(data: data),
                  let controller = PKAddPassesViewController(pass: pass),
                  let root = UIApplication.shared.connectedScenes
                    .compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first
            else { return }
            root.present(controller, animated: true)
        }
    }
}

extension View {
    func reveal(_ shown: Bool, delay: Double) -> some View {
        self.opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .animation(.easeOut(duration: 0.6).delay(delay), value: shown)
    }
}
