import SwiftUI

/** Renders a Bongo Cat style drummer for the menu bar (template monochrome) and settings preview (color). */
struct BongoCatIconView: View {
    var leftPress: CGFloat = 0
    var rightPress: CGFloat = 0
    var size: CGFloat = 18
    var monochrome: Bool = true

    var body: some View {
        Canvas { ctx, sz in
            let scale = min(sz.width, sz.height) / 24.0
            let ink: GraphicsContext.Shading = monochrome
                ? .color(.black)
                : .color(Color(red: 0.25, green: 0.22, blue: 0.28))
            let fillLight: GraphicsContext.Shading = monochrome
                ? .color(.black)
                : .color(Color(red: 0.98, green: 0.96, blue: 0.92))

            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale), cornerRadius: r * scale)
            }

            // Ears
            var earL = Path()
            earL.move(to: CGPoint(x: 3.5 * scale, y: 6 * scale))
            earL.addLine(to: CGPoint(x: 4.5 * scale, y: 1.2 * scale))
            earL.addLine(to: CGPoint(x: 9 * scale, y: 4.5 * scale))
            earL.closeSubpath()
            ctx.fill(earL, with: fillLight)
            ctx.stroke(earL, with: ink, lineWidth: 1.5 * scale)

            var earR = Path()
            earR.move(to: CGPoint(x: 20.5 * scale, y: 6 * scale))
            earR.addLine(to: CGPoint(x: 19.5 * scale, y: 1.2 * scale))
            earR.addLine(to: CGPoint(x: 15 * scale, y: 4.5 * scale))
            earR.closeSubpath()
            ctx.fill(earR, with: fillLight)
            ctx.stroke(earR, with: ink, lineWidth: 1.5 * scale)

            // Head
            ctx.fill(rect(3, 4.5, 18, 12, 5.5), with: fillLight)
            ctx.stroke(rect(3, 4.5, 18, 12, 5.5), with: ink, lineWidth: 1.5 * scale)

            // Eyes (happy curved arcs)
            var eyeL = Path()
            eyeL.addArc(center: CGPoint(x: 8.5 * scale, y: 10 * scale), radius: 1.4 * scale, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
            ctx.stroke(eyeL, with: ink, lineWidth: 1.4 * scale)
            var eyeR = Path()
            eyeR.addArc(center: CGPoint(x: 15.5 * scale, y: 10 * scale), radius: 1.4 * scale, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
            ctx.stroke(eyeR, with: ink, lineWidth: 1.4 * scale)

            // Drum table bar
            ctx.fill(rect(1, 17, 22, 3.5, 1.5), with: ink)

            // Left paw (rotates down with leftPress)
            let lAngle = (-32 + Double(leftPress) * 32) * Double.pi / 180.0
            ctx.translateBy(x: 6.2 * scale, y: 15.5 * scale)
            ctx.rotate(by: .radians(lAngle))
            ctx.fill(rect(-1.4, -6, 2.8, 7.5, 1.3), with: ink)
            ctx.rotate(by: .radians(-lAngle))
            ctx.translateBy(x: -6.2 * scale, y: -15.5 * scale)

            // Right paw
            let rAngle = (32 - Double(rightPress) * 32) * Double.pi / 180.0
            ctx.translateBy(x: 17.8 * scale, y: 15.5 * scale)
            ctx.rotate(by: .radians(rAngle))
            ctx.fill(rect(-1.4, -6, 2.8, 7.5, 1.3), with: ink)
            ctx.rotate(by: .radians(-rAngle))
            ctx.translateBy(x: -17.8 * scale, y: -15.5 * scale)
        }
        .frame(width: size, height: size)
    }
}

/** Renders a monochrome NSImage for the NSStatusItem template. */
enum MenuBarBongoRenderer {
    static func makeImage(left: CGFloat, right: CGFloat) -> NSImage {
        let size = NSSize(width: 22, height: 22)
        let view = BongoCatIconView(leftPress: left, rightPress: right, size: 22, monochrome: true)
        let hosting = NSHostingView(rootView: view.frame(width: 22, height: 22))
        hosting.frame = NSRect(origin: .zero, size: size)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 44, pixelsHigh: 44, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        ctx.imageInterpolation = .high
        NSGraphicsContext.current = ctx
        hosting.displayIgnoringOpacity(hosting.bounds, in: ctx)
        NSGraphicsContext.current = nil
        let img = NSImage(size: size)
        img.addRepresentation(rep)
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
