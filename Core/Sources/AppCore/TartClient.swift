import Foundation

public typealias CommandProgress = @Sendable (String) -> Void

public protocol TartServing: Sendable {
    var library: Library { get }
    var executable: URL? { get }
    func list() async throws -> [Machine]
    func execute(_ command: TartCommand, progress: @escaping CommandProgress) async throws -> String
}

public extension TartServing {
    func execute(_ command: TartCommand) async throws -> String {
        try await execute(command, progress: { _ in })
    }
}

public struct TartClient: TartServing {
    public let library: Library
    public let executable: URL?

    public init(executable: URL?, library: Library = .current) {
        self.executable = executable
        self.library = library
    }

    /// Finder-launched apps usually don't inherit Homebrew's PATH.
    public static func locate(override: String = "") -> URL? {
        let directories = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":").filter { $0.hasPrefix("/") }
        let candidates = override.isEmpty ? [
            "/opt/homebrew/bin/tart", "/usr/local/bin/tart",
            "/Applications/tart.app/Contents/MacOS/tart",
            URL.homeDirectory.appending(path: "Applications/tart.app/Contents/MacOS/tart").path,
        ] + directories.map { "\($0)/tart" } : [override]
        for path in candidates where path.hasPrefix("/") {
            let url = URL(filePath: path)
            guard FileManager.default.isExecutableFile(atPath: path),
                  (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            return url
        }
        return nil
    }

    public func list() async throws -> [Machine] {
        let output = try await execute(.list)
        do {
            return try library.decode(Data(output.utf8))
        } catch is DecodingError {
            throw TartError("Couldn’t read the output of tart list. Check the Tart version in Settings.")
        }
    }

    public func execute(_ command: TartCommand, progress: @escaping CommandProgress) async throws -> String {
        guard let executable else { throw TartError("Choose the Tart executable in Settings.") }
        var environment = ProcessInfo.processInfo.environment
        environment["TART_HOME"] = library.home.path
        environment["TART_NO_AUTO_PRUNE"] = "1"
        environment["NO_COLOR"] = "1"
        environment["PATH"] = (environment["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
        return try await CommandRunner.run(
            executable: executable, arguments: command.arguments(), environment: environment,
            timeout: command.timeout, progress: command.isTransfer ? progress : nil
        )
    }
}
