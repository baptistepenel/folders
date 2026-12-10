import Foundation
import SwiftUI
import AppKit

enum Grouping: String, CaseIterable { case none = "Aucun", date = "Date" }

/// Finder's "Trier par" options.
enum SortKey: String, CaseIterable {
    case name = "Nom", kind = "Type", opened = "Date de dernière ouverture", added = "Date de l'ajout",
         modified = "Date de modification", created = "Date de création", size = "Taille"
}
enum Layout: String { case grid, list, columns }
enum Screen: Hashable { case browse, storage }

struct DateSection: Identifiable {
    let id: Int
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
    var id: String { title }
    let title: String
    let detail: String
    let urls: [URL]
}

/// All derived state is computed once per change, never inside `body`.
@MainActor
final class Browser: ObservableObject {
    @Published private(set) var current: URL
    @Published private(set) var items: [FileItem] = [] { didSet { recompute(); recomputeStats() } }
    @Published private(set) var loading = false
    @Published var grouping: Grouping = .none { didSet { recompute() } }
    @Published var layout: Layout = Layout(rawValue: UserDefaults.standard.string(forKey: "layout") ?? "") ?? .grid {
        didSet { UserDefaults.standard.set(layout.rawValue, forKey: "layout") }
    }
    @Published var sortKey: SortKey = SortKey(rawValue: UserDefaults.standard.string(forKey: "sortKey") ?? "") ?? .name {
        didSet { UserDefaults.standard.set(sortKey.rawValue, forKey: "sortKey"); recompute() }
    }
    @Published var showInspector = true
    @Published var showHidden = false { didSet { reload() } }
    @Published var screen: Screen = .browse
    @Published var editingPath = false
    @Published var selection: Set<URL> = [] { didSet { if selection != oldValue { retarget() } } }
    @Published var search = "" { didSet { recompute() } }
    @Published var openGroup: FileKind? = nil { didSet { recompute() } }
    @Published private(set) var folderSizes: [URL: Int64] = [:]

    // Derived
    @Published private(set) var visible: [FileItem] = []
    @Published private(set) var folders: [FileItem] = []
    @Published private(set) var kindStacks: [(kind: FileKind, items: [FileItem])] = []
    @Published private(set) var dateSections: [DateSection] = []
    @Published private(set) var breakdown: [KindStat] = []
    @Published private(set) var suggestions: [Suggestion] = []
    @Published private(set) var totalSize: Int64 = 0

    // Inspector target: the single selected folder, else the current folder.
    @Published private(set) var inspected: URL
    @Published private(set) var analyzing = false
    private var sizingCurrent = false
    private var other: (items: [FileItem], sizes: [URL: Int64]) = ([], [:])
    @Published private(set) var inspectedItems: [FileItem] = []
    private var analyzeTask: Task<Void, Never>?

    private var back: [URL] = []
    private var forward: [URL] = []
    private var loadTask: Task<Void, Never>?
    private var sizeTask: Task<Void, Never>?
    private var watcher: DispatchSourceFileSystemObject?
    private var watchDebounce: DispatchWorkItem?

    init(start: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")) {
        current = start
        inspected = start
        reload()
    }

    var canGoBack: Bool { !back.isEmpty || openGroup != nil }
    var canGoForward: Bool { !forward.isEmpty }
    var title: String { openGroup?.label ?? displayName(current) }

    // MARK: Network servers (virtual folder listing the server's mounted shares)

    static let serverScheme = "folders-server"
    private(set) var serverShares: [String: [URL]] = [:]

    static func serverURL(_ name: String) -> URL { URL(string: "\(serverScheme)://\(name)")! }
    func isServer(_ u: URL) -> Bool { u.scheme == Self.serverScheme }

    func openServer(_ name: String, shares: [URL]) {
        serverShares[name] = shares
        go(Self.serverURL(name))
    }

