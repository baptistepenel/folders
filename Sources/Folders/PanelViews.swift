import SwiftUI
import AppKit

// MARK: - Inspector: "What takes the space"

struct InspectorView: View {
    @EnvironmentObject var b: Browser
    @State private var confirmTidy = false
    @State private var showAll = false

    var body: some View {
        let stats = b.breakdown
        let maxSize = max(stats.first?.size ?? 1, 1)
        let looseCount = b.items.filter { !$0.isBrowsable }.count
        let folderCount = b.items.filter(\.isBrowsable).count

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(b.current.lastPathComponent).font(.title3.weight(.semibold))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(b.totalSize.bytes).font(.system(size: 28, weight: .bold))
                        Text("in all").foregroundStyle(.secondary)
                    }
                    Text("\(folderCount) folders · \(looseCount) loose files").foregroundStyle(.secondary)
                }

                if !stats.isEmpty {
                    sectionTitle("What takes the space")
                    VStack(spacing: 12) {
                        ForEach(showAll ? stats : Array(stats.prefix(5))) { s in
                            VStack(spacing: 5) {
                                HStack {
                                    Circle().fill(s.color).frame(width: 8, height: 8)
                                    Text(s.label).lineLimit(1)
                                    Spacer()
                                    Text(s.size.bytes).foregroundStyle(.secondary).monospacedDigit()
                                }
                                Bar(fraction: Double(s.size) / Double(maxSize), color: s.color)
                            }
                        }
                        if stats.count > 5 {
                            Button(showAll ? "Show less" : "and \(stats.count - 5) more") { showAll.toggle() }
                                .buttonStyle(.plain).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                let sugg = b.suggestions
                if !sugg.isEmpty {
                    sectionTitle("Suggestions")
                    ForEach(sugg) { s in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(s.title).font(.headline)
                            Text(s.detail).foregroundStyle(.secondary).font(.callout)
                            HStack {
                                Button("Move to Trash") { b.trash(s.urls) }
                                Button("Show") { b.selection = Set(s.urls) }.buttonStyle(.borderless)
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                    }
                }

                if looseCount > 0 {
                    Button { confirmTidy = true } label: {
                        Text("Tidy \(b.current.lastPathComponent)…").frame(maxWidth: .infinity)
                    }
                    .controlSize(.large).buttonStyle(.borderedProminent).tint(Color.brand)
                    .confirmationDialog("Sort \(looseCount) loose files into folders by kind?", isPresented: $confirmTidy) {
                        Button("Tidy") { b.tidy() }
                    } message: {
                        Text("Files move into Videos, Images, PDFs… inside this folder. Nothing is deleted.")
                    }
                }
            }
            .padding(20)
        }
        .background(.background.secondary)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary).kerning(0.6)
    }
}

