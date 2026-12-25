import SwiftUI

/** Pure CoreGraphics template renderer for Bongo Cat.
 *  CRITICAL for macOS template icons: macOS tints pixels by ALPHA only (ignoring color).
 *  So we NEVER fill with white — we draw strokes/shapes with full alpha and leave interiors TRANSPARENT (alpha = 0),
 *  using clear blend where interior cutouts are needed. That guarantees crisp details on ANY menu bar wallpaper. */
enum BongoCatDrawing {
    static func draw(ctx: CGContext, size: CGFloat, leftPawUp: CGFloat, rightPawUp: CGFloat, colored: Bool = false) {
        ctx.saveGState()
        ctx.scaleBy(x: size / 100.0, y: size / 100.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let ink = colored ? NSColor(calibratedRed: 0.24, green: 0.2, blue: 0.26, alpha: 1).cgColor : NSColor.black.cgColor
        ctx.setStrokeColor(ink)
        ctx.setFillColor(ink)

        // 1. Drum table bar at bottom (two-tone colored or clean solid line in template)
        ctx.setLineWidth(8)
        ctx.move(to: CGPoint(x: 6, y: 10))
        ctx.addLine(to: CGPoint(x: 94, y: 10))
        ctx.strokePath()
        if colored {
            ctx.setStrokeColor(NSColor(calibratedRed: 0.85, green: 0.45, blue: 0.2, alpha: 1).cgColor)
            ctx.setLineWidth(4)
            ctx.move(to: CGPoint(x: 12, y: 10)); ctx.addLine(to: CGPoint(x: 88, y: 10)); ctx.strokePath()
            ctx.setStrokeColor(ink); ctx.setFillColor(ink)
        }

        // 2. Cat head: OUTLINE ONLY (transparent inside!) + pointy ears OUTLINE ONLY
        let headPath = CGPath(roundedRect: CGRect(x: 22, y: 38, width: 56, height: 40), cornerWidth: 20, cornerHeight: 20, transform: nil)
        ctx.setLineWidth(6)
        ctx.addPath(headPath)
        ctx.strokePath()

        // Ears as clean stroke triangles (transparent inside)
        let earL = CGMutablePath()
        earL.move(to: CGPoint(x: 24, y: 64))
        earL.addLine(to: CGPoint(x: 24, y: 90))
        earL.addLine(to: CGPoint(x: 42, y: 77))
        earL.closeSubpath()
        let earR = CGMutablePath()
        earR.move(to: CGPoint(x: 58, y: 77))
        earR.addLine(to: CGPoint(x: 76, y: 90))
        earR.addLine(to: CGPoint(x: 76, y: 64))
        earR.closeSubpath()
        ctx.addPath(earL); ctx.strokePath()
        ctx.addPath(earR); ctx.strokePath()

        // Erase the tiny double-line intersection between ear base and head curve so outline is clean
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        // Clear horizontal strip across head top between the two ears so only clean outer silhouette remains
        ctx.fill(CGRect(x: 35, y: 72, width: 30, height: 5))
        ctx.fill(CGRect(x: 29, y: 76, width: 7, height: 4))
        ctx.fill(CGRect(x: 64, y: 76, width: 7, height: 4))
        ctx.restoreGState()
        // Redraw clean flat crown line between ears
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(6)
        ctx.move(to: CGPoint(x: 34, y: 75)); ctx.addLine(to: CGPoint(x: 66, y: 75)); ctx.strokePath()
        ctx.setStrokeColor(ink); ctx.setFillColor(ink)

        // 3. Eyes: two solid round dots inside the transparent face (100% contrast on any wallpaper!)
        ctx.fillEllipse(in: CGRect(x: 35, y: 56, width: 8, height: 9))
        ctx.fillEllipse(in: CGRect(x: 57, y: 56, width: 8, height: 9))

        // 4. Nose + tiny mouth (stroke)
        ctx.setLineWidth(3.5)
        let mouth = CGMutablePath()
        mouth.move(to: CGPoint(x: 45, y: 50))
        mouth.addQuadCurve(to: CGPoint(x: 50, y: 46.5), control: CGPoint(x: 47.5, y: 47))
        mouth.addQuadCurve(to: CGPoint(x: 55, y: 50), control: CGPoint(x: 52.5, y: 47))
        ctx.addPath(mouth); ctx.strokePath()

        // 5. Two paws: OUTLINE circles with transparent interiors, large vertical travel so motion pops!
        // leftPawUp = 1 means paw raised in the air (y=31), 0 means paw down hitting table (y=14)
        let lY: CGFloat = 14 + leftPawUp * 17
        let rY: CGFloat = 14 + rightPawUp * 17

        for (pawX, py) in [(CGFloat(24), lY), (CGFloat(76), rY)] {
            // Erase anything behind the paw circle so overlapping lines don't muddy it
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.fillEllipse(in: CGRect(x: pawX - 12, y: py - 8, width: 24, height: 20))
            ctx.restoreGState()

            ctx.setStrokeColor(ink)
            ctx.setFillColor(ink)
            ctx.setLineWidth(5)
            ctx.strokeEllipse(in: CGRect(x: pawX - 9.5, y: py - 5.5, width: 19, height: 16))
        }

        // 6. Cute motion lines when a paw is hitting the drum (when down: leftPawUp < 0.25)
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(3)
        if leftPawUp < 0.25 {
            ctx.move(to: CGPoint(x: 6, y: 19)); ctx.addLine(to: CGPoint(x: 10, y: 23)); ctx.strokePath()
        }
        if rightPawUp < 0.25 {
            ctx.move(to: CGPoint(x: 94, y: 19)); ctx.addLine(to: CGPoint(x: 90, y: 23)); ctx.strokePath()
        }

        ctx.restoreGState()
    }
}

enum BongoCatBitmap {
    static func makeCGImage(size: Int, leftPress: CGFloat, rightPress: CGFloat, colored: Bool) -> CGImage? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: size, height: size)
        guard let cgCtx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return nil }
        cgCtx.clear(CGRect(x: 0, y: 0, width: size, height: size))
        cgCtx.interpolationQuality = .high
        // For colored view, draw a white rounded background behind face so strokes look natural on any bg? No: keep transparent too for clean icon feel.
        let leftUp = CGFloat(1.0 - min(1.0, max(0.0, leftPress)))
        let rightUp = CGFloat(1.0 - min(1.0, max(0.0, rightPress)))
        BongoCatDrawing.draw(ctx: cgCtx, size: CGFloat(size), leftPawUp: leftUp, rightPawUp: rightUp, colored: colored)
        return rep.cgImage
    }
}

