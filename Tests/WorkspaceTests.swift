import AppCore
import Foundation
import SwiftUI
import XCTest
@testable import TartyTimeApp

actor SampleTart: TartServing {
    let library: Library
    let executable: URL?
    private(set) var inventory: [Machine]
    private(set) var executed: [TartCommand] = []
    private(set) var reads = 0
    private var version = "2.43.0"
    var actions: [TartCommand] { executed.filter { $0 != .version } }
    var readError: TartError?
    var failingAction = false
    private var nextExitState: MachineState?

    init(root: URL, inventory: [Machine], installed: Bool = true) {
        library = Library(home: root)
        self.inventory = inventory
        executable = installed ? root.appending(path: "tart") : nil
    }

    func list() throws -> [Machine] {
        try Task.checkCancellation()
        reads += 1
        if let readError { throw readError }
        return inventory
    }

    func setMachines(_ rows: [Machine]) { inventory = rows }
    func setVersion(_ version: String) { self.version = version }
    func failRefresh(_ error: TartError?) { readError = error }
    func failAction() { failingAction = true }
    func endNextSession(_ state: MachineState) { nextExitState = state }

    func execute(_ command: TartCommand, progress: @escaping CommandProgress) async throws -> String {
        executed.append(command)
        if failingAction { throw TartError("Failed for testing") }
        switch command {
        case .version: return version
        case .ip: return "192.0.2.24"
        case .checkAgent: return "connected"
        case .create(let name, .linux, _):
            inventory.append(await Fixture.local(name, linux: true))
        case .run(let vm, _, _, _):
            if let nextExitState, let index = inventory.firstIndex(where: { $0.id == vm.id }) {
                inventory[index] = Machine(id: vm.id, state: nextExitState, diskGB: vm.diskGB,
                                           allocatedGB: vm.allocatedGB, hardware: vm.hardware, directoryID: vm.directoryID)
                self.nextExitState = nil
            }
        case .remove(let vm): inventory.removeAll { $0.id == vm.id }
        case .pull(let reference):
            if inventory.contains(where: { !$0.isLocal && ($0.name == reference || $0.name == reference + ":latest") }) {
                return ""
            }
            progress("Receiving layers")
            try await Task.sleep(for: .seconds(20))
        default: break
        }
        return ""
    }
}

@MainActor
final class Fixture {
    let root = URL.temporaryDirectory.appending(path: "TartyTime-\(UUID().uuidString)")
    let defaults: UserDefaults
    let tart: SampleTart
    let workspace: Workspace
    let store: ProfileStore

    static func local(_ name: String, state: MachineState = .stopped, linux: Bool = false, directory: String? = nil) -> Machine {
        Machine(id: MachineID(name), state: state, diskGB: linux ? 40 : 100, allocatedGB: linux ? 8 : 38,
                accessed: Date(timeIntervalSince1970: 1_790_121_600),
                hardware: Hardware(system: linux ? "Linux" : "macOS", cores: linux ? 2 : 6,
                                   memoryMB: linux ? 4096 : 8192, display: Display(width: 1920, height: 1080),
                                   macAddress: "02:00:00:00:00:01", hasMachineIdentifier: linux),
                directoryID: directory ?? name)
    }

    static var samples: [Machine] {
        [
            local("macOS Tahoe"),
            local("Ubuntu Server", state: .running, linux: true),
            local("Sequoia", state: .suspended),
            local("Debian", linux: true),
            Machine(id: .init("ghcr.io/cirruslabs/macos-tahoe-base:latest", source: .oci),
                    state: .stopped, diskGB: 50, allocatedGB: 28),
            Machine(id: .init("ghcr.io/cirruslabs/ubuntu:24.04", source: .oci),
                    state: .stopped, diskGB: 20, allocatedGB: 6),
        ]
    }

