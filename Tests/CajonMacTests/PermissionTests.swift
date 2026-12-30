import Testing

@testable import CajonMac

struct PermissionTests {
    /// cajon reads the constants of macOS 27.3 this way. This one is older, so every Mac has it.
    @Test func aConstantOfMacOSIsReadByItsName() {
        #expect(Runner.text(named: "kAXTrustedCheckOptionPrompt") == "AXTrustedCheckOptionPrompt")
        #expect(Runner.text(named: "kAXDoesNotExist") == nil)
    }
}
