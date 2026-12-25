import Foundation

/// Output captured from an external process execution.
public struct ProcessOutput: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var succeeded: Bool {
        exitCode == 0
    }
}

public enum ProcessRunnerError: LocalizedError, Equatable {
    case executableNotFound(String)
    case launchFailed(String, String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Executable not found at path: \(path)"
        case .launchFailed(let path, let reason):
            return "Failed to launch \(path): \(reason)"
        }
    }
}

/// Protocol for executing system tools safely without shell string interpolation.
public protocol ProcessRunning: Sendable {
    func run(executablePath: String, arguments: [String]) throws -> ProcessOutput
}

/// Default process runner using `Foundation.Process` with explicit executable paths and argument arrays.
public struct SystemProcessRunner: ProcessRunning {
    public init() {}

    public func run(executablePath: String, arguments: [String]) throws -> ProcessOutput {
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            throw ProcessRunnerError.executableNotFound(executablePath)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw ProcessRunnerError.launchFailed(executablePath, error.localizedDescription)
        }

        process.waitUntilExit()

        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()

        let stdout = String(data: stdoutData, encoding: .utf8)?.trimmingCharacters(in: .newlines) ?? ""
        let stderr = String(data: stderrData, encoding: .utf8)?.trimmingCharacters(in: .newlines) ?? ""

        return ProcessOutput(exitCode: process.terminationStatus, stdout: stdout, stderr: stderr)
    }
}
