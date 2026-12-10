import SwiftUI
import AppKit

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var b: Browser
    @StateObject private var vols = VolumeList()
    @AppStorage("sidebar.favorites.open") private var favoritesOpen = true
    @AppStorage("sidebar.locations.open") private var locationsOpen = true
    private let fm = FileManager.default
    private var home: URL { fm.homeDirectoryForCurrentUser }

    /// Finder's defaults, plus ~/Developer and Pictures when they exist.
    private var favorites: [(String, String, URL)] {
        var list: [(String, String, URL)] = [
            (tr("Applications"), "square.grid.3x3", URL(fileURLWithPath: "/Applications")),
            (tr("Bureau"), "menubar.dock.rectangle", home.appendingPathComponent("Desktop")),
            (tr("Documents"), "doc", home.appendingPathComponent("Documents")),
        ]
        let dev = home.appendingPathComponent("Developer")
        if fm.fileExists(atPath: dev.path) { list.append(("Developer", "hammer", dev)) }
        let pics = home.appendingPathComponent("Pictures")
        list.append((b.displayName(pics), "photo", pics))
        list.append((tr("Téléchargements"), "arrow.down.circle", home.appendingPathComponent("Downloads")))
        return list
    }

    private func isActive(_ u: URL) -> Bool { b.screen == .browse && b.current == u && b.openGroup == nil }

    var body: some View {
        // Plain VStack, no ScrollView: in a split-view sidebar a ScrollView's hit-testing
        // drifts from its drawing under the titlebar inset (clicks landed rows below).
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                SidebarHeader(title: tr("Favoris"), open: $favoritesOpen)
                if favoritesOpen {
                    ForEach(favorites, id: \.2) { name, icon, url in
                        SidebarRow(title: name, icon: icon, active: isActive(url)) { b.go(url) }
                    }
                }

                SidebarHeader(title: tr("Emplacements"), open: $locationsOpen).padding(.top, 10)
                if locationsOpen {
                    SidebarRow(title: home.lastPathComponent, icon: "house", active: isActive(home)) { b.go(home) }
                    SidebarRow(title: "Macintosh HD", icon: "internaldrive", active: isActive(URL(fileURLWithPath: "/"))) {
                        b.go(URL(fileURLWithPath: "/"))
                    }
                    ForEach(vols.local, id: \.self) { v in
                        SidebarRow(title: v.lastPathComponent, icon: "externaldrive", active: isActive(v),
                                   eject: { vols.eject([v]) }) { b.go(v) }
                    }
                    ForEach(vols.servers) { server in
                        SidebarRow(title: server.name, icon: "server.rack",
                                   active: isActive(Browser.serverURL(server.name)),
                                   eject: { vols.eject(server.shares) }) {
                            b.openServer(server.name, shares: server.shares)
                        }
                    }
                    SidebarRow(title: tr("Corbeille"), icon: "trash", active: isActive(home.appendingPathComponent(".Trash"))) {
                        b.go(home.appendingPathComponent(".Trash"))
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            MachineFooter()
        }
    }
}

