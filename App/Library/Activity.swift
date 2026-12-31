import AppCore
import Foundation
import Observation

@Observable @MainActor
final class Activity: Identifiable {
    enum Phase { case working, completed, failed, cancelled }

    let id = UUID()
    let title: String
    let start = Date()
    let machineID: MachineID?
    let destination: MachineID?
    let directoryID: String?
    let isSession: Bool
    let isTransfer: Bool
    let suspendable: Bool
    var phase = Phase.working
    var message = ""
    @ObservationIgnored var task: Task<Void, Never>?

    init(_ command: TartCommand) {
        title = command.title
        machineID = command.sourceID
        destination = command.destination
        directoryID = command.subject?.directoryID
        isTransfer = command.isTransfer
        if case let .run(vm, _, options, _) = command {
            isSession = true
            suspendable = options.suspendable || vm.state == .suspended
        } else {
            isSession = false
            suspendable = false
        }
    }

    var isPending: Bool { phase == .working }

    /// A transfer can expose a partially-created VM in Tart's inventory.
    /// Reserve both its origin and its destination until the child exits.
    func involves(_ id: MachineID) -> Bool {
        guard isPending else { return false }
        if machineID == id || destination == id { return true }
        guard id.source == .local, let destination, destination.source == .local else { return false }
        return destination.name.caseInsensitiveCompare(id.name) == .orderedSame
    }
}

extension TartCommand {
    var sourceID: MachineID? {
        if case .clone(let source, _) = self { return source.id }
        return subject?.id
    }

    var subject: Machine? {
        switch self {
        case let .clone(.machine(vm), _): vm
        case let .configure(vm, _, _), let .rename(vm, _), let .run(vm, _, _, _),
             let .exportArchive(vm, _), let .remove(vm), let .stop(vm), let .suspend(vm),
             let .ip(vm), let .checkAgent(vm): vm
        default: nil
        }
    }

    var destination: MachineID? {
        switch self {
        case let .create(name, _, _), let .clone(_, name), let .importArchive(_, name), let .rename(_, name):
            MachineID(name)
        case .pull(let image): MachineID(image, source: .oci)
        default: nil
        }
    }

    var title: String {
        switch self {
        case .version: "Check Tart version"
        case .list: "Refresh library"
        case let .create(name, _, _): "Create \(name)"
        case let .clone(_, name): "Clone into \(name)"
        case let .importArchive(_, name): "Import \(name)"
        case .pull(let image): "Pull \(ImageReference(image).title)"
        case let .exportArchive(vm, _): "Export \(vm.title)"
        case let .configure(vm, _, _): "Configure \(vm.title)"
        case let .rename(vm, name): "Rename \(vm.title) to \(name)"
        case let .run(vm, mode, _, _):
            "\(vm.state == .suspended ? "Resume" : "Start") \(vm.title)\(mode == .headless ? " headless" : "")"
        case .stop(let vm): "Stop \(vm.title)"
        case .suspend(let vm): "Suspend \(vm.title)"
        case .remove(let vm): "\(vm.isLocal ? "Delete" : "Remove") \(vm.title)"
        case .ip(let vm): "Find IP address for \(vm.title)"
        case .checkAgent(let vm): "Check guest agent for \(vm.title)"
        }
    }
}