    func displayName(_ u: URL) -> String {
        if isServer(u) { return u.host ?? "" }
        return u.path == "/" ? "Macintosh HD" : FileManager.default.displayName(atPath: u.path)
    }

    // MARK: Navigation

    func go(_ url: URL) {
        screen = .browse
        guard url != current else { openGroup = nil; return }
        back.append(current); forward.removeAll()
        move(to: url)
    }
    func goBack() {
        if openGroup != nil { openGroup = nil; return }
        guard let u = back.popLast() else { return }
        forward.append(current); move(to: u)
    }
    func goForward() {
        guard let u = forward.popLast() else { return }
        back.append(current); move(to: u)
    }
    func goUp() { if !isServer(current), current.path != "/" { go(current.deletingLastPathComponent()) } }

    private func move(to url: URL) {
        current = url
        openGroup = nil; selection = []; search = ""
        retarget()
        reload()
    }

    func open(_ item: FileItem) {
        if item.isBrowsable { go(item.url) } else { NSWorkspace.shared.open(item.url) }
    }

    func openSelection() {
        for u in selection { if let i = items.first(where: { $0.url == u }) { open(i) } }
    }

    func goToTyped(_ text: String) {
        let path = (text as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { NSSound.beep(); return }
        let u = URL(fileURLWithPath: path)
        if isDir.boolValue { go(u) } else { go(u.deletingLastPathComponent()); selection = [u] }
    }

    var pathComponents: [URL] {
        if isServer(current) { return [current] }
        var out: [URL] = []; var u = current
        while u.path != "/" { out.insert(u, at: 0); u = u.deletingLastPathComponent() }
        out.insert(URL(fileURLWithPath: "/"), at: 0)
        return out
    }

    // MARK: Loading (off the main thread)

    func reload() {
        let dir = current, hidden = showHidden
        let shares = serverShares[current.host ?? ""]
        loadTask?.cancel(); sizeTask?.cancel()
        loading = true
        sizingCurrent = true
        if inspected == current { analyzing = true }
        loadTask = Task.detached(priority: .userInitiated) { [weak self] in
            let list = dir.scheme == Browser.serverScheme
                ? (shares ?? []).compactMap(FileLoader.item(for:))
                : FileLoader.list(dir, showHidden: hidden)
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self, self.current == dir else { return }
                self.folderSizes = [:]
                self.items = list
                self.loading = false
                self.computeFolderSizes()
                self.watch()
            }
        }
    }

    private func computeFolderSizes() {
        let folders = items.filter(\.isDirectory).map(\.url)
        let dir = current
        sizeTask = Task.detached(priority: .utility) { [weak self] in
            await Self.measure(folders) { chunk in self?.applySizes(chunk, for: dir) }
            if Task.isCancelled { return }
            await MainActor.run { self?.finishSizing(dir) }
        }
    }

    /// Sizes each folder, handing results back in batches (~4x/second).
    nonisolated static func measure(_ folders: [URL], apply: @escaping @MainActor ([URL: Int64]) -> Void) async {
        var batch: [URL: Int64] = [:]
        var lastFlush = Date()
        for f in folders {
            if Task.isCancelled { return }
            // Volume roots (NAS shares, disks): read used space instead of walking the whole drive.
            let v = try? f.resourceValues(forKeys: [.isVolumeKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey])
            if v?.isVolume == true, let t = v?.volumeTotalCapacity, let a = v?.volumeAvailableCapacity {
                batch[f] = Int64(t - a)
            } else {
                batch[f] = FileLoader.deepSize(f)
            }
            if Date().timeIntervalSince(lastFlush) > 0.25 || f == folders.last {
                let chunk = batch; batch = [:]; lastFlush = Date()
                await MainActor.run { apply(chunk) }
            }
        }
    }

    private func applySizes(_ chunk: [URL: Int64], for dir: URL) {
        guard dir == current else { return }
        folderSizes.merge(chunk) { $1 }
        if sortKey == .size { recompute() }
        recomputeStats()
    }

