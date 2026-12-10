import Foundation
import SwiftUI
import AppKit

/// Traces left behind by apps that are no longer installed.
struct LeftoverPlace: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let kind: PlaceKind
    let size: Int64
}

enum PlaceKind: String {
    case support = "Données (Application Support)"
    case container = "Conteneur"
    case groupContainer = "Conteneur partagé"
    case caches = "Caches"
    case prefs = "Réglages"
    case savedState = "État des fenêtres"
    case web = "Données web"
    case logs = "Journaux"
    case launchAgent = "Lancement automatique"

    /// What the user loses by removing it — shown in the UI.
    var consequence: String {
        switch self {
        case .support, .container, .groupContainer:
            tr("Comptes, projets, historique. Perdus si vous réinstallez l'app.")
        case .prefs: tr("Vos réglages. L'app repartira de zéro si vous la réinstallez.")
        case .caches, .web, .logs, .savedState: tr("Sans risque : rien d'important.")
        case .launchAgent: tr("Tâche de fond qui tente encore de se lancer. À supprimer.")
        }
    }
}

struct Leftover: Identifiable, Hashable {
    let id: String              // grouping key
    var name: String
    var bundleIDs: Set<String>
    var places: [LeftoverPlace]
    var permissions: [String]   // TCC services still granted (Camera, Micro…)
    var lastUsed: Date?

    var size: Int64 { places.reduce(0) { $0 + $1.size } }
    var holdsUserData: Bool { places.contains { [.support, .container, .groupContainer, .prefs].contains($0.kind) } }
}

enum LeftoverScanner {
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    private static let locations: [(String, PlaceKind)] = [
        ("Library/Application Support", .support),
        ("Library/Containers", .container),
        ("Library/Group Containers", .groupContainer),
        ("Library/Caches", .caches),
        ("Library/Preferences", .prefs),
        ("Library/Saved Application State", .savedState),
        ("Library/HTTPStorages", .web),
        ("Library/WebKit", .web),
        ("Library/Logs", .logs),
        ("Library/LaunchAgents", .launchAgent),
    ]

    // MARK: Installed apps

    struct Installed {
        var ids: Set<String> = []
        var names: Set<String> = []   // normalised
        var vendors: Set<String> = [] // "com.adobe" etc.
    }

