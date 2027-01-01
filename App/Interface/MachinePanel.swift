import AppCore
import FritzChatUI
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
                        FritzIconButton("Refresh Library", systemImage: "arrow.clockwise") { workspace.reload() }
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
            }
            .padding(.horizontal, 16)
            Divider()
            footer
                .padding(.horizontal, 16)
        }
        .padding(.vertical, 16)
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
            HStack(spacing: 8) { controls(machine) }
                .controlSize(.small)
                .fixedSize()
                .modifier(FritzGlassControlGroup())
        }
    }

    @ViewBuilder private func controls(_ machine: Machine) -> some View {
        if workspace.busy(machine) {
            ProgressView().controlSize(.small)
                .accessibilityLabel(workspace.pendingActivity(for: machine)?.title ?? "Saving…")
        } else if machine.canStart {
            let start = StartMachineMenu(workspace: workspace, machine: machine, compact: true)
            if #available(macOS 26, *) {
                start.menuStyle(.borderlessButton)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 6)
                    .frame(minHeight: 24)
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                start
            }
        } else if machine.isRunning {
            if workspace.canSuspend(machine) {
                FritzIconButton("Suspend \(machine.name)", systemImage: "pause.fill") {
                    workspace.perform(.suspend(machine))
                }
            }
            FritzButton("Stop") {
                workspace.select(machine.id)
                showLibrary()
                workspace.confirmation = .stop(machine)
            }
            .disabled(libraryBlocked)
            .accessibilityLabel("Stop \(machine.name)")
            .help("Stop \(machine.name)")
        }
    }

    private var footer: some View {
        HStack {
            FritzButton("Open Library", isPrimary: true, action: showLibrary)
                .tint(.blue)
            FritzButton {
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
            FritzIconMenu("Settings and Quit", systemImage: "gearshape") {
                SettingsLink { Label("Settings", systemImage: "gearshape") }
                Divider()
                Button("Quit TartyTime") { NSApp.terminate(nil) }
            }
        }
        .modifier(FritzGlassControlGroup())
    }

    private func showLibrary() {
        dismiss()
        openWindow(id: "library")
        NSApp.activate()
    }
}
