import AppKit
import Combine
import CryptoKit
import ImageIO
import SwiftUI

enum ClipKind: String, Codable {
    case text, image
}

struct ClipItem: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: ClipKind
    let text: String?  // set for text items
    let imageFile: String?  // PNG file name inside the images folder, for image items
    let imageHash: String?  // SHA-256 of the PNG, used to de-duplicate images
    let date: Date

    init(
        id: UUID = UUID(),
        kind: ClipKind,
        text: String? = nil,
        imageFile: String? = nil,
        imageHash: String? = nil,
        date: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageFile = imageFile
        self.imageHash = imageHash
        self.date = date
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, text, imageFile, imageHash, date
    }

    // Backward compatible: history saved by the text-only version has no "kind".
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decodeIfPresent(ClipKind.self, forKey: .kind) ?? .text
        text = try c.decodeIfPresent(String.self, forKey: .text)
        imageFile = try c.decodeIfPresent(String.self, forKey: .imageFile)
        imageHash = try c.decodeIfPresent(String.self, forKey: .imageHash)
        date = try c.decode(Date.self, forKey: .date)
    }
}

@MainActor
final class ClipboardStore: ObservableObject {
    @Published private(set) var items: [ClipItem] = []

    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?
    private let maxItems = 500
    private let maxImages = 50  // images are big, so keep fewer of them
    private let maxImageBytes = 15 * 1024 * 1024  // skip very large images
    private let imagesDir: URL
    private let fileURL: URL
    private let thumbCache = NSCache<NSString, NSImage>()
    // Screenshot folder watching (⌘⇧4 saves a file instead of using the clipboard)
    private let launchDate = Date()
    private var screenshotFolder = FileManager.default.urls(
        for: .desktopDirectory,
        in: .userDomainMask
    )[0]
    private var lastFolderStamp: Date?
    private var rescanUntil = Date.distantPast
    private var importedScreenshotPaths = Set<String>()
    private var screenshotTick = 0
    private var loggedFolderError = false

    init() {
        lastChangeCount = pasteboard.changeCount

        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipMenu", isDirectory: true)
        let images = base.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: images,
            withIntermediateDirectories: true
        )
        imagesDir = images
        fileURL = base.appendingPathComponent("history.json")
        thumbCache.countLimit = 150

