import AppCore
import SwiftUI
import ToastUI

struct LibraryView: View {
    @Bindable var workspace: Workspace
    var automaticRefresh = true
    @Environment(\.scenePhase) private var phase
    @State private var dropping = false

    var body: some View {
        Group {
            if workspace.client.executable == nil {
                MissingTart(workspace: workspace)
            } else {
                NavigationSplitView {
                    LibrarySidebar(workspace: workspace)
                        .navigationSplitViewColumnWidth(min: 208, ideal: 250, max: 380)
                } detail: {
                    VStack(spacing: 0) {
                        if workspace.libraryError == nil, let reason = workspace.version?.readOnlyReason {
                            HStack(spacing: 12) {
                                Label(reason, systemImage: "lock").font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                                SettingsLink()
                            }
                            .padding()
                            Divider()
                        }
                        detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(minWidth: 480)
                    .background(.background)
                    .navigationTitle("Library")
                    .toolbar { toolbar }
                }
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .dropDestination(for: URL.self) { files, _ in
            workspace.reviewFiles(files)
        } isTargeted: { dropping = $0 }
        .overlay {
            if dropping && workspace.available {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .padding(6)
                    .overlay {
                        Label("Open Archive or Installer", systemImage: "square.and.arrow.down")
                            .font(.headline).padding().background(.regularMaterial, in: .rect(cornerRadius: 12))
                    }
                    .allowsHitTesting(false)
            }
        }
        .focusedSceneValue(\.activeLibrary, workspace)
        .toastHost(workspace.toasts)
        .task(id: RefreshPolicy(phase: phase, interval: workspace.refreshSeconds)) {
            guard automaticRefresh, phase == .active || !workspace.loaded else { return }
            repeat {
                await workspace.refresh()
                guard phase == .active, workspace.refreshSeconds > 0 else { return }
                do { try await Task.sleep(for: .seconds(workspace.refreshSeconds)) }
                catch { return }
            } while !Task.isCancelled
        }
        .sheet(item: $workspace.sheet) { item in
            switch item {
            case .new: NewMachineView(workspace: workspace)
            case .file(let file): NewMachineView(workspace: workspace, file: file)
            case .pull: NewMachineView(workspace: workspace, pullOnly: true)
            case .clone(let machine): NameView(workspace: workspace, machine: machine, rename: false)
            case .rename(let machine): NameView(workspace: workspace, machine: machine, rename: true)
            case .configure(let machine):
                if let hardware = machine.hardware {
                    ConfigurationView(workspace: workspace, machine: machine, hardware: hardware)
                }
            }
        }
        .alert(workspace.confirmation?.title ?? "", isPresented: Binding(
            get: { workspace.confirmation != nil },
            set: { if !$0 { workspace.confirmation = nil } }
        ), presenting: workspace.confirmation) { confirmation in
            Button("Cancel", role: .cancel) {}
            Button(confirmation.button, role: .destructive) { workspace.perform(confirmation.command) }
        } message: { confirmation in
            Text(confirmation.message)
        }
    }

    @ViewBuilder private var detail: some View {
        if let error = workspace.libraryError {
            ContentUnavailableView {
                Label("Can’t Read Library", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error).textSelection(.enabled)
            } actions: {
                Button("Try Again") { workspace.reload() }
                SettingsLink()
            }
        } else if !workspace.loaded {
            ProgressView("Opening Library…")
        } else if workspace.machines.isEmpty {
            if workspace.available {
                EmptyLibrary(workspace: workspace)
            } else {
                ContentUnavailableView("No Virtual Machines", systemImage: "desktopcomputer")
            }
        } else if !workspace.query.isEmpty, workspace.visible.isEmpty {
            ContentUnavailableView.search(text: workspace.query)
        } else if let machine = workspace.selected {
            ScrollView {
                VStack(spacing: 24) {
                    if machine.isLocal {
                        MachineDetail(workspace: workspace, machine: machine)
                    } else {
                        ImageDetail(workspace: workspace, machine: machine)
                    }
                }
                .frame(maxWidth: 570)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 32)
                .padding(.top, 22)
                .padding(.bottom, 32)
            }
            .id(machine.id)
        } else {
            ContentUnavailableView("Select a Machine or Image", systemImage: "sidebar.left")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Refresh Library", systemImage: "arrow.clockwise") { workspace.reload() }
                .help("Refresh Library (⌘R)")
                .disabled(workspace.refreshing)
            Button("Activity", systemImage: workspace.hasActiveWork ? "arrow.down.circle.fill" : "clock.arrow.circlepath") {
                workspace.showActivity.toggle()
            }
            .help("Activity")
            .popover(isPresented: $workspace.showActivity, arrowEdge: .bottom) {
                ActivityView(workspace: workspace)
            }
            Menu {
                Button("New Virtual Machine", systemImage: "desktopcomputer") { workspace.sheet = .new }
                Button("Pull OCI Image", systemImage: "arrow.down.circle") { workspace.sheet = .pull }
            } label: {
                Label("New", systemImage: "plus")
            } primaryAction: {
                workspace.sheet = .new
            }
            .help("New Virtual Machine (⌘N)")
            .disabled(!workspace.available)
        }
        if let machine = workspace.selected {
            ToolbarItem {
                Menu {
                    MachineMenu(workspace: workspace, machine: machine)
                } label: {
                    Label("More Actions", systemImage: "ellipsis.circle")
                }
                .menuIndicator(.hidden)
                .disabled(!workspace.available || workspace.busy(machine))
                .help("More Actions")
            }
        }
    }
}

private struct RefreshPolicy: Equatable {
    let phase: ScenePhase
    let interval: Int
}

private struct LibrarySidebar: View {
    @Bindable var workspace: Workspace
    @FocusState private var searchFocused: Bool

    var body: some View {
        let machines = workspace.visible.filter(\.isLocal)
        let images = workspace.visible.filter { !$0.isLocal }
        List(selection: $workspace.selection) {
            if !machines.isEmpty {
                Section("Virtual Machines") {
                    ForEach(machines) { row($0) }
                }
            }
            if !images.isEmpty {
                Section("OCI Images") {
                    ForEach(images) { row($0) }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if !workspace.query.isEmpty && machines.isEmpty && images.isEmpty {
                Text("No Matches").foregroundStyle(.secondary)
            }
        }
        .searchable(text: $workspace.query, placement: .sidebar, prompt: "Search Library")
        .searchFocused($searchFocused)
        .focusedSceneValue(\.librarySearchFocused, searchFocused)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let transfer = workspace.activities.first(where: { $0.isTransfer && $0.isPending }) {
                Button { workspace.showActivity = true } label: {
                    HStack {
                        ProgressView().controlSize(.small)
                        VStack(alignment: .leading) {
                            Text(transfer.title).fontWeight(.medium)
                            Text(transfer.message.isEmpty ? "In progress…" : transfer.message)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ machine: Machine) -> some View {
        HStack(spacing: 10) {
            MachineLabel(machine: machine)
            if workspace.busy(machine) { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
        .tag(machine.id)
        .help(machine.name)
        .contextMenu {
            MachineMenu(workspace: workspace, machine: machine)
                .disabled(workspace.busy(machine) || !workspace.available)
        }
    }
}

struct MachineLabel: View {
    let machine: Machine
    var showHardware = false

    var body: some View {
        HStack(spacing: 10) {
            if machine.isLocal {
                MachineArtwork(theme: Landscape(machine), thumbnail: true).frame(width: 37, height: 28)
            } else {
                Image(systemName: "shippingbox.fill")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 25))
                    .foregroundStyle(.orange)
                    .frame(width: 37)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(machine.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 5) {
                    if machine.isRunning || machine.state == .suspended {
                        Circle().fill(machine.isRunning ? .green : .orange).frame(width: 7, height: 7)
                    }
                    Text(machine.isLocal ? machine.state.title : ImageReference(machine.name).version)
                    if showHardware, let hardware = machine.hardware {
                        Text("· \(hardware.processorDescription) · \(hardware.memoryDescription)")
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

extension Hardware {
    var processorDescription: String { cores == 1 ? "1 core" : "\(cores) cores" }
    var memoryDescription: String {
        memoryMB.isMultiple(of: 1024) ? "\(memoryMB / 1024) GB" : "\(memoryMB) MB"
    }
}

private extension Confirmation {
    var title: String {
        switch self {
        case .stop(let vm): "Stop “\(vm.name)”?"
        case .remove(let vm): vm.isLocal ? "Delete “\(vm.name)”?" : "Remove “\(vm.title)” from the cache?"
        }
    }

    var button: String {
        switch self {
        case .stop: "Stop"
        case .remove(let vm): vm.isLocal ? "Delete" : "Remove"
        }
    }

    var message: String {
        switch self {
        case .stop:
            "Tart requests a shutdown. If the guest doesn’t respond within 30 seconds, Tart will force it to stop. Unsaved work may be lost."
        case .remove(let vm):
            vm.isLocal ? "This permanently deletes the virtual machine and its disk. This can’t be undone."
                : "This removes the local copy of \(vm.name). The image remains in its registry."
        }
    }

    var command: TartCommand {
        switch self {
        case .stop(let vm): .stop(vm)
        case .remove(let vm): .remove(vm)
        }
    }
}
