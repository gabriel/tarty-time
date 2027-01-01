import Foundation
import Testing
@testable import AppCore

struct TartCompatibilityTests {
    /// An old, stopped Linux VM needs no virtualization support on hosted CI.
    /// Test the CLI's real JSON and its handling of previously saved settings.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TARTYTIME_TEST_TART"] != nil))
    func installedRelease() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["TARTYTIME_TEST_TART"])
        let executable = try #require(TartClient.locate(override: path))
        let root = URL.temporaryDirectory.appending(path: "Tart Contract \(UUID())")
        let client = TartClient(executable: executable, library: Library(home: root))
        let id = MachineID("Older Linux")
        let dir = try #require(client.library.directory(for: id))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = """
        {"version":1,"os":"linux","arch":"arm64","cpuCountMin":4,"cpuCount":4,
         "memorySizeMin":4294967296,"memorySize":4294967296,"macAddress":"02:00:00:00:00:01",
         "display":{"width":1024,"height":768},"displayRefit":true}
        """
        try Data(config.utf8).write(to: dir.appending(path: "config.json"))
        try Data().write(to: dir.appending(path: "nvram.bin"))
        let disk = dir.appending(path: "disk.img")
        try Data().write(to: disk)
        let handle = try FileHandle(forWritingTo: disk)
        try handle.truncate(atOffset: 1_000_000_000)
        try handle.close()

        let original = try #require(try await client.list().first)
        try #require(original.id == id && original.directoryID != nil)
        #expect(original.state == .stopped)
        #expect(original.diskGB == 1)
        var hardware = try #require(original.hardware)
        #expect(hardware.displayRefit)
        hardware.cores = 2
        let change = TartCommand.configure(original, hardware: hardware, diskGB: 1)
        let version = try await client.detectedVersion()
        if version < (try TartVersion("2.40.0")) {
            await #expect(throws: TartError.self) { try await client.execute(change) }
            await #expect(throws: TartError.self) { try await client.execute(.remove(original)) }
            let unchanged = try #require(try await client.list().first)
            #expect(unchanged.directoryID == original.directoryID)
            #expect(unchanged.hardware == original.hardware)
            return
        }
        _ = try await client.execute(change)
        let edited = try #require(try await client.list().first)
        #expect(edited.hardware == hardware)
        #expect(edited.directoryID == original.directoryID)
        _ = try await client.execute(.remove(edited))
        #expect(try await client.list().isEmpty)
    }

    @Test func releaseNumbersAreComparedNumerically() throws {
        let current = try TartVersion("2.43.0")
        #expect(try TartVersion(" tart v2.43.0\n") == current)
        #expect(try TartVersion("Tart 2.43.0") == current)
        #expect(try TartVersion("2.100.0") > current)
        #expect(try TartVersion("2.6.1").incompatibility(for: .list) == nil)
        for text in ["1.99.1", "2.6.0", "3.0.0"] {
            let version = try TartVersion(text)
            #expect(version.incompatibility(for: .list)?.contains(text) == true)
            #expect(version.incompatibility(for: .version) == nil)
        }
        for text in ["", "dev", "2.43", "2..1", "2.-1.0", "2.43.0-beta.1", "2.43.0\n3.0.0", "2.43.0.0"] {
            #expect(throws: TartError.self) { try TartVersion(text) }
        }
    }

    @Test func safeguardsFollowTheReleaseThatIntroducedThem() throws {
        let mac = Hardware(system: "macOS", cores: 4, memoryMB: 4096, display: Display(width: 1024, height: 768),
                           macAddress: "02:00:00:00:00:01")
        let vm = Machine(id: .init("Mac"), state: .stopped, diskGB: 80, allocatedGB: 5, hardware: mac)
        var retina = mac
        retina.display = Display(width: 2880, height: 1800, unit: "px", pixelsPerInch: 144)
        let highDensity = Machine(id: .init("HiDPI"), state: .stopped, diskGB: 80, allocatedGB: 5, hardware: retina)
        let linux = Machine(id: .init("Linux"), state: .stopped, diskGB: 12, allocatedGB: 1,
                            hardware: Hardware(system: "Linux", cores: 2, memoryMB: 2048, display: mac.display,
                                               macAddress: "02:00:00:00:00:02", hasMachineIdentifier: true))
        var options = RunOptions()
        options.suspendable = true
        let cases: [(TartCommand, String, String)] = [
            (.clone(.machine(vm), name: "Copy"), "2.40.0", "2.40.1"),
            (.clone(.image("host/base:latest"), name: "Clone"), "2.40.0", "2.40.1"),
            (.clone(.machine(linux), name: "Copy"), "2.41.1", "2.42.0"),
            (.run(linux, mode: .window, options: RunOptions()), "2.41.1", "2.42.0"),
            (.configure(linux, hardware: try #require(linux.hardware), diskGB: 13), "2.41.1", "2.42.0"),
            (.rename(vm, to: "Renamed"), "2.41.1", "2.42.0"),
            (.importArchive(URL(filePath: "/test.tvm"), name: "New"), "2.41.1", "2.42.0"),
            (.run(linux, mode: .headless, options: options), "2.41.1", "2.42.0"),
            (.configure(vm, hardware: retina, diskGB: 80), "2.42.0", "2.43.0"),
            (.run(highDensity, mode: .window, options: RunOptions()), "2.42.0", "2.43.0"),
            (.clone(.machine(highDensity), name: "Copy"), "2.42.0", "2.43.0"),
            (.create("New", installer: .linux, diskGB: 1), "2.42.0", "2.43.0"),
        ]
        for (command, before, first) in cases {
            #expect(try TartVersion(before).incompatibility(for: command)?.contains(first) == true)
            #expect(try TartVersion(first).incompatibility(for: command) == nil)
            #expect(try TartVersion("2.100.0").incompatibility(for: command) == nil)
        }
        let older = try TartVersion("2.40.0")
        #expect(older.incompatibility(for: .run(vm, mode: .headless, options: options)) == nil)
        let readOnly = try TartVersion("2.39.0")
        #expect(readOnly.incompatibility(for: .list) == nil)
        #expect(readOnly.incompatibility(for: .run(vm, mode: .window, options: RunOptions())) != nil)
        #expect(readOnly.incompatibility(for: .ip(linux)) != nil)
        #expect(readOnly.incompatibility(for: .remove(vm)) != nil)
    }

    @Test(arguments: [true, false])
    func olderSetKeepsTheDisplaySetting(_ refit: Bool) throws {
        var hardware = Hardware(system: "Linux", cores: 2, memoryMB: 2048, display: Display(width: 1024, height: 768),
                                displayRefit: refit, macAddress: "02:00:00:00:00:01")
        let vm = Machine(id: .init("Old Linux"), state: .stopped, diskGB: 10, allocatedGB: 1, hardware: hardware)
        hardware.cores = 4
        let edit = TartCommand.configure(vm, hardware: hardware, diskGB: 10)
        #expect(try edit.arguments(for: TartVersion("2.40.1")) ==
                ["set", "--cpu", "4", refit ? "--display-refit" : "--no-display-refit", "--", vm.name])
        #expect(try edit.arguments(for: TartVersion("2.41.0")) == ["set", "--cpu", "4", "--", vm.name])
        #expect(try TartVersion("2.40.0").incompatibility(for: .run(vm, mode: .headless, options: RunOptions())) == nil)
        var options = RunOptions()
        options.suspendable = true
        let suspendable = TartCommand.run(vm, mode: .headless, options: options)
        #expect(try TartVersion("2.43.0").incompatibility(for: suspendable)?.contains("machine identifier") == true)
    }

    @Test func checksTheActualExecutableAndNeverRetriesAnUnsafeCommand() async throws {
        let stub = try Stub()
        defer { stub.clean() }
        let client = stub.client
        let create = TartCommand.create("New", installer: .linux, diskGB: 1)
        try stub.install("2.42.0")
        #expect(try await client.execute(.version) == "2.42.0")
        #expect(try await client.list().isEmpty)
        await #expect(throws: TartError.self) { try await client.execute(create) }
        #expect(try stub.calls() == ["--version", "list --format json"])

        // A Homebrew upgrade retargets the symlink without changing the path in Settings.
        try stub.install("2.100.0")
        _ = try await client.execute(create)
        #expect(try stub.calls() == ["--version", "create --disk-size 1 --linux -- New"])

        // A future release might remove an option. Never silently omit it.
        try Data().write(to: stub.root.appending(path: "reject-create"))
        await #expect(throws: TartError("Unknown option --linux")) { try await client.execute(create) }
        #expect(try stub.calls() == ["create --disk-size 1 --linux -- New"])

        // Replacing an executable at the same resolved path also invalidates the probe.
        try stub.install("3.0.0", at: "tart-2.100.0")
        await #expect(throws: TartError.self) { try await client.execute(create) }
        await #expect(throws: TartError.self) { try await client.list() }
        #expect(try stub.calls() == ["--version"])

        try stub.install("dev")
        await #expect(throws: TartError.self) { try await client.execute(.pull("host/base:latest")) }
        #expect(try stub.calls() == ["--version"])
    }

    @Test func unexpectedListResponsesDoNotBecomeEmptyLibraries() async throws {
        let stub = try Stub()
        defer { stub.clean() }
        try stub.install("2.44.0")
        let client = stub.client
        for response in ["", "Source Name", "{}", #"[{"Name":"demo"}]"#, #"[{"Source":"local","Name":42}]"#] {
            try Data(response.utf8).write(to: stub.inventory)
            do {
                _ = try await client.list()
                Issue.record("Accepted incompatible output")
            } catch let error as TartError {
                #expect(error.message.contains("2.44.0"))
                #expect(error.message.contains("tart list --format json"))
            }
        }
        let response = #"[{"Name":"X","Source":"local","State":"stopped"}]"#
        let invalid = Data(response.utf8.map { $0 == UInt8(ascii: "X") ? 0xff : $0 })
        try invalid.write(to: stub.inventory)
        await #expect(throws: TartError.self) { try await client.list() }
    }

    @Test func failedAndOversizedVersionChecksCanRecover() async throws {
        let stub = try Stub()
        defer { stub.clean() }
        try stub.install("2.43.0")
        let client = stub.client
        try FileManager.default.removeItem(at: stub.versionOutput)
        do {
            _ = try await client.list()
            Issue.record("Listed machines after a failed version check")
        } catch let error as TartError {
            #expect(error.message.contains("tart --version"))
            #expect(error.message.contains("Settings"))
        }
        // Reading only the tail would mistake this for a supported release.
        let oversized = String(repeating: " ", count: 8192) + "2.43.0"
        try Data(oversized.utf8).write(to: stub.versionOutput)
        await #expect(throws: TartError.self) { try await client.list() }
        try Data("2.43.0".utf8).write(to: stub.versionOutput)
        #expect(try await client.list().isEmpty)
        #expect(try stub.calls() == ["--version", "--version", "--version", "list --format json"])
    }

    private struct Stub {
        let root = URL.temporaryDirectory.appending(path: "Tart Test \(UUID())")
        var executable: URL { root.appending(path: "tart") }
        var versionOutput: URL { root.appending(path: "version") }
        var inventory: URL { root.appending(path: "list.json") }
        var client: TartClient { TartClient(executable: executable, library: Library(home: root)) }

        init() throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            try Data("[]".utf8).write(to: inventory)
        }

        func clean() { try? FileManager.default.removeItem(at: root) }

        func install(_ version: String, at name: String? = nil) throws {
            try Data(version.utf8).write(to: versionOutput)
            let script = """
            #!/bin/sh
            set -eu
            test "$TART_NO_AUTO_PRUNE" = 1
            test "$NO_COLOR" = 1
            echo "$*" >> "$TART_HOME/calls"
            case "$1" in
              --version) /bin/cat "$TART_HOME/version" ;;
              list) /bin/cat "$TART_HOME/list.json" ;;
              create) if [ -f "$TART_HOME/reject-create" ]; then echo "Unknown option --linux" >&2; exit 64; fi ;;
            esac
            """
            let target = root.appending(path: name ?? "tart-\(version)")
            try script.write(to: target, atomically: true, encoding: .utf8)
            let files = FileManager.default
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: target.path)
            if files.fileExists(atPath: executable.path) { try files.removeItem(at: executable) }
            try files.createSymbolicLink(at: executable, withDestinationURL: target)
        }

        func calls() throws -> [String] {
            let log = root.appending(path: "calls")
            let lines = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
            try FileManager.default.removeItem(at: log)
            return lines
        }
    }
}
