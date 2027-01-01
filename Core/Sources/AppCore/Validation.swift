import Foundation
import Network
import RegexBuilder
import Virtualization

public enum Validation {
    public static let memoryRangeMB = Int(VZVirtualMachineConfiguration.minimumAllowedMemorySize / 1_048_576)
        ... Int(VZVirtualMachineConfiguration.maximumAllowedMemorySize / 1_048_576)

    static func isComponent(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") &&
            name.rangeOfCharacter(from: .controlCharacters) == nil
    }

    public static func newName(_ name: String, in machines: [Machine] = []) throws {
        guard isComponent(name), !name.hasPrefix("."), !name.hasPrefix("-"),
              !name.contains(":"), name.utf8.count <= 255,
              name == name.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw TartError("Use a name without slashes, colons, or leading dots, dashes or spaces.")
        }
        if machines.contains(where: { $0.isLocal && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            throw TartError("A virtual machine named “\(name)” already exists.")
        }
    }

    public static func image(_ reference: String) throws {
        let component = /[A-Za-z0-9]+(?:[._-][A-Za-z0-9]+)*/
        let image = Regex {
            /[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*(?::([0-9]+))?/
            OneOrMore {
                "/"
                component
            }
            Optionally {
                ChoiceOf {
                    Regex {
                        ":"
                        component
                    }
                    /@sha256:[a-fA-F0-9]{64}/
                }
            }
        }
        guard let match = reference.wholeMatch(of: image),
              match.1.map({ (UInt16($0) ?? 0) > 0 }) ?? true else {
            throw TartError("Enter a Tart image such as ghcr.io/cirruslabs/ubuntu:latest.")
        }
    }

    public static func user(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-") &&
            name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }

    public static func linuxISO(_ url: URL) throws {
        guard !url.path.contains(":") else {
            throw TartError("Select an ISO without colons in its path.")
        }
        try checkFile(url, type: "iso")
    }

    public static func checkFile(_ url: URL, type: String) throws {
        // URL caches resource values. The selection can change on disk while
        // the sheet is open, so check the current directory entry each time.
        var info = stat()
        guard url.isFileURL, url.pathExtension.lowercased() == type,
              lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              FileManager.default.isReadableFile(atPath: url.path) else {
            throw TartError("Choose a readable .\(type) file on this Mac.")
        }
    }
}

public struct SSHConnection: Equatable, Sendable {
    public let address: String
    public let user: String

    public init?(address: String, user: String) {
        guard Validation.user(user), address.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }),
              IPv4Address(address) != nil || IPv6Address(address) != nil else { return nil }
        self.user = user
        self.address = address
    }

    public var command: String { "ssh \(user)@\(address)" }

    public var url: URL? {
        let host = address.contains(":") ? "[\(address)]" : address
        return URL(string: "ssh://\(user)@\(host)")
    }
}

public struct SharedFolder: Identifiable, Equatable, Codable, Sendable {
    public let url: URL
    public var name: String
    public var readOnly: Bool
    public var id: URL { url }

    public init(url: URL, name: String? = nil, readOnly: Bool = true) {
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.readOnly = readOnly
    }
}

public struct RunOptions: Codable, Equatable, Sendable {
    public var shares: [SharedFolder] = []
    public var clipboard = true
    public var audio = true
    public var suspendable = false
    public var hostOnlyNetwork = false
    public var sshUser = ""

    public init() {}

    /// Keep the audio preference for when the user turns suspension off.
    public var playsAudio: Bool { audio && !suspendable }

    public func validate() throws {
        if !sshUser.isEmpty && !Validation.user(sshUser) {
            throw TartError("Use letters, numbers, dashes, periods or underscores in the SSH user.")
        }
        var names = Set<String>()
        for folder in shares {
            guard folder.url.isFileURL, !folder.url.path.contains(":"),
                  Validation.isComponent(folder.name), !folder.name.contains(":"),
                  !folder.name.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw TartError("Each shared folder needs a name without slashes. Tart does not support colons in shared folder names or paths.")
            }
            guard names.insert(folder.name.lowercased()).inserted else {
                throw TartError("Give each shared folder a different name.")
            }
        }
    }

    func arguments() throws -> [String] {
        try validate()
        var arguments: [String] = []
        if !clipboard { arguments.append("--no-clipboard") }
        if !playsAudio { arguments.append("--no-audio") }
        if suspendable { arguments.append("--suspendable") }
        if hostOnlyNetwork { arguments.append("--net-host") }
        for share in shares {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: share.url.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw TartError("The shared folder “\(share.name)” is unavailable. Check its location in Configure.")
            }
            arguments.append("--dir=\(share.name):\(share.url.path)" + (share.readOnly ? ":ro" : ""))
        }
        return arguments
    }
}
