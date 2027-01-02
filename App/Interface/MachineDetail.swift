import AppCore
import SwiftUI

struct MachineDetail: View {
    let workspace: Workspace
    let machine: Machine

    private var options: RunOptions { workspace.options(for: machine) }

    var body: some View {
        VStack(spacing: 12) {
            MachineArtwork(theme: Landscape(machine))
                .frame(width: 206)
                .shadow(color: .black.opacity(0.10), radius: 5, y: 3)

            VStack(spacing: 5) {
                Text(machine.name)
                    .font(.title.bold()).lineLimit(2).multilineTextAlignment(.center)
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    if let system = machine.hardware?.system {
                        Text(system)
                    }
                    Circle().fill(statusColor).frame(width: 8, height: 8)
                    Text(machine.state.title)
                }
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
            if workspace.available {
                controls.controlSize(.large).padding(.top, 4).disabled(workspace.busy(machine))
            }
            if let installer = workspace.installer(for: machine) {
                Label(installer.lastPathComponent, systemImage: "opticaldisc")
                    .font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .help("Read-only installer for this session. Resume reattaches \(installer.path).")
            }
        }

        if machine.isRunning && workspace.available && machine.directoryID != nil {
            ConnectionView(workspace: workspace, machine: machine)
                .id(machine.directoryID)
        }

        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Hardware")
            DetailGroup {
                if let hardware = machine.hardware {
                    DetailRow("Processors", symbol: "cpu", color: .blue) {
                        Text(hardware.processorDescription)
                    }
                    Divider()
                    DetailRow("Memory", symbol: "memorychip", color: .indigo) {
                        Text(hardware.memoryDescription)
                    }
                    Divider()
                    DetailRow("Display", symbol: "display", color: .cyan) {
                        let display = hardware.display
                        Text("\(String(display.width)) × \(String(display.height))")
                    }
                    Divider()
                } else {
                    Label("Couldn’t read the hardware configuration.", systemImage: "exclamationmark.triangle")
                        .font(.callout).padding(.vertical, 12)
                    Divider()
                }
                DiskRow(machine: machine)
            }
        }

        DetailGroup {
            DetailRow("Shared Folders", symbol: "folder.fill", color: .blue) {
                if options.shares.isEmpty {
                    Text("None")
                } else {
                    Text(options.shares.map(\.name).joined(separator: ", ")).lineLimit(2)
                }
            }
            if let date = machine.accessed {
                Divider()
                DetailRow("Last Accessed", symbol: "clock", color: .secondary) {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }
    }

    private var statusColor: Color {
        switch machine.state {
        case .running: .green
        case .suspended: .orange
        default: .secondary
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if workspace.busy(machine) {
                ProgressView().controlSize(.small)
                Text(workspace.pendingActivity(for: machine)?.title ?? "Saving…").foregroundStyle(.secondary)
            } else if machine.directoryID == nil {
                Label("Couldn’t verify the VM’s location. Check the Tart library in Settings.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
            } else if machine.state == .unknown {
                Label("Tart didn’t report a known state. Refresh the library before making changes.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
            } else if machine.canStart {
                StartMachineMenu(workspace: workspace, machine: machine)
                    .buttonStyle(.borderedProminent)
                Button("Configure") { workspace.sheet = .configure(machine) }
                    .disabled(!machine.canEdit)
            } else if machine.isRunning {
                Button("Stop", systemImage: "stop.fill") { workspace.confirmation = .stop(machine) }
                if workspace.canSuspend(machine) {
                    Button("Suspend", systemImage: "pause.fill") { workspace.perform(.suspend(machine)) }
                }
            }
        }
        .frame(minHeight: 30)
    }
}

struct StartMachineMenu: View {
    let workspace: Workspace
    let machine: Machine
    var compact = false

    var body: some View {
        let action = machine.state == .suspended ? "Resume" : "Start"
        let headless = workspace.defaultMode == .headless
        Menu {
            Button("In Window", systemImage: "macwindow") { workspace.start(machine, mode: .window) }
            Button("Headless", systemImage: "terminal") { workspace.start(machine, mode: .headless) }
            if !compact, machine.hardware?.system == "Linux" {
                Divider()
                Button("With ISO", systemImage: "opticaldisc") { workspace.startInstaller(machine) }
            }
        } label: {
            if compact {
                if headless { Label(action, systemImage: "terminal") }
                else { Text(action) }
            } else {
                Label(headless ? "\(action) Headless" : action, systemImage: "play.fill")
                    .frame(minWidth: 65)
            }
        } primaryAction: {
            workspace.start(machine)
        }
        .accessibilityLabel("\(action) \(machine.name) (\(workspace.defaultMode.title))")
        .help("\(action) \(machine.name) (\(workspace.defaultMode.title))")
    }
}

struct ImageDetail: View {
    let workspace: Workspace
    let machine: Machine

    var body: some View {
        let image = ImageReference(machine.name)
        VStack(spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 94)).foregroundStyle(.orange.gradient)
                .padding(.vertical, 14)
                .accessibilityHidden(true)
            Text(image.title).font(.title.bold()).textSelection(.enabled).multilineTextAlignment(.center)
            Text("Cached OCI Image").foregroundStyle(.secondary)
            Button("Create Virtual Machine", systemImage: "plus.rectangle.on.rectangle") {
                workspace.sheet = .clone(machine)
            }
            .controlSize(.large).buttonStyle(.borderedProminent)
            .disabled(!workspace.available || workspace.busy(machine))
        }
        DetailGroup {
            DetailRow("Registry", symbol: "network", color: .blue) { Text(image.registry) }
            Divider()
            DetailRow(machine.name.contains("@") ? "Digest" : "Tag", symbol: "tag", color: .indigo) {
                Text(image.version).monospaced()
            }
            Divider()
            DiskRow(machine: machine)
        }
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Image Reference")
            DetailGroup {
                HStack {
                    Text(machine.name)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Copy Image Reference", systemImage: "doc.on.doc") { workspace.copy(machine.name) }
                        .labelStyle(.iconOnly)
                        .help("Copy Image Reference")
                }
                .padding(.vertical, 12)
            }
            Text("Create a local copy to run or configure this image.")
                .font(.callout).foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }
}

private struct DiskRow: View {
    let machine: Machine

    var body: some View {
        DetailRow("Disk", symbol: "internaldrive", color: .orange) {
            HStack(spacing: 8) {
                if let allocated = machine.allocatedGB {
                    Text(allocated == 0 ? "<1 GB on disk" : "\(allocated) GB on disk")
                        .font(.callout)
                }
                if let capacity = machine.diskGB {
                    if let allocated = machine.allocatedGB, capacity > 0 {
                        ProgressView(value: min(Double(allocated) / Double(capacity), 1.0))
                            .frame(width: 82).tint(.orange)
                            .accessibilityLabel("Allocated disk space")
                            .help("Space allocated on this Mac compared with virtual disk capacity")
                    }
                    Text("\(capacity) GB")
                } else if machine.allocatedGB == nil {
                    Text("Unavailable")
                }
            }
        }
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader).padding(.horizontal, 4)
    }
}

struct DetailGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.045), in: .rect(cornerRadius: 12))
    }
}

struct DetailRow<Value: View>: View {
    let title: String
    let symbol: String
    let color: Color
    @ViewBuilder let value: Value

    init(_ title: String, symbol: String, color: Color, @ViewBuilder value: () -> Value) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.value = value()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
                .font(.system(size: 16, weight: .medium)).frame(width: 22)
                .accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 4)
            value.foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 9)
        .frame(minHeight: 41)
    }
}
