import ServiceManagement
import Testing
@testable import Klarzeile

@Suite("Launch at login status")
struct LaunchAtLoginStatusTests {
    @Test("System statuses map to user-facing states")
    func mapsSystemStatuses() {
        #expect(LaunchAtLoginStatus(serviceStatus: .notRegistered) == .disabled)
        #expect(LaunchAtLoginStatus(serviceStatus: .enabled) == .enabled)
        #expect(LaunchAtLoginStatus(serviceStatus: .requiresApproval) == .requiresApproval)
        #expect(LaunchAtLoginStatus(serviceStatus: .notFound) == .unavailable)
    }

    @Test("Approval still represents the requested preference")
    func treatsApprovalAsRequested() {
        #expect(LaunchAtLoginStatus.enabled.isRequested)
        #expect(LaunchAtLoginStatus.requiresApproval.isRequested)
        #expect(!LaunchAtLoginStatus.disabled.isRequested)
    }
}
