import AppCore
import SwiftUI
import UniformTypeIdentifiers

struct LibraryCommands: Commands {
    let workspace: Workspace
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.activeLibrary) private var focused

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Virtual Machine…") { present(.new) }
                .keyboardShortcut("n")
                .disabled(!workspace.available || workspace.sheet != nil)
            Button("Open Archive or Installer…") {
                openWindow(id: "library")
                let panel = NSOpenPanel()
                panel.title = "Open a Tart Archive, macOS Restore Image or Linux Installer"
                panel.allowedContentTypes = ["tvm", "ipsw", "iso"].compactMap { UTType(filenameExtension: $0) }
                if panel.runModal() == .OK { workspace.reviewFiles(panel.urls) }
            }
            .keyboardShortcut("o")
            .disabled(!workspace.available || workspace.sheet != nil)
            Button("Pull OCI Image…") { present(.pull) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(!workspace.available || workspace.sheet != nil)
        }
        CommandMenu("Machine") {
            if let focused, let machine = focused.selected {
                MachineMenu(workspace: focused, machine: machine)
                    .disabled(!focused.available || focused.busy(machine) || focused.sheet != nil)
                Divider()
            }
            Button("Refresh Library") { workspace.reload() }
                .keyboardShortcut("r")
                .disabled(workspace.client.executable == nil || workspace.refreshing)
            Button("Show Activity") {
                openWindow(id: "library")
                workspace.showActivity = true
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            .disabled(workspace.client.executable == nil)
        }
        CommandGroup(replacing: .help) {
            Link("TartyTime Help", destination: URL(string: "https://tartytime.gabrielh-612.workers.dev/#start")!)
            Link("Tart Documentation", destination: URL(string: "https://tart.run/quick-start/")!)
        }
    }

    private func present(_ sheet: LibrarySheet) {
        openWindow(id: "library")
        workspace.sheet = sheet
    }
}

extension FocusedValues {
    @Entry var activeLibrary: Workspace?
    @Entry var librarySearchFocused: Bool?
}

struct MachineMenu: View {
    let workspace: Workspace
    let machine: Machine
    @FocusedValue(\.librarySearchFocused) private var searchFocused

    var body: some View {
        if machine.canStart {
            Button(machine.state == .suspended ? "Resume in Window" : "Start in Window", systemImage: "play.fill") {
                workspace.start(machine, mode: .window)
            }
            .keyboardShortcut(.return)
            Button(machine.state == .suspended ? "Resume Headless" : "Start Headless", systemImage: "terminal") {
                workspace.start(machine, mode: .headless)
            }
            .keyboardShortcut(.return, modifiers: [.command, .shift])
            if machine.hardware?.system == "Linux" {
                Button(machine.state == .suspended ? "Resume with ISO…" : "Start with ISO…", systemImage: "opticaldisc") { workspace.startInstaller(machine) }
            }
        } else if machine.isRunning {
            if workspace.canSuspend(machine) {
                Button("Suspend", systemImage: "pause") { workspace.perform(.suspend(machine)) }
            }
            Button("Stop…", systemImage: "stop.fill") { workspace.confirmation = .stop(machine) }
        }
        if machine.isLocal {
            Button("Configure…", systemImage: "slider.horizontal.3") { workspace.sheet = .configure(machine) }
                .keyboardShortcut("i")
                .disabled(!machine.canEdit)
            Divider()
            Button("Rename…", systemImage: "pencil") { workspace.sheet = .rename(machine) }
                .disabled(machine.state != .stopped)
            Button("Duplicate…", systemImage: "plus.square.on.square") { workspace.sheet = .clone(machine) }
                .keyboardShortcut("d")
                .disabled(machine.state != .stopped)
            Button("Export…", systemImage: "square.and.arrow.up") { workspace.export(machine) }
                .disabled(machine.state != .stopped)
            Button("Show in Finder", systemImage: "folder") { workspace.reveal(machine) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
        } else {
            Button("Create Virtual Machine…", systemImage: "plus.rectangle.on.rectangle") {
                workspace.sheet = .clone(machine)
            }
            Button("Copy Image Reference", systemImage: "doc.on.doc") { workspace.copy(machine.name) }
        }
        Divider()
        Button(machine.isLocal ? "Delete…" : "Remove from Cache…", systemImage: "trash", role: .destructive) {
            workspace.confirmation = .remove(machine)
        }
        // Let the search field handle Command-Delete as a text edit.
        .keyboardShortcut(searchFocused == true ? nil : KeyboardShortcut(.delete))
        .disabled(!machine.canRemove)
    }
}

extension Workspace {
    func reveal(_ machine: Machine) {
        guard let url = client.library.directory(for: machine.id) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notify("Copied to the clipboard")
    }

    func startInstaller(_ machine: Machine) {
        let panel = NSOpenPanel()
        panel.title = "Choose an ARM64 Linux Installer"
        panel.prompt = machine.state == .suspended ? "Resume" : "Start"
        panel.allowedContentTypes = [UTType(filenameExtension: "iso") ?? .diskImage]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        start(machine, mode: .window, iso: url)
    }

    func export(_ machine: Machine) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "tvm") ?? .data]
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = machine.name + ".tvm"
        panel.prompt = "Export"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform(.exportArchive(machine, to: url))
    }
}
