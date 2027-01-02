import AppCore
import Foundation
import Observation
import ToastUI

enum LibrarySheet: Identifiable {
    case new, file(URL), pull, clone(Machine), configure(Machine), rename(Machine)
    var id: String {
        switch self {
        case .new: "new"
        case .file: "file"
        case .pull: "pull"
        case .clone: "clone"
        case .configure: "configure"
        case .rename: "rename"
        }
    }
}

enum Confirmation {
    case stop(Machine), remove(Machine)
}

@MainActor @Observable
final class Workspace {
    private(set) var client: any TartServing
    private(set) var machines: [Machine] = []
    private(set) var version: TartVersion?
    private(set) var refreshing = false
    private(set) var loaded = false
    private(set) var libraryError: String?
    private(set) var activities: [Activity] = []
    private(set) var saving: MachineID?
    let homebrew: Homebrew?
    private(set) var installStatus: String?
    private var profiles: [String: RunOptions]
    // Installer disks belong to one boot session, including its suspensions.
    // Never carry them into a cold start or another machine with the same name.
    private var media: [String: URL] = [:]
    private let store: ProfileStore
    private let defaults: UserDefaults
    @ObservationIgnored private var request = 0
    let toasts = ToastCenter()

    var query = "" {
        didSet { if query != oldValue { reconcileSelection() } }
    }
    var selection: MachineID? {
        didSet {
            if let selection, oldValue != selection {
                defaults.set(try? JSONEncoder().encode(selection), forKey: "lastSelection")
            }
        }
    }
    var sheet: LibrarySheet?
    var confirmation: Confirmation?
    var showActivity = false

    var defaultMode: RunMode {
        didSet { defaults.set(defaultMode.rawValue, forKey: "runMode") }
    }
    var sshUser: String {
        didSet { defaults.set(sshUser, forKey: "sshUser") }
    }
    var refreshSeconds: Int {
        didSet { defaults.set(refreshSeconds, forKey: "refreshSeconds") }
    }
    var showMenuBar: Bool {
        didSet { defaults.set(showMenuBar, forKey: "showMenuBar") }
    }
    var expandStoppedMachines: Bool {
        didSet { defaults.set(expandStoppedMachines, forKey: "menuBar.expandStopped") }
    }
    var showMenuBarHardware: Bool {
        didSet { defaults.set(showMenuBarHardware, forKey: "menuBar.showHardware") }
    }

    init(client: any TartServing, store: ProfileStore, defaults: UserDefaults, homebrew: Homebrew? = nil) throws {
        self.client = client
        self.store = store
        self.defaults = defaults
        self.homebrew = homebrew
        profiles = try store.load()
        defaultMode = RunMode(rawValue: defaults.string(forKey: "runMode") ?? "") ?? .window
        sshUser = defaults.string(forKey: "sshUser") ?? "admin"
        refreshSeconds = defaults.object(forKey: "refreshSeconds") as? Int ?? 10
        showMenuBar = defaults.bool(forKey: "showMenuBar")
        expandStoppedMachines = defaults.object(forKey: "menuBar.expandStopped") as? Bool ?? true
        showMenuBarHardware = defaults.bool(forKey: "menuBar.showHardware")
        selection = defaults.data(forKey: "lastSelection").flatMap { try? JSONDecoder().decode(MachineID.self, from: $0) }
    }

