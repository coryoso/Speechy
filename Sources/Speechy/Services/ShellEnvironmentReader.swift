import Foundation
import Darwin

@MainActor
enum ShellEnvironmentReader {
    private static var cachedEnvironment: [String: String]?

    static func userEnvironment() -> [String: String] {
        if let cachedEnvironment {
            return cachedEnvironment
        }

        var merged = ProcessInfo.processInfo.environment

        for shellPath in candidateShells() {
            let shellEnvironment = environment(from: shellPath)
            for (key, value) in shellEnvironment where merged[key]?.isEmpty ?? true {
                merged[key] = value
            }
        }

        cachedEnvironment = merged
        return merged
    }

    private static func candidateShells() -> [String] {
        var paths: [String] = []

        if let userShell = userShellPath() {
            paths.append(userShell)
        }

        if let processShell = ProcessInfo.processInfo.environment["SHELL"] {
            paths.append(processShell)
        }

        paths.append(contentsOf: [
            "/opt/homebrew/bin/fish",
            "/usr/local/bin/fish",
            "/bin/zsh",
            "/bin/bash"
        ])

        var seen = Set<String>()
        return paths.filter { path in
            guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path), !seen.contains(path) else {
                return false
            }

            seen.insert(path)
            return true
        }
    }

    private static func userShellPath() -> String? {
        guard let password = getpwuid(getuid()), let shell = password.pointee.pw_shell else {
            return nil
        }

        return String(cString: shell)
    }

    private static func environment(from shellPath: String) -> [String: String] {
        let process = Process()
        let output = Pipe()
        let errors = Pipe()

        process.executableURL = URL(fileURLWithPath: shellPath)
        process.arguments = ["-l", "-i", "-c", "env"]
        process.standardOutput = output
        process.standardError = errors

        do {
            try process.run()
        } catch {
            return [:]
        }

        let deadline = Date().addingTimeInterval(2.0)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        if process.isRunning {
            process.terminate()
            return [:]
        }

        guard process.terminationStatus == 0 else {
            return [:]
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8) else {
            return [:]
        }

        return parseEnvironment(text)
    }

    private static func parseEnvironment(_ text: String) -> [String: String] {
        var environment: [String: String] = [:]

        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let separator = line.firstIndex(of: "="), separator != line.startIndex else {
                continue
            }

            let key = String(line[..<separator])
            let value = String(line[line.index(after: separator)...])

            guard key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else {
                continue
            }

            environment[key] = value
        }

        return environment
    }
}
