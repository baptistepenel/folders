import SwiftUI
import AppKit

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var b: Browser
    private let fm = FileManager.default

    private var favorites: [(String, String, URL)] {
        let home = fm.homeDirectoryForCurrentUser
        return [
            ("Home", "house", home),
            ("Desktop", "menubar.dock.rectangle", home.appendingPathComponent("Desktop")),
            ("Documents", "doc", home.appendingPathComponent("Documents")),
            ("Downloads", "arrow.down.circle", home.appendingPathComponent("Downloads")),
            ("Applications", "square.grid.2x2", URL(fileURLWithPath: "/Applications")),
        ]
    }

    private var volumes: [URL] {
        fm.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section("Favorites") {
                    ForEach(favorites, id: \.2) { name, icon, url in
                        row(name, icon, active: b.screen == .browse && b.current == url) { b.go(url) }
                    }
                }
                Section("Tools") {
                    row("Free Up Space", "gauge.with.dots.needle.33percent", active: b.screen == .storage) { b.screen = .storage }
                }
                Section("Locations") {
                    ForEach(volumes, id: \.self) { v in
                        row(v.path == "/" ? "Macintosh HD" : v.lastPathComponent, "internaldrive", active: b.current == v) { b.go(v) }
                    }
                }
            }
            .listStyle(.sidebar)
            DiskFooter()
        }
    }

    private func row(_ title: String, _ icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3).padding(.horizontal, 6)
        .background(active ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct DiskFooter: View {
    @EnvironmentObject var b: Browser
    @State private var total: Int64 = 1
    @State private var free: Int64 = 0

    var body: some View {
        Button { b.screen = .storage } label: {
            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Host.current().localizedName ?? "This Mac").font(.callout.weight(.medium)).lineLimit(1)
                    ProgressView(value: Double(total - free), total: Double(max(total, 1))).tint(.indigo)
                    Text("\(free.bytes) free").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onAppear {
            let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
            total = Int64(v?.volumeTotalCapacity ?? 1)
            free = v?.volumeAvailableCapacityForImportantUsage ?? 0
        }
    }
}

// MARK: - Toolbar

struct BrowserToolbar: ToolbarContent {
    @EnvironmentObject var b: Browser

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { b.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(!b.canGoBack && b.openGroup == nil)
            Button { b.goForward() } label: { Image(systemName: "chevron.right") }
                .disabled(!b.canGoForward)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("Group", selection: $b.grouping) {
                ForEach(Grouping.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented).frame(width: 170)

            Picker("View", selection: $b.layout) {
                Image(systemName: "square.grid.2x2").tag(Layout.grid)
                Image(systemName: "list.bullet").tag(Layout.list)
            }
            .pickerStyle(.segmented)

            Button { b.showInspector.toggle() } label: { Image(systemName: "sidebar.right") }
                .help("Inspector (⌥⌘I)")
        }
    }
}

// MARK: - Path bar (breadcrumb + ⌘L)

struct PathBar: View {
    @EnvironmentObject var b: Browser
    @State private var editing = false
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            if editing {
                TextField("Path", text: $typed)
                    .textFieldStyle(.plain).font(.body.monospaced())
                    .focused($focused)
                    .onSubmit { b.goToTyped(typed); editing = false }
                    .onExitCommand { editing = false }
            } else {
                ForEach(Array(b.pathComponents.enumerated()), id: \.offset) { i, url in
                    if i > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                    Button(i == 0 ? "Macintosh HD" : url.lastPathComponent) { b.go(url) }
                        .buttonStyle(.plain)
                        .fontWeight(url == b.current && b.openGroup == nil ? .semibold : .regular)
                        .foregroundStyle(url == b.current ? .primary : .secondary)
                }
                if let g = b.openGroup {
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    Text(g.label).fontWeight(.semibold)
                }
                Spacer()
                TextField("Search", text: $b.search).textFieldStyle(.roundedBorder).frame(width: 180)
                Text("⌘L to type a path").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16).frame(height: 40)
        .background(
            Button("") { typed = b.current.path; editing = true; focused = true }
                .keyboardShortcut("l", modifiers: .command).hidden()
        )
    }
}

