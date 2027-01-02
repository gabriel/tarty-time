import Foundation

extension TartError {
    static let archiveExists = TartError("Choose a new filename so the existing archive is preserved.")
}

public enum RunMode: String, Sendable, CaseIterable {
    case window, headless
    public var title: String { self == .window ? "Window" : "Headless" }
}

public enum Installer: Equatable, Sendable {
    case linux
    case macOS(ipsw: URL?)
}

/// Keep the exact library selection while the naming sheet is open. A new
/// image reference, on the other hand, need not be in the local cache yet.
public enum CloneSource: Equatable, Sendable {
    case machine(Machine)
    case image(String)

    public var id: MachineID {
        switch self {
        case .machine(let machine): machine.id
        case .image(let reference): ImageReference(reference).id
        }
    }
}

public enum TartCommand: Equatable, Sendable {
    case version, list
    case create(String, installer: Installer, diskGB: Int)
    case clone(CloneSource, name: String)
    case pull(String)
    case importArchive(URL, name: String)
    case exportArchive(Machine, to: URL)
    case configure(Machine, hardware: Hardware, diskGB: Int?)
    case rename(Machine, to: String)
    case run(Machine, mode: RunMode, options: RunOptions, iso: URL? = nil)
    case stop(Machine)
    case suspend(Machine)
    case remove(Machine)
    case ip(Machine)
    case checkAgent(Machine)

    public var isTransfer: Bool {
        switch self {
        case .create, .clone, .pull, .importArchive, .exportArchive: true
        default: false
        }
    }

    var timeout: Duration? {
        switch self {
        case .run, .create, .clone, .pull, .importArchive, .exportArchive: nil
        case .stop, .suspend, .configure: .seconds(90)
        case .version, .ip, .checkAgent: .seconds(6)
        default: .seconds(30)
        }
    }

    /// Place option values before the argument terminator. A path, share or
    /// user-provided name never becomes a shell command or an overwrite flag.
    public func arguments(for version: TartVersion? = nil) throws -> [String] {
        if let issue = version?.incompatibility(for: self) { throw TartError(issue) }
        switch self {
        case .version:
            return ["--version"]
        case .list:
            return ["list", "--format", "json"]
        case let .create(name, installer, diskGB):
            try Validation.newName(name)
            guard (1...65535).contains(diskGB) else { throw TartError("Enter a valid disk size in GB.") }
            var args = ["create", "--disk-size", String(diskGB)]
            switch installer {
            case .linux: args.append("--linux")
            case .macOS(let ipsw):
                if let ipsw { try Validation.checkFile(ipsw, type: "ipsw") }
                args.append("--from-ipsw=\(ipsw?.path ?? "latest")")
            }
            return args + ["--", name]
        case let .clone(source, name):
            try Validation.newName(name)
            if case .machine(let machine) = source, machine.isLocal {
                try Self.require(machine, .stopped)
            } else {
                try Validation.image(source.id.name)
            }
            return ["clone", "--", source.id.name, name]
        case .pull(let image):
            try Validation.image(image)
            return ["pull", "--", image]
        case let .importArchive(url, name):
            try Validation.newName(name)
            try Validation.checkFile(url, type: "tvm")
            return ["import", "--", url.path, name]
        case let .exportArchive(machine, url):
            try Self.require(machine, .stopped)
            guard url.isFileURL, url.pathExtension.lowercased() == "tvm" else {
                throw TartError("Choose a .tvm file for the archive.")
            }
            var info = stat()
            guard lstat(url.path, &info) != 0 else { throw TartError.archiveExists }
            guard errno == ENOENT else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return ["export", "--", machine.name, url.path]
        case let .configure(machine, hardware, diskGB):
            try Self.require(machine, .stopped)
            guard let current = machine.hardware else { throw TartError("Couldn’t read the VM configuration.") }
            var args = ["set"]
            if current.cores != hardware.cores {
                let range = current.coreRange
                guard range.contains(hardware.cores) else {
                    throw TartError("Choose between \(range.lowerBound) and \(range.upperBound) CPU cores.")
                }
                args += ["--cpu", String(hardware.cores)]
            }
            if current.memoryMB != hardware.memoryMB {
                let range = current.memoryRangeMB
                guard range.contains(hardware.memoryMB) else {
                    throw TartError("Enter a memory size between \(range.lowerBound) and \(range.upperBound) MB.")
                }
                args += ["--memory", String(hardware.memoryMB)]
            }
            if current.display != hardware.display {
                guard (1...65535).contains(hardware.display.width),
                      (1...65535).contains(hardware.display.height) else {
                    throw TartError("Enter a valid display width and height.")
                }
                args += ["--display", hardware.display.argument]
            }
            if current.displayRefit != hardware.displayRefit || version?.needsExplicitDisplayRefit == true {
                args.append(hardware.displayRefit ? "--display-refit" : "--no-display-refit")
            }
            if diskGB != machine.diskGB {
                guard let diskGB, let previous = machine.diskGB, diskGB > previous, diskGB <= 65535 else {
                    throw TartError("Tart can increase disk capacity, but it can’t shrink a disk.")
                }
                args += ["--disk-size", String(diskGB)]
            }
            return args + ["--", machine.name]
        case let .rename(machine, newName):
            try Self.require(machine, .stopped)
            try Validation.newName(newName)
            return ["rename", "--", machine.name, newName]
        case let .run(machine, mode, options, iso):
            try Self.require(machine, .stopped, .suspended)
            var args = ["run"]
            if mode == .headless { args.append("--no-graphics") }
            if let iso {
                guard machine.hardware?.system == "Linux" else {
                    throw TartError("An installer ISO can only start a Linux virtual machine.")
                }
                try Validation.linuxISO(iso)
                args.append("--disk=\(iso.path):ro")
            }
            return try args + options.arguments() + ["--", machine.name]
        case .stop(let machine):
            // 'tart stop' on a suspended machine destroys the saved state.
            try Self.require(machine, .running)
            return ["stop", "--", machine.name]
        case .suspend(let machine):
            try Self.require(machine, .running)
            return ["suspend", "--", machine.name]
        case .remove(let machine):
            guard machine.canRemove else { throw TartError("Shut down the virtual machine before deleting it.") }
            try Self.validate(machine.id)
            return ["delete", "--", machine.name]
        case .ip(let machine):
            try Self.require(machine, .running)
            return ["ip", "--", machine.name]
        case .checkAgent(let machine):
            try Self.require(machine, .running)
            return ["exec", "--", machine.name, "/bin/echo", "connected"]
        }
    }

    private static func validate(_ id: MachineID) throws {
        if id.source == .oci {
            try Validation.image(id.name)
        } else if !Validation.isComponent(id.name) {
            throw TartError("Invalid local virtual machine name.")
        }
    }

    private static func require(_ machine: Machine, _ states: MachineState...) throws {
        try validate(machine.id)
        guard machine.isLocal, states.contains(machine.state) else {
            throw TartError("This action is unavailable for “\(machine.title)” in its current state.")
        }
    }

}