/// Section title; click anywhere on it to fold the section (Finder shows the chevron on hover).
struct SidebarHeader: View {
    let title: String
    @Binding var open: Bool
    @State private var hover = false

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } label: {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(open ? 0 : -90))
                    .opacity(hover || !open ? 1 : 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct NetworkServer: Identifiable {
    var id: String { name }
    let name: String
    let shares: [URL]
}

/// Mounted volumes, refreshed when something is mounted or ejected.
@MainActor
final class VolumeList: ObservableObject {
    @Published var local: [URL] = []
    @Published var servers: [NetworkServer] = []
    @Published private var open: Set<String> = []
    private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    func isOpen(_ server: String) -> Bool { !open.contains("closed:" + server) }
    func toggle(_ server: String) {
        let k = "closed:" + server
        withAnimation(.snappy(duration: 0.2)) { if open.contains(k) { open.remove(k) } else { open.insert(k) } }
    }

    func refresh() {
        let keys: [URLResourceKey] = [.volumeIsLocalKey, .volumeURLForRemountingKey, .volumeIsBrowsableKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var loc: [URL] = []
        var byServer: [String: [URL]] = [:]
        for u in urls where u.path != "/" {
            let v = try? u.resourceValues(forKeys: Set(keys))
            if v?.volumeIsLocal == false {
                // smb://NAS-ECROSNES._smb._tcp.local/Public → "NAS-ECROSNES"
                let host = v?.volumeURLForRemounting?.host ?? u.lastPathComponent
                let name = host.components(separatedBy: ".").first ?? host
                byServer[name, default: []].append(u)
            } else {
                loc.append(u)
            }
        }
        local = loc
        servers = byServer.keys.sorted().map { NetworkServer(name: $0, shares: byServer[$0]!.sorted { $0.lastPathComponent < $1.lastPathComponent }) }
    }

    func eject(_ urls: [URL]) {
        for u in urls { try? NSWorkspace.shared.unmountAndEjectDevice(at: u) }
        refresh()
    }
}

/// Native-looking sidebar row with a violet selection instead of the system blue.
struct SidebarRow: View {
    let title: String
    let icon: String
    let active: Bool
    var expanded: Bool? = nil
    var indent = false
    var eject: (() -> Void)? = nil
    let action: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                Label {
                    Text(title).lineLimit(1)
                } icon: {
                    Image(systemName: icon).foregroundStyle(Color.brand).frame(width: 18)
                }
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let expanded {
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .padding(.trailing, eject == nil ? 0 : 6)
            }
            if let eject {
                Button(action: eject) { Image(systemName: "eject.fill").font(.caption) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help(tr("Éjecter"))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(active ? Color.brandSoft : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// The Mac itself, pinned at the bottom. Selecting it opens Storage.
struct MachineFooter: View {
    @EnvironmentObject var b: Browser
    @EnvironmentObject var s: StorageModel

    var body: some View {
        let active = b.screen == .storage
        Button { b.screen = .storage } label: {
            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 22)).foregroundStyle(Color.brand).frame(width: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.machineName).font(.callout.weight(.medium)).lineLimit(1)
                    Bar(fraction: s.total > 0 ? Double(s.used) / Double(s.total) : 0, color: .brand, height: 4)
                    Text(L("\(s.free.bytes) libres", "\(s.free.bytes) free")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 10)
            .background(active ? Color.brandSoft : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .help(tr("Stockage (⇧⌘S)"))
        .onAppear { s.readVolume() }
    }
}

// MARK: - Toolbar

struct BrowserToolbar: ToolbarContent {
    @EnvironmentObject var b: Browser

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            ControlGroup {
                Button { b.goBack() } label: { Label(tr("Précédent"), systemImage: "chevron.left") }
                    .disabled(!b.canGoBack)
                Button { b.goForward() } label: { Label(tr("Suivant"), systemImage: "chevron.right") }
                    .disabled(!b.canGoForward)
            }
            .controlGroupStyle(.navigation)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Picker(tr("Présentation"), selection: $b.layout) {
                Label(tr("Icônes"), systemImage: "square.grid.2x2").tag(Layout.grid)
                Label(tr("Liste"), systemImage: "list.bullet").tag(Layout.list)
                Label(tr("Colonnes"), systemImage: "rectangle.split.3x1").tag(Layout.columns)
            }
            .pickerStyle(.segmented)
            .help(tr("Changer la présentation"))

            Menu {
                Picker(tr("Trier par"), selection: $b.sortKey) {
                    ForEach(SortKey.allCases, id: \.self) { Text(tr($0.rawValue)) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(tr("Trier par"), systemImage: "arrow.up.arrow.down")
            }
            .help(tr("Trier les éléments"))


            Button { b.showInspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.trailing") }
                .help(tr("Afficher ou masquer l'inspecteur (⌥⌘I)"))
        }
    }
}

// MARK: - Path bar (breadcrumb + ⌘L)

struct PathBar: View {
    @EnvironmentObject var b: Browser
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 3) {
            if b.editingPath {
                Image(systemName: "folder").foregroundStyle(Color.brand)
                TextField(tr("Aller au dossier"), text: $typed)
                    .textFieldStyle(.plain).font(.callout.monospaced())
                    .focused($focused)
                    .onSubmit { b.goToTyped(typed); b.editingPath = false }
                    .onExitCommand { b.editingPath = false }
                    .onChange(of: focused) { _, f in if !f { b.editingPath = false } }
                    .onAppear { typed = b.current.path; focused = true }
            } else {
                ForEach(Array(b.pathComponents.enumerated()), id: \.offset) { i, url in
                    if i > 0 { Image(systemName: "chevron.compact.right").font(.caption).foregroundStyle(.tertiary) }
                    let last = url == b.current && b.openGroup == nil
                    Button { b.go(url) } label: {
                        HStack(spacing: 4) {
                            if i == 0 { Image(systemName: "internaldrive").font(.caption) }
                            Text(b.displayName(url))
                        }
                    }
                    .buttonStyle(.plain)
                    .fontWeight(last ? .semibold : .regular)
                    .foregroundStyle(last ? .primary : .secondary)
                }
                if let g = b.openGroup {
                    Image(systemName: "chevron.compact.right").font(.caption).foregroundStyle(.tertiary)
                    Text(g.label).fontWeight(.semibold)
                }
                Spacer(minLength: 12)
                Text(tr("⌘L pour taper un chemin")).font(.caption).foregroundStyle(.tertiary)
            }
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 14).frame(height: 32)
    }
}

// MARK: - Content

struct ContentArea: View {
    @EnvironmentObject var b: Browser

    var body: some View {
        Group {
            if b.layout == .columns {
                ColumnContent()
            } else if b.loading && b.items.isEmpty {
                ProgressView().controlSize(.small)
            } else if b.visible.isEmpty {
                ContentUnavailableView(b.search.isEmpty ? tr("Dossier vide") : L("Aucun résultat pour « \(b.search) »", "No Results for “\(b.search)”"),
                                       systemImage: b.search.isEmpty ? "folder" : "magnifyingglass")
            } else if b.layout == .list {
                ListContent()
            } else {
                ScrollView {
                    GridContent().padding(.horizontal, 22).padding(.vertical, 16)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .onTapGesture { b.selection = [] }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

struct GridContent: View {
    @EnvironmentObject var b: Browser
    private let cols = [GridItem(.adaptive(minimum: 136, maximum: 170), spacing: 18, alignment: .top)]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14, pinnedViews: []) {
            grid { ForEach(b.visible) { tile($0) } }
        }
    }

    private func grid<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        LazyVGrid(columns: cols, alignment: .leading, spacing: 18, content: c).padding(.bottom, 8)
    }

    @ViewBuilder private func tile(_ item: FileItem) -> some View {
        if item.isBrowsable { FolderTile(item: item) } else { FileTile(item: item) }
    }

    private func header(_ t: String, _ n: Int) -> some View {
        HStack(spacing: 6) {
            Text(t).font(.headline)
            Text("\(n)").font(.headline).foregroundStyle(.tertiary)
        }
    }
}

/// Signature tile: a coloured folder with sheets of paper peeking out.
struct FolderShape: View {
    let color: Color
    let symbol: String
    let top: String
    let bottom: String

    var body: some View {
        ZStack(alignment: .bottom) {
            // Back panel with tab
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 12, bottomTrailingRadius: 12, topTrailingRadius: 10, style: .continuous)
                .fill(color.mix(with: .black, by: 0.12))
                .padding(.top, 12)
                .overlay(alignment: .topLeading) {
                    UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 14, style: .continuous)
                        .fill(color.mix(with: .black, by: 0.12)).frame(width: 52, height: 20)
                }
            // Paper sheets
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white.opacity(1 - Double(i) * 0.07))
                    .frame(height: 46)
                    .padding(.horizontal, 14 + CGFloat(i) * 5)
                    .rotationEffect(.degrees(Double(1 - i) * 2.5))
                    .offset(y: -40 + CGFloat(i) * 3)
                    .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
            }
            // Front panel
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.22).opacity(0.92), color],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .frame(height: 70)
                .overlay {
                    ZStack {
                        Image(systemName: symbol).font(.system(size: 20, weight: .medium)).opacity(0.9)
                        VStack {
                            HStack { Text(top).font(.caption.weight(.semibold)); Spacer() }
                            Spacer()
                            HStack { Text(bottom).font(.caption2).monospacedDigit().opacity(0.9); Spacer() }
                        }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 7)
                }
        }
        .frame(height: 104)
        .compositingGroup()
        .shadow(color: color.opacity(0.25), radius: 5, y: 3)
    }
}

struct TileLabel: View {
    let text: String
    let selected: Bool
    var lines = 1
    var body: some View {
        Text(text).font(.callout).lineLimit(lines).truncationMode(.middle).multilineTextAlignment(.center)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(selected ? Color.brand : .clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .foregroundStyle(selected ? .white : .primary)
    }
}

struct FolderTile: View {
    @EnvironmentObject var b: Browser
    let item: FileItem

    var body: some View {
        let sel = b.selection.contains(item.url)
        VStack(spacing: 7) {
            FolderShape(color: FileKind.folder.color, symbol: "folder",
                        top: plural(item.childCount ?? 0, "élément", "éléments", "item", "items"),
                        bottom: b.folderSizes[item.url]?.bytes ?? "—")
                .padding(4)
                .background(sel ? Color.brandSoft.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            TileLabel(text: item.name, selected: sel)
        }
        .modifier(ItemInteractions(item: item))
    }
}

struct StackTile: View {
    let kind: FileKind
    let count: Int
    let size: Int64
    let action: () -> Void

    var body: some View {
        VStack(spacing: 7) {
            FolderShape(color: kind.color, symbol: kind.symbol, top: plural(count, "fichier", "fichiers", "file", "files"), bottom: size.bytes)
                .padding(4)
            TileLabel(text: kind.label, selected: false)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .accessibilityAddTraits(.isButton)
    }
}

struct FileTile: View {
    @EnvironmentObject var b: Browser
    let item: FileItem

    var body: some View {
        let sel = b.selection.contains(item.url)
        VStack(spacing: 5) {
            FileIcon(item: item, size: 80)
                .padding(8)
                .background(sel ? Color.brandSoft.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            TileLabel(text: item.name, selected: sel, lines: 2)
            Text(item.size.bytes).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .modifier(ItemInteractions(item: item))
    }
}

struct ItemInteractions: ViewModifier {
    @EnvironmentObject var b: Browser
    let item: FileItem

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            // One gesture reading the click count: a count:2 + count:1 pair makes SwiftUI
            // wait out the double-click interval before every single click.
            .onTapGesture {
                if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { b.open(item) } else { select() }
            }
            .onDrag { NSItemProvider(object: item.url as NSURL) }
            .contextMenu { ItemMenu(item: item) }
    }

    private func select() {
        let mods = NSEvent.modifierFlags
        if mods.contains(.command) {
            if b.selection.contains(item.url) { b.selection.remove(item.url) } else { b.selection.insert(item.url) }
        } else if mods.contains(.shift), let anchor = b.selection.first,
                  let a = b.visible.firstIndex(where: { $0.url == anchor }),
                  let z = b.visible.firstIndex(where: { $0.url == item.url }) {
            b.selection = Set(b.visible[min(a, z)...max(a, z)].map(\.url))
        } else {
            b.selection = [item.url]
        }
    }
}

struct ItemMenu: View {
    @EnvironmentObject var b: Browser
    let item: FileItem

    private var targets: [URL] { b.selection.contains(item.url) ? Array(b.selection) : [item.url] }

    var body: some View {
        Button(tr("Ouvrir")) { b.open(item) }
        Button(tr("Afficher dans le Finder")) { NSWorkspace.shared.activateFileViewerSelecting(targets) }
        Button(tr("Copier le chemin")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(targets.map(\.path).joined(separator: "\n"), forType: .string)
        }
        Divider()
        Button(tr("Mettre à la corbeille")) { b.trash(targets) }
    }
}

// MARK: - List (custom rows so selection is violet, not system blue)

enum ListSort { case name, date, size, kind }

struct ListContent: View {
    @EnvironmentObject var b: Browser
    @State private var sort: ListSort = .name
    @State private var ascending = true

    private var rows: [FileItem] {
        let r: [FileItem]
        switch sort {
        case .name: r = b.visible
        case .date: r = b.visible.sorted { $0.modified < $1.modified }
        case .size: r = b.visible.sorted { (b.size(of: $0) ?? 0) < (b.size(of: $1) ?? 0) }
        case .kind: r = b.visible.sorted { $0.kind.label < $1.kind.label }
        }
        return ascending ? r : r.reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                head(tr("Nom"), .name).frame(maxWidth: .infinity, alignment: .leading)
                head(tr("Date de modification"), .date).frame(width: 170, alignment: .leading)
                head(tr("Taille"), .size).frame(width: 80, alignment: .trailing)
                head(tr("Type"), .kind).frame(width: 100, alignment: .leading).padding(.leading, 16)
            }
            .padding(.horizontal, 14).frame(height: 26)
            .overlay(alignment: .bottom) { Divider() }

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, item in
                        ListRow(item: item, striped: i.isMultiple(of: 2))
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
            }
            .onTapGesture { b.selection = [] }
        }
    }

    private func head(_ t: String, _ key: ListSort) -> some View {
        Button {
            if sort == key { ascending.toggle() } else { sort = key; ascending = true }
        } label: {
            HStack(spacing: 4) {
                Text(t)
                if sort == key { Image(systemName: ascending ? "chevron.up" : "chevron.down").font(.caption2) }
            }
        }
        .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.secondary)
    }
}

struct ListRow: View {
    @EnvironmentObject var b: Browser
    let item: FileItem
    let striped: Bool

    var body: some View {
        let sel = b.selection.contains(item.url)
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                FileIcon(item: item, size: 16)
                Text(item.name).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.modified, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                .frame(width: 170, alignment: .leading).foregroundStyle(sel ? .white.opacity(0.85) : .secondary)
            Text(b.size(of: item)?.bytes ?? "--").monospacedDigit()
                .frame(width: 80, alignment: .trailing).foregroundStyle(sel ? .white.opacity(0.85) : .secondary)
            Text(item.kind.label)
                .frame(width: 100, alignment: .leading).padding(.leading, 16).foregroundStyle(sel ? .white.opacity(0.85) : .secondary)
        }
        .font(.callout).lineLimit(1)
        .foregroundStyle(sel ? .white : .primary)
        .padding(.horizontal, 6).frame(height: 24)
        .background {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(sel ? Color.brand : striped ? Color.primary.opacity(0.035) : .clear)
        }
        .modifier(ItemInteractions(item: item))
    }
}

