import Foundation
import Testing
import Virtualization
@testable import AppCore

struct CommandTests {
    private var hardware: Hardware {
        Hardware(system: "Linux", cores: 4, memoryMB: 8192, display: Display(width: 1600, height: 900),
                 macAddress: "ab:12:cd:00:34:56")
    }

    private func vm(_ state: MachineState = .stopped) -> Machine {
        Machine(id: .init("Tester’s Mac $(echo)"), state: state, diskGB: 60, allocatedGB: 10, hardware: hardware)
    }

    @Test(arguments: ["", ".", "..", ".hidden", "demo/foo", "bad\nname", "--overwrite", "test ", "a:b"])
    func invalidName(_ name: String) {
        #expect(throws: TartError.self) { try Validation.newName(name) }
    }

    @Test func validatesSourcesAndNeverOverwrites() throws {
        let source = "ghcr.io/cirruslabs/ubuntu:latest"
        #expect(try TartCommand.clone(.image(source), name: "My Linux").arguments()
                == ["clone", "--", source, "My Linux"])
        #expect(try TartCommand.create("Mac", installer: .macOS(ipsw: nil), diskGB: 80).arguments()
                == ["create", "--disk-size", "80", "--from-ipsw=latest", "--", "Mac"])
        #expect(throws: TartError.self) { try TartCommand.pull("untagged").arguments() }
        #expect(throws: TartError.self) { try TartCommand.pull("https://host/VM").arguments() }
        #expect(throws: TartError.self) { try TartCommand.pull("host/../../local").arguments() }
        #expect(throws: TartError.self) { try Validation.newName(vm().name.lowercased(), in: [vm()]) }
    }

    @Test(arguments: [
        "registry/path/:latest", "registry:port/path", "registry:70000/path", "registry:/path",
        "host/a:b/c", "host/a::tag", "host/a:-bad", "host/a@digest", "host/a@sha256:",
        "host/a:tag@sha256:abc", "host/_image", "host/a//b", "host/a:tag:tag",
    ])
    func rejectsMalformedImageReferences(_ image: String) {
        #expect(throws: TartError.self) { try TartCommand.pull(image).arguments() }
        #expect(throws: TartError.self) { try TartCommand.clone(.image(image), name: "VM").arguments() }
    }

    @Test func acceptsPortsNestedPathsTagsAndDigests() throws {
        let repository = "registry-1.example.org:5000/team/my_vm"
        let tagged = repository + ":v2.1-beta_3"
        let digest = repository + "@sha256:" + String(repeating: "0123456789abcdef", count: 4)
        for image in [repository, tagged, digest] { try Validation.image(image) }
        #expect(CloneSource.image(repository).id == MachineID(repository + ":latest", source: .oci))
        #expect(CloneSource.image(tagged).id == MachineID(tagged, source: .oci))
        #expect(CloneSource.image(digest).id == MachineID(digest, source: .oci))
    }

    @Test func passesAnArgumentVectorAndChecksShares() throws {
        let temp = URL.temporaryDirectory.appending(path: "Test 'one' \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temp) }
        var options = RunOptions()
        options.audio = false
        options.hostOnlyNetwork = true
        options.shares = [SharedFolder(url: temp, name: "Work")]
        #expect(try TartCommand.run(vm(), mode: .headless, options: options).arguments() ==
                ["run", "--no-graphics", "--no-audio", "--net-host", "--dir=Work:\(temp.path):ro", "--", vm().name])
        options.shares.append(SharedFolder(url: temp, name: "work"))
        #expect(throws: TartError.self) { try options.validate() }
        options.shares = [SharedFolder(url: temp, name: "bad:rw")]
        #expect(throws: TartError.self) { try options.validate() }
        options.shares = [SharedFolder(url: temp.appending(path: "missing"))]
        #expect(throws: TartError.self) { try TartCommand.run(vm(), mode: .window, options: options).arguments() }
    }

    @Test func enforcesStateAndGrowOnlyDisk() throws {
        #expect(throws: TartError.self) { try TartCommand.stop(vm(.suspended)).arguments() }
        #expect(throws: TartError.self) { try TartCommand.remove(vm(.running)).arguments() }
        #expect(throws: TartError.self) { try TartCommand.rename(vm(.running), to: "other").arguments() }
        #expect(throws: TartError.self) { try TartCommand.clone(.machine(vm(.running)), name: "Copy").arguments() }
        #expect(throws: TartError.self) { try TartCommand.configure(vm(), hardware: hardware, diskGB: 59).arguments() }
        #expect(throws: TartError.self) { try TartCommand.configure(vm(.running), hardware: hardware, diskGB: 60).arguments() }
        var proposed = hardware
        proposed.memoryMB = 4096
        proposed.displayRefit = true
        #expect(try TartCommand.configure(vm(), hardware: proposed, diskGB: 80).arguments()
                == ["set", "--memory", "4096", "--display-refit", "--disk-size", "80", "--", vm().name])
    }

    @Test func rejectsMemoryOutsideTheVirtualizationLimits() throws {
        for size in [0, 1, Int.max] {
            var proposed = hardware
            proposed.memoryMB = size
            #expect(throws: TartError.self) {
                try TartCommand.configure(vm(), hardware: proposed, diskGB: 60).arguments()
            }
        }
    }

    @Test func oversizedImportedMachineCannotSaveAnotherUnsupportedCPUCount() throws {
        let limit = VZVirtualMachineConfiguration.maximumAllowedCPUCount
        var imported = hardware
        imported.cores = limit + 2
        let machine = Machine(id: .init("Imported"), state: .stopped, diskGB: 60, allocatedGB: 1, hardware: imported)
        var proposed = imported
        proposed.cores = limit + 1
        #expect(throws: TartError.self) {
            try TartCommand.configure(machine, hardware: proposed, diskGB: 60).arguments()
        }
        proposed.cores = limit
        _ = try TartCommand.configure(machine, hardware: proposed, diskGB: 60).arguments()
    }

    @Test func suspensionDisablesAudioWithoutChangingThePreference() throws {
        var options = RunOptions()
        options.suspendable = true
        #expect(!options.playsAudio)
        #expect(try options.arguments() == ["--no-audio", "--suspendable"])
        options.suspendable = false
        #expect(options.playsAudio)
        #expect(try options.arguments().isEmpty)
    }

    @Test func requiresRegularLocalArchiveAndRestoreFiles() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = root.appending(path: "Guest.TVM")
        let restore = root.appending(path: "macOS.IPSW")
        let commands: [TartCommand] = [
            .importArchive(archive, name: "Guest"),
            .create("Mac", installer: .macOS(ipsw: restore), diskGB: 50),
        ]
        for url in [archive, restore] { try Data().write(to: url) }
        for command in commands { _ = try command.arguments() }
        for url in [archive, restore] {
            try FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }
        for command in commands { #expect(throws: TartError.self) { try command.arguments() } }
    }

    @Test func sshUsesOnlyAddressesAndUsernames() throws {
        let target = try #require(SSHConnection(address: "192.0.2.11", user: "dev-one"))
        #expect(target.command == "ssh dev-one@192.0.2.11")
        #expect(target.url?.absoluteString == "ssh://dev-one@192.0.2.11")
        #expect(SSHConnection(address: "2001:db8::1", user: "me")?.url?.absoluteString == "ssh://me@[2001:db8::1]")
        #expect(SSHConnection(address: "192.0.2.11;id", user: "root") == nil)
        #expect(SSHConnection(address: "fe80::1%en0", user: "admin") == nil)
        #expect(SSHConnection(address: "192.0.2.11", user: "-oProxyCommand") == nil)
        #expect(SSHConnection(address: "example.org", user: "hello world") == nil)
    }

    @Test func isoMustBeARegularFileAndIsMountedReadOnly() throws {
        let folder = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).iso")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = folder.appending(path: "Arm installer.iso")
        try Data().write(to: image)
        #expect(throws: TartError.self) { try Validation.linuxISO(folder) }
        #expect(throws: TartError.self) { try Validation.linuxISO(folder.appending(path: "test:rw.iso")) }
        #expect(try TartCommand.run(vm(), mode: .window, options: RunOptions(), iso: image).arguments() ==
                ["run", "--disk=\(image.path):ro", "--", vm().name])
    }
}
