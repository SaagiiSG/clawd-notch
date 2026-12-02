import AppKit
import SwiftUI

struct Anim {
    let frames: [[String]]
    let order: [Int]
    var width: Int { frames[0].first?.count ?? 0 }
    var height: Int { frames[0].count }
}

enum Layout {
    static let width: CGFloat = 440
    static let row: CGFloat = 54
    static let maxRows = 8  // shortcut: a 9th session is not listed; add scrolling if you ever run that many
    static let maxWing = 4  // Clawds per side of the notch
    static let rowCell: CGFloat = 1.9
}

let clawdOrange = Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)

/// One pixel per cell. SwiftUI scales them up without smoothing, so they stay crisp at any size.
let images: [String: [NSImage]] = anims.mapValues { $0.frames.map(bitmap) }

func bitmap(_ rows: [String]) -> NSImage {
    let w = rows.first?.count ?? 1, h = rows.count
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)!
    let px = rep.bitmapData!  // raw RGBA bytes: setColor(.clear) logs two warnings per pixel and froze the first render
    for (y, row) in rows.enumerated() {
        for (x, ch) in row.enumerated() {
            let hex = palette[ch] ?? 0, i = (y * w + x) * 4
            px[i] = UInt8(hex >> 16 & 0xFF); px[i + 1] = UInt8(hex >> 8 & 0xFF); px[i + 2] = UInt8(hex & 0xFF)
            px[i + 3] = palette[ch] == nil ? 0 : 255
        }
    }
    let img = NSImage(size: NSSize(width: w, height: h))
    img.addRepresentation(rep.retagging(with: .sRGB) ?? rep)
    return img
}

struct ClawdView: View {
    let anim: String
    let cell: CGFloat

    var body: some View {
        let name = anims[anim] == nil ? "icon" : anim
        let a = anims[name]!, frames = images[name]!
        TimelineView(.periodic(from: .distantPast, by: 0.15)) { t in
            let tick = Int(t.date.timeIntervalSinceReferenceDate / 0.15)
            Image(nsImage: frames[a.order[tick % a.order.count]])
                .interpolation(.none)
                .resizable()
                .frame(width: CGFloat(a.width) * cell, height: CGFloat(a.height) * cell)
        }
    }
}

struct NotchView: View {
    @ObservedObject var store: Store

    var body: some View {
        let size = store.size
        ZStack(alignment: .top) {
            UnevenRoundedRectangle(bottomLeadingRadius: store.expanded ? 22 : 12, bottomTrailingRadius: store.expanded ? 22 : 12)
                .fill(.black)
                .frame(width: size.width, height: size.height)
            if store.expanded {
                ListView(store: store).frame(width: size.width).transition(.opacity)
            } else {
                WingsView(store: store).frame(width: size.width, height: size.height).transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: size)
    }
}

/// Collapsed: the working sessions' Clawds on either side of the notch, or one chilling Clawd when none are working.
struct WingsView: View {
    @ObservedObject var store: Store

    var body: some View {
        let busy = Array(store.busy.prefix(Layout.maxWing * 2)), half = (busy.count + 1) / 2
        HStack(spacing: 0) {
            Group {
                if busy.isEmpty {
                    ClawdView(anim: "movie", cell: store.cell)
                        .frame(width: store.slot, height: store.notch.height - 4, alignment: .bottom)
                } else {
                    slots(Array(busy[..<half]))
                }
            }
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: store.notch.width)
            slots(Array(busy[half...])).frame(maxWidth: .infinity)
        }
    }

    private func slots(_ sessions: [Session]) -> some View {
        HStack(spacing: 0) {
            ForEach(sessions) { s in
                ClawdView(anim: s.shown(at: store.now), cell: store.cell)
                    .frame(width: store.slot, height: store.notch.height - 4, alignment: .bottom)
                    .contentShape(Rectangle())
                    .onTapGesture { store.focus(s) }
            }
        }
    }
}

/// Expanded: one row per session.
struct ListView: View {
    @ObservedObject var store: Store

    var body: some View {
        let rows = store.list
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: store.notch.height + 8)
            if rows.isEmpty {
                Text("No Claude Code sessions yet")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity).frame(height: Layout.row)
            }
            ForEach(rows.prefix(Layout.maxRows)) { s in RowView(s: s, now: store.now, ask: store.pending[s.id], store: store) }
        }
        .padding(.horizontal, 14)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { store.listHeight = $0 }  // a question makes its row taller
    }
}