        load()
        capture()  // grab whatever is on the clipboard at launch
        startPolling()
    }

    // macOS has no "clipboard changed" notification, so we poll changeCount (cheap).
    private func startPolling() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) {
            [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                strongSelf.checkForChange()
            }
        }
    }

    private func checkForChange() {
        checkScreenshotFolder()
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        capture()
    }

    private func capture() {
        // Skip secrets: password managers flag their copies with these types.
        let types = pasteboard.types?.map(\.rawValue) ?? []
        if types.contains("org.nspasteboard.ConcealedType")
            || types.contains("org.nspasteboard.TransientType")
        {
            return
        }

        // Text wins when both exist (e.g. copying cells from a spreadsheet
        // puts text and a picture on the clipboard).
        if let text = pasteboard.string(forType: .string),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            addText(text)
            return
        }

        if let png = currentImagePNG() {
            addImage(png)
        }
    }

    /// Returns the clipboard image as PNG data, or nil if there is none or it is too large.
    private func currentImagePNG() -> Data? {
        if let png = pasteboard.data(forType: .png) {
            return png.count <= maxImageBytes ? png : nil
        }
        if let tiff = pasteboard.data(forType: .tiff),
            let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:])
        {
            return png.count <= maxImageBytes ? png : nil
        }
        return nil
    }

    // MARK: - Adding items

    private func addText(_ text: String) {
        // If the text already exists in the list, do nothing so it stays in place
        guard !items.contains(where: { $0.kind == .text && $0.text == text })
        else {
            return
        }
        items.insert(ClipItem(kind: .text, text: text), at: 0)
        trim()
        save()
    }

    private func addImage(_ png: Data) {
        let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }
            .joined()

        // If the image already exists in the list, do nothing so it stays in place
        guard !items.contains(where: { $0.imageHash == hash }) else {
            return
        }

        let name = UUID().uuidString + ".png"
        do {
            try png.write(
                to: imagesDir.appendingPathComponent(name),
                options: .atomic
            )
        } catch {
            return
        }
        items.insert(
            ClipItem(kind: .image, imageFile: name, imageHash: hash),
            at: 0
        )
        trim()
        save()
    }

    // MARK: - Screenshots saved to disk (⌘⇧4 without ⌃)

    // ⌘⇧4 saves a file instead of using the clipboard. We watch the screenshot folder
    // (its modification date changes whenever a file is added) and import new screenshots.
    private func checkScreenshotFolder() {
        screenshotTick += 1
        if screenshotTick % 20 == 1 {
            screenshotFolder = currentScreenshotFolder()
        }  // pick up location changes

        guard
            let stamp =
                (try? screenshotFolder.resourceValues(forKeys: [
                    .contentModificationDateKey
                ]))?
                .contentModificationDate
        else { return }

        if stamp != lastFolderStamp {
            lastFolderStamp = stamp
            rescanUntil = Date().addingTimeInterval(4)  // a file shows up a moment before it is complete
        }
        if Date() < rescanUntil { scanScreenshotFolder() }
    }

    private func currentScreenshotFolder() -> URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?
            .string(forKey: "location")
        {
            return URL(
                fileURLWithPath: (path as NSString).expandingTildeInPath,
                isDirectory: true
            )
        }
        return FileManager.default.urls(
            for: .desktopDirectory,
            in: .userDomainMask
        )[0]
    }

    private func scanScreenshotFolder() {
        let imageExtensions: Set<String> = [
            "png", "jpg", "jpeg", "heic", "tiff", "tif",
        ]
        let keys: [URLResourceKey] = [
            .creationDateKey, .contentModificationDateKey,
        ]

        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: screenshotFolder,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            )
        } catch {
            if !loggedFolderError {
                loggedFolderError = true
                print(
                    "quickboard: can't read \(screenshotFolder.path): \(error.localizedDescription)"
                )
            }
            return
        }

        for url in files
        where imageExtensions.contains(url.pathExtension.lowercased()) {
            guard !importedScreenshotPaths.contains(url.path),
                let values = try? url.resourceValues(forKeys: Set(keys)),
                let created = values.creationDate, created >= launchDate,  // only new files
                let modified = values.contentModificationDate,
                Date().timeIntervalSince(modified) > 0.7,  // finished writing
                looksLikeScreenshot(url),
                let data = try? Data(contentsOf: url),
                let png = pngData(from: data)
            else { continue }

            importedScreenshotPaths.insert(url.path)
            addImage(png)  // duplicates are merged by hash
        }
    }

    private func looksLikeScreenshot(_ url: URL) -> Bool {
        // macOS tags screenshots with this extended attribute.
        if getxattr(
            url.path,
            "com.apple.metadata:kMDItemIsScreenCapture",
            nil,
            0,
            0,
            0
        ) >= 0 {
            return true
        }
        let name = url.lastPathComponent
        return name.hasPrefix("Screenshot") || name.hasPrefix("Screen Shot")
    }

    private func pngData(from data: Data) -> Data? {
        let png: Data?
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {  // already a PNG
            png = data
        } else if let rep = NSBitmapImageRep(data: data) {  // JPEG, HEIC, ...
            png = rep.representation(using: .png, properties: [:])
        } else {
            png = nil
        }
        guard let result = png, result.count <= maxImageBytes else {
            return nil
        }
        return result
    }

    private func trim() {
        var removed: [ClipItem] = []

        // Overall limit (items are newest first, so the end is the oldest).
        if items.count > maxItems {
            removed += items.suffix(items.count - maxItems)
            items.removeLast(items.count - maxItems)
        }

        // Separate, smaller limit for images so the images folder can't grow huge.
        let imageIDs = items.filter { $0.kind == .image }.map(\.id)
        if imageIDs.count > maxImages {
            let drop = Set(imageIDs.suffix(imageIDs.count - maxImages))
            removed += items.filter { drop.contains($0.id) }
            items.removeAll { drop.contains($0.id) }
        }

        removed.forEach { deleteFile(of: $0) }
    }

    private func deleteFile(of item: ClipItem) {
        guard let name = item.imageFile else { return }
        thumbCache.removeObject(forKey: name as NSString)
        try? FileManager.default.removeItem(
            at: imagesDir.appendingPathComponent(name)
        )
    }

    // MARK: - Actions

    func copyBack(_ item: ClipItem) {
        switch item.kind {
        case .text:
            guard let text = item.text else { return }
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            lastChangeCount = pasteboard.changeCount
            addText(text)

        case .image:
            guard let name = item.imageFile,
                let png = try? Data(
                    contentsOf: imagesDir.appendingPathComponent(name)
                )
            else { return }
            pasteboard.clearContents()
            pasteboard.setData(png, forType: .png)
            if let tiff = NSImage(data: png)?.tiffRepresentation {
                pasteboard.setData(tiff, forType: .tiff)  // for apps that only read TIFF
            }
            lastChangeCount = pasteboard.changeCount
            addImage(png)
        }
    }

    func delete(_ item: ClipItem) {
        items.removeAll { $0.id == item.id }
        deleteFile(of: item)
        save()
    }

    func clearAll() {
        items.forEach { deleteFile(of: $0) }
        items.removeAll()
        save()
    }

    /// A downsampled preview for the list, cached in memory.
    func thumbnail(for item: ClipItem) -> NSImage? {
        guard let name = item.imageFile else { return nil }
        let key = name as NSString
        if let cached = thumbCache.object(forKey: key) { return cached }

        let url = imagesDir.appendingPathComponent(name)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
        ]
        guard
            let cg = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                options as CFDictionary
            )
        else { return nil }
        let image = NSImage(
            cgImage: cg,
            size: NSSize(width: cg.width, height: cg.height)
        )
        thumbCache.setObject(image, forKey: key)
        return image
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([ClipItem].self, from: data)
        else { return }
        // Drop image entries whose file was removed from disk.
        items = decoded.filter { item in
            guard item.kind == .image else { return true }
            guard let name = item.imageFile else { return false }
            return FileManager.default.fileExists(
                atPath: imagesDir.appendingPathComponent(name).path
            )
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
