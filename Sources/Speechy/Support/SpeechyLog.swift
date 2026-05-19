import Foundation
import OSLog

enum SpeechyLog {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.corneliuscarl.Speechy"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let setup = Logger(subsystem: subsystem, category: "setup")
    static let permissions = Logger(subsystem: subsystem, category: "permissions")
}