    static func installed() -> Installed {
        var out = Installed()
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     "/Applications/Utilities", home.appendingPathComponent("Applications").path,
                     "/System/Library/CoreServices", "/Library/Application Support"]
        for root in roots {
            guard let e = FileManager.default.enumerator(atPath: root) else { continue }
            while let rel = e.nextObject() as? String {
                guard rel.hasSuffix(".app") else {
                    if e.level > 3 { e.skipDescendants() }
                    continue
                }
                e.skipDescendants()
                let path = "\(root)/\(rel)"
                var name = (rel as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
                // "T3 Code (Nightly)" → "T3 Code"
                if let paren = name.firstIndex(of: "(") { name = String(name[..<paren]) }
                out.names.insert(norm(name))
                if let id = Bundle(path: path)?.bundleIdentifier?.lowercased() {
                    out.ids.insert(id)
                    let parts = id.split(separator: ".")
                    if parts.count >= 2 { out.vendors.insert(parts.prefix(2).joined(separator: ".")) }
                }
            }
        }
        // Command-line tools install data too (Homebrew casks, npm…): treat their names as installed.
        for bin in ["/opt/homebrew/bin", "/usr/local/bin"] {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: bin)) ?? [] { out.names.insert(norm(n)) }
        }
        return out
    }

    static func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    static func letters(_ s: String) -> String { s.lowercased().filter(\.isLetter) }

    private static func looksLikeBundleID(_ s: String) -> Bool {
        let p = s.split(separator: ".")
        guard p.count >= 3, !s.contains(" "), let first = p.first else { return false }
        return (2...10).contains(first.count) && first.allSatisfy { $0.isLetter }
    }

    /// Tool and system folders that are not tied to a single app.
    private static let ignored: Set<String> = [
        "caches", "byhost", "pnpm", "npm", "yarn", "node", "nodegyp", "msplaywright", "playwright", "electron",
        "electronbuilder", "coresimulator", "cef", "firestore", "chromecrashpadhandler", "swiftpm", "orgswiftswiftpm",
        "homebrew", "pip", "pypoetry", "typescript", "corepack", "deno", "bun", "gradle", "cocoapods", "jetbrains",
        "google", "microsoft", "mozilla", "crashpad", "sentry", "askpermissiond", "tesseract", "fontconfig",
        "matplotlib", "huggingface", "torch", "ollama", "vscode", "code", "steam", "unity", "adobe", "zoom",
    ]

    private static func isUUID(_ s: String) -> Bool { UUID(uuidString: s) != nil }

    private static func isApple(_ s: String) -> Bool {
        let l = s.lowercased()
        if l.hasPrefix("com.apple") || l.hasPrefix("group.com.apple") || l.hasPrefix("apple") { return true }
        // Apple folders without bundle ids
        return ["addressbook", "animoji", "app store", "callhistorydb", "callhistorytransactions", "cloudkit",
                "crashreporter", "dock", "dmd", "familycircle", "fileprovider", "icdd", "icloud", "knowledge",
                "mobilesync", "networkserviceproxy", "quicklook", "siri", "syncservices", "contextstoreagent",
                "accounts", "geoservices", "metadata", "homekit", "identityservices", "akd", "askpermission",
                "audiocomponents", "familysettings", "keychains", "mail", "messages", "safari", "photos",
                "screentime", "spotlight", "transparencyd", "videosubscriptionsd", "voicetrigger", "assistant",
                "callservices", "databases", "default.store", "diagnosticreports", "mobile documents",
                "group containers", "maps", "news", "stocks", "weather", "podcasts", "music", "tv", "books",
                "passkit", "notes", "reminders", "calendars", "facetime", "findmy", "homeenergyd",
                "studentd", "sharedimagecache", "biome", "duetexpertcenter", "coredata", "cachedelete",
                "storeassets", "tipsd", "translationd", "ubiquity", "familycircled", "suggestions", "trial",
                "ckks", "intelligenceplatform", "com.crashlytics", "[worker].null", "fsck_apfs", "shazamkit"]
            .contains(l)
    }

    private static func isInstalled(_ raw: String, _ inst: Installed) -> Bool {
        let l = raw.lowercased()
        if looksLikeBundleID(l) {
            if inst.ids.contains(l) { return true }
            // Helpers / extensions of an installed app: "com.foo.app.helper", or a team prefix "ABCDE12345.com.foo"
            if inst.ids.contains(where: { l.hasPrefix($0) || $0.hasPrefix(l) }) { return true }
            let parts = l.split(separator: ".")
            let vendor = parts.prefix(2).joined(separator: ".")
            if inst.vendors.contains(vendor) && parts.count <= 3 { return true }
            return parts.dropFirst(2).contains { inst.names.contains(norm(String($0))) }
        }
        let n = norm(raw)
        guard n.count > 2, !isUUID(raw), !ignored.contains(n) else { return true }
        // "t3code-updater", "orca_helper" → compare the first word too
        let head = norm(String(raw.split(whereSeparator: { "-_ ".contains($0) }).first ?? Substring(raw)))
        return inst.names.contains { name in
            name.count > 2 && (n == name || n.hasPrefix(name) || name.hasPrefix(n) || (head.count > 2 && head == name))
        }
    }

    // MARK: Scan

    static func scan() -> [Leftover] {
        let inst = installed()
        var groups: [String: Leftover] = [:]

        func key(for raw: String) -> (key: String, display: String, id: String?) {
            var s = raw
            if s.hasSuffix(".plist") { s = String(s.dropLast(6)) }
            if s.hasSuffix(".savedState") { s = String(s.dropLast(11)) }
            // Strip team-id prefixes: "UBF8T346G9.com.microsoft" → "com.microsoft"
            if let dot = s.firstIndex(of: "."), s[..<dot].count == 10, s[..<dot].allSatisfy({ $0.isUppercase || $0.isNumber }) {
                s = String(s[s.index(after: dot)...])
            }
            if s.hasPrefix("group.") { s = String(s.dropFirst(6)) }
            if looksLikeBundleID(s) {
                let parts = s.split(separator: ".").map(String.init)
                let generic: Set<String> = ["client", "app", "mac", "macos", "osx", "desktop", "www", "helper", "service", "launcher", "agent", "main"]
                let app = generic.contains(parts[2].lowercased()) ? parts[1] : parts[2]
                let pretty = app.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
                return (letters(app), pretty.prefix(1).uppercased() + pretty.dropFirst(), s.lowercased())
            }
            // Version numbers don't make a different app: "AIRobin 28.1.0 Settings" → "airobinsettings"
            return (letters(s), s, nil)
        }

        for (rel, kind) in locations {
            let dir = home.appendingPathComponent(rel)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { continue }
            for raw in names where !raw.hasPrefix(".") {
                var stripped = raw
                for suffix in [".plist", ".savedState"] where stripped.hasSuffix(suffix) { stripped = String(stripped.dropLast(suffix.count)) }
                if isApple(stripped) || isInstalled(stripped, inst) || ignored.contains(letters(stripped)) { continue }
                let k = key(for: raw)
                guard k.key.count > 2 else { continue }
                let url = dir.appendingPathComponent(raw)
                let size = FileLoader.deepSize(url) + ((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize).map(Int64.init) ?? 0)
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                var g = groups[k.key] ?? Leftover(id: k.key, name: k.display, bundleIDs: [], places: [], permissions: [], lastUsed: nil)
                if k.id == nil, g.bundleIDs.isEmpty || g.name.count >= k.display.count {
                    g.name = k.display.replacingOccurrences(of: #"\s*\d+(\.\d+)+"#, with: "", options: .regularExpression)
                }
                if let id = k.id { g.bundleIDs.insert(id) }
                g.places.append(LeftoverPlace(url: url, kind: kind, size: size))
                if let m = modified, m > (g.lastUsed ?? .distantPast) { g.lastUsed = m }
                groups[k.key] = g
            }
        }

        // Privacy & Security: permissions still granted to apps that are gone.
        for (client, service) in tccGrants() where !isApple(client) && !isInstalled(client, inst) {
            let k = key(for: client)
            var g = groups[k.key] ?? Leftover(id: k.key, name: k.display, bundleIDs: [], places: [], permissions: [], lastUsed: nil)
            g.bundleIDs.insert(client.lowercased())
            if !g.permissions.contains(service) { g.permissions.append(service) }
            groups[k.key] = g
        }

        return groups.values
            .filter { $0.size > 0 || !$0.permissions.isEmpty }
            .sorted { $0.size > $1.size }
    }

    // MARK: Privacy (TCC) — readable with Full Disk Access

    private static let serviceNames: [String: String] = [
        "kTCCServiceCamera": tr("Caméra"), "kTCCServiceMicrophone": tr("Micro"),
        "kTCCServiceScreenCapture": tr("Enregistrement de l'écran"), "kTCCServiceAccessibility": tr("Accessibilité"),
        "kTCCServiceSystemPolicyAllFiles": tr("Accès complet au disque"), "kTCCServiceAppleEvents": tr("Automatisation"),
        "kTCCServiceListenEvent": tr("Surveillance de la saisie"), "kTCCServicePostEvent": tr("Contrôle de l'ordinateur"),
        "kTCCServiceSystemPolicyDesktopFolder": tr("Dossier Bureau"), "kTCCServiceSystemPolicyDocumentsFolder": tr("Dossier Documents"),
        "kTCCServiceSystemPolicyDownloadsFolder": tr("Dossier Téléchargements"), "kTCCServicePhotos": tr("Photos"),
        "kTCCServiceAddressBook": tr("Contacts"), "kTCCServiceCalendar": tr("Calendrier"), "kTCCServiceReminders": tr("Rappels"),
        "kTCCServiceLiveFilesProvider": tr("Fournisseur de fichiers"), "kTCCServiceBluetoothAlways": tr("Bluetooth"),
    ]

    static func tccGrants() -> [(String, String)] {
        let db = home.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db").path
        let out = StorageModel.run("/usr/bin/sqlite3", ["-readonly", db,
            "SELECT client, service FROM access WHERE client_type = 0 AND auth_value > 0;"])
        return out.split(separator: "\n").compactMap { line in
            let p = line.split(separator: "|", maxSplits: 1).map(String.init)
            guard p.count == 2, let s = serviceNames[p[1]] else { return nil }
            return (p[0], s)
        }
    }

    /// Moves files to the Trash and revokes the stale permissions.
    static func remove(_ items: [Leftover], completion: @escaping (Error?) -> Void) {
        for item in items {
            for id in item.bundleIDs where !item.permissions.isEmpty {
                _ = StorageModel.run("/usr/bin/tccutil", ["reset", "All", id])
            }
            for p in item.places where p.kind == .launchAgent {
                _ = StorageModel.run("/bin/launchctl", ["bootout", "gui/\(getuid())", p.url.path])
            }
        }
        let urls = items.flatMap { $0.places.map(\.url) }
        guard !urls.isEmpty else { completion(nil); return }
        NSWorkspace.shared.recycle(urls) { _, err in completion(err) }
    }
}

