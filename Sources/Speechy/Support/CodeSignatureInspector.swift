import Foundation
import Security

@MainActor
enum CodeSignatureInspector {
    static func logCurrentProcess() {
        var code: SecCode?
        let copyStatus = SecCodeCopySelf(SecCSFlags(), &code)
        guard copyStatus == errSecSuccess, let code else {
            SpeechyLog.app.error("SecCodeCopySelf failed status=\(copyStatus, privacy: .public)")
            return
        }

        var staticCode: SecStaticCode?
        let staticStatus = SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode)
        guard staticStatus == errSecSuccess, let staticCode else {
            SpeechyLog.app.error("SecCodeCopyStaticCode failed status=\(staticStatus, privacy: .public)")
            return
        }

        logDesignatedRequirement(for: staticCode)
        logSigningInformation(for: staticCode)
    }

    private static func logDesignatedRequirement(for code: SecStaticCode) {
        var requirement: SecRequirement?
        let requirementStatus = SecCodeCopyDesignatedRequirement(code, SecCSFlags(), &requirement)
        guard requirementStatus == errSecSuccess, let requirement else {
            SpeechyLog.app.error("SecCodeCopyDesignatedRequirement failed status=\(requirementStatus, privacy: .public)")
            return
        }

        var requirementText: CFString?
        let copyStatus = SecRequirementCopyString(requirement, SecCSFlags(), &requirementText)
        guard copyStatus == errSecSuccess, let requirementText else {
            SpeechyLog.app.error("SecRequirementCopyString failed status=\(copyStatus, privacy: .public)")
            return
        }

        SpeechyLog.app.info("Runtime code requirement \(String(requirementText), privacy: .public)")
    }

    private static func logSigningInformation(for code: SecStaticCode) {
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSDynamicInformation)
        let status = SecCodeCopySigningInformation(code, flags, &information)
        guard status == errSecSuccess, let dictionary = information as? [String: Any] else {
            SpeechyLog.app.error("SecCodeCopySigningInformation failed status=\(status, privacy: .public)")
            return
        }

        let identifier = dictionary[kSecCodeInfoIdentifier as String] as? String ?? "nil"
        let teamIdentifier = dictionary[kSecCodeInfoTeamIdentifier as String] as? String ?? "nil"
        let format = dictionary[kSecCodeInfoFormat as String] as? String ?? "nil"
        let mainExecutable = dictionary[kSecCodeInfoMainExecutable as String] as? URL

        SpeechyLog.app.info(
            """
            Runtime signing info identifier=\(identifier, privacy: .public) \
            teamIdentifier=\(teamIdentifier, privacy: .public) \
            format=\(format, privacy: .public) \
            mainExecutable=\(mainExecutable?.path ?? "nil", privacy: .public)
            """
        )
    }
}