struct BongoCatIconView: View {
    var leftPress: CGFloat = 0
    var rightPress: CGFloat = 0
    var size: CGFloat = 18
    var monochrome: Bool = true

    var body: some View {
        let px = Int(size * 4) // High resolution 4x supersampling
        let cg = BongoCatBitmap.makeCGImage(size: max(px, 88), leftPress: leftPress, rightPress: rightPress, colored: !monochrome)
        Group {
            if let cg {
                Image(cg, scale: CGFloat(cg.width) / size, label: Text("Bongo Cat"))
                    .resizable()
                    .renderingMode(monochrome ? .template : .original)
            } else {
                Image(systemName: "cat.fill")
            }
        }
        .frame(width: size, height: size)
    }
}

enum MenuBarBongoRenderer {
    static func makeImage(left: CGFloat, right: CGFloat) -> NSImage {
        let size = NSSize(width: 22, height: 22)
        guard let cg = BongoCatBitmap.makeCGImage(size: 88, leftPress: left, rightPress: right, colored: false) else { return NSImage() }
        let img = NSImage(cgImage: cg, size: size)
        img.isTemplate = true
        return img
    }
}

/** Playground settings page: all 8 modes + Lubing simulator + Bongo Cat + Cursor Pan + Speaker Guard. */
struct PlaygroundSettings: View {
    let app: AppController
    @Bindable var preferences: Preferences

