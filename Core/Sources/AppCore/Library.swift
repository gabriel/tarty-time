import Foundation
import Virtualization

public struct TartError: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum Source: String, Codable, Sendable {
    case local, oci
}

public enum MachineState: String, Sendable {
    case running, stopped, suspended, unknown

    public var title: String { rawValue.capitalized }
}

public struct MachineID: Hashable, Codable, Sendable {
    public let source: Source
    public let name: String

    public init(_ name: String, source: Source = .local) {
        self.name = name
        self.source = source
    }
}

public struct Machine: Identifiable, Equatable, Sendable {
    public let id: MachineID
    public let state: MachineState
    public let diskGB: Int?
    public let allocatedGB: Int?
    public let accessed: Date?
    public let hardware: Hardware?
    /// Identifies the VM directory across a rename. Never apply shares by VM name alone.
    public let directoryID: String?

    public var name: String { id.name }
    public var isLocal: Bool { id.source == .local }
    public var isRunning: Bool { isLocal && state == .running }
    public var canStart: Bool { isLocal && (state == .stopped || state == .suspended) }
    public var canEdit: Bool { isLocal && state == .stopped && hardware != nil }
    public var canRemove: Bool { state == .stopped }
    public var title: String { isLocal ? name : ImageReference(name).title }

    public init(
        id: MachineID, state: MachineState, diskGB: Int?, allocatedGB: Int?,
        accessed: Date? = nil, hardware: Hardware? = nil, directoryID: String? = nil
    ) {
        self.id = id
        self.state = state
        self.diskGB = diskGB
        self.allocatedGB = allocatedGB
        self.accessed = accessed
        self.hardware = hardware
        self.directoryID = directoryID
    }

    public func matches(_ query: String) -> Bool {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return search.isEmpty || [name, hardware?.system, isLocal ? state.title : "OCI Image"]
            .compactMap { $0 }.contains { $0.localizedStandardContains(search) }
    }
}

public struct ImageReference: Equatable, Sendable {
    public let text: String

    public init(_ text: String) { self.text = text }

    /// Tart lists an implicit tag as ":latest". A registry port isn't a tag.
    public var id: MachineID {
        let component = text.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        let explicit = component.contains(":") || component.contains("@")
        return MachineID(explicit ? text : text + ":latest", source: .oci)
    }

    public var title: String {
        let component = text.split(separator: "/").last ?? Substring(text)
        return String(component.prefix { $0 != ":" && $0 != "@" })
    }

    public var version: String {
        if let digest = text.split(separator: "@").dropFirst().first {
            return String(digest.prefix(19))
        }
        let component = text.split(separator: "/").last ?? Substring(text)
        return component.split(separator: ":").dropFirst().first.map(String.init) ?? "latest"
    }

    public var registry: String { String(text.prefix { $0 != "/" }) }
}

public struct Display: Decodable, Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var unit: String?
    public var pixelsPerInch: Int?

    public init(width: Int, height: Int, unit: String? = nil, pixelsPerInch: Int? = nil) {
        self.width = width
        self.height = height
        self.unit = unit
        self.pixelsPerInch = pixelsPerInch
    }

    public var argument: String {
        "\(width)x\(height)" + (unit ?? "") + (pixelsPerInch.map { "@\($0)" } ?? "")
    }
}

public struct Hardware: Equatable, Sendable {
    private var minimumCores = VZVirtualMachineConfiguration.minimumAllowedCPUCount
    private var minimumMemoryMB = Int(VZVirtualMachineConfiguration.minimumAllowedMemorySize / 1_048_576)

    public var coreRange: ClosedRange<Int> {
        // A larger imported VM can keep its original count up to the framework limit.
        let count = max(cores, ProcessInfo.processInfo.processorCount)
        let limit = min(count, VZVirtualMachineConfiguration.maximumAllowedCPUCount)
        return minimumCores...max(minimumCores, limit)
    }

    public var memoryRangeMB: ClosedRange<Int> {
        let limit = Int(VZVirtualMachineConfiguration.maximumAllowedMemorySize / 1_048_576)
        return minimumMemoryMB...max(minimumMemoryMB, limit)
    }

    public let system: String
    public var cores: Int
    public var memoryMB: Int
    public var display: Display
    public var displayRefit: Bool
    public let macAddress: String
    public let diskFormat: String
    let hasMachineIdentifier: Bool

    public init(
        system: String, cores: Int, memoryMB: Int, display: Display,
        displayRefit: Bool = false, macAddress: String, diskFormat: String = "raw", hasMachineIdentifier: Bool = false
    ) {
        self.system = system
        self.cores = cores
        self.memoryMB = memoryMB
        self.display = display
        self.displayRefit = displayRefit
        self.macAddress = macAddress
        self.diskFormat = diskFormat
        self.hasMachineIdentifier = hasMachineIdentifier
    }

