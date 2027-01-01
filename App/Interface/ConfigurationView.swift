import AppCore
import FormsUI
import SwiftUI

struct ConfigurationView: View {
    private enum Tab: String, CaseIterable {
        case hardware = "Hardware", startup = "Startup", sharing = "Shared Folders"
    }

    let workspace: Workspace
    let machine: Machine
    @State private var tab: Tab = .hardware
    @State private var hardware: Hardware
    @State private var memory: String
    @State private var disk: String
    @State private var width: String
    @State private var height: String
    @State private var options: RunOptions
    @State private var saveError: String?
    @State private var confirmGrowth = false
    @State private var saving = false

    init(workspace: Workspace, machine: Machine, hardware: Hardware) {
        self.workspace = workspace
        self.machine = machine
        _hardware = State(initialValue: hardware)
        _memory = State(initialValue: String(hardware.memoryMB))
        _disk = State(initialValue: machine.diskGB.map(String.init) ?? "")
        _width = State(initialValue: String(hardware.display.width))
        _height = State(initialValue: String(hardware.display.height))
        _options = State(initialValue: workspace.options(for: machine))
    }

    private var proposed: Hardware {
        var result = hardware
        result.memoryMB = Int(memory) ?? 0
        result.display.width = Int(width) ?? 0
        result.display.height = Int(height) ?? 0
        return result
    }

    private var changed: Bool {
        proposed != machine.hardware || Int(disk) != machine.diskGB || options != workspace.options(for: machine)
    }

    private var maxMemory: Int {
        max(hardware.memoryMB, Int(ProcessInfo.processInfo.physicalMemory / 1_048_576))
    }

    private var validation: String? {
        guard (1...maxMemory).contains(proposed.memoryMB) else {
            return "Enter a memory size between 1 and \(maxMemory) MB."
        }
        do {
            try options.validate()
            _ = try TartCommand.configure(machine, hardware: proposed, diskGB: Int(disk)).arguments()
            return nil
        } catch { return error.localizedDescription }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: machine.name, symbol: "slider.horizontal.3")
            Picker("Configuration", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.top, 14)
            GroupedForm {
                switch tab {
                case .hardware: hardwareSettings
                case .startup: startup
                case .sharing: sharing
                }
            }
            .id(tab)
            .frame(height: 340)
            SheetActions(label: "Save", error: validation, disabled: !changed, saving: saving) {
                if Int(disk) != machine.diskGB { confirmGrowth = true }
                else { save() }
            }
        }
        .frame(width: 550)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .alert("Increase Disk Capacity?", isPresented: $confirmGrowth) {
            Button("Cancel", role: .cancel) {}
            Button("Increase to \(disk) GB") { save() }
        } message: {
            Text("Tart can’t shrink this disk later. You may need to expand the partition inside the guest.")
        }
        .alert("Couldn’t Save Changes", isPresented: Binding(
            get: { saveError != nil }, set: { if !$0 { saveError = nil } }
        )) {
            Button("OK") {}
        } message: { Text(saveError ?? "") }
    }

    @ViewBuilder private var hardwareSettings: some View {
        Section("Resources") {
            FormStepper("CPU cores", value: $hardware.cores, in: 1...max(hardware.cores, ProcessInfo.processInfo.processorCount))
            FormRow("Memory") {
                NumberControl(label: "Memory in MB", text: $memory, range: 1...maxMemory, step: 512, unit: "MB")
            }
            if let current = machine.diskGB {
                FormRow("Disk capacity", subtitle: "Capacity can only increase.") {
                    NumberControl(label: "Disk capacity in GB", text: $disk, range: current...max(65535, current), step: 5, unit: "GB")
                }
            }
        }
        Section("Display") {
            FormRow("Resolution") {
                HStack(spacing: 6) {
                    TextField("Width", text: $width).frame(width: 58).accessibilityLabel("Display width")
                    Text("×").foregroundStyle(.secondary)
                    TextField("Height", text: $height).frame(width: 58).accessibilityLabel("Display height")
                    if let unit = hardware.display.unit { Text(unit).foregroundStyle(.secondary) }
                    Menu("Presets") {
                        ForEach(["1024x768", "1280x800", "1440x900", "1920x1080", "2560x1440"], id: \.self) { preset in
                            Button(preset.replacingOccurrences(of: "x", with: " × ")) {
                                let parts = preset.split(separator: "x")
                                width = String(parts[0])
                                height = String(parts[1])
                            }
                        }
                    }
                    .fixedSize()
                }
                .monospacedDigit().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
            }
            FormToggle("Resize display to fit window", isOn: $hardware.displayRefit)
        }
    }

    @ViewBuilder private var startup: some View {
        Section {
            FormToggle("Enable suspension", subtitle: "Tart disables some devices to allow saving a running session.",
                       isOn: $options.suspendable)
            FormToggle("Share clipboard", isOn: $options.clipboard)
            FormToggle("Play guest audio", isOn: $options.audio).disabled(options.suspendable)
        } header: {
            Text("Devices")
        }
        Section("Network") {
            FormToggle("Host-only networking", subtitle: "Limit connectivity to the host network.",
                       isOn: $options.hostOnlyNetwork)
            FormTextField("SSH user", text: $options.sshUser, prompt: Text(workspace.sshUser))
            FormRow("MAC address") { Text(hardware.macAddress).monospaced().textSelection(.enabled) }
        }
    }

    @ViewBuilder private var sharing: some View {
        Section {
            ForEach($options.shares) { $share in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField("Mount name", text: $share.name).textFieldStyle(.roundedBorder).accessibilityLabel("Mount name")
                        Toggle("Read only", isOn: $share.readOnly).controlSize(.small).fixedSize()
                        Button("Remove Folder", systemImage: "minus.circle") {
                            options.shares.removeAll { $0.id == share.id }
                        }
                        .buttonStyle(.plain).labelStyle(.iconOnly).help("Remove Folder")
                    }
                    Text(share.url.path).foregroundStyle(.secondary).font(.callout).lineLimit(2).truncationMode(.middle)
                }
            }
            FormRow(options.shares.isEmpty ? "No folders shared" : "Share another folder") {
                Button("Add Folder…", systemImage: "plus") { addFolders() }
            }
        } header: {
            Text("Shared Folders")
        } footer: {
            Text("TartyTime shares these folders on the next start. Turning off Read only lets the guest modify or delete files on this Mac.")
            if hardware.system == "Linux" {
                Text("Mount the VirtioFS tag com.apple.virtio-fs.automount in Linux.").textSelection(.enabled)
            } else {
                Text("In macOS, look in /Volumes/My Shared Files.").textSelection(.enabled)
            }
        }
    }

    private func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !options.shares.contains(where: { $0.url == url }) {
            options.shares.append(SharedFolder(url: url))
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await workspace.save(machine, hardware: proposed, diskGB: Int(disk), options: options)
                workspace.sheet = nil
            } catch { saveError = error.localizedDescription }
        }
    }
}
