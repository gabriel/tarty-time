import AppCore
import ScreenCaptureKit
import SwiftUI
import SwiftUISnapshotTesting
import XCTest
@testable import TartyTimeApp

@MainActor final class WindowTests: XCTestCase {
    func testLibraryWindow() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let view = LibraryView(workspace: workspace, automaticRefresh: false).defaultAppStorage(fixture.defaults)
        let window = host(view, size: CGSize(width: 980, height: 720))
        defer { window.close() }
        try await capture(window, "library")
        XCTAssertNotNil(window.toolbar)
        XCTAssertEqual(workspace.selected?.name, "macOS Tahoe")
        let list = try XCTUnwrap(findList(in: window.contentView))
        XCTAssertGreaterThanOrEqual(list.numberOfRows, workspace.machines.count)
        let firstRow = list.selectedRow
        XCTAssertGreaterThanOrEqual(firstRow, 0)
        window.makeFirstResponder(list)
        list.selectRowIndexes(IndexSet(integer: firstRow + 1), byExtendingSelection: false)
        window.appearance = NSAppearance(named: .darkAqua)
        try await capture(window, "running-dark")
        XCTAssertEqual(workspace.selected?.name, "Ubuntu Server")
        workspace.select(workspace.machines[4].id)
        window.setContentSize(CGSize(width: 760, height: 560))
        try await capture(window, "image-compact")

