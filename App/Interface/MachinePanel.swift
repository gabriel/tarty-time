import AppCore
import SwiftUI

struct MenuBarInventory {
    let running: [Machine]
    let other: [Machine]
    let stopped: [Machine]

    init(_ machines: [Machine]) {
        running = machines.filter(\.isRunning)
        other = machines.filter { $0.isLocal && !$0.isRunning && $0.state != .stopped }
        stopped = machines.filter { $0.isLocal && $0.state == .stopped }
    }

    var count: Int { running.count + other.count + stopped.count }
}

struct MachinePanel: View {
    @Bindable var workspace: Workspace
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    private var libraryBlocked: Bool { workspace.sheet != nil || workspace.confirmation != nil }

    var body: some View {
        let inventory = MenuBarInventory(workspace.machines)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if workspace.client.executable == nil {
                    Label("Set Up Tart", systemImage: "desktopcomputer")
                } else if workspace.libraryError != nil {
                    Label("Can’t Read Library", systemImage: "exclamationmark.triangle")
                } else if !workspace.loaded {
                    Text("Opening Library…")
                } else if inventory.count == 0 {
                    Text("No Local Machines")
                } else {
                    Text("\(inventory.running.count) of \(inventory.count) running")
                        .monospacedDigit()
                        .accessibilityLabel("\(inventory.running.count) of \(inventory.count) virtual machines running")
                }
                Spacer()
                if workspace.refreshing {
                    ProgressView("Refreshing Library").labelsHidden().controlSize(.small)
                } else if workspace.client.executable != nil {
                    Button("Refresh Library", systemImage: "arrow.clockwise") { workspace.reload() }
                        .labelStyle(.iconOnly)
                        .help("Refresh Library")
                }
            }
            .font(.headline)
            if workspace.available && inventory.count > 0 {
                machineList(inventory)
            } else if workspace.client.executable == nil {
                Text("Open the library to install Tart or choose an existing copy.").foregroundStyle(.secondary)
            } else if workspace.libraryError != nil {
                Text("Try refreshing or open the library for details.").foregroundStyle(.secondary)
            } else if workspace.available {
                Text("Create or import a virtual machine in the library.").foregroundStyle(.secondary)
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 356)
    }

    private func machineList(_ inventory: MenuBarInventory) -> some View {
        let rows = VStack(alignment: .leading, spacing: 10) {
            ForEach(inventory.running + inventory.other) { machine in row(machine) }
            if !inventory.stopped.isEmpty {
                DisclosureGroup(isExpanded: $workspace.expandStoppedMachines) {
                    VStack(spacing: 10) {
                        ForEach(inventory.stopped) { machine in row(machine) }
                    }
                    .padding(.top, 6)
                } label: {
                    Text("Stopped (\(inventory.stopped.count))").fontWeight(.medium)
                }
            }
        }
        return ViewThatFits(in: .vertical) {
            rows.fixedSize(horizontal: false, vertical: true)
            ScrollView { rows }.frame(height: 320)
        }
        .frame(maxHeight: 320)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ machine: Machine) -> some View {
        HStack(spacing: 10) {
            Button {
                workspace.select(machine.id)
                showLibrary()
            } label: {
                MachineLabel(machine: machine, showHardware: workspace.showMenuBarHardware)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show in Library")
            .help("Show \(machine.name) in Library")
            .disabled(libraryBlocked)
            controls(machine)
                .controlSize(.small)
                .fixedSize()
        }
    }

    @ViewBuilder private func controls(_ machine: Machine) -> some View {
        if workspace.busy(machine) {
            ProgressView().controlSize(.small)
                .accessibilityLabel(workspace.pendingActivity(for: machine)?.title ?? "Saving…")
        } else if machine.canStart {
            StartMachineMenu(workspace: workspace, machine: machine, compact: true)
        } else if machine.isRunning {
            if workspace.canSuspend(machine) {
                Button("Suspend", systemImage: "pause.fill") { workspace.perform(.suspend(machine)) }
                    .labelStyle(.iconOnly)
                    .accessibilityLabel("Suspend \(machine.name)")
                    .help("Suspend \(machine.name)")
            }
            Button("Stop…") {
                workspace.select(machine.id)
                showLibrary()
                workspace.confirmation = .stop(machine)
            }
            .disabled(libraryBlocked)
            .accessibilityLabel("Stop \(machine.name)…")
            .help("Stop \(machine.name)")
        }
    }

    private var footer: some View {
        HStack {
            Button("Open Library", action: showLibrary)
            Button {
                showLibrary()
                workspace.showActivity = true
            } label: {
                if workspace.activities.contains(where: { $0.phase == .failed }) {
                    Label("Activity", systemImage: "exclamationmark.triangle.fill")
                        .accessibilityLabel("Activity, failed tasks")
                } else {
                    Text("Activity")
                }
            }
            .disabled(libraryBlocked)
            Spacer()
            Menu {
                SettingsLink { Label("Settings…", systemImage: "gearshape") }
                Divider()
                Button("Quit TartyTime") { NSApp.terminate(nil) }
            } label: {
                Label("More Actions", systemImage: "gearshape")
            }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .help("Settings and Quit")
        }
    }

    private func showLibrary() {
        dismiss()
        openWindow(id: "library")
        NSApp.activate()
    }
}
