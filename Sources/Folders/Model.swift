import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Kind

enum FileKind: String, CaseIterable, Identifiable {
    case folder, video, image, pdf, document, installer, archive, audio, code, app, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .folder: tr("Dossiers")
        case .video: tr("Vidéos")
        case .image: tr("Images")
        case .pdf: tr("PDF")
        case .document: tr("Documents")
        case .installer: tr("Installeurs")
        case .archive: tr("Archives")
        case .audio: tr("Audio")
        case .code: tr("Code")
        case .app: tr("Apps")
        case .other: tr("Autres")
        }
    }

    var symbol: String {
        switch self {
        case .folder: "folder.fill"
        case .video: "film"
        case .image: "photo"
        case .pdf: "doc.richtext"
        case .document: "doc.text"
        case .installer: "shippingbox"
        case .archive: "archivebox"
        case .audio: "waveform"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .app: "app.dashed"
        case .other: "ellipsis"
        }
    }

    var color: Color {
        switch self {
        case .folder: Color(red: 0.42, green: 0.36, blue: 0.86)
        case .video: Color(red: 0.20, green: 0.50, blue: 0.58)
        case .image: Color(red: 0.86, green: 0.52, blue: 0.18)
        case .pdf: Color(red: 0.78, green: 0.26, blue: 0.24)
        case .document: Color(red: 0.24, green: 0.46, blue: 0.86)
        case .installer: Color(red: 0.36, green: 0.40, blue: 0.46)
        case .archive: Color(red: 0.55, green: 0.42, blue: 0.30)
        case .audio: Color(red: 0.80, green: 0.30, blue: 0.55)
        case .code: Color(red: 0.25, green: 0.60, blue: 0.40)
        case .app: Color(red: 0.30, green: 0.30, blue: 0.70)
        case .other: Color(white: 0.55)
        }
    }

    static func classify(_ url: URL, isDirectory: Bool) -> FileKind {
        let ext = url.pathExtension.lowercased()
        if ext == "app" { return .app }
        if isDirectory { return .folder }
        if ["dmg", "pkg", "mpkg", "iso"].contains(ext) { return .installer }
        if ext == "pdf" { return .pdf }
        if ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"].contains(ext) { return .archive }
        if ["swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "json", "yml", "yaml", "sh", "html", "css", "md", "c", "h", "m", "java", "kt"].contains(ext) { return .code }
        guard let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .text) || type.conforms(to: .presentation) || type.conforms(to: .spreadsheet)
            || ["doc", "docx", "pages", "key", "numbers", "rtf", "odt", "xls", "xlsx", "ppt", "pptx", "csv"].contains(ext) {
            return .document
        }
        return .other
    }
}

// MARK: - Item

struct FileItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let kind: FileKind
    let size: Int64          // logical size for files; filled lazily for folders
    let modified: Date
    var created: Date = .distantPast
    var added: Date = .distantPast
    var opened: Date = .distantPast
    let childCount: Int?

    var id: URL { url }
    var isBrowsable: Bool { isDirectory && !isPackage }
}

// MARK: - Loading

enum FileLoader {
    static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .totalFileAllocatedSizeKey, .fileSizeKey,
        .contentModificationDateKey, .isHiddenKey,
        .creationDateKey, .addedToDirectoryDateKey, .contentAccessDateKey,
    ]

    static func list(_ dir: URL, showHidden: Bool) -> [FileItem] {
        let opts: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: opts) else { return [] }
        return urls.compactMap(item(for:))
    }

    static func item(for url: URL) -> FileItem? {
        guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
        let isDir = v.isDirectory ?? false
        let isPkg = v.isPackage ?? false
        var count: Int? = nil
        if isDir && !isPkg {
            count = (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.filter { !$0.hasPrefix(".") }.count
        }
        var f = FileItem(
            url: url, name: url.lastPathComponent, isDirectory: isDir, isPackage: isPkg,
            kind: FileKind.classify(url, isDirectory: isDir),
            size: Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0),
            modified: v.contentModificationDate ?? .distantPast,
            childCount: count
        )
        f.created = v.creationDate ?? .distantPast
        f.added = v.addedToDirectoryDate ?? f.created
        f.opened = v.contentAccessDate ?? .distantPast
        return f
    }

    /// Recursive allocated size. Cheap enough for typical folders; cancellable.
    static func deepSize(_ url: URL) -> Int64 {
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey], options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in e {
            if Task.isCancelled { return total }
            if let v = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]), v.isRegularFile == true {
                total += Int64(v.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}

extension Int64 {
    var bytes: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}
