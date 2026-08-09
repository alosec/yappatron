import XCTest
@testable import Yappatron

final class ReliabilityTests: XCTestCase {
    func testProductionRecoveryPolicyIsImmediateBoundedAndBacksOff() {
        let policy = ProviderRecoveryPolicy.production

        XCTAssertEqual(policy.maximumAttempts, 6)
        XCTAssertEqual(policy.delayNanoseconds(forAttempt: 1), 0)
        XCTAssertEqual(policy.delayNanoseconds(forAttempt: 2), 500_000_000)
        XCTAssertEqual(policy.delayNanoseconds(forAttempt: 6), 8_000_000_000)
        XCTAssertNil(policy.delayNanoseconds(forAttempt: 0))
        XCTAssertNil(policy.delayNanoseconds(forAttempt: 7))

        let delays = (1...policy.maximumAttempts).compactMap {
            policy.delayNanoseconds(forAttempt: $0)
        }
        XCTAssertEqual(delays, delays.sorted())
    }

    func testConnectionFailureGateReportsOncePerHealthySession() {
        let gate = ProviderConnectionFailureGate()
        let error = NSError(domain: "ReliabilityTests", code: 1)
        var reports = 0

        XCTAssertTrue(gate.report(error) { _ in reports += 1 })
        XCTAssertFalse(gate.report(error) { _ in reports += 1 })
        XCTAssertEqual(reports, 1)

        gate.reset()
        XCTAssertTrue(gate.report(error) { _ in reports += 1 })
        XCTAssertEqual(reports, 2)
    }

    func testRelaunchUsesLaunchServicesWithoutCreatingKeepAliveCustody() {
        let command = ApplicationLifecyclePlan.relaunch
        let script = command.arguments.joined(separator: " ")

        XCTAssertEqual(command.executablePath, "/bin/sh")
        XCTAssertTrue(script.contains("/usr/bin/open -na"))
        XCTAssertTrue(script.contains(ApplicationLifecyclePlan.relaunchBundleEnvironmentKey))
        XCTAssertTrue(script.contains("launchctl remove \(ApplicationLifecyclePlan.legacyRelaunchJobLabel)"))
        XCTAssertFalse(script.contains("launchctl submit"))
    }

    func testQuitRemovesTheLegacyKeepAliveJob() {
        XCTAssertEqual(
            ApplicationLifecyclePlan.removeLegacyRelaunchJob,
            ApplicationLifecycleCommand(
                executablePath: "/bin/launchctl",
                arguments: ["remove", "com.yappatron.app.local"]
            )
        )
    }
}