// MARK: - Status bar

struct StatusBar: View {
    @EnvironmentObject var b: Browser
    @EnvironmentObject var s: StorageModel

    var body: some View {
        HStack(spacing: 4) {
            Text(plural(b.visible.count, "élément", "éléments", "item", "items"))
            if !b.selection.isEmpty { Text("· " + plural(b.selection.count, "sélectionné", "sélectionnés", "selected", "selected")) }
            Text(L("· \(s.free.bytes) disponibles", "· \(s.free.bytes) available"))
            Spacer()
            if b.loading { ProgressView().controlSize(.mini) }
        }
        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        .padding(.horizontal, 14).frame(height: 24)
    }
}

// MARK: - Columns (Finder-style)

/// One column per level: the current folder, then each folder picked to its right.
struct ColumnContent: View {
    @EnvironmentObject var b: Browser
    @State private var trail: [URL] = []        // folders opened to the right of `current`
    @State private var picked: [URL: URL] = [:] // highlighted row per column

    var body: some View {
        let cols = [b.current] + trail
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(cols.enumerated()), id: \.element) { i, dir in
                        BrowserColumn(dir: dir, picked: picked[dir]) { item in tap(item, column: i, dir: dir) }
                            .frame(width: 240).id(dir)
                        Divider()
                    }
                }
            }
            .onChange(of: trail) { _, t in withAnimation { proxy.scrollTo(t.last ?? b.current, anchor: .trailing) } }
        }
        .onChange(of: b.current) { _, _ in trail = []; picked = [:] }
    }

    private func tap(_ item: FileItem, column i: Int, dir: URL) {
        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { b.open(item); return }
        trail = Array(trail.prefix(i))
        for k in picked.keys where !([b.current] + trail).contains(k) { picked[k] = nil }
        picked[dir] = item.url
        if item.isBrowsable { trail.append(item.url) }
        b.selection = [item.url]
    }
}

struct BrowserColumn: View {
    @EnvironmentObject var b: Browser
    let dir: URL
    let picked: URL?
    let tap: (FileItem) -> Void
    @State private var items: [FileItem] = []

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(dir == b.current ? b.visible : items) { item in
                    let sel = picked == item.url
                    HStack(spacing: 6) {
                        FileIcon(item: item, size: 16)
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        if item.isBrowsable {
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                                .foregroundStyle(sel ? .white.opacity(0.85) : .secondary)
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(sel ? .white : .primary)
                    .padding(.horizontal, 6).frame(height: 22)
                    .background(sel ? Color.brand : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { tap(item) }
                    .onDrag { NSItemProvider(object: item.url as NSURL) }
                    .contextMenu { ItemMenu(item: item) }
                }
            }
            .padding(6)
        }
        .task(id: dir) {
            let d = dir, hidden = b.showHidden
            let list = await Task.detached(priority: .userInitiated) {
                d.scheme == "folders-server" ? [] : FileLoader.list(d, showHidden: hidden)
            }.value
            items = list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}