    private let gridCols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(L("playground_title")).font(.title3.weight(.semibold))
                    Spacer()
                    if preferences.playMode != .normal {
                        Button(L("playground_back_normal")) { preferences.playMode = .normal }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                Text(L("playground_subtitle")).font(.caption).foregroundStyle(.secondary)

                // Modes grid
                LazyVGrid(columns: gridCols, spacing: 8) {
                    ForEach(PlayMode.allCases, id: \.self) { mode in
                        ModeCard(mode: mode, isSelected: preferences.playMode == mode) {
                            preferences.playMode = mode
                            // Preview sound when selecting a mode
                            app.previewPlayMode(mode)
                        }
                    }
                }

                // Mode-specific live hints
                if preferences.playMode == .woodenFish {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(String(format: L("merit_today_count"), preferences.meritTodayCount)).font(.callout.weight(.semibold))
                            Text(String(format: L("merit_total_count"), preferences.meritTotalCount)).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(L("merit_reset")) { app.resetMerit() }.controlSize(.small)
                        }
                        Text(L("merit_rage_hint")).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.08)))
                }

                if preferences.playMode == .morse {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(L("morse_live_label")).font(.callout.weight(.semibold))
                            Spacer()
                            Button(L("morse_clear")) { app.playground.resetMorsePractice() }.controlSize(.small)
                        }
                        Text(app.playground.morseDecodedText.isEmpty ? "…" : app.playground.morseDecodedText)
                            .font(.system(size: 18, weight: .medium, design: .monospaced))
                        Text(L("morse_keyer_hint")).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.08)))
                }

                // Hidden Konami hint
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").foregroundStyle(.orange)
                    Text(L("konami_hint")).font(.caption).foregroundStyle(.secondary)
                }

                // Lubing Simulator
                Section {
                    LubingTunerView(app: app, preferences: preferences)
                }

                // Fun utilities
                Section {
                    Toggle(L("bongo_cat_enable"), isOn: $preferences.bongoCatEnabled)
                    HStack(spacing: 8) {
                        BongoCatIconView(leftPress: app.playground.leftPawPress, rightPress: app.playground.rightPawPress, size: 32, monochrome: false)
                        Text(L("bongo_cat_hint")).font(.caption).foregroundStyle(.secondary)
                    }
                    if preferences.bongoCatEnabled {
                        Button(L("bongo_tap_button")) { app.playground.tapBongoPaw() }.controlSize(.small)
                    }

                    Divider().padding(.vertical, 2)

                    Toggle(L("cursor_pan_enable"), isOn: $preferences.cursorPanEnabled)
                    Text(L("cursor_pan_hint")).font(.caption).foregroundStyle(.secondary)

                    Divider().padding(.vertical, 2)

                    Toggle(L("speaker_guard_enable"), isOn: $preferences.speakerGuardEnabled)
                    Text(L("speaker_guard_hint")).font(.caption).foregroundStyle(.secondary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.035)))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: pageWidth, height: 670)
        .onAppear { app.playground.ensureOverlayTimerRunning() }
    }
}

private struct ModeCard: View {
    let mode: PlayMode
    let isSelected: Bool
    let action: () -> Void

    private var icon: String {
        switch mode {
        case .normal: return "keyboard.fill"
        case .woodenFish: return "sparkle.magnifyingglass" // replaced by symbol fallback below
        case .mahjong: return "rectangle.stack.fill"
        case .abacus: return "slider.horizontal.3"
        case .beads: return "circle.hexagongrid.fill"
        case .lofi: return "music.note.house.fill"
        case .morse: return "waveform.path"
        case .arcade: return "gamecontroller.fill"
        case .typewriter: return "typewriter"
        }
    }