    init(machines: [Machine] = Fixture.samples, installed: Bool = true) async throws {
        tart = SampleTart(root: root, inventory: machines, installed: installed)
        store = try ProfileStore(url: root.appending(path: "test.sqlite"), library: tart.library)
        // An absolute suite path also keeps the empty plist left by macOS
        // after removePersistentDomain inside the disposable fixture.
        defaults = try XCTUnwrap(UserDefaults(suiteName: root.appending(path: "Preferences").path))
        workspace = try Workspace(client: tart, store: store, defaults: defaults)
        await workspace.refresh()
    }

    func clean() {
        defaults.removePersistentDomain(forName: root.appending(path: "Preferences").path)
        defaults.synchronize()
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor final class WorkspaceTests: XCTestCase {
    func testVersionChangeBlocksUnsupportedActionsAndRecoversOnRefresh() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let selected = try XCTUnwrap(workspace.selected)
        let create = TartCommand.create("Test", installer: .linux, diskGB: 1)
        await fixture.tart.setVersion("2.39.0")
        await workspace.refresh()
        XCTAssertTrue(workspace.loaded)
        XCTAssertNil(workspace.libraryError)
        XCTAssertNotNil(workspace.version?.readOnlyReason)
        XCTAssertFalse(workspace.available)
        XCTAssertEqual(workspace.selected, selected)
        XCTAssertNil(workspace.perform(.remove(selected)))

        await fixture.tart.setVersion("2.42.0")
        await workspace.refresh()
        XCTAssertTrue(workspace.available)
        XCTAssertNotNil(workspace.version?.notice)
        XCTAssertNil(workspace.perform(create))
        XCTAssertTrue(workspace.activities.isEmpty)
        let reads = await fixture.tart.reads

        await fixture.tart.setVersion("3.0.0")
        await workspace.refresh()
        XCTAssertEqual(workspace.version?.description, "3.0.0")
        XCTAssertTrue(workspace.libraryError?.contains("3.0.0") == true)
        XCTAssertEqual(workspace.selected, selected)
        XCTAssertFalse(workspace.available)
        XCTAssertNil(workspace.perform(.remove(selected)))
        let blockedReads = await fixture.tart.reads
        let actions = await fixture.tart.actions
        XCTAssertEqual(blockedReads, reads)
        XCTAssertTrue(actions.isEmpty)

        await fixture.tart.setVersion("2.100.0")
        await workspace.refresh()
        XCTAssertTrue(workspace.available)
        XCTAssertNil(workspace.version?.notice)
        XCTAssertNil(workspace.libraryError)
        XCTAssertEqual(workspace.selected, selected)
    }

    func testMissingDirectoryIdentityCannotAuthorizeDeletion() async throws {
        let vm = Machine(id: .init("Moved"), state: .stopped, diskGB: 5, allocatedGB: 1)
        let fixture = try await Fixture(machines: [vm])
        defer { fixture.clean() }
        let removal = try XCTUnwrap(fixture.workspace.perform(.remove(vm)))
        await removal.task?.value
        XCTAssertEqual(removal.phase, .failed)
        let actions = await fixture.tart.actions
        XCTAssertTrue(actions.isEmpty)
    }

    func testMenuBarGroupsLocalMachinesIndependentlyOfSearch() async throws {
        let unknown = Fixture.local("Unrecognized", state: .unknown)
        let fixture = try await Fixture(machines: Fixture.samples + [unknown])
        defer { fixture.clean() }
        fixture.workspace.query = "Debian"
        let inventory = MenuBarInventory(fixture.workspace.machines)
        XCTAssertEqual(inventory.count, 5)
        XCTAssertEqual(inventory.running.map(\.name), ["Ubuntu Server"])
        XCTAssertEqual(inventory.other.map(\.name), ["Sequoia", "Unrecognized"])
        XCTAssertEqual(inventory.stopped.map(\.name), ["macOS Tahoe", "Debian"])
        XCTAssertEqual(fixture.workspace.selected?.name, "Debian")
    }

    func testMenuBarPreferencesSurviveHidingAndReopening() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        XCTAssertFalse(workspace.showMenuBar)
        XCTAssertTrue(workspace.expandStoppedMachines)
        XCTAssertFalse(workspace.showMenuBarHardware)
        workspace.showMenuBar = true
        workspace.expandStoppedMachines = false
        workspace.showMenuBarHardware = true
        workspace.showMenuBar = false
        let restored = try Workspace(client: fixture.tart, store: fixture.store, defaults: fixture.defaults)
        XCTAssertFalse(restored.showMenuBar)
        restored.showMenuBar = true
        XCTAssertFalse(restored.expandStoppedMachines)
        XCTAssertTrue(restored.showMenuBarHardware)
        XCTAssertTrue(fixture.defaults.bool(forKey: "showMenuBar"))
    }

