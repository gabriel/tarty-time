import Darwin
import Foundation

public typealias CommandProgress = @Sendable (String) -> Void

public protocol TartServing: Sendable {
    var library: Library { get }
    var executable: URL? { get }
    func detectedVersion() async throws -> TartVersion
    func list() async throws -> [Machine]
    func execute(_ command: TartCommand, progress: @escaping CommandProgress) async throws -> String
}

public extension TartServing {
    func detectedVersion() async throws -> TartVersion {
        try await TartVersion(execute(.version))
    }

    func execute(_ command: TartCommand) async throws -> String {
        try await execute(command, progress: { _ in })
    }
}

public actor TartClient: TartServing {
    public nonisolated let library: Library
    public nonisolated let executable: URL?
    private typealias Installation = (binary: Binary, version: TartVersion)
    private var cached: Installation?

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

    public func detectedVersion() async throws -> TartVersion {
        try await checkedInstallation().version
    }

    public func list() async throws -> [Machine] {
        let (binary, version) = try await checkedInstallation()
        let output = try await run(.list, at: binary.url, version: version)
        do {
            return try library.decode(Data(output.utf8))
        } catch is DecodingError {
            throw TartError("Tart \(version) returned unexpected data from “tart list --format json”. Check for a TartyTime update or choose another copy in Settings → Tart.")
        }
    }

    public func execute(_ command: TartCommand, progress: @escaping CommandProgress) async throws -> String {
        let (binary, version) = try await checkedInstallation()
        if command == .version { return version.description }
        guard case let .exportArchive(machine, destination) = command else {
            return try await run(command, at: binary.url, version: version, progress: progress)
        }

        // Tart writes directly to its output file, including on cancellation.
        // Stage on the destination volume and publish without replacing a file
        // that appeared while the export was running.
        _ = try command.arguments(for: version)
        let staging = destination.deletingLastPathComponent().appending(path: ".tartytime-\(UUID())")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: staging) }
        let archive = staging.appending(path: "archive.tvm")
        let output = try await run(.exportArchive(machine, to: archive), at: binary.url,
                                   version: version, progress: progress)
        try Task.checkCancellation()
        guard renamex_np(archive.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST { throw TartError.archiveExists }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        return output
    }

    private func checkedInstallation() async throws -> Installation {
        guard let executable else { throw TartError("Choose the Tart executable in Settings.") }
        let binary = try Binary(executable)
        if let cached, cached.binary == binary { return cached }
        let output: String
        do {
            output = try await run(.version, at: binary.url)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw TartError("Couldn’t run “tart --version”. Check the executable in Settings → Tart. \(error.localizedDescription)")
        }
        guard try Binary(executable) == binary else {
            throw TartError("Tart changed while checking its version. Refresh the library and try again.")
        }
        let installation = (binary, try TartVersion(output))
        cached = installation
        return installation
    }

    private func run(_ command: TartCommand, at executable: URL, version: TartVersion? = nil,
                     progress: CommandProgress? = nil) async throws -> String {
        var environment = ProcessInfo.processInfo.environment
        environment["TART_HOME"] = library.home.path
        environment["TART_NO_AUTO_PRUNE"] = "1"
        environment["NO_COLOR"] = "1"
        environment["PATH"] = (environment["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
        return try await CommandRunner.run(
            executable: executable, arguments: command.arguments(for: version), environment: environment,
            timeout: command.timeout, progress: command.isTransfer ? progress : nil
        )
    }

    /// Homebrew can retarget its symlink while the app is open. Run the
    /// resolved executable we checked and invalidate the probe on replacement.
    private struct Binary: Equatable {
        let url: URL
        let device: dev_t
        let inode: ino_t
        let seconds: Int
        let nanoseconds: Int

        init(_ executable: URL) throws {
            url = executable.resolvingSymlinksInPath()
            var info = stat()
            guard stat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
                throw TartError("Couldn’t find Tart. Choose the executable in Settings → Tart.")
            }
            device = info.st_dev
            inode = info.st_ino
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }
}