struct RowView: View {
    let s: Session
    let now: Date
    let ask: Pending?
    let store: Store
    @State private var hot = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            info.frame(height: Layout.row)
            if let ask {
                actions(ask).padding(.leading, 27 * Layout.rowCell + 12).padding(.bottom, 10)
            }
        }
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 12).fill(s.needsYou ? clawdOrange.opacity(0.16) : .white.opacity(hot ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { hot = $0 }
        .onTapGesture { store.focus(s) }
    }

    /// Answer what the session is asking, right here. The same box stays open in the terminal; whichever answers first wins.
    private func actions(_ p: Pending) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let text = p.text {
                Text(text).font(p.tool == "Bash" ? .system(size: 11, design: .monospaced) : .system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.88)).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            switch p.tool {
            case "AskUserQuestion":
                if p.multiSelect || p.options.isEmpty {  // shortcut: pick-several questions are answered in the terminal
                    pill("Answer in terminal", main: false) { store.focus(s) }
                } else {
                    VStack(alignment: .leading, spacing: 5) {  // one per line, like the terminal: labels can be long
                        ForEach(Array(p.options.enumerated()), id: \.offset) { i, label in pill(label, main: i == 0) { store.answer(s.id, pick: label) } }
                    }
                }
            case "ExitPlanMode":
                HStack(spacing: 6) {
                    pill("Approve plan") { store.answer(s.id, choice: "approve") }
                    pill("Keep planning", main: false) { store.answer(s.id, choice: "keep") }
                }
            default:
                HStack(spacing: 6) {
                    pill("Allow") { store.answer(s.id, choice: "allow") }
                    pill("Deny", main: false) { store.answer(s.id, choice: "deny") }
                }
            }
        }
    }

    private func pill(_ title: String, main: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, 10).frame(height: 24)
                .foregroundStyle(.white.opacity(main ? 1 : 0.85))
                .background(Capsule().fill(main ? clawdOrange : .white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }

    private var info: some View {
        HStack(spacing: 12) {
            ClawdView(anim: s.shown(at: now), cell: Layout.rowCell)
                .frame(width: 27 * Layout.rowCell, height: 44, alignment: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(s.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 0)
                    if let p = s.ctxPct {
                        Text("\(Int(p.rounded()))%").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(tint(p))
                    }
                }
                Text(activity)
                    .font(.system(size: 11)).foregroundStyle(s.needsYou ? clawdOrange : .white.opacity(0.62))
                    .lineLimit(1).truncationMode(.tail)
                HStack(spacing: 8) {
                    Text(meta).font(.system(size: 10)).foregroundStyle(.white.opacity(0.38)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let p = s.ctxPct { bar(p) }
                }
            }
        }
    }

    private var activity: String {
        if let ask, ask.tool == "AskUserQuestion" {  // the question itself is shown in full below
            return ask.questions.count > 1 ? "Asking you · \(ask.answers.count + 1) of \(ask.questions.count)" : "Asking you"
        }
        guard !s.busy(at: now) else { return s.detail }
        let mins = Int(now.timeIntervalSince(s.since) / 60)
        return s.detail + " · " + (mins < 1 ? "just now" : mins < 60 ? "\(mins)m ago" : "\(mins / 60)h ago")
    }

    private var meta: String {
        let size = s.model?.contains("context") == true ? nil : s.ctxSize.map { $0 >= 1_000_000 ? "\($0 / 1_000_000)M" : "\($0 / 1000)k" }
        let folder = s.title == nil ? nil : s.folder  // untitled rows already show the folder as their name
        return [folder, s.model, size.map { $0 + " context" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func tint(_ p: Double) -> Color {
        p < 50 ? .white.opacity(0.7) : p < 80 ? Color(red: 0.96, green: 0.79, blue: 0.23) : Color(red: 0.9, green: 0.28, blue: 0.3)
    }

    private func bar(_ p: Double) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.12))
            Capsule().fill(tint(p)).frame(width: 64 * min(max(p, 0), 100) / 100)
        }
        .frame(width: 64, height: 3)
    }
}
