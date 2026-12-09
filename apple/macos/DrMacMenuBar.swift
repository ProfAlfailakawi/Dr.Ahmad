import AppKit
import SwiftUI

// MARK: - «تابع القراءة» in the menu bar
//
// What this Mac is in the middle of reading (the same shelf as the library's home: articles by paragraph, books and
// papers by page), with the progress of each, plus «بحث في المكتبة». It reads only the model's own reading list;
// nothing is fetched here, nothing plays, nothing is sent.

struct DrMacMenuBarStatus: View {
    @ObservedObject var model: DrMacModel
    @Environment(\.openWindow) private var openWindow

    private var shelf: [DrReadingEntry] { Array(DrReading.shelf(model.reading).prefix(3)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("تابع القراءة").font(.caption.weight(.semibold)).foregroundStyle(DrInk.ember)
            if shelf.isEmpty {
                Text("ابدأ مقالاً أو كتاباً، وسيظهر هنا موضعك فيه.")
                    .font(.callout).foregroundStyle(DrInk.soft)
            } else {
                ForEach(shelf) { entry in
                    Button { show { model.resume(entry) } } label: { row(entry) }
                        .buttonStyle(.plain)
                }
            }
            Divider()
            HStack(spacing: 8) {
                Button { show(nil) } label: { Label("افتح المكتبة", systemImage: "building.columns") }
                Spacer()
                Button { show { model.focusSearch() } } label: { Label("بحث", systemImage: "magnifyingglass") }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 330)
        .tint(DrInk.accent)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar-u-nu-latn"))
    }

    private func row(_ entry: DrReadingEntry) -> some View {
        let place = entry.kind == .article ? "قرأتَ \(DrReading.percent(entry.progress))"
                                           : "الصفحة \(entry.position + 1) من \(entry.total)"
        return VStack(alignment: .leading, spacing: 4) {
            Text(entry.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(DrInk.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
            ProgressView(value: entry.progress).controlSize(.small)
            Text(verbatim: place).font(.system(size: 11).monospacedDigit()).foregroundStyle(DrInk.soft)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("يفتح موضعك")
    }

    private func show(_ then: (() -> Void)?) {
        openWindow(id: "library")
        NSApplication.shared.activate(ignoringOtherApps: true)
        then?()
    }
}
