import Foundation
import SwiftUI
import AppKit

enum Grouping: String, CaseIterable { case none = "None", kind = "Kind", date = "Date" }
enum Layout: String { case grid, list }
enum Screen: Hashable { case browse, storage }

struct DateSection: Identifiable {
    let id: String
    let title: String
    let items: [FileItem]
}

struct KindStat: Identifiable {
    var id: String { label }
    let label: String
    let color: Color
    let size: Int64
}

struct Suggestion: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    let urls: [URL]
}

@MainActor
final class Browser: ObservableObject {
    @Published private(set) var current: URL
    @Published private(set) var items: [FileItem] = []
    @Published var grouping: Grouping = .kind
    @Published var layout: Layout = .grid
    @Published var showInspector = true
    @Published var showHidden = false { didSet { reload() } }
    @Published var screen: Screen = .browse
    @Published var selection: Set<URL> = []
    @Published var search = ""
    @Published var folderSizes: [URL: Int64] = [:]
    @Published var openGroup: FileKind? = nil   // drill into a "By kind" stack

    private var back: [URL] = []
    private var forward: [URL] = []
    private var sizeTask: Task<Void, Never>?
    private var watcher: DispatchSourceFileSystemObject?

    init(start: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")) {
        current = start
        reload()
    }

    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    // MARK: Navigation

    func go(_ url: URL) {
        screen = .browse
        guard url != current else { openGroup = nil; return }
        back.append(current); forward.removeAll()
        current = url; openGroup = nil; selection = []; search = ""
        reload()
    }
    func goBack() {
        if openGroup != nil { openGroup = nil; return }
        guard let u = back.popLast() else { return }
        forward.append(current); current = u; reload()
    }
    func goForward() {
        guard let u = forward.popLast() else { return }
        back.append(current); current = u; reload()
    }
    func goUp() { go(current.deletingLastPathComponent()) }

    func open(_ item: FileItem) {
        if item.isBrowsable { go(item.url) } else { NSWorkspace.shared.open(item.url) }
    }

    func goToTyped(_ text: String) {
        let path = (text as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDir) {
            let u = URL(fileURLWithPath: path)
            if isDir.boolValue { go(u) } else { go(u.deletingLastPathComponent()); selection = [u] }
        } else { NSSound.beep() }
    }

    var pathComponents: [URL] {
        var out: [URL] = []; var u = current
        while u.path != "/" { out.insert(u, at: 0); u = u.deletingLastPathComponent() }
        out.insert(URL(fileURLWithPath: "/"), at: 0)
        return out
    }

    // MARK: Loading

    func reload() {
        items = FileLoader.list(current, showHidden: showHidden)
        folderSizes = [:]
        computeFolderSizes()
        watch()
    }

    private func computeFolderSizes() {
        sizeTask?.cancel()
        let folders = items.filter(\.isDirectory).map(\.url)
        sizeTask = Task.detached(priority: .utility) { [weak self] in
            for f in folders {
                if Task.isCancelled { return }
                let s = FileLoader.deepSize(f)
                await MainActor.run { self?.folderSizes[f] = s }
            }
        }
    }

    private func watch() {
        watcher?.cancel()
        let fd = Darwin.open(current.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            self.items = FileLoader.list(self.current, showHidden: self.showHidden)
        }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        watcher = src
    }

    func size(of item: FileItem) -> Int64? {
        item.isDirectory ? folderSizes[item.url] : item.size
    }

    // MARK: Derived

    var visible: [FileItem] {
        let base = search.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(search) }
        let scoped = openGroup.map { g in base.filter { $0.kind == g && !$0.isBrowsable } } ?? base
        return scoped.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var folders: [FileItem] { visible.filter(\.isBrowsable) }
    var looseFiles: [FileItem] { visible.filter { !$0.isBrowsable } }

    /// Kind stacks for the "By kind" grid section.
    var kindStacks: [(kind: FileKind, items: [FileItem])] {
        Dictionary(grouping: looseFiles, by: \.kind)
            .map { ($0.key, $0.value) }
            .sorted { total($0.1) > total($1.1) }
    }

