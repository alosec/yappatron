import Foundation

struct ApplicationLifecycleCommand: Equatable {
    let executablePath: String
    let arguments: [String]
}

enum ApplicationLifecyclePlan {
    static let legacyRelaunchJobLabel = "com.yappatron.app.local"
    static let relaunchBundleEnvironmentKey = "YAPPATRON_RELAUNCH_BUNDLE"

    static var removeLegacyRelaunchJob: ApplicationLifecycleCommand {
        ApplicationLifecycleCommand(
            executablePath: "/bin/launchctl",
            arguments: ["remove", legacyRelaunchJobLabel]
        )
    }

    static var relaunch: ApplicationLifecycleCommand {
        ApplicationLifecycleCommand(
            executablePath: "/bin/sh",
            arguments: [
                "-c",
                "sleep 0.15; /usr/bin/open -na \"$\(relaunchBundleEnvironmentKey)\"; /bin/launchctl remove \(legacyRelaunchJobLabel) >/dev/null 2>&1 || true"
            ]
        )
    }
}
