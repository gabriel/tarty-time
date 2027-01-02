import Foundation

/// Keep the CLI and the forms on the same release policy, based on the
/// behavior of each Tart command.
public struct TartVersion: Comparable, CustomStringConvertible, Sendable {
    private let major: Int
    private let minor: Int
    private let patch: Int

    private init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init(_ output: String) throws {
        var text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("tart ") || text.hasPrefix("Tart ") { text.removeFirst(5) }
        if text.hasPrefix("v") { text.removeFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let major = Int(parts[0]), let minor = Int(parts[1]), let patch = Int(parts[2]) else {
            throw TartError("Couldn’t identify a stable Tart release from “tart --version”. Choose a released copy of Tart 2.x in Settings → Tart.")
        }
        self.init(major, minor, patch)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    // 2.6.1 first distinguished disk capacity from allocated size in list.
    private static let minimum = Self(2, 6, 1)
    private static let management = Self(2, 40, 0)
    private static let recommended = Self(2, 43, 0)

    // Before 2.41, set cleared displayRefit unless explicitly supplied.
    var needsExplicitDisplayRefit: Bool { self < Self(2, 41, 0) }

    // Older Tart releases can round a directory's birth time when opening
    // a VM. That would detach its saved network settings and shared folders.
    public var readOnlyReason: String? {
        guard self >= Self.minimum, self < Self.management else { return nil }
        return "This library is read-only with Tart \(self) to protect saved VM settings. Choose Tart \(Self.management) or later in the 2.x series to manage VMs."
    }

    public var notice: String? {
        if let issue = incompatibility(for: .list) { return issue }
        if let readOnlyReason { return readOnlyReason }
        guard self < Self.recommended else { return nil }
        return "Some actions require a newer Tart. Update to Tart \(Self.recommended) or later in the 2.x series for all features."
    }

    public func incompatibility(for command: TartCommand) -> String? {
        if command == .version { return nil }
        guard major == Self.minimum.major, self >= Self.minimum else {
            return "TartyTime doesn’t support Tart \(self). Choose Tart \(Self.recommended) in Settings → Tart, or check for a TartyTime update."
        }
        if command != .list, let readOnlyReason { return readOnlyReason }
        func require(_ release: Self, _ reason: String) -> String? {
            guard self < release else { return nil }
            return "\(reason) requires Tart \(release) or later. Update Tart \(self) or choose another copy in Settings → Tart."
        }

        // set rewrites the entire configuration. run and clone can also
        // rewrite it when Tart needs to generate a different MAC address.
        func preserveConfiguration(_ hardware: Hardware?) -> String? {
            if hardware?.display.pixelsPerInch != nil {
                return require(Self(2, 43, 0), "Preserving display pixel density")
            }
            if hardware?.hasMachineIdentifier == true {
                return require(Self(2, 42, 0), "Preserving Linux machine identifiers")
            }
            return nil
        }

        switch command {
        // These releases first refused to replace a destination that appeared
        // while the command was working. The app never passes --overwrite.
        case .clone(let source, _):
            if let issue = require(Self(2, 40, 1), "Cloning without overwriting an existing VM") { return issue }
            if case .machine(let machine) = source { return preserveConfiguration(machine.hardware) }
            return nil
        case .importArchive:
            return require(Self(2, 42, 0), "Importing without overwriting an existing VM")
        case .create:
            return require(Self(2, 43, 0), "Creating without overwriting an existing VM")
        case .rename:
            return require(Self(2, 42, 0), "Preventing a rename while a VM starts")
        case let .configure(machine, hardware, _):
            return preserveConfiguration(machine.hardware) ?? preserveConfiguration(hardware)
        case let .run(machine, _, options, _):
            if #unavailable(macOS 26), options.hostOnlyNetwork && self >= Self(2, 40, 1) {
                return "Host-only networking with Tart \(self) requires macOS 26 or later."
            }
            if machine.hardware?.system == "Linux", options.suspendable || machine.state == .suspended {
                if let issue = require(Self(2, 42, 0), "Suspending or resuming Linux VMs") { return issue }
                if machine.hardware?.hasMachineIdentifier == false {
                    return "Tart can’t suspend or resume this Linux VM because it has no machine identifier."
                }
            }
            return preserveConfiguration(machine.hardware)
        case .suspend(let machine) where machine.hardware?.system == "Linux":
            return require(Self(2, 42, 0), "Suspending Linux VMs")
        case .version, .list, .pull, .exportArchive, .stop, .suspend, .remove, .ip, .checkAgent:
            return nil
        }
    }
}
