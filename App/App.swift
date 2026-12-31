import AppCore
import FritzChatUI
import FritzUpdateUI
import FritzUpdates
import SwiftUI

@main
enum TartyLauncher {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst() == ["--version"] {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            print("Tarty \(version ?? "unknown")")
            return
        }
        TartyApp.main()
    }
}

struct TartyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("appearance") private var appearance = AppAppearance.system
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Tarty", id: "library") {
            if let workspace = delegate.workspace {
                LibraryView(workspace: workspace)
            } else if let failure = delegate.failure {
                ContentUnavailableView("Couldn’t Open Tarty", systemImage: "exclamationmark.triangle",
                                       description: Text(failure))
                    .frame(minWidth: 480, minHeight: 340)
            }
        }
        .defaultSize(width: 980, height: 720)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .defaultLaunchBehavior(delegate.testing ? .suppressed : .automatic)
        .onChange(of: appearance, initial: true) { appearance.apply(to: NSApp) }
        .commands {
            SidebarCommands()
            CommandGroup(after: .appInfo) {
                CheckForUpdatesCommand(updater: delegate.updater)
            }
            if let workspace = delegate.workspace {
                LibraryCommands(workspace: workspace)
            }
        }

        Settings {
            if let workspace = delegate.workspace {
                TartySettings(workspace: workspace, updater: delegate.updater)
            }
        }
        .defaultSize(width: 740, height: 530)
        .windowResizability(.contentMinSize)
        .fritzWindowStyle()

        MenuBarExtra("Tarty", systemImage: "desktopcomputer", isInserted: Binding(
            get: { delegate.workspace?.showMenuBar ?? false },
            set: { delegate.workspace?.showMenuBar = $0 }
        )) {
            if let workspace = delegate.workspace {
                Button("Show Library") { showLibrary() }
                    .onAppear { workspace.reload() }
                Divider()
                ForEach(workspace.machines.filter(\.isLocal)) { machine in
                    Menu {
                        Button("Show in Tarty") {
                            workspace.select(machine.id)
                            showLibrary()
                        }
                        if machine.isRunning {
                            Button("Stop…") {
                                showLibrary()
                                workspace.confirmation = .stop(machine)
                            }
                        } else if machine.canStart {
                            Button("Start in Window") { workspace.start(machine, mode: .window) }
                            Button("Start Headless") { workspace.start(machine, mode: .headless) }
                        }
                    } label: {
                        Label(machine.name, systemImage: machine.isRunning ? "play.fill" : "desktopcomputer")
                    }
                    .disabled(workspace.busy(machine) || !workspace.available)
                }
                Divider()
                SettingsLink()
                Button("Quit Tarty") { NSApp.terminate(nil) }
            }
        }
    }

    private func showLibrary() {
        openWindow(id: "library")
        NSApp.activate()
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let testing = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    let updater = AppUpdater(updateChannel: UserDefaults.standard.string(forKey: "updateChannel") == "beta" ? .beta : .release)
    private(set) var workspace: Workspace?
    private(set) var failure: String?

    override init() {
        super.init()
        if !testing {
            do { workspace = try Workspace.live() }
            catch { failure = error.localizedDescription }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        FritzSheetTermination.install()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !testing && workspace?.showMenuBar != true && workspace?.hasActiveWork != true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard workspace?.hasActiveWork == true else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Tarty is still working"
        alert.informativeText = "Wait for current changes to finish, or cancel transfers in Activity before quitting."
        alert.runModal()
        return .terminateCancel
    }
}