// MARK: - Content

struct ContentArea: View {
    @EnvironmentObject var b: Browser

    var body: some View {
        Group {
            if b.visible.isEmpty {
                ContentUnavailableView(b.search.isEmpty ? "Empty folder" : "No results",
                                       systemImage: b.search.isEmpty ? "folder" : "magnifyingglass")
            } else if b.layout == .list {
                ListContent()
            } else {
                ScrollView { GridContent().padding(20) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct GridContent: View {
    @EnvironmentObject var b: Browser
    private let cols = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 20)]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            switch b.grouping {
            case .kind where b.openGroup == nil:
                if !b.folders.isEmpty {
                    header("Folders", b.folders.count)
                    LazyVGrid(columns: cols, spacing: 20) {
                        ForEach(b.folders) { FolderTile(item: $0) }
                    }
                }
                if !b.kindStacks.isEmpty {
                    header("By kind", b.kindStacks.count)
                    LazyVGrid(columns: cols, spacing: 20) {
                        ForEach(b.kindStacks, id: \.kind) { s in
                            StackTile(kind: s.kind, count: s.items.count, size: b.total(s.items)) { b.openGroup = s.kind }
                        }
                    }
                }
            case .date:
                ForEach(b.dateSections) { s in
                    header(s.title, s.items.count)
                    LazyVGrid(columns: cols, spacing: 20) { ForEach(s.items) { tile($0) } }
                }
            default:
                LazyVGrid(columns: cols, spacing: 20) { ForEach(b.visible) { tile($0) } }
            }
        }
    }

    @ViewBuilder private func tile(_ item: FileItem) -> some View {
        if item.isBrowsable { FolderTile(item: item) } else { FileTile(item: item) }
    }

    private func header(_ t: String, _ n: Int) -> some View {
        HStack(spacing: 6) {
            Text(t).font(.headline)
            Text("\(n)").foregroundStyle(.secondary)
        }
    }
}

/// The signature "folder with paper sheets" tile.
struct FolderShape: View {
    let color: Color
    let symbol: String
    let top: String
    let bottom: String

    var body: some View {
        ZStack(alignment: .bottom) {
            // back + tab
            UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 12, bottomTrailingRadius: 12, topTrailingRadius: 12)
                .fill(color.opacity(0.85))
                .overlay(alignment: .topLeading) {
                    UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10)
                        .fill(color.opacity(0.85)).frame(width: 56, height: 14).offset(y: -10)
                }
            // sheets
            ForEach(0..<3) { i in
                RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.92 - Double(i) * 0.08))
                    .frame(height: 50).padding(.horizontal, 20 + CGFloat(i) * 4)
                    .rotationEffect(.degrees(Double(i - 1) * 3))
                    .offset(y: -44 + CGFloat(i) * 4)
            }
            // front
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .frame(height: 78)
                .overlay {
                    VStack {
                        HStack { Text(top).font(.caption.weight(.semibold)); Spacer() }
                        Spacer()
                        Image(systemName: symbol).font(.title2)
                        Spacer()
                        HStack { Text(bottom).font(.caption2); Spacer() }
                    }
                    .foregroundStyle(.white).padding(8)
                }
        }
        .frame(height: 118)
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    }
}

struct FolderTile: View {
    @EnvironmentObject var b: Browser
    let item: FileItem

