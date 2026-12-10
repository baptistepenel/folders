import Foundation
import SwiftUI
import AppKit
import IOKit

enum Verdict: String {
    case safe = "Supprimable", review = "À vérifier", auto = "Se vide seul", restart = "Se vide au redémarrage"
}

struct StorageBucket: Identifiable {
    let id: String
    let title: String
    let detail: String
    let verdict: Verdict
    var size: Int64
    /// Folders whose *contents* get moved to Trash when cleared.
    var targets: [URL] = []
    /// For "Review": individual entries the user can pick.
    var entries: [FileItem] = []
}

@MainActor
final class StorageModel: ObservableObject {
    @Published var total: Int64 = 0
    @Published var free: Int64 = 0
    @Published var buckets: [StorageBucket] = []
    @Published var snapshots: [String] = []
    @Published var scanning = false
    @Published var lastError: String?

    private let home = FileManager.default.homeDirectoryForCurrentUser
    private func h(_ p: String) -> URL { home.appendingPathComponent(p) }

    var used: Int64 { total - free }
    var reclaimable: Int64 { buckets.filter { $0.verdict == .safe }.reduce(0) { $0 + $1.size } }

    func scan() {
        guard !scanning else { return }
        scanning = true
        readVolume()
        snapshots = Self.listSnapshots()
        let home = self.home
        Task.detached(priority: .userInitiated) {
            let result = Self.measure(home: home)
            await MainActor.run {
                self.buckets = result
                self.scanning = false
            }
        }
    }