        window.appearance = NSAppearance(named: .aqua)
        workspace.select(workspace.machines[0].id)
        try await capture(window, "library-compact")
        await fixture.tart.setVersion("2.39.0")
        await workspace.refresh()
        try await capture(window, "tart-read-only")
        XCTAssertFalse(workspace.available)
        XCTAssertNil(workspace.libraryError)
        XCTAssertEqual(list.selectedRow, firstRow)
        await fixture.tart.setVersion("3.0.0")
        await workspace.refresh()
        try await capture(window, "tart-unsupported")
        XCTAssertNotNil(workspace.libraryError)
        await fixture.tart.setVersion("2.43.0")
        await workspace.refresh()
        XCTAssertTrue(workspace.available)
        workspace.query = "Ubuntu"
        XCTAssertEqual(workspace.visible.count, 2)
        await fixture.tart.setMachines([])
        workspace.query = ""
        await workspace.refresh()
        try await capture(window, "empty")
    }

    private func findList(in view: NSView?) -> NSTableView? {
        if let list = view as? NSTableView { return list }
        for child in view?.subviews ?? [] {
            if let list = findList(in: child) { return list }
        }
        return nil
    }

    func testSheetDismissalAndReselection() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let window = host(LibraryView(workspace: workspace, automaticRefresh: false),
                          size: CGSize(width: 980, height: 720))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(220))
        let selected = try XCTUnwrap(workspace.selected)
        let iso = fixture.root.appending(path: "Linux Installer.iso")
        let ipsw = fixture.root.appending(path: "Mac Restore.ipsw")
        let archive = fixture.root.appending(path: "Imported VM.tvm")
        for file in [iso, ipsw, archive] { try Data().write(to: file) }
        let items: [(LibrarySheet, String)] = [
            (.new, "new-sheet"), (.configure(selected), "hardware-sheet"), (.file(iso), "linux-sheet"),
            (.file(ipsw), "mac-sheet"), (.file(archive), "import-sheet"),
            (.pull, "pull-sheet"),
        ]
        for (item, name) in items {
            workspace.sheet = item
            let deadline = ContinuousClock.now + .seconds(3)
            while window.attachedSheet == nil && .now < deadline {
                try await Task.sleep(for: .milliseconds(30))
            }
            let sheet = try XCTUnwrap(window.attachedSheet)
            try await capture(sheet, name)
            XCTAssertLessThan(sheet.frame.width, window.frame.width)
            XCTAssertLessThan(sheet.frame.height, window.frame.height)
            workspace.sheet = nil
            while window.attachedSheet != nil && .now < deadline {
                try await Task.sleep(for: .milliseconds(30))
            }
            XCTAssertNil(window.attachedSheet)
            XCTAssertEqual(workspace.selected, selected)
        }
        let executed = await fixture.tart.executed
        XCTAssertEqual(executed, [.version])
    }

    func testPreferencesAndEditors() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        let vm = try XCTUnwrap(workspace.selected)
        let hardware = try XCTUnwrap(vm.hardware)
        let settings = TartyTimeSettings(workspace: workspace, updater: .init()).defaultAppStorage(fixture.defaults)
        let window = host(settings, size: CGSize(width: 740, height: 530))
        defer { window.close() }
        try await capture(window, "settings")
        let sidebar = try XCTUnwrap(findList(in: window.contentView))
        XCTAssertGreaterThanOrEqual(sidebar.numberOfRows, 5)
        sidebar.selectRowIndexes(IndexSet(integer: sidebar.selectedRow + 1), byExtendingSelection: false)
        try await capture(window, "menu-bar-settings-off")
        workspace.showMenuBar = true
        workspace.showMenuBarHardware = true
        window.setContentSize(CGSize(width: 660, height: 420))
        try await capture(window, "menu-bar-settings")
        window.setContentSize(CGSize(width: 740, height: 530))
        await fixture.tart.setVersion("2.42.0")
        await workspace.refresh()
        sidebar.selectRowIndexes(IndexSet(integer: sidebar.selectedRow + 1), byExtendingSelection: false)
        try await capture(window, "tart-settings")
        sidebar.selectRowIndexes(IndexSet(integer: sidebar.numberOfRows - 1), byExtendingSelection: false)
        try await capture(window, "updates")
        XCTAssertNil(fixture.defaults.object(forKey: UpdatePreferences.key))
        try render(ConfigurationView(workspace: workspace, machine: vm, hardware: hardware),
                   size: CGSize(width: 550, height: 535), name: "configure")
        try render(NewMachineView(workspace: workspace), size: CGSize(width: 510, height: 450), name: "new")
        let unavailable = try await Fixture(machines: [], installed: false)
        defer { unavailable.clean() }
        try render(MissingTart(workspace: unavailable.workspace), size: CGSize(width: 760, height: 550), name: "setup")
    }

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    func testMachinePanel() async throws {
        let fixture = try await Fixture()
        defer { fixture.clean() }
        let workspace = fixture.workspace
        // Keep one live panel while the list grows and shrinks so the system can
        // composite Liquid Glass without recreating the capture target.
        let host = NSHostingController(rootView: MachinePanel(workspace: workspace))
        host.sizingOptions = []
        let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        defer { panel.close() }
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentViewController = host

        func snapshot(_ name: String, dark: Bool = false) async throws -> CGFloat {
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            // Let SwiftUI apply the changed disclosure or inventory before measuring.
            await Task.yield()
            host.view.layoutSubtreeIfNeeded()
            let size = host.sizeThatFits(in: CGSize(width: 356, height: 1000))
            XCTAssertEqual(size.width, 356)
            XCTAssertGreaterThan(size.height, 80)
            XCTAssertLessThan(size.height, 480)
            panel.setContentSize(size)
            panel.center()
            panel.makeKeyAndOrderFront(nil)
            try await capture(panel, name)
            return panel.frame.height
        }
        let expanded = try await snapshot("menu-bar")
        workspace.expandStoppedMachines = false
        workspace.showMenuBarHardware = true
        let collapsed = try await snapshot("menu-bar-dark", dark: true)
        XCTAssertLessThan(collapsed, expanded)
        workspace.expandStoppedMachines = true
        workspace.defaultMode = .headless
        await fixture.tart.setMachines((1...30).map { Fixture.local("Long virtual machine name for testing \($0)") })
        await workspace.refresh()
        let scrolling = try await snapshot("menu-bar-long")
        XCTAssertGreaterThan(scrolling, expanded)
        await fixture.tart.setVersion("2.39.0")
        await workspace.refresh()
        _ = try await snapshot("menu-bar-read-only")
        await fixture.tart.setVersion("2.43.0")
        await fixture.tart.failRefresh(TartError("Unavailable"))
        await workspace.refresh()
        _ = try await snapshot("menu-bar-error")
        await fixture.tart.failRefresh(nil)
        await fixture.tart.setMachines([])
        await workspace.refresh()
        _ = try await snapshot("menu-bar-empty")
        let actions = await fixture.tart.actions
        XCTAssertTrue(actions.isEmpty)
    }

    private func host(_ view: some View, size: CGSize) -> NSWindow {
        // Render controls consistently even with the test host in the background.
        #if compiler(>=6.4)
        let host = NSHostingController(rootView: view.environment(\.appearsActive, true))
        #else
        let host = NSHostingController(rootView: view.environment(\.controlActiveState, .key))
        #endif
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.animationBehavior = .none
        window.contentViewController = host
        window.setContentSize(size)
        window.appearance = NSAppearance(named: .aqua)
        window.center()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func render(_ view: some View, size: CGSize, name: String) throws {
        let image = try snapshotImage(view: view.background(.background), size: size)
        let bitmap = try XCTUnwrap(image.representations.first as? NSBitmapImageRep)
        XCTAssertEqual(bitmap.pixelsWide, Int(size.width) * 2)
        try save(bitmap, name)
    }

    /// ScreenCaptureKit preserves the native title bar and sidebar materials.
    /// Restrict capture to the synthetic test window in this process only.
    private func capture(_ window: NSWindow, _ name: String) async throws {
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(350))
        let content = try await SCShareableContent.currentProcess
        let ownWindow = try XCTUnwrap(content.windows.first {
            $0.windowID == CGWindowID(window.windowNumber) &&
                $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        })
        let configuration = SCStreamConfiguration()
        configuration.showsCursor = false
        configuration.includeChildWindows = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.width = Int(window.frame.width * 2)
        configuration.height = Int(window.frame.height * 2)
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: ownWindow), configuration: configuration
        )
        XCTAssertEqual(image.width, configuration.width)
        try save(NSBitmapImageRep(cgImage: image), name)
    }

    private func save(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["TARTYTIME_SNAPSHOTS"] else { return }
        let url = URL(filePath: directory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: url.appending(path: "\(name).png"), options: .atomic)
    }
}
