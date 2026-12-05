import SwiftUI
import Testing
@testable import StationDesignKit

struct KitTokensTests {
    private func rgbHex(_ color: Color) -> UInt32 {
        let resolved = color.resolve(in: EnvironmentValues())
        let r = UInt32(max(0, min(255, (Double(resolved.red) * 255).rounded())))
        let g = UInt32(max(0, min(255, (Double(resolved.green) * 255).rounded())))
        let b = UInt32(max(0, min(255, (Double(resolved.blue) * 255).rounded())))
        return (r << 16) | (g << 8) | b
    }

    @Test func sidebarGroundAndChamberKeepRecessedCharcoalContrast() {
        let ground = PublicColor.sidebarGround.resolve(in: EnvironmentValues())
        let chamber = PublicColor.sidebarChamber.resolve(in: EnvironmentValues())

        #expect(rgbHex(PublicColor.sidebarGround) == 0x141518)
        #expect(rgbHex(PublicColor.sidebarChamber) == 0x0E0F12)
        #expect(chamber.red < ground.red)
        #expect(chamber.green < ground.green)
        #expect(chamber.blue < ground.blue)
        #expect(chamber.red > 0 && chamber.green > 0 && chamber.blue > 0)
    }
}
