import SwiftUI
import AppKit
import QuickLookThumbnailing

extension Color {
    /// App-wide violet. Also shipped as AccentColor in the asset catalog so native controls follow.
    static let brand = Color(red: 0.50, green: 0.36, blue: 0.95)
    static let brandSoft = Color(red: 0.50, green: 0.36, blue: 0.95).opacity(0.22)
}

// MARK: - Icons & thumbnails (cached; NSWorkspace icon lookups are slow)

@MainActor
final class IconCache {
    static let shared = IconCache()
    private let icons = NSCache<NSString, NSImage>()
    private let thumbs = NSCache<NSURL, NSImage>()

    func icon(for url: URL) -> NSImage {
        // Apps, packages and folders have custom icons; other files share one per extension.
        let ext = url.pathExtension.lowercased()
        let custom = ext.isEmpty || ext == "app" || ext == "dmg"
        let key = (custom ? url.path : "ext:\(ext)") as NSString
        if let i = icons.object(forKey: key) { return i }
        let i = custom ? NSWorkspace.shared.icon(forFile: url.path)
                       : NSWorkspace.shared.icon(for: .init(filenameExtension: ext) ?? .data)
        icons.setObject(i, forKey: key)
        return i
    }

    func cachedThumbnail(_ url: URL) -> NSImage? { thumbs.object(forKey: url as NSURL) }

    func thumbnail(_ url: URL, size: CGFloat) async -> NSImage? {
        if let t = thumbs.object(forKey: url as NSURL) { return t }
        let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                               scale: NSScreen.main?.backingScaleFactor ?? 2,
                                               representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) else { return nil }
        let img = rep.nsImage
        thumbs.setObject(img, forKey: url as NSURL)
        return img
    }
}

/// File icon that upgrades to a Quick Look thumbnail for images, videos and PDFs.
struct FileIcon: View {
    let item: FileItem
    let size: CGFloat
    @State private var thumb: NSImage?

    private var wantsThumb: Bool { [.image, .video, .pdf].contains(item.kind) }

    var body: some View {
        Group {
            if let thumb {
                Image(nsImage: thumb).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size > 40 ? 6 : 2))
                    .shadow(color: .black.opacity(0.18), radius: size > 40 ? 2 : 0, y: 1)
            } else {
                Image(nsImage: IconCache.shared.icon(for: item.url)).resizable().interpolation(.high)
            }
        }
        .frame(width: size, height: size)
        .task(id: item.url) {
            guard wantsThumb, size >= 32 else { return }
            thumb = IconCache.shared.cachedThumbnail(item.url)
            if thumb == nil { thumb = await IconCache.shared.thumbnail(item.url, size: size) }
        }
    }
}

// MARK: - App icon (Finder-style two-tone face, in violet)

struct AppIconView: View {
    /// Canvas size. The body follows Apple's macOS grid: 824/1024 with ~22.5% corner radius.
    var canvas: CGFloat = 1024

    var body: some View {
        let s = canvas * 824 / 1024
        ZStack {
            ZStack {
                HStack(spacing: 0) {
                    LinearGradient(colors: [Color(red: 0.80, green: 0.72, blue: 1.0), Color(red: 0.66, green: 0.55, blue: 0.98)],
                                   startPoint: .top, endPoint: .bottom)
                    LinearGradient(colors: [Color(red: 0.47, green: 0.33, blue: 0.93), Color(red: 0.33, green: 0.20, blue: 0.78)],
                                   startPoint: .top, endPoint: .bottom)
                }
                // Profile line splitting the two halves
                Path { p in
                    p.move(to: CGPoint(x: s * 0.56, y: 0))
                    p.addCurve(to: CGPoint(x: s * 0.46, y: s * 0.56), control1: CGPoint(x: s * 0.50, y: s * 0.22), control2: CGPoint(x: s * 0.40, y: s * 0.50))
                    p.addLine(to: CGPoint(x: s * 0.55, y: s * 0.56))
                    p.addCurve(to: CGPoint(x: s * 0.54, y: s), control1: CGPoint(x: s * 0.56, y: s * 0.75), control2: CGPoint(x: s * 0.52, y: s * 0.88))
                    p.addLine(to: CGPoint(x: s, y: s)); p.addLine(to: CGPoint(x: s, y: 0)); p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(red: 0.47, green: 0.33, blue: 0.93), Color(red: 0.33, green: 0.20, blue: 0.78)],
                                     startPoint: .top, endPoint: .bottom))
                let ink = Color(red: 0.13, green: 0.08, blue: 0.30)
                // Eyes
                Capsule().fill(ink).frame(width: s * 0.055, height: s * 0.17).position(x: s * 0.30, y: s * 0.36)
                Capsule().fill(ink).frame(width: s * 0.055, height: s * 0.17).position(x: s * 0.72, y: s * 0.36)
                // Smile
                Path { p in
                    p.move(to: CGPoint(x: s * 0.24, y: s * 0.68))
                    p.addQuadCurve(to: CGPoint(x: s * 0.80, y: s * 0.68), control: CGPoint(x: s * 0.52, y: s * 0.86))
                }
                .stroke(ink, style: StrokeStyle(lineWidth: s * 0.045, lineCap: .round))
            }
            .frame(width: s, height: s)
            .clipShape(RoundedRectangle(cornerRadius: s * 0.225, style: .continuous))
            .shadow(color: .black.opacity(0.28), radius: canvas * 0.012, y: canvas * 0.01)
        }
        .frame(width: canvas, height: canvas)
    }

    /// Writes a 1024px PNG; used by build-app.sh to produce the .icns.
    @MainActor static func export(to path: String) {
        let r = ImageRenderer(content: AppIconView(canvas: 1024))
        r.scale = 1
        guard let cg = r.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
