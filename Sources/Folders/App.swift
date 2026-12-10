import SwiftUI
import AppKit

@main
struct FoldersApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var browser = Browser()
    @StateObject private var storage = StorageModel()
    @AppStorage("showPathBar") private var showPathBar = false

    init() {
        // `Folders --export-icon out.png` renders the app icon and exits (used by build-app.sh).
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--export-icon"), i + 1 < args.count {
            MainActor.assumeIsolated { AppIconView.export(to: args[i + 1]) }
            exit(0)
        }
        // `Folders --leftovers` prints what the cleaner would show (debug).
        if args.contains("--leftovers") {
            for l in LeftoverScanner.scan() {
                print(l.size.bytes, "|", l.name, "|", l.places.map(\.url.lastPathComponent).joined(separator: ", "), "|", l.permissions.joined(separator: ","))
            }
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
            CommandMenu("Aller") {
                Button("Précédent") { browser.goBack() }.keyboardShortcut("[", modifiers: .command)
                Button("Suivant") { browser.goForward() }.keyboardShortcut("]", modifiers: .command)
                Button("Dossier parent") { browser.goUp() }.keyboardShortcut(.upArrow, modifiers: .command)
                Divider()
                Button("Départ") { browser.go(FileManager.default.homeDirectoryForCurrentUser) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Téléchargements") { browser.go(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")) }
                    .keyboardShortcut("l", modifiers: [.command, .option])
                Button("Applications") { browser.go(URL(fileURLWithPath: "/Applications")) }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Divider()
                Button("Stockage") { browser.screen = .storage }.keyboardShortcut("s", modifiers: [.command, .shift])
            }
            CommandGroup(after: .toolbar) {
                Button("Par icônes") { browser.layout = .grid }.keyboardShortcut("1", modifiers: .command)
                Button("Par liste") { browser.layout = .list }.keyboardShortcut("2", modifiers: .command)
                Divider()
                Button(showPathBar ? "Masquer la barre du chemin" : "Afficher la barre du chemin") { showPathBar.toggle() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                Button(browser.showInspector ? "Masquer l'inspecteur" : "Afficher l'inspecteur") { browser.showInspector.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                Button(browser.showHidden ? "Masquer les fichiers cachés" : "Afficher les fichiers cachés") { browser.showHidden.toggle() }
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
    @AppStorage("showPathBar") private var showPathBar = false

    var body: some View {
        VStack(spacing: 0) {
            if showPathBar || b.editingPath {
                PathBar()
                Divider()
            }
            ContentArea()
            Divider()
            StatusBar()
        }
        .background(
            Button("") { b.editingPath = true }.keyboardShortcut("l", modifiers: .command).hidden()
        )
        .animation(.snappy(duration: 0.15), value: b.editingPath)
        .navigationTitle(b.title)
        .searchable(text: $b.search, placement: .toolbar, prompt: "Rechercher dans « \(b.title) »")
        .toolbar { BrowserToolbar() }
        .inspector(isPresented: $b.showInspector) {
            InspectorView().inspectorColumnWidth(min: 260, ideal: 290, max: 360)
        }
    }
}
