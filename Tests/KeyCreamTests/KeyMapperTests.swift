import CoreGraphics
import Foundation
import Testing
@testable import KeyCream

struct KeyMapperTests {
    @Test func scanCodeMappingMatchesStandardKeys() {
        #expect(KeyMapper.scanCode(for: 0) == 30)     // A -> 30
        #expect(KeyMapper.scanCode(for: 36) == 28)    // Return -> 28
        #expect(KeyMapper.scanCode(for: 49) == 57)    // Space -> 57
        #expect(KeyMapper.scanCode(for: 51) == 14)    // Backspace -> 14
        #expect(KeyMapper.scanCode(for: 126) == 57416) // Up arrow
        #expect(KeyMapper.scanCode(for: 999) == nil)
        #expect(KeyMapper.isReturn(36))
        #expect(KeyMapper.isReturn(76))
        #expect(!KeyMapper.isReturn(49))
    }

    @Test func stereoPanningFollowsKeyPosition() {
        let leftA = KeyMapper.pan(forScanCode: KeyMapper.scanCode(for: 0)!) // A
        let rightSemicolon = KeyMapper.pan(forScanCode: KeyMapper.scanCode(for: 41)!) // ;
        #expect(leftA < -0.05)
        #expect(rightSemicolon > 0.05)
        #expect(abs(KeyMapper.pan(forScanCode: 57)) < 0.05) // space near center
    }

    @Test func resolveFallsBackToPreferredAndNeighbourKeys() {
        let available: Set<Int> = [2, 3, 30, 31, 56]
        #expect(KeyMapper.resolve(30, available: available) == 30)
        // Missing right shift (54) -> fallback list prefers left shift (42) then 56
        #expect(KeyMapper.resolve(54, available: available) == 56)
        // Missing backspace (14) -> nearest main-block key from [2,3,30,31] is 3
        #expect(KeyMapper.resolve(14, available: available) == 3)
        #expect(KeyMapper.resolve(30, available: []) == nil)
    }

    @Test func modifierTransitionsReadDeviceBits() {
        #expect(KeyMapper.isModifierDown(keyCode: 56, flags: .maskShift))
        #expect(!KeyMapper.isModifierDown(keyCode: 56, flags: []))
        #expect(KeyMapper.isModifierDown(keyCode: 55, flags: .maskCommand))
        // Holding only right Command also sets maskCommand, which is expected on shared mask check
        #expect(!KeyMapper.isModifierDown(keyCode: 55, flags: CGEventFlags(rawValue: 0x0008)))
    }
}