    func testResumeReattachesInstallerOnlyForTheSameSession() async throws {
        let vm = Fixture.local("Boot Linux", linux: true)
        let fixture = try await Fixture(machines: [vm])
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let iso = fixture.root.appending(path: "installer.iso")
        try Data().write(to: iso)
        await fixture.tart.endNextSession(.suspended)
        workspace.start(vm, iso: iso)
        await workspace.activities.first?.task?.value
        let suspended = try XCTUnwrap(workspace.selected)
        XCTAssertEqual(suspended.state, .suspended)
        XCTAssertEqual(workspace.installer(for: suspended), iso)
        let replacement = Fixture.local(vm.name, state: .suspended, linux: true, directory: "other")
        XCTAssertNil(workspace.installer(for: replacement))
        await fixture.tart.endNextSession(.stopped)
        workspace.start(suspended)
        await workspace.activities.first?.task?.value
        let actions = await fixture.tart.actions
        XCTAssertEqual(actions.last, .run(suspended, mode: .window, options: RunOptions(), iso: iso))
        XCTAssertEqual(workspace.selected?.state, .stopped)
        XCTAssertNil(workspace.installer(for: suspended))
    }

    func testCheckingAnUnavailableTartPathExplainsHowToRecover() async throws {
        let fixture = try await Fixture(machines: [], installed: false)
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let path = fixture.root.appending(path: "missing/tart").path
        workspace.setExecutable(path)
        XCTAssertFalse(workspace.available)
        XCTAssertNil(workspace.client.executable)
        XCTAssertEqual(workspace.customPath, path)
        XCTAssertTrue(workspace.toasts.pending.contains { $0.message.contains("choose an existing copy") })
    }

