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
        VStack(alignment: .leading, spacing: 0) {
            if workspace.available && inventory.count > 0 {
                HStack {
                    Text("Virtual Machines").font(.headline)
                    Spacer()
                    Text("\(inventory.running.count) of \(inventory.count) running")
                        .monospacedDigit().foregroundStyle(.secondary)
                        .accessibilityLabel("\(inventory.running.count) of \(inventory.count) virtual machines running")
                }
                .padding([.horizontal, .top], 16)
                .padding(.bottom, 12)
                machineList(inventory)
            } else {
                status.padding(16)
            }
            Divider()
            footer
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .frame(width: 356)
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            if workspace.client.executable == nil {
                Label("Set Up Tart", systemImage: "desktopcomputer").font(.headline)
                Text("Open the library to install Tart or choose an existing copy.").foregroundStyle(.secondary)
            } else if workspace.libraryError != nil {
                Label("Can’t Read Library", systemImage: "exclamationmark.triangle").font(.headline)
                Text("Try refreshing or open the library for details.").foregroundStyle(.secondary)
            } else if !workspace.loaded {
                Text("Opening Library…").font(.headline)
            } else if let reason = workspace.version?.readOnlyReason {
                Label("Read-Only Library", systemImage: "lock").font(.headline)
                Text(reason).foregroundStyle(.secondary)
            } else {
                Text("No Local Machines").font(.headline)
                Text("Create or import a virtual machine in the library.").foregroundStyle(.secondary)
            }
        }
    }

    private func machineList(_ inventory: MenuBarInventory) -> some View {
        let rows = VStack(alignment: .leading, spacing: 12) {
            ForEach(inventory.running + inventory.other) { machine in row(machine) }
            if !inventory.stopped.isEmpty {
                DisclosureGroup(isExpanded: $workspace.expandStoppedMachines) {
                    VStack(spacing: 12) {
                        ForEach(inventory.stopped) { machine in row(machine) }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("Stopped (\(inventory.stopped.count))")
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { workspace.expandStoppedMachines.toggle() }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        // Leave room for the disclosure and six standard rows above the fixed footer.
        let listHeight: CGFloat = 300
        return ViewThatFits(in: .vertical) {
            rows.fixedSize(horizontal: false, vertical: true)
            ScrollView { rows }.frame(height: listHeight)
        }
        .frame(maxHeight: listHeight)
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
                    .padding(.horizontal, 2)
                    .frame(minWidth: 88, minHeight: 24)
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                start
            }
        } else if machine.isRunning {
            let canSuspend = workspace.canSuspend(machine)
            if canSuspend {
                FritzIconButton("Suspend \(machine.name)", systemImage: "pause.fill") {
                    workspace.perform(.suspend(machine))
                }
            }
            FritzButton {
                workspace.select(machine.id)
                showLibrary()
                workspace.confirmation = .stop(machine)
            } label: {
                Text("Stop").frame(minWidth: canSuspend ? nil : 64)
            }
            .disabled(libraryBlocked)
            .accessibilityLabel("Stop \(machine.name)")
            .help("Stop \(machine.name)")
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            FritzButton(isPrimary: true, action: showLibrary) {
                Text("Open Library").frame(maxWidth: .infinity)
            }
            .tint(.blue)
            FritzButton {
                showLibrary()
                workspace.showActivity = true
            } label: {
                Group {
                    if workspace.activities.contains(where: { $0.phase == .failed }) {
                        Label("Activity", systemImage: "exclamationmark.triangle.fill")
                            .accessibilityLabel("Activity, failed tasks")
                    } else {
                        Text("Activity")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(libraryBlocked)
            if workspace.client.executable != nil {
                Group {
                    if workspace.refreshing {
                        ProgressView("Refreshing Library").labelsHidden().controlSize(.small)
                    } else {
                        FritzIconButton("Refresh Library", systemImage: "arrow.clockwise") { workspace.reload() }
                    }
                }
                .frame(width: 24, height: 24)
            }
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
