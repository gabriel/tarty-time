import Foundation
import Testing
@testable import AppCore

struct ProcessTests {
    @Test func homebrewSetupUsesTheDisplayedCommandAndVerifiesInstallation() async throws {
        let directory = URL.temporaryDirectory.appending(path: "Test Homebrew \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let brew = directory.appending(path: "brew")
        let stub = """
        #!/bin/sh
        set -eu
        test "$#" = 2
        test "$1" = install
        test "$2" = openai/tools/tart
        """
        try stub.write(to: brew, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: brew.path)
        let homebrew = Homebrew(executable: brew)
        #expect(Homebrew.installCommand == "brew install openai/tools/tart")
        await #expect(throws: TartError.self) { try await homebrew.installTart { _ in } }
        try FileManager.default.createSymbolicLink(at: directory.appending(path: "tart"), withDestinationURL: brew)
        try await homebrew.installTart { _ in }
    }

    @Test func reportsExitStatusDiagnosticsAndLaunchErrors() async throws {
        let noExecutable = TartClient(executable: nil)
        await #expect(throws: TartError.self) { try await noExecutable.list() }
        let missing = URL.temporaryDirectory.appending(path: UUID().uuidString)
        await #expect(throws: (any Error).self) { try await TartClient(executable: missing).list() }
        do {
            _ = try await CommandRunner.run(executable: URL(filePath: "/bin/ls"), arguments: [missing.path],
                                            environment: [:], timeout: .seconds(2), progress: nil)
            Issue.record("Expected ls to reject an unknown file")
        } catch let error as TartError {
            #expect(error.message.contains(missing.lastPathComponent))
        }
    }

    @Test func largeOutputDoesNotFillAPipe() async throws {
        let text = try await CommandRunner.run(executable: URL(filePath: "/usr/bin/jot"), arguments: ["100000"],
                                               environment: [:], timeout: .seconds(5), progress: nil)
        #expect(text.count <= 8192)
        #expect(text.hasSuffix("100000"))
    }

    @Test func timeoutAndCancellationReapOwnedChildren() async throws {
        let sleep = URL(filePath: "/bin/sleep")
        let start = ContinuousClock.now
        await #expect(throws: TartError.self) {
            try await CommandRunner.run(executable: sleep, arguments: ["10"], environment: [:],
                                        timeout: .milliseconds(100), progress: nil)
        }
        let child = Task {
            try await CommandRunner.run(executable: sleep, arguments: ["10"], environment: [:],
                                        timeout: nil, progress: nil)
        }
        try await Task.sleep(for: .milliseconds(125))
        child.cancel()
        await #expect(throws: CancellationError.self) { try await child.value }
        #expect(start.duration(to: .now) < .seconds(5))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["TARTYTIME_SMOKE"] == "1"))
    func isolatedTartLibrary() async throws {
        let executable = try #require(TartClient.locate())
        let root = URL.temporaryDirectory.appending(path: "TartyTime Smoke \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let client = TartClient(executable: executable, library: Library(home: root))
        #expect(try await client.list().isEmpty)
        let name = "First Linux"
        _ = try await client.execute(.create(name, installer: .linux, diskGB: 1))
        let original = try #require(try await client.list().first)
        let identity = try #require(original.directoryID)
        var hardware = try #require(original.hardware)
        #expect(hardware.system == "Linux")
        hardware.cores = 2
        hardware.memoryMB = 2048
        hardware.display = Display(width: 1280, height: 800)
        hardware.displayRefit = true
        _ = try await client.execute(.configure(original, hardware: hardware, diskGB: 2))
        let edited = try #require(try await client.list().first)
        #expect(edited.hardware == hardware)
        #expect(edited.diskGB == 2)
        _ = try await client.execute(.rename(edited, to: "Renamed"))
        let renamed = try #require(try await client.list().first)
        #expect(renamed.directoryID == identity)
        _ = try await client.execute(.clone(.machine(renamed), name: "Copy"))
        let copy = try #require(try await client.list().first { $0.name == "Copy" })
        #expect(copy.directoryID != identity)
        await #expect(throws: TartError.self) { try await client.execute(.clone(.machine(renamed), name: "Copy")) }
        let archive = root.appending(path: "export.tvm")
        _ = try await client.execute(.exportArchive(copy, to: archive))
        _ = try await client.execute(.importArchive(archive, name: "Imported"))
        let machines = try await client.list()
        #expect(machines.map(\.name).sorted() == ["Copy", "Imported", "Renamed"])
        for machine in machines { _ = try await client.execute(.remove(machine)) }
        #expect(try await client.list().isEmpty)
    }
}
