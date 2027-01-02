import Foundation
import Testing
@testable import AppCore

struct ArchiveTests {
    @Test func exportRefusesADanglingLink() throws {
        let link = URL.temporaryDirectory.appending(path: "\(UUID()).tvm")
        let target = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        defer { try? FileManager.default.removeItem(at: link) }
        let vm = Machine(id: MachineID("Test"), state: .stopped, diskGB: 10, allocatedGB: 1)
        #expect(throws: TartError.archiveExists) { try TartCommand.exportArchive(vm, to: link).arguments() }
    }

    @Test(arguments: ["success", "failure", "cancel", "collision"])
    func exportsPublishOnlyCompletedArchives(_ scenario: String) async throws {
        let root = URL.temporaryDirectory.appending(path: "Archive Test \(UUID())")
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let executable = root.appending(path: "tart")
        let archive = root.appending(path: "Test VM.tvm")
        let started = root.appending(path: "started")
        let script = """
        #!/bin/sh
        set -eu
        if [ "$1" = --version ]; then
            echo 2.43.0
            exit 0
        fi
        test "$1" = export
        test "$2" = --
        printf partial > "$4"
        case "$3" in
            failure) echo 'Not enough space' >&2; exit 1 ;;
            cancel) touch "$TART_HOME/started"; exec /bin/sleep 10 ;;
            collision) printf original > "$TART_HOME/Test VM.tvm" ;;
        esac
        printf complete > "$4"
        """
        try script.write(to: executable, atomically: false, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let client = TartClient(executable: executable, library: Library(home: root))
        let vm = Machine(id: MachineID(scenario), state: .stopped, diskGB: 10, allocatedGB: 1)
        let command = TartCommand.exportArchive(vm, to: archive)
        switch scenario {
        case "cancel":
            let task = Task { try await client.execute(command) }
            let deadline = ContinuousClock.now + .seconds(3)
            while !files.fileExists(atPath: started.path), .now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(files.fileExists(atPath: started.path))
            #expect(!files.fileExists(atPath: archive.path))
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            try files.removeItem(at: started)
        case "failure":
            await #expect(throws: TartError("Not enough space")) { try await client.execute(command) }
        case "collision":
            await #expect(throws: TartError.archiveExists) { try await client.execute(command) }
            #expect(try String(contentsOf: archive, encoding: .utf8) == "original")
            try files.removeItem(at: archive)
        default:
            _ = try await client.execute(command)
            #expect(try String(contentsOf: archive, encoding: .utf8) == "complete")
            await #expect(throws: TartError.self) { try await client.execute(command) }
            try files.removeItem(at: archive)
        }
        #expect(try files.contentsOfDirectory(atPath: root.path) == ["tart"])
    }
}
