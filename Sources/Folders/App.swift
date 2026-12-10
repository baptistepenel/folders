import SwiftUI
import AppKit

@main
struct FoldersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var browser = Browser()
    @StateObject private var storage = StorageModel()

    init() {
        // `Folders --export-icon out.png` renders the app icon and exits (used by build-app.sh).
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--export-icon"), i + 1 < args.count {
            MainActor.assumeIsolated { AppIconView.export(to: args[i + 1]) }
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("Folders") {
            RootView()
                .environmentObject(browser)
                .environmentObject(storage)
                .tint(.brand)
                .frame(minWidth: 900, minHeight: 560)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Go") {
                Button("Back") { browser.goBack() }.keyboardShortcut("[", modifiers: .command)
                Button("Forward") { browser.goForward() }.keyboardShortcut("]", modifiers: .command)
                Button("Enclosing Folder") { browser.goUp() }.keyboardShortcut(.upArrow, modifiers: .command)
                Divider()
                Button("Home") { browser.go(FileManager.default.homeDirectoryForCurrentUser) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Downloads") { browser.go(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")) }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Button("Applications") { browser.go(URL(fileURLWithPath: "/Applications")) }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Divider()
                Button("Storage") { browser.screen = .storage }.keyboardShortcut("s", modifiers: [.command, .shift])
            }
            CommandGroup(after: .toolbar) {
                Button("as Icons") { browser.layout = .grid }.keyboardShortcut("1", modifiers: .command)
                Button("as List") { browser.layout = .list }.keyboardShortcut("2", modifiers: .command)
                Divider()
                Button(browser.showInspector ? "Hide Inspector" : "Show Inspector") { browser.showInspector.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                Button(browser.showHidden ? "Hide Hidden Files" : "Show Hidden Files") { browser.showHidden.toggle() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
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
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            switch b.screen {
            case .browse: BrowserScreen()
            case .storage: StorageView()
            }
        }
    }
}

struct BrowserScreen: View {
    @EnvironmentObject var b: Browser

    var body: some View {
        VStack(spacing: 0) {
            PathBar()
            Divider()
            ContentArea()
            Divider()
            StatusBar()
        }
        .navigationTitle(b.title)
        .searchable(text: $b.search, placement: .toolbar, prompt: "Search \(b.title)")
        .toolbar { BrowserToolbar() }
        .inspector(isPresented: $b.showInspector) {
            InspectorView().inspectorColumnWidth(min: 260, ideal: 290, max: 360)
        }
    }
}