// MARK: - UI

@MainActor
final class LeftoverModel: ObservableObject {
    @Published var items: [Leftover] = []
    @Published var scanning = false
    @Published var picked: Set<String> = []
    @Published var error: String?

    var pickedSize: Int64 { items.filter { picked.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func scan() {
        scanning = true
        Task.detached(priority: .userInitiated) {
            let r = LeftoverScanner.scan()
            await MainActor.run {
                self.items = r
                // Pre-select only what's harmless to lose.
                self.picked = Set(r.filter { !$0.holdsUserData }.map(\.id))
                self.scanning = false
            }
        }
    }

    func removePicked() {
        let chosen = items.filter { picked.contains($0.id) }
        LeftoverScanner.remove(chosen) { err in
            Task { @MainActor in
                if let err { self.error = err.localizedDescription }
                self.items.removeAll { self.picked.contains($0.id) }
                self.picked = []
            }
        }
    }
}

struct LeftoversSheet: View {
    @Environment(\.dismiss) var dismiss
    @StateObject private var m = LeftoverModel()
    @State private var expanded: Set<String> = []
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("Restes d'apps supprimées")).font(.title2.weight(.semibold))
                Text(tr("Quand on met une app à la corbeille, macOS garde ses données, ses réglages et ses autorisations. Voici ce qui traîne encore."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    legend("person.crop.circle.badge.exclamationmark", .orange, tr("Contient vos données : perdues si vous réinstallez l'app"))
                    legend("hand.raised", Color.brand, tr("Autorisation encore active dans Confidentialité"))
                }
                .font(.caption).padding(.top, 4)
            }
            .padding(20)
            Divider()

            if m.scanning {
                VStack(spacing: 10) { ProgressView(); Text(tr("Recherche des restes…")).foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if m.items.isEmpty {
                ContentUnavailableView(tr("Rien à nettoyer"), systemImage: "checkmark.seal", description: Text(tr("Aucun reste d'app désinstallée.")))
            } else {
                List {
                    ForEach(m.items) { item in row(item) }
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
            }

            Divider()
            HStack {
                Button(m.picked.count == m.items.count ? tr("Tout désélectionner") : tr("Tout sélectionner")) {
                    m.picked = m.picked.count == m.items.count ? [] : Set(m.items.map(\.id))
                }
                .disabled(m.items.isEmpty)
                Text(plural(m.picked.count, "sélectionné", "sélectionnés", "selected", "selected") + " · \(m.pickedSize.bytes)")
                    .foregroundStyle(.secondary).monospacedDigit()
                if let e = m.error { Text(e).foregroundStyle(.red).font(.caption) }
                Spacer()
                Button(tr("Fermer")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Mettre à la corbeille")) { confirm = true }
                    .buttonStyle(.borderedProminent).disabled(m.picked.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 720, height: 600)
        .onAppear { m.scan() }
        .confirmationDialog(L("Nettoyer \(m.picked.count) app\(m.picked.count > 1 ? "s" : "") ?", "Clean up \(m.picked.count) app\(m.picked.count == 1 ? "" : "s")?"), isPresented: $confirm) {
            Button(tr("Mettre à la corbeille")) { m.removePicked() }
        } message: {
            Text(tr("Les fichiers vont dans la Corbeille : vous pouvez les récupérer tant qu'elle n'est pas vidée. Les autorisations de Confidentialité seront retirées."))
        }
    }

    private func legend(_ icon: String, _ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { Image(systemName: icon).foregroundStyle(c); Text(t).foregroundStyle(.secondary) }
    }

    private func row(_ item: Leftover) -> some View {
        let open = expanded.contains(item.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { m.picked.contains(item.id) },
                    set: { if $0 { m.picked.insert(item.id) } else { m.picked.remove(item.id) } }))
                    .labelsHidden().toggleStyle(.checkbox)
                Image(systemName: "app.dashed").font(.title2).foregroundStyle(.tertiary).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.name).font(.body.weight(.medium))
                        if item.holdsUserData {
                            Image(systemName: "person.crop.circle.badge.exclamationmark").foregroundStyle(.orange)
                                .help(tr("Contient vos données : comptes, projets, réglages. Perdus si vous réinstallez l'app."))
                        }
                        if !item.permissions.isEmpty {
                            Image(systemName: "hand.raised").foregroundStyle(Color.brand)
                                .help(L("Autorisations encore actives : ", "Permissions still granted: ") + item.permissions.joined(separator: ", "))
                        }
                    }
                    Text(summary(item)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(item.size > 0 ? item.size.bytes : "—").monospacedDigit().foregroundStyle(.secondary)
                Button { toggle(item.id) } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(open ? 90 : 0))
                }
                .buttonStyle(.borderless)
            }
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(item.places) { p in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tr(p.kind.rawValue)).font(.caption.weight(.medium))
                                Text(tr(p.kind.consequence)).font(.caption).foregroundStyle(.secondary)
                                Text(p.url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~"))
                                    .font(.caption2.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
                            }
                            Spacer()
                            Text(p.size.bytes).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            Button { NSWorkspace.shared.activateFileViewerSelecting([p.url]) } label: {
                                Image(systemName: "magnifyingglass")
                            }
                            .buttonStyle(.borderless).help(tr("Afficher dans le Finder"))
                        }
                    }
                    if !item.permissions.isEmpty {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(tr("Confidentialité et sécurité")).font(.caption.weight(.medium))
                            Text(L("Toujours autorisée : ", "Still allowed: ") + item.permissions.joined(separator: ", ") + L(". Ces autorisations seront retirées.", ". These permissions will be revoked."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.leading, 48).padding(.vertical, 4)
            }
        }
        .padding(.vertical, 4)
    }

    private func toggle(_ id: String) {
        withAnimation(.snappy(duration: 0.2)) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    private func summary(_ item: Leftover) -> String {
        var parts = Set(item.places.map { tr($0.kind.rawValue) }).sorted()
        if !item.permissions.isEmpty { parts.append(plural(item.permissions.count, "autorisation", "autorisations", "permission", "permissions")) }
        var s = parts.joined(separator: " · ")
        if let d = item.lastUsed { s += L(" · modifié ", " · modified ") + d.formatted(.relative(presentation: .named)) }
        return s
    }
}