    /// "MacBook Air", "Mac mini"… read from the device tree.
    let machineName: String = {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        defer { IOObjectRelease(entry) }
        if entry != 0, let data = IORegistryEntryCreateCFProperty(entry, "product-name" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data {
            let name = String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
            return String(name.split(separator: "(").first ?? Substring(name)).trimmingCharacters(in: .whitespaces)
        }
        return Host.current().localizedName ?? tr("Ce Mac")
    }()

    func readVolume() {
        let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        total = Int64(v?.volumeTotalCapacity ?? 0)
        free = v?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    nonisolated static func measure(home: URL) -> [StorageBucket] {
        func h(_ p: String) -> URL { home.appendingPathComponent(p) }
        func existing(_ urls: [URL]) -> [URL] { urls.filter { FileManager.default.fileExists(atPath: $0.path) } }
        func sum(_ urls: [URL]) -> Int64 { urls.reduce(0) { $0 + FileLoader.deepSize($1) } }

        let devTargets = existing([
            h("Library/Developer/Xcode/DerivedData"),
            h("Library/Developer/Xcode/Archives"),
            h("Library/Developer/Xcode/iOS DeviceSupport"),
            h("Library/Developer/CoreSimulator/Caches"),
            h(".npm/_cacache"),
            h("Library/Caches/Yarn"),
            h("Library/pnpm/store"),
            h("Library/Caches/Homebrew"),
            h("Library/Caches/pip"),
            h(".gradle/caches"),
            h(".cocoapods/repos"),
            h("Library/Caches/org.swift.swiftpm"),
        ])
        let cacheTargets = existing([h("Library/Caches")])
        let logTargets = existing([h("Library/Logs")])
        let trash = existing([h(".Trash")])

        let purgeable: Int64 = {
            let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            return max(0, (v?.volumeAvailableCapacityForImportantUsage ?? 0) - Int64(v?.volumeAvailableCapacity ?? 0))
        }()

        let swap: Int64 = {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Volumes/VM")) ?? []
            return files.filter { $0.hasPrefix("swapfile") }.reduce(Int64(0)) { acc, f in
                let a = try? FileManager.default.attributesOfItem(atPath: "/System/Volumes/VM/\(f)")
                return acc + ((a?[.size] as? NSNumber)?.int64Value ?? 0)
            }
        }()

        return [
            StorageBucket(id: "dev", title: tr("Caches développeur"), detail: tr("Xcode, simulateurs, npm, Homebrew… Recréés au besoin."),
                          verdict: .safe, size: sum(devTargets), targets: devTargets),
            StorageBucket(id: "caches", title: tr("Caches des apps"), detail: tr("Fichiers temporaires pour charger plus vite. Recréés au besoin."),
                          verdict: .safe, size: sum(cacheTargets), targets: cacheTargets),
            StorageBucket(id: "support", title: tr("Restes d'apps supprimées"), detail: tr("Données, réglages et autorisations d'apps désinstallées."),
                          verdict: .review, size: LeftoverScanner.scan().reduce(0) { $0 + $1.size }),
            StorageBucket(id: "logs", title: tr("Journaux"), detail: tr("Fichiers de diagnostic que personne ne lit."),
                          verdict: .safe, size: sum(logTargets), targets: logTargets),
            StorageBucket(id: "trash", title: tr("Corbeille"), detail: tr("Déjà supprimé, mais prend encore de la place."),
                          verdict: .review, size: sum(trash)),
            StorageBucket(id: "purgeable", title: tr("Espace purgeable"), detail: tr("macOS le libère tout seul quand il en a besoin."),
                          verdict: .auto, size: purgeable),
            StorageBucket(id: "swap", title: tr("Fichiers d'échange"), detail: tr("Mémoire virtuelle. Diminue après un redémarrage."),
                          verdict: .restart, size: swap),
        ].filter { $0.size > 0 }.sorted { $0.size > $1.size }
    }

    nonisolated private static func installedAppKeys() -> Set<String> {
        var keys = Set<String>()
        for dir in ["/Applications", "/Applications/Utilities", "/System/Applications",
                    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path] {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".app") {
                keys.insert(norm(String(name.dropLast(4))))
                if let b = Bundle(path: "\(dir)/\(name)") {
                    if let id = b.bundleIdentifier {
                        keys.insert(id.lowercased())
                        id.split(separator: ".").forEach { if $0.count > 3 { keys.insert(norm(String($0))) } }
                    }
                }
            }
        }
        return keys
    }

    nonisolated private static func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    nonisolated private static func matches(_ folder: String, _ keys: Set<String>) -> Bool {
        let f = folder.lowercased()
        if keys.contains(f) { return true }
        let n = norm(folder)
        return keys.contains { k in k.count > 3 && (n.contains(k) || k.contains(n)) }
    }

    nonisolated private static func systemOwned(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("com.apple") || ["addressbook", "callhistorydb", "cloudkit", "crashreporter", "dock", "icdd",
                "knowledge", "mobilesync", "networkserviceproxy", "syncservices", "filesync", "accounts", "animoji",
                "fileprovider", "app store", "familycircle", "quicklook", "siri", "contextstoreagent", "dmd"].contains(n)
    }

    // MARK: Snapshots

    nonisolated static func listSnapshots() -> [String] {
        let out = run("/usr/bin/tmutil", ["listlocalsnapshots", "/"])
        return out.split(separator: "\n").map(String.init).filter { $0.contains("com.apple.TimeMachine") }
    }

    func thinSnapshots() {
        // Ask macOS to reclaim up to 1 TB of snapshot space at max urgency. No admin needed.
        _ = Self.run("/usr/bin/tmutil", ["thinlocalsnapshots", "/", "1000000000000", "4"])
        snapshots = Self.listSnapshots()
        readVolume()
    }

    nonisolated static func run(_ tool: String, _ args: [String]) -> String {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Clearing — always to the Trash, never rm.

    func clear(_ bucket: StorageBucket) {
        let fm = FileManager.default
        let contents = bucket.targets.flatMap { dir in
            ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
        }
        recycle(contents)
    }

    func recycle(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.recycle(urls) { [weak self] _, error in
            Task { @MainActor in
                if let error { self?.lastError = error.localizedDescription }
                self?.scan()
            }
        }
    }

    func emptyTrash() {
        // Finder owns the Trash; ask it, so the usual confirmation applies.
        let s = NSAppleScript(source: "tell application \"Finder\" to empty trash")
        s?.executeAndReturnError(nil)
        scan()
    }

    static var hasFullDiskAccess: Bool {
        let probe = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari")
        return (try? FileManager.default.contentsOfDirectory(atPath: probe.path)) != nil
    }
}
