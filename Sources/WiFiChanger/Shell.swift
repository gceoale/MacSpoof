import Foundation

enum ShellError: LocalizedError {
    case failed(status: Int32, output: String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Authorisation cancelled."
        case .failed(let status, let output):
            let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Command failed (exit \(status))." : trimmed
        }
    }
}

enum Shell {
    /// Runs a command without elevation and returns stdout+stderr.
    @discardableResult
    static func run(_ launchPath: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw ShellError.failed(status: process.terminationStatus, output: output)
        }
        return output
    }

    /// Runs a `/bin/sh` script as root. macOS shows its own password prompt, so
    /// the password never passes through this app. Batch every privileged step
    /// into one call, since each call is a separate prompt.
    @discardableResult
    static func runPrivileged(_ script: String) throws -> String {
        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let applescript = """
        do shell script "\(escaped)" with administrator privileges
        """

        do {
            return try run("/usr/bin/osascript", ["-e", applescript])
        } catch let ShellError.failed(status, output) {
            if output.contains("-128") || output.localizedCaseInsensitiveContains("User canceled") {
                throw ShellError.cancelled
            }
            throw ShellError.failed(status: status, output: output)
        }
    }
}
