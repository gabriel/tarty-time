import AppCore
import FritzChatUI
import FritzUpdateUI
import FritzUpdates
import SwiftUI

@main
enum TartyTimeLauncher {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst() == ["--version"] {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            print("TartyTime \(version ?? "unknown")")
            return
        }
        TartyTimeApp.main()
    }
}

struct TartyTimeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("appearance") private var appearance = AppAppearance.system

    var body: some Scene {
        Window("TartyTime", id: "library") {
            if let workspace = delegate.workspace {
                LibraryView(workspace: workspace)
            } else if let failure = delegate.failure {
                ContentUnavailableView("Couldn’t Open TartyTime", systemImage: "exclamationmark.triangle",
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
                TartyTimeSettings(workspace: workspace, updater: delegate.updater)
            }
        }
        .defaultSize(width: 740, height: 530)
        .windowResizability(.contentMinSize)
        .fritzWindowStyle()

        MenuBarExtra("TartyTime", systemImage: "desktopcomputer", isInserted: Binding(
            get: { delegate.workspace?.showMenuBar ?? false },
            set: { delegate.workspace?.showMenuBar = $0 }
        )) {
            if let workspace = delegate.workspace {
                MachinePanel(workspace: workspace)
                    .task { await workspace.refresh() }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let testing = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    let updater = AppUpdater(updateChannel: UpdatePreferences.initialChannel())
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
        alert.messageText = "TartyTime is still working"
        alert.informativeText = "Wait for current changes to finish, or cancel transfers in Activity before quitting."
        alert.runModal()
        return .terminateCancel
    }
}
