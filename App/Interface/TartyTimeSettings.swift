import AppCore
import FormsUI
import FritzChatUI
import FritzUpdateUI
import FritzUpdates
import SettingsUI
import SwiftUI

struct TartyTimeSettings: View {
    private enum Pane { case general, menuBar, tart, shortcuts, updates }
    @State private var selection = Pane.general
    @AppStorage("appearance") private var appearance = AppAppearance.system
    @AppStorage(UpdatePreferences.key) private var channel = AppUpdateChannel.release.rawValue
    @Bindable var workspace: Workspace
    @ObservedObject var updater: AppUpdater

    private var panes: [SettingsPane<Pane>] {
        [
            SettingsPane("General", systemImage: "gearshape.fill", color: .gray, id: Pane.general,
                         keywords: ["Appearance", "Refresh", "Headless", "SSH", "Start Mode"]),
            SettingsPane("Menu Bar", systemImage: "menubar.rectangle", color: .teal, id: Pane.menuBar,
                         keywords: ["Menubar", "Status Item", "Stopped", "Hardware", "CPU", "Memory"]),
            SettingsPane("Tart", systemImage: "terminal.fill", color: .indigo, id: Pane.tart,
                         keywords: ["Command Line", "Executable", "Library"]),
            SettingsPane("Shortcuts", systemImage: "keyboard.fill", color: .blue, id: Pane.shortcuts),
            SettingsPane("Updates", systemImage: "arrow.down.circle.fill", color: .green, id: Pane.updates,
                         keywords: ["Beta", "Release", "Version", "Automatic"]),
        ]
    }

    var body: some View {
        SettingsBrowser(selection: $selection, groups: [SettingsPaneGroup("TartyTime", panes: panes)]) { pane in
            Group {
                switch pane {
                case .general: general
                case .menuBar: menuBar
                case .tart: tart
                case .shortcuts: shortcuts
                case .updates: updates
                }
            }
            .frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 660, idealWidth: 740, minHeight: 420, idealHeight: 530)
        .fritzWindowBackground(resizable: true)
    }

    private var general: some View {
        SettingsForm {
            Section("General") {
                SettingsPicker("Appearance", selection: $appearance, style: .segmented) {
                    ForEach(AppAppearance.allCases) { option in Text(option.title).tag(option) }
                }
                SettingsPicker("Refresh library", selection: $workspace.refreshSeconds) {
                    Text("Manually").tag(0)
                    ForEach([5, 10, 30, 60], id: \.self) { seconds in
                        Text("Every \(seconds) seconds").tag(seconds)
                    }
                }
            }
            Section {
                SettingsPicker("Default start mode", selection: $workspace.defaultMode) {
                    ForEach(RunMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
                }
                FormTextField("Default SSH user", text: $workspace.sshUser, prompt: Text("admin"))
            } header: {
                Text("Virtual Machines")
            } footer: {
                if !Validation.user(workspace.sshUser) {
                    Text("Use letters, numbers, periods, dashes or underscores in the SSH user.").foregroundStyle(.red)
                } else {
                    Text("Headless machines run without a display window. Closing TartyTime leaves running machines on.")
                }
            }
        }
    }

    private var menuBar: some View {
        SettingsForm {
            Section {
                SettingsToggle("Show TartyTime in the menu bar", isOn: $workspace.showMenuBar)
            } header: {
                Text("Menu Bar")
            } footer: {
                Text("Keep TartyTime available when you close the library. Click the display icon to manage local virtual machines.")
            }
            Section("Virtual Machines") {
                SettingsToggle("Expand stopped machines",
                               subtitle: "You can also collapse or expand this list in the menu bar.",
                               isOn: $workspace.expandStoppedMachines)
                SettingsToggle("Show CPU and memory",
                               subtitle: "Show the cores and memory assigned to each machine.",
                               isOn: $workspace.showMenuBarHardware)
            }
            .disabled(!workspace.showMenuBar)
        }
    }

    private var tart: some View {
        SettingsForm {
            Section {
                SettingsRow("Tart", subtitle: workspace.version.map { "Version \($0.description)" } ?? "Version unavailable") {
                    FritzButton("Choose") { workspace.chooseTart() }
                        .disabled(!workspace.canChangeExecutable)
                }
                if let url = workspace.client.executable {
                    Text(url.path).textSelection(.enabled).font(.system(.callout, design: .monospaced))
                }
                if let notice = workspace.version?.notice {
                    Label(notice, systemImage: "exclamationmark.triangle").font(.callout)
                }
                if !workspace.customPath.isEmpty {
                    FritzButton("Use Automatic Detection") { workspace.setExecutable("") }
                        .disabled(!workspace.canChangeExecutable)
                }
                Link("Tart Documentation", destination: URL(string: "https://tart.run/quick-start/")!)
                    .buttonStyle(.link)
            } header: {
                Text("Command Line")
            } footer: {
                Text("TartyTime runs the selected executable with your account. Choose a trusted copy of Tart.")
            }
            Section {
                SettingsRow("Tart home", subtitle: "\(workspace.client.library.home.path)") {
                    FritzButton("Show in Finder") { NSWorkspace.shared.open(workspace.client.library.home) }
                }
            } header: {
                Text("Library")
            } footer: {
                Text("TartyTime uses the same library as the Tart CLI. Set TART_HOME before launching to use another library.")
            }
        }
    }

    private var shortcuts: some View {
        SettingsForm {
            Section("Library") {
                SettingsRow("New virtual machine") { FormShortcut(["⌘", "N"], accessibilityLabel: "Command N") }
                SettingsRow("Open archive or installer") { FormShortcut(["⌘", "O"], accessibilityLabel: "Command O") }
                SettingsRow("Pull OCI image") { FormShortcut(["⇧", "⌘", "P"], accessibilityLabel: "Shift Command P") }
                SettingsRow("Refresh library") { FormShortcut(["⌘", "R"], accessibilityLabel: "Command R") }
                SettingsRow("Show activity") { FormShortcut(["⌥", "⌘", "0"], accessibilityLabel: "Option Command zero") }
            }
            Section("Selected Machine") {
                SettingsRow("Start in window") { FormShortcut(["⌘", "↩"], accessibilityLabel: "Command Return") }
                SettingsRow("Start headless") { FormShortcut(["⇧", "⌘", "↩"], accessibilityLabel: "Shift Command Return") }
                SettingsRow("Configure") { FormShortcut(["⌘", "I"], accessibilityLabel: "Command I") }
                SettingsRow("Duplicate") { FormShortcut(["⌘", "D"], accessibilityLabel: "Command D") }
                SettingsRow("Show in Finder") { FormShortcut(["⇧", "⌘", "R"], accessibilityLabel: "Shift Command R") }
            }
        }
    }

    private var updates: some View {
        SettingsForm {
            Section {
                SettingsRow("TartyTime", subtitle: "Version \(UpdatePreferences.version)") {
                    FritzButton("Check for Updates") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
                AppUpdateChannelPicker(selection: $channel, updater: updater, channels: UpdatePreferences.channels)
                    .disabled(!updater.isConfigured)
                AppUpdateChecksToggle(updater: updater)
            } header: {
                Text("Updates")
            } footer: {
                if !updater.isConfigured {
                    Text("Update checks are unavailable in this local build.")
                } else if updater.startupState == .failed {
                    Text("TartyTime couldn’t start the updater. Reopen the app to try again.")
                } else if channel == AppUpdateChannel.beta.rawValue {
                    Text("You’ll receive beta versions and stable releases.")
                } else {
                    Text("You’ll receive stable releases only.")
                }
            }
        }
    }
}
