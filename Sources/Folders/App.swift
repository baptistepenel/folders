import SwiftUI
import AppKit

@main
struct FoldersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var browser = Browser()
    @StateObject private var storage = StorageModel()

    var body: some Scene {
        WindowGroup("Folders") {
            RootView()
                .environmentObject(browser)
                .environmentObject(storage)
                .frame(minWidth: 960, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Back") { browser.goBack() }.keyboardShortcut("[", modifiers: .command)
                Button("Forward") { browser.goForward() }.keyboardShortcut("]", modifiers: .command)
                Button("Enclosing Folder") { browser.goUp() }.keyboardShortcut(.upArrow, modifiers: .command)
                Divider()
                Button("as Icons") { browser.layout = .grid }.keyboardShortcut("1", modifiers: .command)
                Button("as List") { browser.layout = .list }.keyboardShortcut("2", modifiers: .command)
                Button("Toggle Inspector") { browser.showInspector.toggle() }.keyboardShortcut("i", modifiers: [.command, .option])
                Button(browser.showHidden ? "Hide Hidden Files" : "Show Hidden Files") { browser.showHidden.toggle() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        // Needed when launched via `swift run` (no bundle) to get a dock icon and focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

struct RootView: View {
    @EnvironmentObject var b: Browser

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            switch b.screen {
            case .browse:
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        PathBar()
                        Divider()
                        ContentArea()
                        Divider()
                        StatusBar()
                    }
                    if b.showInspector {
                        Divider()
                        InspectorView().frame(width: 300)
                    }
                }
                .toolbar { BrowserToolbar() }
                .navigationTitle(b.openGroup?.label ?? b.current.lastPathComponent)
            case .storage:
                StorageView().navigationTitle("Free Up Space")
            }
        }
    }
}
