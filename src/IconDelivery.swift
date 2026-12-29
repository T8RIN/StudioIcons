import AppKit
import CryptoKit
import UniformTypeIdentifiers

let files = FileManager.default
let workspace = NSWorkspace.shared

func text(_ ru: String, _ en: String) -> String {
    Bundle.main.preferredLocalizations.first == "ru" ? ru : en
}

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct AccessDenied: LocalizedError {
    var errorDescription: String? {
        text("macOS не разрешила изменить значок. В разделе «Управление приложениями» можно включить Studio Icons и повторить попытку. Это разрешение распространяется и на другие приложения.",
             "macOS blocked the icon change. You can enable Studio Icons in App Management and try again. This permission also applies to other apps.")
    }
}

struct IconDelivery {
    let tool: URL
    let candidates: [URL]
    let state: URL

    private struct Receipt: Codable {
        let path: String
        let rendering: Data
        let assigned: Data
        let version: String?
    }

    private var receipt: Receipt? {
        guard let data = try? Data(contentsOf: state) else { return nil }
        return try? PropertyListDecoder().decode(Receipt.self, from: data)
    }

    private func customIcon(_ studio: URL) throws -> Data? {
        let file = studio.appendingPathComponent("Icon\r")
        guard files.fileExists(atPath: file.path) else { return nil }
        let data = try Data(contentsOf: file.appendingPathComponent("..namedfork/rsrc"))
        return Data(SHA256.hash(data: data))
    }

    private func prepareIcon(_ source: NSImage, preview: NSBitmapImageRep, accent: Accent) throws -> NSImage {
        // IconServices may take time to produce a rendition. Finish before Finder opens the icon file.
        let size = NSSize(width: 512, height: 512)
        let result = NSImage(size: size)
        for side in [16, 32, 64, 128, 256, 512, 1024] {
            let bitmap = try side == 128 ? preview : render(source, pixels: side)
            if side != 128 { accent.apply(to: bitmap) }
            bitmap.size = size
            result.addRepresentation(bitmap)
        }
        return result
    }

    private func isStudio(_ url: URL) -> Bool {
        guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
              Bundle(url: url)?.bundleIdentifier == "com.google.android.studio" else { return false }
        return files.isExecutableFile(atPath: url.appendingPathComponent("Contents/MacOS/studio").path)
    }

    private var bookmark: URL { state.deletingLastPathComponent().appendingPathComponent("Studio.bookmark") }

    private func resolve(_ studio: URL) -> URL {
        var stale = false
        guard let data = try? Data(contentsOf: bookmark),
              let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.standardizedFileURL.path == studio.path else { return studio }
        return url
    }

    private func requestAccess(to studio: URL) throws -> URL {
        let panel = NSOpenPanel()
        panel.title = "Studio Icons"
        panel.message = text("Выбери Android Studio, чтобы разрешить изменение её значка.",
                             "Choose Android Studio to allow changing its icon.")
        panel.prompt = text("Выбрать", "Choose")
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = studio.deletingLastPathComponent()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.nameFieldStringValue = studio.lastPathComponent
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { throw CocoaError(.userCancelled) }
        guard url.standardizedFileURL.path == studio.path, isStudio(url) else {
            throw Failure(text("Выбери Android Studio.app в папке приложений.", "Select Android Studio.app in the Applications folder."))
        }
        return url
    }

    @discardableResult
    func apply(interactive: Bool = false, preference: Accent = .selected) throws -> Bool {
        guard let candidate = candidates.first(where: isStudio) else { return false }
        let studio = resolve(candidate)
        let scoped = studio.startAccessingSecurityScopedResource()
        defer { if scoped { studio.stopAccessingSecurityScopedResource() } }
        let previous = receipt
        let current = try customIcon(studio)
        if let current, previous?.assigned != current {
            throw Failure(text("У Android Studio уже есть свой значок Finder. Он сохранён. Удали его в свойствах приложения, чтобы включить Studio Icons.",
                               "Android Studio already has a custom Finder icon. Remove it in Get Info before enabling Studio Icons."))
        }
        let artwork = tool.appendingPathComponent("Contents/Helpers/Studio Artwork.app")
        guard Bundle(url: artwork)?.bundleIdentifier == "local.studioicons.artwork" else {
            throw CocoaError(.fileNoSuchFile)
        }
        let source = workspace.icon(forFile: artwork.path)
        let theme = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? "RegularLight"
        let accent = theme.hasPrefix("Regular") ? preference : .blue
        let preview = try render(source, pixels: 128)
        accent.apply(to: preview)
        guard let bytes = preview.bitmapData else { throw CocoaError(.fileReadCorruptFile) }
        let key = Data(SHA256.hash(data: Data(bytes: bytes, count: preview.bytesPerPlane)))
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if current != nil, previous?.rendering == key, previous?.path == studio.path, previous?.version == version { return true }

        let icon = try prepareIcon(source, preview: preview, accent: accent)
        try files.createDirectory(at: state.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !workspace.setIcon(icon, forFile: studio.path, options: []) {
            guard interactive else { throw AccessDenied() }
            let selected = try requestAccess(to: studio)
            guard workspace.setIcon(icon, forFile: selected.path, options: []) else { throw AccessDenied() }
            try? selected.bookmarkData().write(to: bookmark, options: .atomic)
        }
        do {
            guard let assigned = try customIcon(studio) else { throw CocoaError(.fileWriteUnknown) }
            let record = Receipt(path: studio.path, rendering: key, assigned: assigned, version: version)
            try PropertyListEncoder().encode(record).write(to: state, options: .atomic)
        } catch {
            workspace.setIcon(nil, forFile: studio.path, options: [])
            throw error
        }
        return true
    }

    func restore() throws {
        guard let previous = receipt else { return }
        for candidate in candidates where isStudio(candidate) {
            let studio = resolve(candidate)
            let scoped = studio.startAccessingSecurityScopedResource()
            defer { if scoped { studio.stopAccessingSecurityScopedResource() } }
            if try customIcon(studio) == previous.assigned,
               !workspace.setIcon(nil, forFile: studio.path, options: []) {
                throw AccessDenied()
            }
        }
        try files.removeItem(at: state)
        if files.fileExists(atPath: bookmark.path) { try files.removeItem(at: bookmark) }
    }
}
