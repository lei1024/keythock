import Foundation
import Testing
@testable import KeyCream

struct SoundPackTests {
    @Test func decodesMechvibesSingleSlices() throws {
        let json = """
        {"name":"Test","key_define_type":"single","sound":"s.wav","defines":{"30":[100,80],"31":[200,90]}}
        """
        let cfg = try JSONDecoder().decode(SoundPackConfig.self, from: Data(json.utf8))
        #expect(cfg.name == "Test")
        #expect(cfg.keyDefineType == .single)
        guard case .slice(let start, let dur)? = cfg.defines["30"] else {
            Issue.record("Expected slice"); return
        }
        #expect(start == 100 && dur == 80)
    }

    @Test func decodesMechvibesV2TimingArraysWithRelease() throws {
        let json = """
        {"id":"v2","name":"V2","config_version":"2","definition_method":"single","audio_file":"a.ogg","key_define_type":"single",
         "defines":{"30":{"timing":[[0,60],[120,180]]}}}
        """
        let cfg = try JSONDecoder().decode(SoundPackConfig.self, from: Data(json.utf8))
        guard case .pair(let s, let d, let rs, let rd)? = cfg.defines["30"] else {
            Issue.record("Expected pair"); return
        }
        #expect(s == 0 && d == 60)
        #expect(rs == 120 && rd == 60) // end - start
    }

    @Test func infersTypeWhenKeyDefineTypeMissing() throws {
        let json = """
        {"name":"Mix","sound":"s.wav","defines":{"30":[10,50]}}
        """
        let cfg = try JSONDecoder().decode(SoundPackConfig.self, from: Data(json.utf8))
        #expect(cfg.keyDefineType == .single)

        let jsonMulti = """
        {"name":"Multi","defines":{"30":"a.wav"}}
        """
        let cfg2 = try JSONDecoder().decode(SoundPackConfig.self, from: Data(jsonMulti.utf8))
        #expect(cfg2.keyDefineType == .multi)
    }

    @Test func allBundledResourcesAreDiscoverableWhenPresent() throws {
        // Uses the build directory produced by build.sh if tests run after a build; skip gracefully otherwise.
        let envPath = ProcessInfo.processInfo.environment["KEYCREAM_TEST_APP_RESOURCES"]
        if let resDir = envPath {
            let fm = FileManager.default
            let keycapDir = URL(fileURLWithPath: resDir).appendingPathComponent("KeycapSets/Cherry")
            let pack = SoundPack.keycapFolderIfValid(directory: keycapDir, displayName: "Cherry", source: .bundled)
            #expect(pack != nil)
            #expect(pack?.isKeycapFolder == true)
            #expect(pack?.switchName == "Cherry")

            let mech = SoundPack.makeMechvibesPack(from: URL(fileURLWithPath: resDir).appendingPathComponent("SoundPacks/Everglide-oreo"), source: .bundled)
            #expect(mech?.config.name != nil)
        } else {
            _ = fmSkip()
        }
    }

    private func fmSkip() -> Bool { true }
}
