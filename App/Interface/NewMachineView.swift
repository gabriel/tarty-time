import AppCore
import FormsUI
import SwiftUI
import UniformTypeIdentifiers

struct NewMachineView: View {
    private enum Method: String, CaseIterable {
        case image = "Image", mac = "macOS", linux = "Linux", archive = "Import"
    }

    let workspace: Workspace
    let pullOnly: Bool
    @State private var method: Method = .image
    @State private var reference = "ghcr.io/cirruslabs/ubuntu:latest"
    @State private var name = ""
    @State private var disk = "50"
    @State private var ipsw: URL?
    @State private var iso: URL?
    @State private var archive: URL?
    @State private var fileError: String?
    @FocusState private var focusName: Bool

    init(workspace: Workspace, pullOnly: Bool = false, file: URL? = nil) {
        self.workspace = workspace
        self.pullOnly = pullOnly
        guard let file else { return }
        switch file.pathExtension.lowercased() {
        case "iso":
            _method = State(initialValue: .linux)
            _iso = State(initialValue: file)
        case "ipsw":
            _method = State(initialValue: .mac)
            _ipsw = State(initialValue: file)
        case "tvm":
            _method = State(initialValue: .archive)
            _archive = State(initialValue: file)
            _name = State(initialValue: file.deletingPathExtension().lastPathComponent)
        default: break
        }
    }

    private var examples: [(String, String)] {
        [
            ("macOS Tahoe", "macos-tahoe-base"), ("macOS Sequoia", "macos-sequoia-base"),
            ("Ubuntu", "ubuntu"), ("Debian", "debian"), ("Fedora", "fedora"),
        ]
    }

    private var source: CloneSource {
        let id = ImageReference(reference).id
        if let image = workspace.machines.first(where: { $0.id == id }) {
            return .machine(image)
        }
        return .image(reference)
    }

    private var selectedFile: URL? {
        switch method {
        case .image: nil
        case .mac: ipsw
        case .linux: iso
        case .archive: archive
        }
    }

    private func validateFile() {
        fileError = nil
        guard let file = selectedFile else { return }
        do {
            switch method {
            case .image: break
            case .mac: try Validation.checkFile(file, type: "ipsw")
            case .linux: try Validation.linuxISO(file)
            case .archive: try Validation.checkFile(file, type: "tvm")
            }
        } catch { fileError = error.localizedDescription }
    }

    private var validation: String? {
        do {
            if let command, let issue = workspace.version?.incompatibility(for: command) { return issue }
            if !pullOnly, !name.isEmpty { try workspace.validateDestination(MachineID(name)) }
            switch method {
            case .image:
                if !reference.isEmpty {
                    try Validation.image(reference)
                    try workspace.validateDestination(source.id)
                }
            case .linux, .mac:
                if !disk.isEmpty, !(1...65535).contains(Int(disk) ?? 0) { return "Enter a disk capacity between 1 and 65,535 GB." }
            case .archive: break
            }
            return fileError
        } catch { return error.localizedDescription }
    }

    private var actionLabel: String {
        if pullOnly { return "Pull" }
        if method == .archive { return "Import" }
        if method == .linux, iso != nil { return "Create and Start" }
        return "Create"
    }