    static func live() throws -> Workspace {
        let defaults = UserDefaults.standard
        let executable = TartClient.locate(override: defaults.string(forKey: "tartPath") ?? "")
        let client = TartClient(executable: executable)
        let folder = URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "TartyTime")
        let store = try ProfileStore(url: folder.appending(path: "profiles.sqlite"), library: client.library)
        return try Workspace(client: client, store: store, defaults: defaults, homebrew: .current)
    }

    var selected: Machine? { machines.first { $0.id == selection && $0.matches(query) } }
    var visible: [Machine] { machines.filter { $0.matches(query) } }
    var available: Bool { client.executable != nil && loaded && libraryError == nil && version?.readOnlyReason == nil }
    var hasActiveWork: Bool { installStatus != nil || saving != nil || activities.contains { $0.isPending && !$0.isSession } }
    var canChangeExecutable: Bool { installStatus == nil && saving == nil && !activities.contains(where: \.isPending) }
    var customPath: String { defaults.string(forKey: "tartPath") ?? "" }

    func options(for machine: Machine) -> RunOptions {
        machine.directoryID.flatMap { profiles[$0] } ?? RunOptions()
    }

    func installer(for machine: Machine) -> URL? {
        guard machine.isRunning || machine.state == .suspended, let key = machine.directoryID else { return nil }
        return media[key]
    }

    private func reconcileSelection() {
        guard selected == nil else { return }
        let matches = visible
        selection = matches.first(where: \.isLocal)?.id ?? matches.first?.id
    }

    func pendingActivity(for machine: Machine) -> Activity? {
        activities.first { $0.involves(machine.id) && !($0.isSession && machine.isRunning) }
    }

    func busy(_ machine: Machine) -> Bool {
        saving == machine.id || pendingActivity(for: machine) != nil
    }

    func validateDestination(_ id: MachineID) throws {
        if id.source == .local { try Validation.newName(id.name, in: machines) }
        if activities.contains(where: { $0.involves(id) }) {
            throw TartError("“\(id.name)” is already in use by another task.")
        }
    }

    // Tart's suspend request signals the VM process. An unsupported device
    // can make that process exit, so don't guess how an external VM started.
    func canSuspend(_ machine: Machine) -> Bool {
        machine.isRunning && activities.contains {
            $0.machineID == machine.id && $0.directoryID == machine.directoryID && $0.suspendable && $0.isPending
        }
    }

    func select(_ id: MachineID) {
        query = ""
        selection = id
    }

    /// Dragging a file from Finder only pre-fills the sheet. Leave the final
    /// choice of name, disk size and whether to boot to the user.
    @discardableResult
    func reviewFiles(_ files: [URL]) -> Bool {
        guard available, sheet == nil else { return false }
        guard files.count == 1, let file = files.first, file.isFileURL,
              ["tvm", "ipsw", "iso"].contains(file.pathExtension.lowercased()) else {
            toasts.show("Choose one .tvm archive, .ipsw restore image or .iso installer.", severity: .warning)
            return false
        }
        sheet = .file(file)
        return true
    }

    func installTart() async {
        guard let homebrew, canChangeExecutable, client.executable == nil else { return }
        installStatus = "Starting Homebrew…"
        do {
            try await homebrew.installTart { [weak self] line in
                Task { @MainActor in
                    if self?.installStatus != nil { self?.installStatus = line }
                }
            }
            installStatus = nil
            setExecutable("")
        } catch {
            installStatus = nil
            toasts.report(error)
        }
    }

    func setExecutable(_ path: String) {
        guard canChangeExecutable else { return }
        request += 1
        defaults.set(path, forKey: "tartPath")
        client = TartClient(executable: TartClient.locate(override: path), library: client.library)
        version = nil
        loaded = false
        libraryError = nil
        machines = []
        if client.executable == nil {
            notify("Tart is still unavailable. Install Tart or choose an existing copy.")
        }
        reload()
    }

    func reload() {
        Task { await refresh() }
    }

    func refresh() async {
        request += 1
        let token = request
        defer { if token == request { refreshing = false } }
        guard client.executable != nil else { return }
        refreshing = true
        var detected: TartVersion?
        do {
            // Keep Settings useful even when this release can't list VMs.
            let release = try await client.detectedVersion()
            guard token == request else { return }
            detected = release
            if let issue = release.incompatibility(for: .list) { throw TartError(issue) }
            let result = try await client.list()
            guard token == request else { return }
            version = release
            if machines != result { machines = result }
            for key in media.keys {
                let attached = result.contains { $0.directoryID == key && ($0.isRunning || $0.state == .suspended) }
                let starting = activities.contains { $0.directoryID == key && $0.isSession && $0.isPending }
                if !attached && !starting { media[key] = nil }
            }
            reconcileSelection()
            loaded = true
            libraryError = nil
        } catch is CancellationError {
            return
        } catch {
            guard token == request else { return }
            version = detected
            libraryError = error.localizedDescription
        }
    }

    func notify(_ text: String) {
        toasts.show(text)
        guard let toast = toasts.pending.first(where: { $0.message == text && $0.severity == .info }) else { return }
        Task { [toasts] in
            try? await Task.sleep(for: .seconds(3))
            toasts.dismiss(toast.id)
        }
    }

    func start(_ machine: Machine, mode: RunMode? = nil, iso: URL? = nil) {
        let disk = iso ?? installer(for: machine)
        perform(.run(machine, mode: mode ?? defaultMode, options: options(for: machine), iso: disk))
    }

    func clearFinished() { activities.removeAll { !$0.isPending } }

    @discardableResult
    func perform(_ command: TartCommand, startWithISO iso: URL? = nil) -> Activity? {
        guard available else { return nil }
        if case .suspend(let vm) = command, !canSuspend(vm) { return nil }
        let source = command.subject
        if let source, busy(source) { return nil }
        do {
            if let issue = version?.incompatibility(for: command) { throw TartError(issue) }
            if let iso { try Validation.linuxISO(iso) }
            if let destination = command.destination { try validateDestination(destination) }
            if case .clone(let origin, _) = command, activities.contains(where: { $0.involves(origin.id) }) {
                throw TartError("Wait for the current task on “\(origin.id.name)” to finish.")
            }
        } catch {
            toasts.report(error)
            return nil
        }
        let activity = Activity(command)
        let previous = selection
        let previousQuery = query
        activities.insert(activity, at: 0)
        if activities.count > 30, let index = activities.lastIndex(where: { !$0.isPending }) {
            activities.remove(at: index)
        }

        activity.task = Task { [activity] in
            defer { activity.task = nil }
            do {
                if source != nil || command.destination != nil {
                    let latest = try await client.list()
                    if let source { try verify(source, in: latest) }
                    if let destination = command.destination, destination.source == .local {
                        try Validation.newName(destination.name, in: latest)
                    }
                }
                try Task.checkCancellation()
                if case .run(let machine, _, _, let installer) = command {
                    if let key = machine.directoryID { media[key] = installer }
                    watchStartup(of: machine, activity: activity)
                }
                let output = try await client.execute(command) { [weak activity] text in
                    Task { @MainActor in
                        if activity?.isPending == true { activity?.message = text }
                    }
                }
                if case .suspend(let machine) = command { try await waitForSuspension(of: machine) }
                if case .remove(let machine) = command, let key = machine.directoryID {
                    try store.save(RunOptions(), for: key)
                    profiles[key] = nil
                }
                let next: TartCommand?
                if let iso, case .create(let name, .linux, _) = command {
                    next = try await installerCommand(for: name, iso: iso)
                } else {
                    next = nil
                }
                activity.message = output
                activity.phase = .completed
                if let destination = command.destination, selection == previous, query == previousQuery {
                    select(destination)
                }
                if let next { perform(next) }
            } catch is CancellationError {
                activity.phase = .cancelled
                activity.message = ""
            } catch {
                activity.phase = .failed
                activity.message = error.localizedDescription
                toasts.report(error)
            }
            // A cancelled transfer can still change the cache. Refresh from
            // a fresh task so cancellation doesn't skip the inventory read.
            if Task.isCancelled { await Task { await refresh() }.value }
            else { await refresh() }
        }
        return activity
    }

    private func installerCommand(for name: String, iso: URL) async throws -> TartCommand {
        let inventory = try await client.list()
        guard let created = inventory.first(where: { $0.id == MachineID(name) }),
              created.directoryID != nil, created.state == .stopped, created.hardware?.system == "Linux" else {
            throw TartError("Created “\(name)” but couldn’t start it. Refresh the library and choose Start with ISO.")
        }
        // A new guest never inherits an existing machine's host shares.
        return .run(created, mode: .window, options: RunOptions(), iso: iso)
    }

    func validateConfiguration(_ machine: Machine, hardware: Hardware, diskGB: Int?, options: RunOptions) throws {
        try options.validate()
        let change = TartCommand.configure(machine, hardware: hardware, diskGB: diskGB)
        _ = try change.arguments()
        if machine.hardware != hardware || machine.diskGB != diskGB,
           let issue = version?.incompatibility(for: change) {
            throw TartError(issue)
        }
        if options != self.options(for: machine),
           let issue = version?.incompatibility(for: .run(machine, mode: defaultMode, options: options)) {
            throw TartError(issue)
        }
    }

    func save(_ machine: Machine, hardware: Hardware, diskGB: Int?, options: RunOptions) async throws {
        guard available, !busy(machine), saving == nil, machine.canEdit, let key = machine.directoryID else {
            throw TartError("The virtual machine is unavailable. Refresh the library and try again.")
        }
        try validateConfiguration(machine, hardware: hardware, diskGB: diskGB, options: options)
        saving = machine.id
        defer { saving = nil }
        do {
            try verify(machine, in: await client.list())
            if machine.hardware != hardware || machine.diskGB != diskGB {
                _ = try await client.execute(.configure(machine, hardware: hardware, diskGB: diskGB))
            }
            try store.save(options, for: key)
            profiles[key] = options
        } catch {
            await refresh()
            throw error
        }
        await refresh()
    }

    /// A dialog or menu may have stayed open while another program replaced
    /// or started a VM. Compare against a fresh inventory before acting.
    private func verify(_ machine: Machine, in inventory: [Machine]) throws {
        guard !machine.isLocal || machine.directoryID != nil else {
            throw TartError("Couldn’t verify the location of “\(machine.title)”. Check the Tart library in Settings before making changes.")
        }
        let latest = inventory.first { $0.id == machine.id }
        guard let latest, latest.directoryID == machine.directoryID, latest.state == machine.state,
              latest.hardware == machine.hardware, latest.diskGB == machine.diskGB else {
            throw TartError("“\(machine.title)” changed outside TartyTime. Review the refreshed library and try again.")
        }
    }

    /// The CLI signals the running VM before its state has been written.
    /// Keep the controls disabled until the save finishes.
    private func waitForSuspension(of machine: Machine) async throws {
        let deadline = ContinuousClock.now + .seconds(60)
        while .now < deadline {
            try await Task.sleep(for: .milliseconds(500))
            let current = try await client.list().first { $0.id == machine.id && $0.directoryID == machine.directoryID }
            if current?.state == .suspended { return }
            if current?.isRunning != true { break }
        }
        throw TartError("Couldn’t confirm that “\(machine.name)” was suspended. Check the library and Activity.")
    }

    private func watchStartup(of machine: Machine, activity: Activity) {
        Task {
            let deadline = ContinuousClock.now + .seconds(60)
            while activity.isPending, .now < deadline {
                try? await Task.sleep(for: .milliseconds(750))
                guard activity.isPending else { return }
                if !refreshing { await refresh() }
                if machines.contains(where: { $0.id == machine.id && $0.isRunning }) { return }
            }
        }
    }
}
