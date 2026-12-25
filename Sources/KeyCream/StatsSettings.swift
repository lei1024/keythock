import SwiftUI

/** Typing statistics + physical-layout keyboard heatmap. Purely local, never logs text. */
struct StatsSettings: View {
    let app: AppController
    private var stats: TypingStatsManager { app.stats }

    private let columns: CGFloat = 4

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L("stats_header"))
                    .font(.title3.weight(.semibold))
                Text(L("stats_privacy_note"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                // Top summary cards
                HStack(spacing: 10) {
                    StatCard(title: L("stats_today_keys"), value: formatInt(stats.todayPresses), symbol: "keyboard")
                    StatCard(title: L("stats_today_kpm"), value: "\(stats.estimatedKPM)", symbol: "speedometer", sub: String(format: L("stats_today_peak_kpm"), stats.todayPeakKPM))
                    StatCard(title: L("stats_total_keys"), value: compactInt(stats.snapshot.totalPresses), symbol: "sum")
                }

                HStack(spacing: 10) {
                    StatCard(title: L("stats_peak_kpm"), value: "\(stats.snapshot.peakKPM)", symbol: "flame")
                    StatCard(title: L("stats_best_day"), value: formatInt(stats.snapshot.bestDayTotal), symbol: "calendar")
                    StatCard(title: L("stats_longest_session"), value: formatDuration(stats.snapshot.longestSessionSeconds), symbol: "clock")
                }

                // Heatmap
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L("stats_heatmap_title")).font(.headline)
                        Spacer()
                        Text(L("stats_heatmap_hint")).font(.caption).foregroundStyle(.secondary)
                    }
                    KeyboardHeatmap(stats: stats)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))

                // Top 5 keys
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("stats_top_keys")).font(.headline)
                    let top = topKeys
                    if top.isEmpty {
                        Text(L("stats_empty")).font(.callout).foregroundStyle(.secondary)
                    } else {
                        let maxCount = Double(top.first?.count ?? 1)
                        ForEach(top, id: \.keyCode) { item in
                            HStack(spacing: 10) {
                                Text(item.label)
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 52, alignment: .center)
                                    .padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.18)))
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color.accentColor.opacity(0.7))
                                        .frame(width: max(2, geo.size.width * CGFloat(Double(item.count) / maxCount)))
                                }
                                .frame(height: 12)
                                Text(formatInt(item.count))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .trailing)
                            }
                        }
                    }
                }

                HStack {
                    Spacer()
                    Button(L("stats_reset"), role: .destructive) {
                        stats.resetAll()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: pageWidth, height: 680)
        .onAppear { stats.saveNow() }
    }

    private var topKeys: [(keyCode: Int64, label: String, count: Int)] {
        stats.snapshot.keyCounts
            .compactMap { (k, v) -> (Int64, String, Int)? in
                guard let code = Int64(k) else { return nil }
                return (code, TypingStatsManager.keyLabel(for: code), v)
            }
            .sorted { $0.2 > $1.2 }
            .prefix(6)
            .map { (keyCode: $0.0, label: $0.1, count: $0.2) }
    }

    private func formatInt(_ v: Int) -> String {
        v.formatted(.number.locale(Localization.locale))
    }

    private func compactInt(_ v: Int) -> String {
        if v >= 1_000_000 { return String(format: "%.2fM", Double(v) / 1_000_000) }
        if v >= 10_000 { return String(format: "%.1fK", Double(v) / 1_000) }
        return formatInt(v)
    }

    private func formatDuration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds)s" }
        let m = seconds / 60
        if m < 60 { return "\(m)m" }
        return String(format: "%dh %dm", m / 60, m % 60)
    }
}

private struct StatCard: View {
    let title: String
    let value: String
    let symbol: String
    var sub: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
            if let sub {
                Text(sub).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
    }
}

/** ANSI-like MacBook keyboard layout by macOS virtual keyCode and relative width units. */
private struct KeyboardHeatmap: View {
    let stats: TypingStatsManager

    struct KeyDef {
        let code: Int64
        let label: String
        let width: CGFloat // unit key width (1.0 = standard letter key)
    }

    private static let rows: [[KeyDef]] = [
        [K(53,"esc",1.4), K(122,"F1",1), K(120,"F2",1), K(99,"F3",1), K(118,"F4",1), K(96,"F5",1), K(97,"F6",1), K(98,"F7",1), K(100,"F8",1), K(101,"F9",1), K(109,"F10",1), K(103,"F11",1), K(111,"F12",1)],
        [K(50,"`",1), K(18,"1",1), K(19,"2",1), K(20,"3",1), K(21,"4",1), K(23,"5",1), K(22,"6",1), K(26,"7",1), K(28,"8",1), K(25,"9",1), K(29,"0",1), K(27,"-",1), K(24,"=",1), K(51,"⌫",1.7)],
        [K(48,"tab",1.6), K(12,"Q",1), K(13,"W",1), K(14,"E",1), K(15,"R",1), K(17,"T",1), K(16,"Y",1), K(32,"U",1), K(34,"I",1), K(31,"O",1), K(35,"P",1), K(33,"[",1), K(30,"]",1), K(42,"\\",1)],
        [K(57,"caps",1.9), K(0,"A",1), K(1,"S",1), K(2,"D",1), K(3,"F",1), K(5,"G",1), K(4,"H",1), K(38,"J",1), K(40,"K",1), K(37,"L",1), K(41,";",1), K(39,"'",1), K(36,"↵",2.1)],
        [K(56,"⇧",2.4), K(6,"Z",1), K(7,"X",1), K(8,"C",1), K(9,"V",1), K(11,"B",1), K(45,"N",1), K(46,"M",1), K(43,",",1), K(47,".",1), K(44,"/",1), K(60,"⇧",2.6)],
        [K(59,"ctrl",1.3), K(58,"opt",1.2), K(55,"⌘",1.6), K(49,"",6.4), K(54,"⌘",1.6), K(61,"opt",1.2), K(123,"←",1), K(126,"↑",1), K(124,"→",1)],
    ]

    private static func K(_ code: Int64, _ label: String, _ width: CGFloat) -> KeyDef {
        KeyDef(code: code, label: label, width: width)
    }

    var body: some View {
        GeometryReader { geo in
            let maxUnits: CGFloat = 15.4
            let unitW = (geo.size.width - 6 * 3) / maxUnits
            VStack(spacing: 3) {
                ForEach(0..<Self.rows.count, id: \.self) { r in
                    HStack(spacing: 3) {
                        ForEach(Self.rows[r].indices, id: \.self) { i in
                            let k = Self.rows[r][i]
                            HeatKey(label: k.label, intensity: stats.intensity(forKeyCode: k.code), width: unitW * k.width, height: 24)
                        }
                    }
                }
            }
        }
        .frame(height: 6 * 27)
    }
}

private struct HeatKey: View {
    let label: String
    let intensity: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(fillColor)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: label.count > 1 ? 8 : 10, weight: .medium))
                    .foregroundStyle(intensity > 0.55 ? Color.white : Color.primary.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(width: width, height: height)
    }

    private var fillColor: Color {
        if intensity < 0.01 { return Color.primary.opacity(0.045) }
        // Deep indigo -> warm orange gradient (keythock brand color accent)
        let r = min(1, 0.35 + intensity * 0.65)
        let g = max(0.12, 0.25 + intensity * 0.35 - (intensity > 0.6 ? (intensity - 0.6) * 0.3 : 0))
        let b = max(0.05, 0.9 - intensity * 0.8)
        return Color(red: r, green: g * (intensity > 0.5 ? 0.9 : 1.1), blue: b)
    }
}