    var dateSections: [DateSection] {
        let cal = Calendar.current
        func bucket(_ d: Date) -> (Int, String) {
            if cal.isDateInToday(d) { return (0, "Today") }
            if cal.isDateInYesterday(d) { return (1, "Yesterday") }
            let days = cal.dateComponents([.day], from: d, to: .now).day ?? 0
            if days < 7 { return (2, "Previous 7 days") }
            if days < 30 { return (3, "Previous 30 days") }
            if cal.isDate(d, equalTo: .now, toGranularity: .year) { return (4, "Earlier this year") }
            return (5 + (cal.component(.year, from: .now) - cal.component(.year, from: d)), String(cal.component(.year, from: d)))
        }
        let groups = Dictionary(grouping: visible) { bucket($0.modified).0 }
        return groups.keys.sorted().map { k in
            let its = groups[k]!.sorted { $0.modified > $1.modified }
            return DateSection(id: "\(k)", title: bucket(its[0].modified).1, items: its)
        }
    }

    func total(_ list: [FileItem]) -> Int64 { list.reduce(0) { $0 + (size(of: $1) ?? 0) } }

    var totalSize: Int64 { total(items) }

    /// "What takes the space": loose files by kind + each subfolder on its own.
    var breakdown: [KindStat] {
        var stats = Dictionary(grouping: items.filter { !$0.isBrowsable }, by: \.kind).map {
            KindStat(label: $0.key.label, color: $0.key.color, size: total($0.value))
        }
        stats += items.filter(\.isBrowsable).map {
            KindStat(label: $0.name, color: FileKind.folder.color, size: folderSizes[$0.url] ?? 0)
        }
        return stats.filter { $0.size > 0 }.sorted { $0.size > $1.size }
    }

    var suggestions: [Suggestion] {
        var out: [Suggestion] = []
        // Installers whose app is already in /Applications
        let installed = Set(((try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? [])
            .map { normalize($0.replacingOccurrences(of: ".app", with: "")) })
        let dupes = items.filter { $0.kind == .installer }.filter { item in
            let stem = normalize(item.url.deletingPathExtension().lastPathComponent)
            return installed.contains { !$0.isEmpty && stem.hasPrefix($0) }
        }
        if !dupes.isEmpty {
            out.append(Suggestion(
                title: "\(dupes.count) installer\(dupes.count > 1 ? "s" : "") · \(total(dupes).bytes)",
                detail: dupes.count == 1 ? "\(dupes[0].name) is already installed" : "Apps already installed in /Applications",
                urls: dupes.map(\.url)))
        }
        // Big old files
        let old = items.filter { !$0.isDirectory && $0.size > 200_000_000 && $0.modified < Date.now.addingTimeInterval(-90 * 86400) }
        if !old.isEmpty {
            out.append(Suggestion(
                title: "\(old.count) large file\(old.count > 1 ? "s" : "") · \(total(old).bytes)",
                detail: "Over 200 MB and untouched for 3 months", urls: old.map(\.url)))
        }
        return out
    }

    private func normalize(_ s: String) -> String {
        let letters = s.lowercased().prefix { !$0.isNumber }
        return String(letters.filter(\.isLetter))
    }

    // MARK: Actions

    func trash(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { [weak self] _, _ in
            Task { @MainActor in self?.reload() }
        }
    }

    /// Moves loose files into subfolders named after their kind.
    func tidy() {
        let fm = FileManager.default
        for item in items where !item.isBrowsable {
            let dir = current.appendingPathComponent(item.kind.label)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var dest = dir.appendingPathComponent(item.name)
            var n = 2
            while fm.fileExists(atPath: dest.path) {
                dest = dir.appendingPathComponent("\(item.url.deletingPathExtension().lastPathComponent) \(n).\(item.url.pathExtension)")
                n += 1
            }
            try? fm.moveItem(at: item.url, to: dest)
        }
        reload()
    }
}