    private func finishSizing(_ dir: URL) {
        guard dir == current else { return }
        sizingCurrent = false
        if inspected == current { analyzing = false }
    }

    // MARK: Inspector target

    private func retarget() {
        var target = current
        if selection.count == 1, let u = selection.first, !isServer(u),
           (try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])).map({ $0.isDirectory == true && $0.isPackage != true }) == true {
            target = u
        }
        guard target != inspected else { return }
        inspected = target
        analyzeTask?.cancel()
        if target == current {
            analyzing = sizingCurrent
            recomputeStats()
            return
        }
        other = ([], [:]); analyzing = true; recomputeStats()
        let hidden = showHidden
        analyzeTask = Task.detached(priority: .userInitiated) { [weak self] in
            let list = FileLoader.list(target, showHidden: hidden)
            if Task.isCancelled { return }
            await MainActor.run {
                guard let self, self.inspected == target else { return }
                self.other = (list, [:]); self.recomputeStats()
            }
            await Self.measure(list.filter(\.isDirectory).map(\.url)) { chunk in
                guard let self, self.inspected == target else { return }
                self.other.sizes.merge(chunk) { $1 }; self.recomputeStats()
            }
            if Task.isCancelled { return }
            await MainActor.run { if self?.inspected == target { self?.analyzing = false } }
        }
    }

    private func watch() {
        watcher?.cancel()
        guard !isServer(current) else { return }
        let fd = Darwin.open(current.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in
            // Downloads in progress fire many events; coalesce.
            self?.watchDebounce?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.reload() }
            self?.watchDebounce = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        watcher = src
    }

    func size(of item: FileItem) -> Int64? {
        item.isDirectory ? folderSizes[item.url] : item.size
    }

    func total(_ list: [FileItem]) -> Int64 { list.reduce(0) { $0 + (size(of: $1) ?? 0) } }
    private func total(_ list: [FileItem], _ sizes: [URL: Int64]) -> Int64 {
        list.reduce(0) { $0 + ($1.isDirectory ? sizes[$1.url] ?? 0 : $1.size) }
    }

    // MARK: Derived

    private func recompute() {
        let base = search.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(search) }
        let scoped = openGroup.map { g in base.filter { $0.kind == g && !$0.isBrowsable } } ?? base
        let byName: (FileItem, FileItem) -> Bool = { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        // Dates and sizes: newest / largest first, like Finder.
        switch sortKey {
        case .name: visible = scoped.sorted(by: byName)
        case .kind: visible = scoped.sorted { $0.kind.label == $1.kind.label ? byName($0, $1) : $0.kind.label < $1.kind.label }
        case .opened: visible = scoped.sorted { $0.opened > $1.opened }
        case .added: visible = scoped.sorted { $0.added > $1.added }
        case .modified: visible = scoped.sorted { $0.modified > $1.modified }
        case .created: visible = scoped.sorted { $0.created > $1.created }
        case .size: visible = scoped.sorted { (size(of: $0) ?? 0) > (size(of: $1) ?? 0) }
        }
        folders = visible.filter(\.isBrowsable)
        let loose = visible.filter { !$0.isBrowsable }
        kindStacks = Dictionary(grouping: loose, by: \.kind)
            .map { ($0.key, $0.value) }
            .sorted { $0.1.reduce(0) { $0 + $1.size } > $1.1.reduce(0) { $0 + $1.size } }
        dateSections = grouping == .date ? Self.byDate(visible) : []
    }

    private func recomputeStats() {
        let (its, sizes) = inspected == current ? (items, folderSizes) : other
        totalSize = total(its, sizes)
        var stats = Dictionary(grouping: its.filter { !$0.isBrowsable }, by: \.kind).map {
            KindStat(label: $0.key.label, color: $0.key.color, size: total($0.value, sizes))
        }
        stats += its.filter(\.isBrowsable).map {
            KindStat(label: $0.name, color: FileKind.folder.color, size: sizes[$0.url] ?? 0)
        }
        breakdown = stats.filter { $0.size > 0 }.sorted { $0.size > $1.size }
        inspectedItems = its
        suggestions = makeSuggestions(its, sizes)
    }

    private static func byDate(_ list: [FileItem]) -> [DateSection] {
        let cal = Calendar.current
        let thisYear = cal.component(.year, from: .now)
        func bucket(_ d: Date) -> (Int, String) {
            if cal.isDateInToday(d) { return (0, tr("Aujourd'hui")) }
            if cal.isDateInYesterday(d) { return (1, tr("Hier")) }
            let days = cal.dateComponents([.day], from: d, to: .now).day ?? 0
            if days < 7 { return (2, tr("7 jours précédents")) }
            if days < 30 { return (3, tr("30 jours précédents")) }
            let y = cal.component(.year, from: d)
            if y == thisYear { return (4, tr("Plus tôt cette année")) }
            return (5 + thisYear - y, String(y))
        }
        var titles: [Int: String] = [:]
        let groups = Dictionary(grouping: list) { item -> Int in
            let b = bucket(item.modified); titles[b.0] = b.1; return b.0
        }
        return groups.keys.sorted().map { k in
            DateSection(id: k, title: titles[k] ?? "", items: groups[k]!.sorted { $0.modified > $1.modified })
        }
    }

    private func makeSuggestions(_ items: [FileItem], _ sizes: [URL: Int64]) -> [Suggestion] {
        func total(_ l: [FileItem]) -> Int64 { self.total(l, sizes) }
        var out: [Suggestion] = []
        let installed = InstalledApps.names
        let dupes = items.filter { $0.kind == .installer }.filter { item in
            let stem = InstalledApps.stem(item.url.deletingPathExtension().lastPathComponent)
            return stem.count > 2 && installed.contains { $0.count > 2 && stem.hasPrefix($0) }
        }
        if !dupes.isEmpty {
            out.append(Suggestion(
                title: plural(dupes.count, "installeur", "installeurs", "installer", "installers") + " · \(total(dupes).bytes)",
                detail: dupes.count == 1 ? L("\(dupes[0].name) est déjà installée.", "\(dupes[0].name) is already installed.") : "Ces apps sont déjà installées.",
                urls: dupes.map(\.url)))
        }
        let cutoff = Date.now.addingTimeInterval(-90 * 86400)
        let old = items.filter { !$0.isDirectory && $0.size > 200_000_000 && $0.modified < cutoff }
        if !old.isEmpty {
            out.append(Suggestion(
                title: plural(old.count, "gros fichier", "gros fichiers", "large file", "large files") + " · \(total(old).bytes)",
                detail: tr("Plus de 200 Mo, pas ouvert depuis 3 mois."), urls: old.map(\.url)))
        }
        return out
    }

    // MARK: Actions

    func trash(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { [weak self] _, _ in
            Task { @MainActor in self?.selection.subtract(urls); self?.reload() }
        }
    }

}

/// Installed app names, read once (and refreshed at most every minute).
enum InstalledApps {
    nonisolated(unsafe) private static var cache: (Date, Set<String>)?

    static var names: Set<String> {
        if let c = cache, Date().timeIntervalSince(c.0) < 60 { return c.1 }
        let dirs = ["/Applications", "/Applications/Utilities",
                    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path]
        let set = Set(dirs.flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
            .filter { $0.hasSuffix(".app") }
            .map { stem(String($0.dropLast(4))) })
        cache = (Date(), set)
        return set
    }

    /// "PhotoEditor-3.2" → "photoeditor"
    static func stem(_ s: String) -> String {
        String(s.lowercased().prefix { !$0.isNumber }.filter(\.isLetter))
    }
}
