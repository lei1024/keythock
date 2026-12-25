import SwiftUI

/** Typing statistics + physical-layout keyboard heatmap. Purely local, never logs text. */
struct StatsSettings: View {
    let app: AppController
    private var stats: TypingStatsManager { app.stats }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Compact header + privacy pill
                HStack(alignment: .center) {
                    Text(L("stats_header"))
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Label(L("stats_privacy_badge"), systemImage: "lock.shield.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                Text(L("stats_privacy_note"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                // 4 non-overlapping metric cards
                HStack(spacing: 10) {
                    MetricCard(title: L("stats_today_keys"), value: formatInt(stats.todayPresses), symbol: "keyboard", accent: .orange)
                    MetricCard(title: L("stats_live_kpm"), value: "\(stats.estimatedKPM)", symbol: "gauge.with.dots.needle.33percent", sub: String(format: L("stats_today_peak_kpm"), max(stats.todayPeakKPM, stats.estimatedKPM)), accent: .orange)
                    MetricCard(title: L("stats_total_keys"), value: formatInt(stats.snapshot.totalPresses), symbol: "sum", accent: .orange)
                    MetricCard(title: L("stats_peak_kpm"), value: "\(stats.snapshot.peakKPM)", symbol: "flame.fill", sub: String(format: L("stats_best_day_short"), formatInt(stats.snapshot.bestDayTotal)), accent: .orange)
                }

                // 7-day trend strip (replaces repetitive duplicate cards)
                WeekTrendCard(stats: stats)

                // Keyboard heatmap with unified warm scale + legend
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L("stats_heatmap_title")).font(.headline)
                        Spacer()
                        HeatLegend()
                    }
                    KeyboardHeatmap(stats: stats)
                        .frame(maxWidth: .infinity)
                }
                .padding(12)
                .background(cardBackground)

                // Top keys with unified brand bars
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("stats_top_keys")).font(.headline)
                    let top = topKeys
                    if top.isEmpty {
                        Text(L("stats_empty")).font(.callout).foregroundStyle(.secondary)
                    } else {
                        let total = Double(max(1, top.map(\.count).reduce(0, +)))
                        let maxCount = Double(max(1, top.first?.count ?? 1))
                        ForEach(top, id: \.keyCode) { item in
                            HStack(spacing: 10) {
                                Text(item.label)
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 56)
                                    .padding(.vertical, 3)
                                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.orange.opacity(0.14)))
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.68, blue: 0.36), Color(red: 0.95, green: 0.36, blue: 0.14)], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(4, geo.size.width * CGFloat(Double(item.count) / maxCount)))
                                }
                                .frame(height: 10)
                                Text(formatInt(item.count))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                        }
                    }
                }

                HStack {
                    Spacer()
                    Button(L("stats_reset"), role: .destructive) {
                        stats.resetAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: pageWidth, height: 670)
        .onAppear { stats.saveNow() }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(0.035))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.05)))
    }

    private var topKeys: [(keyCode: Int64, label: String, count: Int)] {
        stats.snapshot.keyCounts
            .compactMap { (k, v) -> (Int64, String, Int)? in
                guard let code = Int64(k) else { return nil }
                return (code, TypingStatsManager.rankingLabel(for: code), v)
            }
            .sorted { $0.2 > $1.2 }
            .prefix(6)
            .map { (keyCode: $0.0, label: $0.1, count: $0.2) }
    }

    private func formatInt(_ v: Int) -> String {
        v.formatted(.number.locale(Localization.locale))
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let symbol: String
    var sub: String? = nil
    var accent: Color = .orange

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(accent)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(value)
                .font(.system(size: 23, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(sub ?? " ")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accent.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(accent.opacity(0.14)))
        )
    }
}

private struct WeekTrendCard: View {
    let stats: TypingStatsManager

    private var days: [(label: String, count: Int, isToday: Bool)] {
        let cal = Calendar.current
        let today = Date()
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let weekdayFmt = DateFormatter()
        weekdayFmt.locale = Localization.locale
        weekdayFmt.dateFormat = "E"

        return (0..<7).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let key = df.string(from: date)
            return (weekdayFmt.string(from: date), stats.snapshot.dailyTotals[key] ?? 0, offset == 0)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("stats_week_trend")).font(.headline)
                Spacer()
                Text(String(format: L("stats_longest_session_short"), formattedSession)).font(.caption).foregroundStyle(.secondary)
            }
            let maxVal = CGFloat(max(1, days.map(\.count).max() ?? 1))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                    VStack(spacing: 3) {
                        Text(d.count > 0 ? "\(d.count)" : "")
                            .font(.system(size: 8)).monospacedDigit().foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(d.isToday ? Color.orange : Color.orange.opacity(0.28))
                            .frame(height: max(3, 44 * CGFloat(d.count) / maxVal))
                        Text(d.label)
                            .font(.system(size: 9))
                            .foregroundStyle(d.isToday ? Color.orange : Color.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.035)))
    }

    private var formattedSession: String {
        let s = stats.snapshot.longestSessionSeconds
        if s < 60 { return "\(s) \(L("unit_seconds_short"))" }
        let m = s / 60
        if m < 60 { return "\(m) \(L("unit_minutes_short"))" }
        return "\(m / 60)\(L("unit_hours_short"))\(m % 60)\(L("unit_minutes_short"))"
    }
}