    var body: some View {
        let sel = b.selection.contains(item.url)
        VStack(spacing: 8) {
            FolderShape(color: FileKind.folder.color, symbol: "folder",
                        top: "\(item.childCount ?? 0) items",
                        bottom: b.folderSizes[item.url]?.bytes ?? "…")
            Text(item.name).lineLimit(1).truncationMode(.middle)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(sel ? Color.accentColor : .clear, in: Capsule())
                .foregroundStyle(sel ? .white : .primary)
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
        VStack(spacing: 8) {
            FolderShape(color: kind.color, symbol: kind.symbol, top: "\(count) file\(count > 1 ? "s" : "")", bottom: size.bytes)
            Text(kind.label)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 1, perform: action)
    }
}

struct FileTile: View {
    @EnvironmentObject var b: Browser
    let item: FileItem

    var body: some View {
        let sel = b.selection.contains(item.url)
        VStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable().interpolation(.high).frame(width: 84, height: 84)
                .padding(10)
                .background(sel ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
            Text(item.name).lineLimit(2).multilineTextAlignment(.center).font(.callout)
                .padding(.horizontal, 6)
                .background(sel ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(sel ? .white : .primary)
            Text(item.size.bytes).font(.caption).foregroundStyle(.secondary)
        }
        .frame(height: 150, alignment: .top)
        .modifier(ItemInteractions(item: item))
    }
}

struct ItemInteractions: ViewModifier {
    @EnvironmentObject var b: Browser
    let item: FileItem

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { b.open(item) }
            .simultaneousGesture(TapGesture().modifiers(.command).onEnded {
                if b.selection.contains(item.url) { b.selection.remove(item.url) } else { b.selection.insert(item.url) }
            })
            .simultaneousGesture(TapGesture().onEnded {
                if !NSEvent.modifierFlags.contains(.command) { b.selection = [item.url] }
            })
            .onDrag { NSItemProvider(object: item.url as NSURL) }
            .contextMenu { ItemMenu(item: item) }
    }
}

struct ItemMenu: View {
    @EnvironmentObject var b: Browser
    let item: FileItem

    var body: some View {
        Button("Open") { b.open(item) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.url.path, forType: .string)
        }
        Divider()
        Button("Move to Trash", role: .destructive) {
            let targets = b.selection.contains(item.url) ? Array(b.selection) : [item.url]
            b.trash(targets)
        }
    }
}

// MARK: - List

struct ListContent: View {
    @EnvironmentObject var b: Browser
    @State private var order = [KeyPathComparator(\FileItem.name, comparator: .localizedStandard)]

    var rows: [FileItem] { b.visible.sorted(using: order) }

    var body: some View {
        Table(rows, selection: $b.selection, sortOrder: $order) {
            TableColumn("Name", value: \.name, comparator: .localizedStandard) { item in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 18, height: 18)
                    Text(item.name).lineLimit(1)
                }
            }
            TableColumn("Date Modified", value: \.modified) { Text($0.modified, format: .dateTime.day().month().year().hour().minute()).foregroundStyle(.secondary) }
                .width(170)
            TableColumn("Size") { item in
                Text(b.size(of: item)?.bytes ?? "…").foregroundStyle(.secondary).monospacedDigit()
            }
            .width(90)
            TableColumn("Kind") { Text($0.kind.label).foregroundStyle(.secondary) }.width(100)
        }
        .contextMenu(forSelectionType: URL.self) { urls in
            Button("Open") { urls.forEach { u in if let i = b.items.first(where: { $0.url == u }) { b.open(i) } } }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(Array(urls)) }
            Divider()
            Button("Move to Trash", role: .destructive) { b.trash(Array(urls)) }
        } primaryAction: { urls in
            if let u = urls.first, let i = b.items.first(where: { $0.url == u }) { b.open(i) }
        }
    }
}

// MARK: - Status bar

struct StatusBar: View {
    @EnvironmentObject var b: Browser
    var body: some View {
        let free = (try? b.current.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        HStack {
            Text("\(b.visible.count) items · \(free.bytes) available")
            if !b.selection.isEmpty { Text("· \(b.selection.count) selected") }
            Spacer()
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).frame(height: 26)
    }
}
