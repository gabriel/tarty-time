import Foundation
import Testing
@testable import AppCore

/// Opt-in only. Boot a read-only ARM64 installer on an isolated, host-only
/// Linux guest without needing a registry, a login or a persistent disk.
struct LifecycleTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TARTYTIME_BOOT"] == "1"))
    func headlessLifecycle() async throws {
        let executable = try #require(TartClient.locate())
        let path = try #require(ProcessInfo.processInfo.environment["TARTYTIME_TEST_ISO"])
        let iso = URL(filePath: path)
        let root = URL.temporaryDirectory.appending(path: "TartyTimeBoot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let client = TartClient(executable: executable, library: Library(home: root))
        let name = "TartyTime-\(UUID().uuidString)"
        #expect(try await client.list().isEmpty)
        _ = try await client.execute(.create(name, installer: .linux, diskGB: 1))
        let vm = try #require(try await client.list().first)
        var hardware = try #require(vm.hardware)
        hardware.cores = 1
        hardware.memoryMB = 512
        _ = try await client.execute(.configure(vm, hardware: hardware, diskGB: 1))

        var options = RunOptions()
        options.audio = false
        options.clipboard = false
        options.hostOnlyNetwork = true
        options.suspendable = true
        for action in [MachineState.suspended, .stopped] {
            let current = try #require(try await client.list().first)
            #expect(current.name == name)
            #expect(current.state == (action == .suspended ? .stopped : .suspended))
            let session = Task { [options] in try await client.execute(.run(current, mode: .headless, options: options, iso: iso)) }
            do {
                let deadline = ContinuousClock.now + .seconds(8)
                var running: Machine?
                while .now < deadline {
                    try await Task.sleep(for: .milliseconds(200))
                    running = try await client.list().first { $0.name == name && $0.isRunning }
                    if running != nil { break }
                }
                guard let running else { throw TartError("The temporary machine did not start.") }
                try await Task.sleep(for: .seconds(1))
                _ = try await client.execute(action == .suspended ? .suspend(running) : .stop(running))
                _ = try await session.value
            } catch {
                session.cancel()
                if case .failure(let launchError) = await session.result, !(launchError is CancellationError) {
                    throw launchError
                }
                throw error
            }
        }
        let stopped = try #require(try await client.list().first)
        #expect(stopped.state == .stopped)
        _ = try await client.execute(.remove(stopped))
        #expect(try await client.list().isEmpty)
    }
}