    private var badgeColor: Color {
        switch mode {
        case .normal: return .gray
        case .woodenFish: return Color(red: 0.72, green: 0.42, blue: 0.16)
        case .mahjong: return .green
        case .abacus: return .brown
        case .beads: return .indigo
        case .lofi: return .purple
        case .morse: return .blue
        case .arcade: return .pink
        case .typewriter: return .teal
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if mode == .woodenFish {
                        WoodenFishIconView(size: 26)
                    } else {
                        Image(systemName: symbolName)
                            .font(.system(size: 20))
                            .foregroundStyle(badgeColor)
                    }
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(mode.titleKey)).font(.callout.weight(.semibold))
                    Text(L("playdesc_" + mode.rawValue)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? badgeColor.opacity(0.14) : Color.primary.opacity(0.03))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSelected ? badgeColor : Color.clear, lineWidth: 1.5))
            )
        }
        .buttonStyle(.plain)
    }

    private var symbolName: String {
        switch mode {
        case .woodenFish: return "circle"
        default: return icon
        }
    }
}

private struct LubingTunerView: View {
    let app: AppController
    @Bindable var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "dial.medium.fill").foregroundStyle(.orange)
                Text(L("lubing_title")).font(.headline)
                Spacer()
                Button(L("lubing_reset")) {
                    preferences.saveLubingConfig(.neutral)
                    app.playPreview()
                }.controlSize(.small)
            }
            Text(L("lubing_hint")).font(.caption).foregroundStyle(.secondary)

            KnobRow(label: L("lubing_amount"), value: binding(\.lubrication), lowLabel: L("lubing_dry"), highLabel: L("lubing_wet"))
            KnobRow(label: L("lubing_ping"), value: binding(\.springPing), lowLabel: L("lubing_none"), highLabel: L("lubing_strong"))
            KnobRow(label: L("lubing_housing"), value: binding(\.housing), lowLabel: L("lubing_alu"), highLabel: L("lubing_hollow"))
            KnobRow(label: L("lubing_material"), value: binding(\.material), lowLabel: "ABS", highLabel: "POM")

            HStack {
                Button(L("lubing_audition")) { app.playLubingAudition() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Spacer()
                Button(L("lubing_save_preset")) {
                    promptSavePresetName()
                }
                .controlSize(.small)
            }

            if !preferences.lubingPresets.isEmpty {
                ForEach(preferences.lubingPresets) { preset in
                    HStack {
                        Text(preset.name).font(.callout)
                        Spacer()
                        Button(L("lubing_apply")) { preferences.applyLubingPreset(preset); app.playPreview() }.controlSize(.small)
                        Button(role: .destructive) { preferences.deleteLubingPreset(id: preset.id) } label: {
                            Image(systemName: "trash")
                        }.controlSize(.small).buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.05)))
    }

    private func promptSavePresetName() {
        let alert = NSAlert()
        alert.messageText = L("lubing_save_prompt_title")
        alert.informativeText = L("lubing_save_prompt_body")
        alert.addButton(withTitle: L("lubing_save_preset"))
        alert.addButton(withTitle: Localization.string("cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = L("lubing_name_placeholder")
        field.stringValue = L("lubing_default_preset_name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { preferences.saveLubingPreset(name: name) }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<LubingConfig, Double>) -> Binding<Double> {
        Binding(
            get: { preferences.lubingConfig[keyPath: keyPath] },
            set: { newVal in
                var cfg = preferences.lubingConfig
                cfg[keyPath: keyPath] = newVal
                preferences.saveLubingConfig(cfg)
            }
        )
    }
}

private struct KnobRow: View {
    let label: String
    let value: Binding<Double>
    let lowLabel: String
    let highLabel: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.caption).frame(width: 68, alignment: .leading)
            Text(lowLabel).font(.caption2).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
            Slider(value: value, in: 0...1)
            Text(highLabel).font(.caption2).foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
        }
    }
}
