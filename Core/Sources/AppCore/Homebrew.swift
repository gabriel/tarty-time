import Foundation

/// Offer installation only when Homebrew is already installed in a standard
/// prefix. A Finder-launched app can't count on the user's shell PATH.
public struct Homebrew: Sendable {
    private static let arguments = ["install", "openai/tools/tart"]
    public static let installCommand = (["brew"] + arguments).joined(separator: " ")
    public let executable: URL

    public static var current: Homebrew? {
        for path in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
            if FileManager.default.isExecutableFile(atPath: path) {
                return Homebrew(executable: URL(filePath: path))
            }
        }
        return nil
    }

    public func installTart(progress: @escaping CommandProgress) async throws {
        var environment = ProcessInfo.processInfo.environment
        let bin = executable.deletingLastPathComponent().path
        environment["PATH"] = bin + ":" + (environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")
        environment["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        environment["NO_COLOR"] = "1"
        _ = try await CommandRunner.run(executable: executable, arguments: Self.arguments, environment: environment,
                                        timeout: nil, progress: progress)
        guard TartClient.locate(override: bin + "/tart") != nil else {
            throw TartError("Homebrew finished, but Tart wasn’t found. Choose the Tart executable manually.")
        }
    }
}