private struct HeatLegend: View {
    var body: some View {
        HStack(spacing: 4) {
            Text(L("heat_less")).font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(HeatColor.color(for: Double(i) / 4.0)).frame(width: 16, height: 10)
                }
            }
            Text(L("heat_more")).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

enum HeatColor {
    /** Warm sequential ramp from pale apricot to deep burnt orange — matches KeyThock's brand keycap. */
    static func color(for t: Double) -> Color {
        let t = min(max(t, 0), 1)
        if t <= 0.001 { return Color(red: 0.90, green: 0.88, blue: 0.86) }
        let stops: [(Double, (Double, Double, Double))] = [
            (0.0, (1.00, 0.91, 0.78)),
            (0.25, (1.00, 0.76, 0.50)),
            (0.5, (0.98, 0.55, 0.23)),
            (0.75, (0.88, 0.36, 0.12)),
            (1.0, (0.66, 0.20, 0.07)),
        ]
        for i in 0..<(stops.count - 1) {
            let a = stops[i], b = stops[i + 1]
            if t >= a.0 && t <= b.0 {
                let f = (t - a.0) / (b.0 - a.0)
                let r = a.1.0 + (b.1.0 - a.1.0) * f
                let g = a.1.1 + (b.1.1 - a.1.1) * f
                let bl = a.1.2 + (b.1.2 - a.1.2) * f
                return Color(red: r, green: g, blue: bl)
            }
        }
        return Color(red: 0.66, green: 0.20, blue: 0.07)
    }

    static func textColor(for t: Double) -> Color {
        t > 0.45 ? Color.white : Color(red: 0.28, green: 0.24, blue: 0.22)
    }
}

/** ANSI MacBook layout: each row's width weights sum to 15.0 units; widths computed per row with its own gap count so every row aligns pixel-perfectly. */
private struct KeyboardHeatmap: View {
    let stats: TypingStatsManager

    struct KeyDef {
        let code: Int64
        let label: String
        let weight: CGFloat
    }

    private static func K(_ code: Int64, _ label: String, _ weight: CGFloat) -> KeyDef {
        KeyDef(code: code, label: label, weight: weight)
    }

    private static let rows: [[KeyDef]] = [
        [K(53,"esc",1.5), K(122,"F1",1), K(120,"F2",1), K(99,"F3",1), K(118,"F4",1), K(96,"F5",1), K(97,"F6",1), K(98,"F7",1), K(100,"F8",1), K(101,"F9",1), K(109,"F10",1), K(103,"F11",1), K(111,"F12",1), K(63,"fn",1.5)], // 1.5+11+1.5? F1..F12 count: 122,120,99,118,96,97,98,100,101,109,103,111 = 12 keys -> 1.5+12+1.5 = 15.0
        [K(50,"`",1), K(18,"1",1), K(19,"2",1), K(20,"3",1), K(21,"4",1), K(23,"5",1), K(22,"6",1), K(26,"7",1), K(28,"8",1), K(25,"9",1), K(29,"0",1), K(27,"-",1), K(24,"=",1), K(51,"⌫",2)], // 13+2 = 15
        [K(48,"tab",1.5), K(12,"Q",1), K(13,"W",1), K(14,"E",1), K(15,"R",1), K(17,"T",1), K(16,"Y",1), K(32,"U",1), K(34,"I",1), K(31,"O",1), K(35,"P",1), K(33,"[",1), K(30,"]",1), K(42,"\\",1.5)], // 1.5+12+1.5 = 15
        [K(57,"caps",1.75), K(0,"A",1), K(1,"S",1), K(2,"D",1), K(3,"F",1), K(5,"G",1), K(4,"H",1), K(38,"J",1), K(40,"K",1), K(37,"L",1), K(41,";",1), K(39,"'",1), K(36,"↵",2.25)], // 1.75+11+2.25 = 15
        [K(56,"⇧",2.25), K(6,"Z",1), K(7,"X",1), K(8,"C",1), K(9,"V",1), K(11,"B",1), K(45,"N",1), K(46,"M",1), K(43,",",1), K(47,".",1), K(44,"/",1), K(60,"⇧",2.75)], // 2.25+10+2.75 = 15
        [K(59,"⌃",1.25), K(58,"⌥",1.25), K(55,"⌘",1.5), K(49,"",5.25), K(54,"⌘",1.5), K(61,"⌥",1.25), K(123,"←",1), K(125,"↓",1), K(124,"→",1)], // 1.25+1.25+1.5+5.25+1.5+1.25+3 = 15.0
    ]

    static func normalizedWeights() -> [[CGFloat]] {
        rows.map { row in
            let total = row.reduce(0) { $0 + $1.weight }
            return row.map { $0.weight * 15.0 / total }
        }
    }

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 3
            let weights = Self.normalizedWeights()
            VStack(spacing: gap) {
                ForEach(Self.rows.indices, id: \.self) { r in
                    let row = Self.rows[r]
                    let unit = (geo.size.width - CGFloat(max(0, row.count - 1)) * gap) / 15.0
                    HStack(spacing: gap) {
                        ForEach(row.indices, id: \.self) { i in
                            HeatKey(label: row[i].label, intensity: stats.intensity(forKeyCode: row[i].code), width: weights[r][i] * unit, height: 26)
                        }
                    }
                }
            }
        }
        .frame(height: 6 * 29)
    }
}

private struct HeatKey: View {
    let label: String
    let intensity: Double
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(HeatColor.color(for: intensity))
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8)
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: label.count > 1 ? 8 : 10.5, weight: .medium))
                    .foregroundStyle(HeatColor.textColor(for: intensity))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(width: max(8, width), height: height)
    }
}
