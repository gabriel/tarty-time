import Foundation
import Testing
@testable import AppCore

struct LibraryTests {
    private let library = Library(home: URL.temporaryDirectory.appending(path: UUID().uuidString))

    @Test func toleratesOlderAndAdditiveInventoryFields() throws {
        let rows = try library.decode(Data("""
        [
            {"Source":"local","Name":"Older","Disk":40,"Size":9,"SizeOnDisk":7,"Running":false,"State":"stopped"},
            {"Source":"OCI","Name":"host/base:latest","Disk":null,"Size":0,"Running":false,"State":"stopped"},
            {"Source":"local","Name":"Newer","Disk":"80","Size":"12","State":"SUSPENDED",
             "Accessed":"2026-12-18T13:30:24.123Z","Extra":{"new":true}},
            {"Source":"other","ID":123},
            {"Source":"local","Name":"Unavailable","Disk":-1,"Size":"2 GB","State":"running","Accessed":123}
        ]
        """.utf8))
        #expect(rows.map(\.name) == ["Older", "host/base:latest", "Newer", "Unavailable"])
        #expect(rows[0].diskGB == 40)
        #expect(rows[0].allocatedGB == 9)
        #expect(rows[0].accessed == nil)
        #expect(rows[1].diskGB == nil)
        #expect(rows[1].allocatedGB == 0)
        #expect(rows[2].diskGB == 80)
        #expect(rows[2].allocatedGB == 12)
        #expect(rows[2].state == .suspended)
        #expect(rows[2].accessed != nil)
        #expect(rows[3].diskGB == nil)
        #expect(rows[3].allocatedGB == nil)
        #expect(rows[3].accessed == nil)
        #expect(rows[3].isRunning)
    }

    @Test func ambiguousStatesNeverAuthorizeChanges() throws {
        let rows = try library.decode(Data("""
        [
            {"Source":"local","Name":"Missing","Running":false},
            {"Source":"local","Name":"Conflict","Running":true,"State":"stopped"},
            {"Source":"local","Name":"Future","State":"migrating","Running":true},
            {"Source":"local","Name":"Invalid","State":{"value":"stopped"},"Running":false},
            {"Source":"local","Name":"Invalid flag","State":"stopped","Running":1},
            {"Source":"OCI","Name":"host/base:latest","State":"unknown"}
        ]
        """.utf8))
        #expect(rows.count == 6)
        for row in rows {
            #expect(row.state == .unknown)
            #expect(!row.canStart && !row.canEdit && !row.canRemove && !row.isRunning)
            #expect(throws: TartError.self) { try TartCommand.remove(row).arguments() }
        }
        let conflict = Data("""
        [{"Source":"local","Name":"A","State":"stopped"},{"Source":"local","Name":"A","State":"running"}]
        """.utf8)
        #expect(throws: TartError.self) { try library.decode(conflict) }
        #expect(throws: TartError.self) { try library.decode(Data(#"[{"Source":"other"}]"#.utf8)) }
    }

    @Test func loadsTartJSONAndKeepsUnknownCapacitySeparateFromZero() throws {
        let machines = try library.decode(Data("""
        [
            {"Source":"local","Name":"Studio","Disk":100,"Size":0,"Accessed":"2026-12-18T13:30:24Z","Running":false,"State":"suspended"},
            {"Source":"local","Name":"Swift","Disk":"-","Size":64,"Running":true},
            {"Source":"OCI","Name":"ghcr.io/team/Studio@sha256:abcd","Disk":50,"Size":21,"State":"stopped"},
            {"Source":"local","Name":"Next","State":"future","Running":false}
        ]
        """.utf8))
        #expect(machines.count == 4)
        #expect(machines[0].state == .suspended)
        #expect(machines[0].canStart)
        #expect(!machines[0].canEdit)
        #expect(!machines[0].canRemove)
        #expect(machines[0].accessed != nil)
        #expect(machines[0].allocatedGB == 0)
        #expect(machines[1].diskGB == nil)
        #expect(machines[1].isRunning)
        #expect(machines[2].title == "Studio")
        #expect(!machines[2].canStart)
        #expect(machines[2].matches("team/Studio"))
        #expect(machines[3].state == .unknown)
        #expect(!machines[3].canRemove)
        #expect(!machines[3].canStart)
    }