    /// Opening a VM through 'tart get' updates its access date. Read only these
    /// fields during refresh and let 'tart set' handle every configuration write.
    static func load(from directory: URL) throws -> Hardware {
        struct Configuration: Decodable {
            let version: Int?
            let os: String?
            let cpuCountMin: Int?
            let memorySizeMin: Int?
            let cpuCount: Int
            let memorySize: Int
            let macAddress: String
            let display: Display?
            let displayRefit: Bool?
            let diskFormat: String?
            let machineIdentifier: String?
        }

        let data = try Data(contentsOf: directory.appending(path: "config.json"))
        let config = try JSONDecoder().decode(Configuration.self, from: data)
        // This file is a read-only optimization, not the inventory contract.
        // Leave editing unavailable if Tart changes its schema or units.
        let display = config.display ?? Display(width: 1024, height: 768)
        guard config.version == nil || config.version == 1,
              config.cpuCount > 0, config.memorySize >= 1_048_576,
              config.diskFormat == nil || config.diskFormat == "raw" || config.diskFormat == "asif",
              display.width > 0, display.height > 0,
              display.unit == nil || display.unit == "px" || display.unit == "pt",
              display.pixelsPerInch.map({ $0 > 0 }) ?? true else {
            throw TartError("Unsupported Tart hardware configuration.")
        }
        let system: String = switch config.os?.lowercased() {
        case "linux": "Linux"
        case "darwin", "macos", nil: "macOS"
        default: throw TartError("Unsupported Tart guest operating system.")
        }
        var hardware = Hardware(
            system: system, cores: config.cpuCount, memoryMB: config.memorySize / 1_048_576,
            display: display, displayRefit: config.displayRefit ?? (system == "macOS"), macAddress: config.macAddress,
            diskFormat: config.diskFormat ?? "raw", hasMachineIdentifier: config.machineIdentifier != nil
        )
        // Tart records the restore image's requirements for macOS. Linux
        // configurations also contain these fields but permit smaller guests.
        if system == "macOS" {
            hardware.minimumCores = max(hardware.minimumCores, config.cpuCountMin ?? 0)
            if let bytes = config.memorySizeMin, bytes > 0 {
                hardware.minimumMemoryMB = max(hardware.minimumMemoryMB, (bytes - 1) / 1_048_576 + 1)
            }
        }
        return hardware
    }
}

public struct Library: Sendable {
    public let home: URL

    public init(home: URL) { self.home = home.standardizedFileURL }

    public static var current: Library {
        let custom = ProcessInfo.processInfo.environment["TART_HOME"]
        return Library(home: custom.map { URL(filePath: $0, directoryHint: .isDirectory) }
                       ?? URL.homeDirectory.appending(path: ".tart"))
    }

    public func directory(for id: MachineID) -> URL? {
        guard id.source == .local, Validation.isComponent(id.name) else { return nil }
        return home.appending(path: "vms").appending(component: id.name, directoryHint: .isDirectory)
    }

    public func decode(_ data: Data) throws -> [Machine] {
        let rows = try JSONDecoder().decode([ListRow].self, from: data)
        var seen = [MachineID: MachineState]()
        let machines: [Machine] = try rows.compactMap { row in
            guard let id = row.id else { return nil }
            if let previous = seen.updateValue(row.state, forKey: id) {
                guard previous == row.state else { throw TartError("Tart reported conflicting VM states. Refresh the library.") }
                return nil
            }
            if id.source == .local && !Validation.isComponent(id.name) {
                throw TartError("Tart returned an invalid local machine name.")
            }
            let directory = directory(for: id)
            let directoryID = directory.flatMap(Self.directoryID)
            return Machine(
                id: id, state: row.state, diskGB: row.disk, allocatedGB: row.size,
                accessed: row.accessed, hardware: directoryID == nil ? nil : directory.flatMap { try? Hardware.load(from: $0) },
                directoryID: directoryID
            )
        }
        guard rows.isEmpty || !machines.isEmpty else {
            throw TartError("Tart reported only unrecognized library sources. Check for a TartyTime update or choose another copy in Settings → Tart.")
        }
        return machines
    }

    static func directoryID(_ url: URL) -> String? {
        var details = stat()
        guard lstat(url.path, &details) == 0, details.st_mode & S_IFMT == S_IFDIR else { return nil }
        let birth = details.st_birthtimespec
        return "\(details.st_ino)-\(birth.tv_sec)-\(birth.tv_nsec)"
    }
}

private struct ListRow: Decodable {
    let id: MachineID?
    let state: MachineState
    let disk: Int?
    let size: Int?
    let accessed: Date?

    private enum CodingKeys: String, CodingKey {
        case name = "Name", source = "Source", state = "State", running = "Running"
        case disk = "Disk", size = "Size", accessed = "Accessed"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let source = try values.decode(String.self, forKey: .source)
        id = try Source(rawValue: source.lowercased()).map { source in
            MachineID(try values.decode(String.self, forKey: .name), source: source)
        }

        // Running is deprecated and false for both suspended and stopped VMs.
        // A missing, contradictory or new state must never authorize deletion.
        let running = try? values.decode(Bool.self, forKey: .running)
        if !values.contains(.state) {
            state = running == true ? .running : .unknown
        } else if let status = try? values.decode(String.self, forKey: .state),
                  let reported = MachineState(rawValue: status.lowercased()),
                  !values.contains(.running) || running == (reported == .running) {
            state = reported
        } else {
            state = .unknown
        }
        // ASIF disks may report an unavailable capacity while the guest owns the disk.
        func gigabytes(_ key: CodingKeys) -> Int? {
            if let value = try? values.decode(Int.self, forKey: key), value >= 0 { return value }
            guard let text = try? values.decode(String.self, forKey: key),
                  text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(text)
        }
        disk = gigabytes(.disk)
        size = gigabytes(.size)
        let timestamp = try? values.decode(String.self, forKey: .accessed)
        accessed = timestamp.flatMap {
            (try? Date($0, strategy: .iso8601)) ??
                (try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
    }
}
