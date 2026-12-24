import Foundation

/** One key's sound definition in a Mechvibes pack: a single file, one slice, or press + release slices. */
enum KeySoundDefinition: Decodable {
    case file(String)
    case slice(startMs: Double, durationMs: Double)
    case pair(startMs: Double, durationMs: Double, releaseStartMs: Double, releaseDurationMs: Double)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let name = try? container.decode(String.self) {
            self = .file(name)
            return
        }
        if let timing = try? container.decode(TimingWrapper.self) {
            try self.init(ranges: timing.timing)
            return
        }
        let values = try container.decode([Double].self)
        guard values.count == 2 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected [start, duration]")
        }
        self = .slice(startMs: values[0], durationMs: values[1])
    }

    private init(ranges: [[Double]]) throws {
        guard let first = ranges.first, first.count == 2 else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid timing range"))
        }
        if let second = ranges.dropFirst().first, second.count == 2 {
            self = .pair(startMs: first[0], durationMs: max(1, first[1] - first[0]),
                         releaseStartMs: second[0], releaseDurationMs: max(1, second[1] - second[0]))
        } else {
            self = .slice(startMs: first[0], durationMs: first[1])
        }
    }

    private struct TimingWrapper: Decodable { let timing: [[Double]] }
}

/** A Mechvibes `config.json`. Lenient on purpose: real-world packs mix V1 and V2 conventions. */
struct SoundPackConfig: Decodable {
    enum KeyDefineType: String, Decodable {
        case multi
        case single
    }

    let name: String
    let keyDefineType: KeyDefineType
    let sound: String
    let defines: [String: KeySoundDefinition?]
    let recommendedVolume: Double?

    enum CodingKeys: String, CodingKey {
        case name, sound, defines
        case keyDefineType = "key_define_type"
        case recommendedVolume = "recommended_volume"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Custom Sound"
        sound = try container.decodeIfPresent(String.self, forKey: .sound) ?? ""
        recommendedVolume = try container.decodeIfPresent(Double.self, forKey: .recommendedVolume)
        defines = try container.decodeIfPresent([String: KeySoundDefinition?].self, forKey: .defines) ?? [:]

        if let explicit = try container.decodeIfPresent(KeyDefineType.self, forKey: .keyDefineType) {
            keyDefineType = explicit
        } else if sound.isEmpty || defines.values.contains(where: { if case .file? = $0 { return true }; return false }) {
            keyDefineType = .multi
        } else {
            keyDefineType = .single
        }
    }

    init(name: String, keyDefineType: KeyDefineType, sound: String, defines: [String: KeySoundDefinition?], recommendedVolume: Double? = nil) {
        self.name = name
        self.keyDefineType = keyDefineType
        self.sound = sound
        self.defines = defines
        self.recommendedVolume = recommendedVolume
    }
}

struct SoundPack: Identifiable {
    enum Source: Equatable {
        case bundled
        case user
    }

    /** Stable identifier used to remember the selection. User packs are prefixed with `user-`. */
    let id: String
    let directory: URL
    let config: SoundPackConfig
    let source: Source
    /** Non-nil when this is a Kliq-style folder of `<code>-down` / `<code>-up` files. */
    let keycapFolderName: String?

    init(id: String, directory: URL, config: SoundPackConfig, source: Source = .bundled, keycapFolderName: String? = nil) {
        self.id = id
        self.directory = directory
        self.config = config
        self.source = source
        self.keycapFolderName = keycapFolderName
    }

    static func keycapFolder(directory: URL, displayName: String, source: Source, idPrefix: String = "") -> SoundPack {
        let config = SoundPackConfig(name: displayName, keyDefineType: .multi, sound: "", defines: [:])
        return SoundPack(id: "\(idPrefix)\(directory.lastPathComponent)", directory: directory,
                         config: config, source: source, keycapFolderName: displayName)
    }

    var isKeycapFolder: Bool { keycapFolderName != nil }

    enum Feel: Int, CaseIterable {
        case linear, tactile, clicky

        var titleKey: String { ["feel_linear", "feel_tactile", "feel_clicky"][rawValue] }
    }

    struct Look {
        let brand: String
        let switchName: String
        let feel: Feel
        let housing: UInt32
        let stem: UInt32
        var isClear = false
    }

    var name: String {
        guard let brand else { return switchName }
        return brand.isEmpty ? switchName : "\(brand) \(switchName)"
    }
    var switchName: String { look?.switchName ?? (keycapFolderName ?? config.name) }
    var brand: String? { look?.brand.isEmpty == true ? nil : look?.brand }
    var look: Look? {
        if let keycapFolderName {
            return Self.keycapLooks.first { $0.switchName == keycapFolderName }
        }
        return Self.looks[id]
    }

    /** Group heading used in settings cards. */
    var cardGroupKey: String {
        if source == .user { return "__user__" }
        if isKeycapFolder { return "__keycap__" }
        if let look { return "feel:\(look.feel.rawValue)" }
        return "__other__"
    }

    static let defaultID = "Everglide-oreo"

