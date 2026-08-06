import Darwin
import Foundation

struct WebhookBearerTokenFile {
    enum TokenError: LocalizedError {
        case notRegularFile
        case wrongOwner
        case insecurePermissions(Int)
        case invalidContents

        var errorDescription: String? {
            switch self {
            case .notRegularFile:
                return "Webhook bearer token path is not a regular file."
            case .wrongOwner:
                return "Webhook bearer token file is not owned by the current user."
            case .insecurePermissions(let permissions):
                return String(format: "Webhook bearer token file permissions are too open (%03o).", permissions)
            case .invalidContents:
                return "Webhook bearer token file is empty or malformed."
            }
        }
    }

    static func load(from configuredPath: String) throws -> String? {
        let trimmedPath = configuredPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else { return nil }

        let path = (trimmedPath as NSString).expandingTildeInPath
        let attributes = try FileManager.default.attributesOfItem(atPath: path)

        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw TokenError.notRegularFile
        }

        if let ownerID = attributes[.ownerAccountID] as? NSNumber,
           ownerID.uint32Value != getuid() {
            throw TokenError.wrongOwner
        }

        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
        guard permissions & 0o077 == 0 else {
            throw TokenError.insecurePermissions(permissions)
        }

        let raw = try String(contentsOfFile: path, encoding: .utf8)
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.count >= 32,
              token.unicodeScalars.allSatisfy({ !$0.properties.isWhitespace }) else {
            throw TokenError.invalidContents
        }

        return token
    }
}