    @Test func readsConfigurationsWithoutOpeningOrWritingVMs() throws {
        let dir = try #require(library.directory(for: MachineID("Test")))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: library.home) }
        let data = Data("""
        {"cpuCount":4,"memorySize":8589934592,"macAddress":"00:11:22:33:44:55","displayRefit":true,
         "display":{"width":2880,"height":1800,"unit":"px","pixelsPerInch":144}}
        """.utf8)
        let config = dir.appending(path: "config.json")
        try data.write(to: config)
        let list = Data(#"[{"Name":"Test","Source":"local","State":"stopped"}]"#.utf8)
        let machine = try #require(library.decode(list).first)
        let hardware = try #require(machine.hardware)
        #expect(machine.directoryID != nil)
        #expect(machine.matches("macos"))
        #expect(hardware.memoryMB == 8192)
        #expect(hardware.displayRefit)
        #expect(hardware.display.argument == "2880x1800px@144")
        #expect(try Data(contentsOf: config) == data)
        let newer = Data("""
        {"version":2,"cpuCount":4,"memorySize":8589934592,"macAddress":"00:11:22:33:44:55"}
        """.utf8)
        try newer.write(to: config)
        let unrecognized = try #require(library.decode(list).first)
        #expect(unrecognized.directoryID == machine.directoryID)
        #expect(unrecognized.hardware == nil)
        #expect(!unrecognized.canEdit)
        #expect(try Data(contentsOf: config) == newer)
        try Data("broken".utf8).write(to: config)
        #expect(try library.decode(list).first?.hardware == nil)
    }

    @Test func refusesAmbiguousLocalPathsAndDeduplicatesRows() throws {
        #expect(library.directory(for: .init("../a")) == nil)
        #expect(library.directory(for: .init("name", source: .oci)) == nil)
        let bad = Data(#"[{"Name":"..","Source":"local"}]"#.utf8)
        #expect(throws: TartError.self) { try library.decode(bad) }
        let duplicate = Data(#"[{"Name":"Test","Source":"local"},{"Name":"Test","Source":"local"}]"#.utf8)
        #expect(try library.decode(duplicate).count == 1)
    }

    @Test func restoreMinimumsApplyToMacGuestsButNotLinuxDefaults() throws {
        defer { try? FileManager.default.removeItem(at: library.home) }
        for os in ["darwin", "linux"] {
            let directory = try #require(library.directory(for: MachineID(os)))
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let config = """
            {"os":"\(os)","cpuCount":4,"cpuCountMin":2,"memorySize":8589934592,
             "memorySizeMin":4294967296,"macAddress":"00:11:22:33:44:55"}
            """
            try Data(config.utf8).write(to: directory.appending(path: "config.json"))
            let list = Data("""
            [{"Name":"\(os)","Source":"local","State":"stopped"}]
            """.utf8)
            let machine = try #require(library.decode(list).first)
            let current = try #require(machine.hardware)
            var proposed = current
            proposed.cores = 2
            proposed.memoryMB = 4096
            _ = try TartCommand.configure(machine, hardware: proposed, diskGB: nil).arguments()
            if os == "darwin" {
                proposed.cores = 1
                #expect(throws: TartError.self) {
                    try TartCommand.configure(machine, hardware: proposed, diskGB: nil).arguments()
                }
                proposed.cores = 2
                proposed.memoryMB = 4095
                #expect(throws: TartError.self) {
                    try TartCommand.configure(machine, hardware: proposed, diskGB: nil).arguments()
                }
            } else {
                proposed.cores = 1
                proposed.memoryMB = 512
                _ = try TartCommand.configure(machine, hardware: proposed, diskGB: nil).arguments()
            }
        }
    }

    @Test func splitsRegistryPortsTagsAndDigests() {
        let tagged = ImageReference("host:8080/group/ubuntu:24.04")
        #expect(tagged.title == "ubuntu")
        #expect(tagged.version == "24.04")
        #expect(tagged.registry == "host:8080")
        let image = ImageReference("ghcr.io/group/base@sha256:1234567890abcdef123456")
        #expect(image.title == "base")
        #expect(image.version == "sha256:1234567890ab")
    }
}