    private var command: TartCommand? {
        if pullOnly { return reference.isEmpty ? nil : .pull(reference) }
        guard !name.isEmpty else { return nil }
        switch method {
        case .image: return reference.isEmpty ? nil : .clone(source, name: name)
        case .mac: return Int(disk).map { .create(name, installer: .macOS(ipsw: ipsw), diskGB: $0) }
        case .linux: return Int(disk).map { .create(name, installer: .linux, diskGB: $0) }
        case .archive: return archive.map { .importArchive($0, name: name) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: pullOnly ? "Pull OCI Image" : "New Virtual Machine",
                        symbol: pullOnly ? "arrow.down.circle" : "plus.rectangle.on.rectangle")
            if !pullOnly {
                Picker("Source", selection: $method) {
                    ForEach(Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .padding(.horizontal, 20).padding(.top, 16)
            }
            GroupedForm {
                if !pullOnly {
                    Section {
                        FormTextField("Name", text: $name, prompt: Text("Virtual machine name"))
                            .focused($focusName)
                    }
                }
                switch method {
                case .image: imageSection
                case .mac, .linux: diskSection
                case .archive:
                    Section {
                        filePicker("Archive", type: "tvm", selection: $archive)
                    } footer: {
                        Text("Choose a .tvm file made with Tart’s export command.")
                    }
                }
            }
            .frame(height: pullOnly ? 165 : 225)
            SheetActions(label: actionLabel,
                         error: validation, disabled: command == nil || !workspace.available) {
                guard let command else { return }
                validateFile()
                guard fileError == nil else { return }
                if workspace.perform(command, startWithISO: method == .linux ? iso : nil) != nil {
                    workspace.sheet = nil
                }
            }
        }
        .frame(width: 510)
        .onChange(of: selectedFile, initial: true) { validateFile() }
        .onAppear { focusName = !pullOnly }
    }

    private var imageSection: some View {
        Section {
            FormRow("Tart image") {
                Menu("Choose Image") {
                    let cached = workspace.machines.filter { !$0.isLocal }
                    if !cached.isEmpty {
                        Section("Cached") {
                            ForEach(cached) { item in
                                Button("\(item.title) · \(ImageReference(item.name).version)") { reference = item.name }
                            }
                        }
                    }
                    Section("Cirrus Labs") {
                        ForEach(examples, id: \.1) { title, slug in
                            Button(title) { reference = "ghcr.io/cirruslabs/\(slug):latest" }
                        }
                    }
                }
                .fixedSize()
            }
            TextField("Image reference", text: $reference)
                .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                .accessibilityLabel("Image reference")
        } footer: {
            Text(pullOnly
                 ? "Download the image to Tart’s cache. You can create a virtual machine from it later."
                 : "Choose an image or paste a registry reference. Tart downloads any missing layers and creates a local copy. Images can be several gigabytes.")
        }
    }

    private var diskSection: some View {
        Section {
            if method == .mac {
                filePicker("Restore image", type: "ipsw", selection: $ipsw)
            } else {
                filePicker("Installer ISO", type: "iso", selection: $iso)
            }
            FormRow("Disk capacity") {
                NumberControl(label: "Disk capacity in GB", text: $disk, range: 1...65535, step: 5, unit: "GB")
            }
        } footer: {
            if method == .mac {
                Text(ipsw == nil
                     ? "Tart downloads the latest compatible macOS restore image. Choose a local IPSW file to skip this download."
                     : "Tart installs macOS from the selected restore image.")
            } else if iso != nil {
                Text("The machine will start in a window with the installer mounted read-only. The ISO is attached for this session only.")
            } else {
                Text("Choose an ARM64 installer to start Linux right away, or create an empty disk and use Machine → Start with ISO later.")
            }
        }
    }

    private func filePicker(_ title: LocalizedStringKey, type: String, selection: Binding<URL?>) -> some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 4)
            Text(selection.wrappedValue?.lastPathComponent ?? (type == "ipsw" ? "Latest macOS" : "No file selected"))
                .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                .help(selection.wrappedValue?.path ?? "")
            if selection.wrappedValue != nil {
                Button("Clear", systemImage: "xmark.circle.fill") { selection.wrappedValue = nil }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
            }
            Button("Choose") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [UTType(filenameExtension: type) ?? .data]
                guard panel.runModal() == .OK, let url = panel.url else { return }
                selection.wrappedValue = url
                // Re-selecting a repaired file at the same URL doesn't trigger onChange.
                validateFile()
                if type == "tvm", name.isEmpty { name = url.deletingPathExtension().lastPathComponent }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct NameView: View {
    let workspace: Workspace
    let machine: Machine
    let rename: Bool
    @State private var name: String
    @FocusState private var focus: Bool

    init(workspace: Workspace, machine: Machine, rename: Bool) {
        self.workspace = workspace
        self.machine = machine
        self.rename = rename
        var suggested = machine.title
        if !rename {
            if machine.isLocal { suggested += " Copy" }
            var suffix = 2
            let base = suggested
            while workspace.machines.contains(where: { $0.isLocal && $0.name.caseInsensitiveCompare(suggested) == .orderedSame }) {
                suggested = "\(base) \(suffix)"
                suffix += 1
            }
        }
        _name = State(initialValue: suggested)
    }

    private var command: TartCommand {
        rename ? .rename(machine, to: name) : .clone(.machine(machine), name: name)
    }

    private var error: String? {
        if let issue = workspace.version?.incompatibility(for: command) { return issue }
        if name.isEmpty || (rename && name == machine.name) { return nil }
        do { try workspace.validateDestination(MachineID(name)) }
        catch { return error.localizedDescription }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: rename ? "Rename Virtual Machine" : machine.isLocal ? "Duplicate Virtual Machine" : "Create Virtual Machine",
                        symbol: rename ? "pencil" : "plus.square.on.square")
            VStack(alignment: .leading, spacing: 12) {
                Text(machine.name).lineLimit(2).truncationMode(.middle).foregroundStyle(.secondary)
                TextField("Name", text: $name).textFieldStyle(.roundedBorder).focused($focus)
                if !rename && machine.isLocal {
                    Text("The new machine starts without shared folders.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            SheetActions(label: rename ? "Rename" : machine.isLocal ? "Duplicate" : "Create",
                         error: error, disabled: !workspace.available || workspace.busy(machine) || name.isEmpty || name == machine.name) {
                workspace.sheet = nil
                workspace.perform(command)
            }
        }
        .frame(width: 460)
        .onAppear { focus = true }
    }
}