struct Bar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: max(height, g.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

// MARK: - Free Up Space

struct StorageView: View {
    @EnvironmentObject var s: StorageModel
    @State private var pending: StorageBucket?
    @State private var reviewing: StorageBucket?
    @State private var confirmEmptyTrash = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !StorageModel.hasFullDiskAccess { fdaBanner }
                overview.padding(28)
                Divider()
                details.padding(28)
                Divider()
                footer.padding(28)
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(s.machineName)
        .navigationSubtitle("\(s.free.bytes) available of \(s.total.bytes)")
        .onAppear { if s.buckets.isEmpty { s.scan() } }
        .toolbar {
            Button { s.scan() } label: { Image(systemName: "arrow.clockwise") }.disabled(s.scanning)
        }
        .confirmationDialog(pending.map { "Move \($0.size.bytes) of \($0.title.lowercased()) to the Trash?" } ?? "",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            Button("Move to Trash") { if let p = pending { s.clear(p) }; pending = nil }
        } message: { Text("Apps rebuild these files when they need them. You can restore from the Trash.") }
        .confirmationDialog("Empty the Trash? This can't be undone.", isPresented: $confirmEmptyTrash) {
            Button("Empty Trash", role: .destructive) { s.emptyTrash() }
        }
        .sheet(item: $reviewing) { ReviewSheet(bucket: $0) }
    }

    private var fdaBanner: some View {
        HStack {
            Image(systemName: "lock.shield").foregroundStyle(.orange)
            Text("Grant Full Disk Access for complete numbers.")
            Spacer()
            Button("Open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
            }
        }
        .padding(14).background(.orange.opacity(0.1))
    }

    private var overview: some View {
        let accounted = s.buckets.reduce(0) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Storage").font(.headline)
                Spacer()
                Text("\(s.used.bytes) of \(s.total.bytes) used").foregroundStyle(.secondary)
            }
            GeometryReader { g in
                HStack(spacing: 2) {
                    Rectangle().fill(Color.primary.opacity(0.75))
                        .frame(width: g.size.width * frac(s.used - accounted))
                    Rectangle().fill(Color.brand).frame(width: g.size.width * frac(accounted))
                    Rectangle().fill(.quaternary)
                }
                .clipShape(Capsule())
            }
            .frame(height: 14)
            HStack(spacing: 18) {
                legend(Color.primary.opacity(0.75), "Your files & apps", s.used - accounted)
                legend(.brand, "Hidden system data", accounted)
                legend(Color.secondary.opacity(0.3), "Free", s.free)
            }
            .font(.callout)
        }
    }

    private func frac(_ v: Int64) -> CGFloat { s.total > 0 ? CGFloat(max(v, 0)) / CGFloat(s.total) : 0 }

    private func legend(_ c: Color, _ t: String, _ v: Int64) -> some View {
        HStack(spacing: 6) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(t)
            Text(v.bytes).foregroundStyle(.secondary)
        }
    }

    private var details: some View {
        let maxSize = max(s.buckets.first?.size ?? 1, 1)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("What's really in there").foregroundStyle(Color.brand)
                Spacer()
                if s.scanning { ProgressView().controlSize(.small); Text("Scanning…").foregroundStyle(.secondary) }
            }
            .padding(.bottom, 14)

            if !s.snapshots.isEmpty {
                Divider()
                row(title: "Local snapshots",
                    detail: "\(s.snapshots.count) Time Machine snapshot\(s.snapshots.count > 1 ? "s" : "") kept on your Mac until it needs the room.",
                    fraction: nil, color: .brand, size: nil) {
                    Button("Thin now") { s.thinSnapshots() }.buttonStyle(Pill(tint: .brand, filled: true))
                }
            }

            ForEach(s.buckets) { bk in
                Divider()
                row(title: bk.title, detail: bk.detail, fraction: Double(bk.size) / Double(maxSize),
                    color: bk.verdict == .safe ? .brand : .brand.opacity(0.4), size: bk.size) {
                    switch bk.verdict {
                    case .safe:
                        Button(bk.verdict.rawValue) { pending = bk }.buttonStyle(Pill(tint: .brand, filled: true))
                    case .review:
                        Button(bk.verdict.rawValue) {
                            if bk.id == "trash" { confirmEmptyTrash = true } else { reviewing = bk }
                        }.buttonStyle(Pill(tint: .primary, filled: false))
                    case .auto, .restart:
                        Text(bk.verdict.rawValue).modifier(PillLabel(tint: .secondary, filled: false))
                    }
                }
            }
        }
    }

    private func row<A: View>(title: String, detail: String, fraction: Double?, color: Color, size: Int64?, @ViewBuilder action: () -> A) -> some View {
        HStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3)
                Text(detail).foregroundStyle(.secondary)
            }
            .frame(width: 360, alignment: .leading)
            if let fraction { Bar(fraction: fraction, color: color, height: 6) } else { Spacer() }
            action().frame(width: 150, alignment: .leading)
            Text(size?.bytes ?? "").font(.title3).monospacedDigit().frame(width: 90, alignment: .trailing)
        }
        .padding(.vertical, 16)
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(s.reclaimable.bytes).font(.system(size: 44, weight: .regular, design: .serif))
            Text("safe to clear, sent to the Trash so you can undo.").foregroundStyle(.secondary)
            Spacer()
            if let e = s.lastError { Text(e).foregroundStyle(.red).font(.caption) }
        }
    }
}

struct ReviewSheet: View {
    @EnvironmentObject var s: StorageModel
    @Environment(\.dismiss) var dismiss
    let bucket: StorageBucket
    @State private var picked: Set<URL> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(bucket.title).font(.title2.weight(.semibold))
            Text("No installed app matches these folders. Check before removing — some belong to command-line tools.")
                .foregroundStyle(.secondary)
            Table(bucket.entries, selection: $picked) {
                TableColumn("Folder") { Text($0.name) }
                TableColumn("Last modified") { Text($0.modified, format: .dateTime.day().month().year()) }.width(120)
                TableColumn("Size") { Text($0.size.bytes).monospacedDigit() }.width(80)
            }
            .contextMenu(forSelectionType: URL.self) { urls in
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(Array(urls)) }
            }
            .frame(minHeight: 320)
            HStack {
                Text("\(bucket.entries.filter { picked.contains($0.url) }.reduce(0) { $0 + $1.size }.bytes) selected")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Move to Trash") { s.recycle(Array(picked)); dismiss() }
                    .disabled(picked.isEmpty).buttonStyle(.borderedProminent)
            }
        }
        .padding(24).frame(width: 640)
    }
}

struct PillLabel: ViewModifier {
    let tint: Color
    let filled: Bool
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(filled ? tint : tint.opacity(0.8))
            .background(filled ? tint.opacity(0.14) : Color(nsColor: .controlBackgroundColor), in: Capsule())
    }
}

struct Pill: ButtonStyle {
    let tint: Color
    let filled: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PillLabel(tint: tint, filled: filled))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