    func testOpenRequiresOneLocalFileAndNeverRunsWithoutConfirmation() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let iso = fixture.root.appending(path: "Install.ISO")
        let archive = fixture.root.appending(path: "My Machine.tvm")
        XCTAssertFalse(workspace.reviewFiles([URL(string: "https://example.org/test.iso")!]))
        XCTAssertFalse(workspace.reviewFiles([archive, iso]))
        XCTAssertFalse(workspace.reviewFiles([fixture.root.appending(path: "other.zip")]))
        XCTAssertTrue(workspace.reviewFiles([iso]))
        XCTAssertFalse(workspace.reviewFiles([archive]))
        guard case .file(let selected) = workspace.sheet else { return XCTFail("Missing file sheet") }
        XCTAssertEqual(selected, iso)
        let actions = await fixture.tart.executed
        XCTAssertEqual(actions, [.version])
    }

    func testCreateAndStartBootsOnlyTheNewLinuxMachine() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let iso = fixture.root.appending(path: "test installer.iso")
        try Data().write(to: iso)
        workspace.defaultMode = .headless
        let command = TartCommand.create("Test Linux", installer: .linux, diskGB: 40)
        let creation = try XCTUnwrap(workspace.perform(command, startWithISO: iso))
        await creation.task?.value
        let launch = try XCTUnwrap(workspace.activities.first(where: \.isSession))
        await launch.task?.value
        let created = try XCTUnwrap(workspace.selected)
        XCTAssertEqual(created.name, "Test Linux")
        let actions = await fixture.tart.actions
        XCTAssertEqual(actions, [command, .run(created, mode: .window, options: RunOptions(), iso: iso)])
    }

    func testSearchNeverTargetsAHiddenVM() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        workspace.query = "ubuntu"
        XCTAssertEqual(workspace.selected?.name, "Ubuntu Server")
        workspace.query = "no results"
        XCTAssertNil(workspace.selected)
        await workspace.refresh()
        XCTAssertNil(workspace.selection)
        workspace.query = ""
        XCTAssertEqual(workspace.selected, workspace.machines.first)
        let external = workspace.machines[1]
        XCTAssertFalse(workspace.canSuspend(external))
        XCTAssertNil(workspace.perform(.suspend(external)))
    }

    func testCloneReservesSourceAndDestinationUntilItFinishes() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let machine = try XCTUnwrap(workspace.selected)
        let copy = try XCTUnwrap(workspace.perform(.clone(.machine(machine), name: "Copy")))
        XCTAssertTrue(workspace.busy(machine))
        XCTAssertTrue(workspace.busy(Fixture.local("Copy")))
        XCTAssertNil(workspace.perform(.remove(machine)))
        XCTAssertNil(workspace.perform(.create("COPY", installer: .linux, diskGB: 1)))
        await copy.task?.value
        XCTAssertFalse(workspace.busy(machine))
        XCTAssertEqual(copy.phase, .completed)
        let actions = await fixture.tart.actions
        XCTAssertEqual(actions, [.clone(.machine(machine), name: "Copy")])
    }

    func testReplacementWhileNamingACopyCannotBecomeItsSource() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let original = try XCTUnwrap(workspace.selected)
        await fixture.tart.setMachines([Fixture.local(original.name, directory: "other")])
        await workspace.refresh()
        let copy = try XCTUnwrap(workspace.perform(.clone(.machine(original), name: "Copy")))
        await copy.task?.value
        XCTAssertEqual(copy.phase, .failed)
        let actions = await fixture.tart.actions
        XCTAssertTrue(actions.isEmpty)
    }

    func testPreservesSelectionAndRowsOnErrorThenSelectsAfterRemoval() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let selected = workspace.machines[3]
        workspace.select(selected.id)
        workspace.query = "linux"
        XCTAssertEqual(workspace.visible.count, 2)
        await fixture.tart.failRefresh(TartError("Unavailable"))
        await workspace.refresh()
        XCTAssertEqual(workspace.selected, selected)
        XCTAssertFalse(workspace.available)
        XCTAssertNil(workspace.perform(.remove(selected)))
        await fixture.tart.failRefresh(nil)
        await workspace.refresh()
        let removal = try XCTUnwrap(workspace.perform(.remove(selected)))
        await removal.task?.value
        XCTAssertTrue(workspace.available)
        XCTAssertFalse(workspace.machines.contains(selected))
        XCTAssertNotNil(workspace.selected)
    }

    func testRechecksStaleActionAndNeverDeletesAReplacement() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let selected = try XCTUnwrap(workspace.selected)
        await fixture.tart.setMachines([Fixture.local(selected.name, directory: "replacement")])
        let removal = try XCTUnwrap(workspace.perform(.remove(selected)))
        await removal.task?.value
        XCTAssertEqual(removal.phase, .failed)
        let actions = await fixture.tart.executed
        XCTAssertFalse(actions.contains(.remove(selected)))
        XCTAssertEqual(workspace.selected?.directoryID, "replacement")
    }

    func testShareEditsFollowTheFolderAcrossRemovalAndIgnoreLateWrites() {
        let first = SharedFolder(url: URL(filePath: "/first"))
        let second = SharedFolder(url: URL(filePath: "/second"))
        var folders = [first, second]
        let shares = Binding(get: { folders }, set: { folders = $0 })
        let firstFields = shares.binding(for: first)
        let secondFields = shares.binding(for: second)
        firstFields.name.wrappedValue = "invalid:name"
        XCTAssertEqual(folders.first?.name, "invalid:name")
        folders.removeFirst()
        firstFields.name.wrappedValue = "late edit"
        firstFields.readOnly.wrappedValue = false
        XCTAssertEqual(folders, [second])
        secondFields.name.wrappedValue = "Renamed"
        XCTAssertEqual(folders.first?.name, "Renamed")
        folders.removeAll()
        XCTAssertEqual(secondFields.wrappedValue.id, second.id)
        secondFields.name.wrappedValue = "Another late edit"
        XCTAssertTrue(folders.isEmpty)
    }

    func testSharedFoldersSurviveRenameOnlyAndAreIsolatedByLibrary() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let vm = try XCTUnwrap(workspace.selected)
        let hardware = try XCTUnwrap(vm.hardware)
        var profile = RunOptions()
        profile.shares = [SharedFolder(url: fixture.root)]
        try await workspace.save(vm, hardware: hardware, diskGB: vm.diskGB, options: profile)
        let restored = try Workspace(client: fixture.tart, store: fixture.store, defaults: fixture.defaults)
        XCTAssertEqual(restored.options(for: Fixture.local("Renamed", directory: vm.directoryID)), profile)
        XCTAssertEqual(restored.options(for: Fixture.local(vm.name, directory: "replacement")), RunOptions())
        let other = try ProfileStore(url: fixture.root.appending(path: "test.sqlite"),
                                     library: Library(home: fixture.root.appending(path: "other")))
        XCTAssertTrue(try other.load().isEmpty)
        let removal = try XCTUnwrap(workspace.perform(.remove(vm)))
        await removal.task?.value
        XCTAssertTrue(try fixture.store.load().isEmpty)
    }

    func testFailedHardwareUpdateDoesNotPersistShares() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let vm = try XCTUnwrap(workspace.selected)
        var hardware = try XCTUnwrap(vm.hardware)
        hardware.cores += 1
        var options = RunOptions()
        options.shares = [SharedFolder(url: fixture.root)]
        await fixture.tart.failAction()
        do {
            try await workspace.save(vm, hardware: hardware, diskGB: vm.diskGB, options: options)
            XCTFail("Expected Tart to fail")
        } catch {
            XCTAssertEqual(workspace.options(for: vm), RunOptions())
            XCTAssertNil(workspace.saving)
        }
    }

    func testCancellationReleasesActivity() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let transfer = try XCTUnwrap(workspace.perform(.pull("ghcr.io/test/base:latest")))
        XCTAssertTrue(workspace.hasActiveWork)
        XCTAssertNil(workspace.perform(.pull("ghcr.io/test/base:latest")))
        XCTAssertNil(workspace.perform(.clone(.image("ghcr.io/test/base:latest"), name: "New VM")))
        await fixture.tart.setMachines([Fixture.local("External change")])
        transfer.task?.cancel()
        await transfer.task?.value
        XCTAssertEqual(transfer.phase, .cancelled)
        XCTAssertEqual(workspace.selected?.name, "External change")
        XCTAssertFalse(workspace.hasActiveWork)
        workspace.clearFinished()
        XCTAssertTrue(workspace.activities.isEmpty)
    }

    func testUntaggedPullReservesAndSelectsTheLatestTag() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let image = try XCTUnwrap(workspace.machines.first { !$0.isLocal })
        let repository = String(image.name.dropLast(":latest".count))
        let pull = try XCTUnwrap(workspace.perform(.pull(repository)))
        XCTAssertTrue(workspace.busy(image))
        XCTAssertNil(workspace.perform(.pull(image.name)))
        XCTAssertNil(workspace.perform(.clone(.image(image.name), name: "New VM")))
        await pull.task?.value
        XCTAssertEqual(pull.phase, .completed)
        XCTAssertEqual(workspace.selected, image)
    }
}
