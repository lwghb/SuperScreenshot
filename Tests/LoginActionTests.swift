import ServiceManagement
import Testing
@testable import SuperScreenshot

@Test func loginActionFollowsSystemStatus() {
    if #available(macOS 13, *) {
        #expect(LoginAction(status: .enabled) == .disable)
        #expect(LoginAction(status: .notRegistered) == .enable)
        #expect(LoginAction(status: .notFound) == .enable)
        #expect(LoginAction(status: .requiresApproval) == .requestApproval)
    }
}