    /** Folder for user-imported packs that survives app updates and reinstalls. */
    static var userDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("KeyCream/SoundPacks", isDirectory: true)
    }

    private static let looks: [String: Look] = [
        "NovelKeys-cream": Look(brand: "NovelKeys", switchName: "Cream", feel: .linear, housing: 0xE6D8BA, stem: 0xF6ECD6),
        "CherryMX-black-pbt": Look(brand: "Cherry MX", switchName: "Black (PBT)", feel: .linear, housing: 0x2B2A2C, stem: 0x141315),
        "CherryMX-red-pbt": Look(brand: "Cherry MX", switchName: "Red (PBT)", feel: .linear, housing: 0x2B2A2C, stem: 0xD8352D),
        "CherryMX-brown-pbt": Look(brand: "Cherry MX", switchName: "Brown (PBT)", feel: .tactile, housing: 0x2B2A2C, stem: 0x8B5632),
        "CherryMX-blue-pbt": Look(brand: "Cherry MX", switchName: "Blue (PBT)", feel: .clicky, housing: 0x2B2A2C, stem: 0x2F6FE0),
        "Everglide-crystal-purple": Look(brand: "Everglide", switchName: "Crystal Purple", feel: .tactile, housing: 0xB7A2EA, stem: 0x7A4BD8, isClear: true),
        "Everglide-oreo": Look(brand: "Everglide", switchName: "Oreo", feel: .tactile, housing: 0x1B1A1C, stem: 0xF1EFEA),
    ]

    /** Keycap profiles share one group; each profile's own name is its label. */
    private static let keycapLooks: [Look] = [
        Look(brand: "", switchName: "Cherry", feel: .linear, housing: 0x2B2A2C, stem: 0xD8352D),
        Look(brand: "", switchName: "DSA", feel: .linear, housing: 0x3B4252, stem: 0x88C0D0),
        Look(brand: "", switchName: "KAT", feel: .tactile, housing: 0x2E3440, stem: 0xE5C07B),
        Look(brand: "", switchName: "MT3", feel: .tactile, housing: 0x4C566A, stem: 0xD8DEE9),
        Look(brand: "", switchName: "OEM", feel: .linear, housing: 0xECEFF4, stem: 0x5E81AC),
        Look(brand: "", switchName: "SA", feel: .clicky, housing: 0x1F2937, stem: 0xF59E0B),
        Look(brand: "", switchName: "XDA", feel: .linear, housing: 0x3F3F46, stem: 0xA1A1AA),
    ]

    static func groupedByBrand(_ packs: [SoundPack]) -> [(title: String, packs: [SoundPack])] {
        Dictionary(grouping: packs) { pack -> String in
            if pack.isKeycapFolder { return Localization.string("keycap_profile_group") }
            if pack.source == .user { return Localization.string("custom_pack_group") }
            return pack.brand ?? pack.config.name
        }
        .map { (title: $0.key, packs: $0.value.sorted { $0.switchName.localizedStandardCompare($1.switchName) == .orderedAscending }) }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /** Bundled Mechvibes packs + bundled Kliq keycap sets + user packs in Application Support. */
    static func allAvailable() -> [SoundPack] {
        bundledMechvibes() + bundledKeycapSets() + userPacks()
    }

    static func bundledMechvibes() -> [SoundPack] {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("SoundPacks"),
              let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return []
        }
        return folders.compactMap { Self.makeMechvibesPack(from: $0, source: .bundled) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static let keycapSetNames = ["Cherry", "KAT", "MT3", "XDA", "OEM", "SA", "DSA"]

    static func bundledKeycapSets() -> [SoundPack] {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("KeycapSets") else { return [] }
        return keycapSetNames.compactMap { name in
            let dir = root.appendingPathComponent(name, isDirectory: true)
            return keycapFolderIfValid(directory: dir, displayName: name, source: .bundled, idPrefix: "keycap-")
        }
    }

    static func userPacks() -> [SoundPack] {
        let root = userDirectory
        guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        var result: [SoundPack] = []
        for dir in entries.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let name = dir.lastPathComponent
            let pack: SoundPack?
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("config.json").path) {
                pack = Self.makeMechvibesPack(from: dir, source: .user, idPrefix: "user-")
            } else {
                pack = keycapFolderIfValid(directory: dir, displayName: name, source: .user, idPrefix: "user-keycap-")
            }
            if let pack { result.append(pack) }
        }
        return result
    }

    static func makeMechvibesPack(from directory: URL, source: Source, idPrefix: String = "") -> SoundPack? {
        do {
            let data = try Data(contentsOf: directory.appendingPathComponent("config.json"))
            let config = try JSONDecoder().decode(SoundPackConfig.self, from: data)
            return SoundPack(id: "\(idPrefix)\(directory.lastPathComponent)", directory: directory, config: config, source: source)
        } catch {
            print("Skipping sound pack \(directory.lastPathComponent): \(error)")
            return nil
        }
    }

    static func keycapFolderIfValid(directory: URL, displayName: String, source: Source, idPrefix: String = "") -> SoundPack? {
        let audioExts: Set<String> = ["wav", "caf", "aiff", "aif", "m4a", "mp3"]
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return nil }
        let hasDown = files.contains { file in
            let stem = (file as NSString).deletingPathExtension
            let ext = (file as NSString).pathExtension.lowercased()
            return stem.hasSuffix("-down") && Int(stem.dropLast(5)) != nil && audioExts.contains(ext)
        }
        guard hasDown else { return nil }
        return keycapFolder(directory: directory, displayName: displayName, source: source, idPrefix: idPrefix)
    }
}
