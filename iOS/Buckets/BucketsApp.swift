import SwiftUI
import AVKit
import WebKit
import SafariServices
import WidgetKit
import AudioToolbox
import UniformTypeIdentifiers
import LinkPresentation

@MainActor @Observable final class Library {
    var data: LibraryData { didSet { persist(previous: oldValue) } }
    var storageError: String?
    var trashEntries: [LibraryTrashEntry] = []
    private let trashFile = URL.documentsDirectory.appending(path: "buckets-trash.json")
    func deleteBucket(_ id: UUID) {
        guard let entry = LibraryTrashEntry.bucket(id, in: data) else { return }
        var next = data; next.deleteBucket(id); saveDeletion(entry, next: next)
    }
    func deleteLinks(_ ids: Set<UUID>) {
        let links = data.links.filter { ids.contains($0.id) }; guard !links.isEmpty else { return }
        let entry = LibraryTrashEntry(name: links.count == 1 ? links[0].title : "\(links.count) links", links: links)
        var next = data; next.deleteLinks(ids); saveDeletion(entry, next: next)
    }
    private func saveDeletion(_ entry: LibraryTrashEntry, next: LibraryData) {
        do {
            let entries = [entry] + trashEntries
            try JSONEncoder().encode(entries).write(to: trashFile, options: .atomic)
            trashEntries = entries; data = next
        } catch { storageError = "Could not move the item to Trash. Nothing was deleted." }
    }
    func restoreTrash(_ entry: LibraryTrashEntry) {
        var next = data; next.restoreTrash(entry); data = next
        guard storageError == nil else { return }
        do {
            let entries = trashEntries.filter { $0.id != entry.id }
            try JSONEncoder().encode(entries).write(to: trashFile, options: .atomic); trashEntries = entries
        } catch { storageError = "The item was restored, but Trash could not be updated." }
    }
    private var fetchingPreviews: Set<UUID> = []
    func refreshPreview(_ id: UUID, force: Bool = false) async {
        guard let link = data.links.first(where: { $0.id == id }), let url = URL(string: link.url), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), !fetchingPreviews.contains(id), force || (UserDefaults.standard.object(forKey: "automaticPreviews") as? Bool ?? true), force || link.previewFetchedAt == nil else { return }
        fetchingPreviews.insert(id); defer { fetchingPreviews.remove(id) }
        let provider = LPMetadataProvider(); provider.timeout = 12
        async let summary = PageSummary.fetch(url)
        let metadata = try? await provider.startFetchingMetadata(for: url)
        var image: Data?
        if let item = metadata?.imageProvider, item.canLoadObject(ofClass: UIImage.self) {
            let original: UIImage? = await withCheckedContinuation { continuation in
                item.loadObject(ofClass: UIImage.self) { value, _ in continuation.resume(returning: value as? UIImage) }
            }
            if let original, original.size.width > 0, original.size.height > 0 {
                let scale = min(1, 256 / max(original.size.width, original.size.height))
                let size = CGSize(width: max(1, original.size.width * scale), height: max(1, original.size.height * scale))
                image = UIGraphicsImageRenderer(size: size).image { _ in original.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.7)
            }
        }
        let description = await summary
        guard let index = data.links.firstIndex(where: { $0.id == id && $0.url == link.url }) else { return }
        var updated = data.links[index]
        updated.previewFetchedAt = (metadata != nil || description != nil) ? Date() : nil
        if let title = metadata?.title, !title.isEmpty {
            updated.previewTitle = String(title.prefix(300))
            if updated.usesAutomaticTitle == true || updated.title == url.host { updated.title = String(title.prefix(300)) }
        }
        if let description { updated.previewDescription = description }
        if let image { updated.previewImage = image }
        data.links[index] = updated
    }
    var undoData: LibraryData?
    var moveNotice: String?
    var recentBuckets: [UUID] = (UserDefaults.standard.stringArray(forKey: "recentDropBuckets") ?? []).compactMap(UUID.init(uuidString:))
    func rememberDestination(_ id: UUID?) {
        UserDefaults(suiteName: SharedStore.group)?.set(id?.uuidString, forKey: "lastShareBucket")
        if let id { recentBuckets.removeAll { $0 == id }; recentBuckets.insert(id, at: 0); recentBuckets = Array(recentBuckets.prefix(6)); UserDefaults.standard.set(recentBuckets.map(\.uuidString), forKey: "recentDropBuckets") }
    }
    func beginMove() { undoData = data; moveNotice = nil }
    func finishMove(into id: UUID? = nil) {
        moveNotice = "Moved"
        if let id { recentBuckets.removeAll { $0 == id }; recentBuckets.insert(id, at: 0); recentBuckets = Array(recentBuckets.prefix(6)); UserDefaults.standard.set(recentBuckets.map(\.uuidString), forKey: "recentDropBuckets") }
    }
    func undoMove() {
        guard let previous = undoData else { return }
        var restored = data
        restored.restoreOrganization(from: previous)
        data = restored; undoData = nil; moveNotice = nil
    }

    private let file = URL.documentsDirectory.appending(path: "buckets-library.json")
    init() {
        if let bytes = try? Data(contentsOf: file), var stored = try? JSONDecoder().decode(LibraryData.self, from: bytes) {
            let renamed = ["Outside, please": "Outdoors", "Camera roll dreams": "Photography", "Things to build": "Projects", "Good-looking things": "Design"]
            for index in stored.buckets.indices { if let name = renamed[stored.buckets[index].name] { stored.buckets[index].name = name } }
            data = stored
        }
        else { data = LibraryData(buckets: [], links: []) }
        if let bytes = try? Data(contentsOf: trashFile), let entries = try? JSONDecoder().decode([LibraryTrashEntry].self, from: bytes) { trashEntries = entries }
    }
    func persist(previous: LibraryData? = nil) {
        do {
            let journalFile = URL.documentsDirectory.appending(path: "buckets-sync-journal.json")
            var journal: LibrarySyncJournal
            if FileManager.default.fileExists(atPath: journalFile.path) { journal = try JSONDecoder().decode(LibrarySyncJournal.self, from: Data(contentsOf: journalFile)) }
            else { journal = LibrarySyncJournal(); try journal.record(previous ?? data) }
            try journal.record(data)
            try JSONEncoder().encode(journal).write(to: journalFile, options: .atomic)
            let bytes = try JSONEncoder().encode(data)
            try bytes.write(to: file, options: .atomic)
            try SharedStore.publish(data)
            WidgetCenter.shared.reloadAllTimelines()
            storageError = nil
        } catch { storageError = "Could not save your changes: \(error.localizedDescription)" }
    }
    func importSharedLinks() {
        for (file, capture) in SharedStore.pendingCaptures() {
            var updated = data
            updated.importCapture(capture)
            data = updated
            if storageError == nil { try? FileManager.default.removeItem(at: file) }
        }
        persist()
    }
    func bucket(_ id: UUID?) -> Bucket? { data.buckets.first { $0.id == id } }
}
struct LibraryBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var library = LibraryData(buckets: [], links: [])
    init(library: LibraryData = LibraryData(buckets: [], links: [])) { self.library = library }
    init(configuration: ReadConfiguration) throws { guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }; library = try BackupCodec.decode(data) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: try BackupCodec.encode(library)) }
}
struct LinkThumbnail: View {
    let link: SavedLink
    let color: Color
    var body: some View {
        Group {
            if let data = link.previewImage, let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: LinkArtwork.symbol(for: link.url)).font(.system(size: 32, weight: .light)).frame(maxWidth: .infinity, maxHeight: .infinity).background(color.opacity(0.75)) }
        }.frame(width: 64, height: 74).clipShape(RoundedRectangle(cornerRadius: 7))
    }
}
enum Look: String, CaseIterable { case retro = "Workshop", soft = "Field kit", modern = "Clean utility" }
struct Palette {
    let look: Look
    private func adaptive(_ light: UIColor, _ dark: UIColor) -> Color { Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light }) }
    private var theme: RetroSheetTheme { RetroSheetTheme() }
    var ink: Color { theme.ink }
    var background: Color { theme.background }
    var paper: Color { theme.paper }
    var edge: Color { theme.edge }
    var shadow: Color { theme.shadow }
    var keyFace: Color { theme.keyFace }
    var keyHighlight: Color { theme.keyHighlight }
    var radius: CGFloat { look == .modern ? 10 : 7 }
    var border: Color { theme.edge }
    func bucketColor(_ index: Int) -> Color { Self.colors[max(0, min(Self.colors.count - 1, index))] }
    func bucketColor(_ bucket: Bucket?) -> Color { bucket.map { Self.customColor($0.customColorHex) ?? bucketColor($0.color) } ?? bucketColor(2) }
    static func customColor(_ hex: String?) -> Color? {
        guard let hex, hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
    static let colorNames = ["Green", "Olive", "Steel", "Yellow", "Blue", "Teal", "Purple", "Coral", "Pink", "Brown", "Charcoal", "Red", "Orange", "Cream", "Mint", "Lilac", "Navy", "Rose", "Lime"]
    static let colors: [Color] = [Color(red: 0.22, green: 0.55, blue: 0.34), Color(red: 0.75, green: 0.79, blue: 0.69), Color(red: 0.67, green: 0.74, blue: 0.78), Color(red: 0.90, green: 0.73, blue: 0.29), Color(red: 0.31, green: 0.48, blue: 0.73), Color(red: 0.22, green: 0.59, blue: 0.57), Color(red: 0.56, green: 0.44, blue: 0.69), Color(red: 0.79, green: 0.43, blue: 0.36), Color(red: 0.76, green: 0.52, blue: 0.64), Color(red: 0.56, green: 0.43, blue: 0.31), Color(red: 0.38, green: 0.42, blue: 0.38), Color(red: 0.75, green: 0.23, blue: 0.23), Color(red: 0.90, green: 0.48, blue: 0.20), Color(red: 0.91, green: 0.88, blue: 0.72), Color(red: 0.55, green: 0.79, blue: 0.66), Color(red: 0.73, green: 0.65, blue: 0.84), Color(red: 0.23, green: 0.31, blue: 0.47), Color(red: 0.84, green: 0.42, blue: 0.52), Color(red: 0.65, green: 0.77, blue: 0.28)]

}
struct PailBody: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.width * 0.12, y: r.height * 0.32))
        p.addLine(to: CGPoint(x: r.width * 0.88, y: r.height * 0.32))
        p.addLine(to: CGPoint(x: r.width * 0.76, y: r.height * 0.91))
        p.addQuadCurve(to: CGPoint(x: r.width * 0.24, y: r.height * 0.91), control: CGPoint(x: r.width * 0.50, y: r.height * 1.02))
        p.closeSubpath()
        return p
    }
}
struct PailHandle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.width * 0.23, y: r.height * 0.40))
        p.addCurve(to: CGPoint(x: r.width * 0.77, y: r.height * 0.40), control1: CGPoint(x: r.width * 0.14, y: -r.height * 0.10), control2: CGPoint(x: r.width * 0.86, y: -r.height * 0.10))
        return p
    }
}
struct PixelPailBody: Shape {
    var inset = false
    func path(in r: CGRect) -> Path {
        var p = Path()
        let points: [(CGFloat, CGFloat)] = inset
            ? [(3,7),(13,7),(13,11),(12,11),(12,16),(11,16),(11,17),(5,17),(5,16),(4,16),(4,11),(3,11)]
            : [(1,6),(15,6),(15,9),(14,9),(14,14),(13,14),(13,17),(12,17),(12,18),(10,18),(10,19),(6,19),(6,18),(4,18),(4,17),(3,17),(3,14),(2,14),(2,9),(1,9)]
        for (i, pt) in points.enumerated() {
            let q = CGPoint(x: pt.0 / 16 * r.width, y: pt.1 / 20 * r.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath(); return p
    }
}
struct PixelHandle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let points: [(CGFloat, CGFloat)] = [(3,6),(3,3),(4,3),(4,2),(5,2),(5,1),(11,1),(11,2),(12,2),(12,3),(13,3),(13,6),(11,6),(11,3),(10,3),(10,2),(6,2),(6,3),(5,3),(5,6)]
        for (i, pt) in points.enumerated() {
            let q = CGPoint(x: pt.0 / 16 * r.width, y: pt.1 / 20 * r.height)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath(); return p
    }
}
struct BucketScrollObserver: ViewModifier {
    var vertical = false
    var onOffset: (CGFloat) -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                vertical ? geometry.contentOffset.y : geometry.contentOffset.x
            } action: { oldOffset, newOffset in
                onOffset(newOffset - oldOffset)
            }
        } else { content }
    }
}
struct PailView: View {
    var color: Color
    var ink: Color
    var symbol: String = ""
    var name: String = ""
    var retro = true
    var pattern = "Plain"
    var monochrome = false
    var lidded = false
    private let artworkInk = Color(red: 0.10, green: 0.12, blue: 0.10)
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        GeometryReader { g in
            ZStack {
                if !retro { PailHandle().stroke(artworkInk, style: StrokeStyle(lineWidth: max(2, g.size.width * 0.035), lineCap: .round)) }
                if retro {
                    PixelHandle().fill(monochrome ? ink : (colorScheme == .dark ? Color(red: 0.48, green: 0.52, blue: 0.49) : artworkInk))
                    PixelPailBody().fill(monochrome ? ink : artworkInk)
                        .overlay { if colorScheme == .dark && !monochrome { PixelPailBody().stroke(Color.white.opacity(0.18), lineWidth: 1) } }
                    PixelPailBody(inset: true).fill(color)
                    if lidded {
                        Rectangle().fill(color).frame(width: g.size.width * 0.88, height: g.size.height * 0.10).overlay(Rectangle().stroke(artworkInk, lineWidth: 3)).position(x: g.size.width / 2, y: g.size.height * 0.30)
                    }
                    BucketPattern(pattern: pattern).mask(PixelPailBody(inset: true))
                    PixelPailBody(inset: true).fill(artworkInk.opacity(0.18))
                        .mask(Rectangle().frame(width: g.size.width / 16).position(x: g.size.width * 12.5 / 16, y: g.size.height / 2))
                    Rectangle().fill(Color.white.opacity(0.30))
                        .frame(width: g.size.width / 16, height: g.size.height * 3 / 20)
                        .position(x: g.size.width * 4.5 / 16, y: g.size.height * 9 / 20)
                } else {
                PailBody().fill(color)
                PailBody().stroke(artworkInk, lineWidth: max(1.5, g.size.width * 0.025))
                Capsule().fill(color).frame(width: g.size.width * 0.84, height: g.size.height * 0.08).overlay(Capsule().stroke(artworkInk, lineWidth: max(1.5, g.size.width * 0.025))).position(x: g.size.width * 0.5, y: g.size.height * 0.33)
                }
                if !name.isEmpty {
                    Text(name).font(.system(size: max(8, g.size.width * 0.085), weight: .black, design: .monospaced)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7).foregroundStyle(artworkInk).padding(.horizontal, 5).frame(width: g.size.width * 0.57, height: g.size.height * 0.25).background(Color(red: 0.94, green: 0.94, blue: 0.87)).overlay(Rectangle().stroke(artworkInk, lineWidth: 1)).position(x: g.size.width * 0.5, y: g.size.height * 0.69)
                }
                if !symbol.isEmpty { Image(systemName: symbol).font(.system(size: g.size.width * 0.35, weight: .medium)).foregroundStyle(artworkInk.opacity(0.65)).position(x: g.size.width * 0.5, y: g.size.height * 0.63) }
            }
        }.accessibilityHidden(true)
    }
}
struct BucketPattern: View {
    static let styles = ["Plain", "Flowers", "Stripes", "Checker", "Stars", "Polka dots", "Zigzag", "Waves", "Plaid", "Bolts", "Camo", "Skull", "Flame", "Mushroom", "Bolt", "Smiley", "Pizza", "Car", "Flower", "Coffee", "Mountain", "Heart"]
    private static let icons: [String: [String]] = [
        "Pizza": ["OOOOOOOO", ".YYYYYY.", ".YRYYRY.", "..YYYY..", "..YRYY..", "...YY...", "...YY...", "....Y..."],
        "Car": ["........", "..BBBB..", ".B##B#B.", "BBBBBBBB", "#BBBBBB#", "BBBBBBBB", ".XX..XX.", ".XX..XX."],
        "Flower": ["...PP...", "..PPPP..", ".PPYYPP.", "..PPPP..", "...GG...", ".G.GG...", "..GGGG..", "...GG..."],
        "Coffee": ["..#.#...", "...#....", "........", ".######.", ".#OOO#.#", ".#OOO###", "..####..", ".XXXXXX."],
        "Mountain": ["...##...", "..####..", "..B##B..", ".BBBBBB.", ".BBBBBB.", "BBBBBBBB", "BBBBBBBB", "GGGGGGGG"],
        "Heart": [".RR..RR.", "RRRRRRRR", "RRRRRRRR", "RRRRRRRR", ".RRRRRR.", "..RRRR..", "...RR...", "........"],
        "Skull": ["..####..", ".######.", "##X##X##", "##X##X##", ".######.", "..#XX#..", "..####..", "..#.#..."],
        "Flame": ["....O...", "...OO...", "..OO.O..", ".OOOOO..", ".OOYOOO.", "OOYYYOO.", ".OYYYOO.", "..OOO..."],
        "Mushroom": ["..RRRR..", ".R##RRR.", "RR##RR#R", "RRRRR##R", "RRRRRRRR", "..####..", "..####..", ".######."],
        "Bolt": ["....YYY.", "...YYY..", "..YYY...", ".YYYYYY.", "...YYY..", "..YYY...", "..YY....", ".Y......"],
        "Smiley": ["..YYYY..", ".YYYYYY.", "YYXYYXYY", "YYXYYXYY", "YYYYYYYY", "YXYXXYXY", ".YXYYXY.", "..YYYY.."]
    ]
    let pattern: String
    var body: some View {
        Canvas { context, size in
            let pixel = size.width / 16
            let row = size.height / 20
            func dot(_ x: Int, _ y: Int, _ color: Color) { context.fill(Path(CGRect(x: Double(x) * pixel, y: Double(y) * row, width: pixel, height: row)), with: .color(color)) }
            if let sprite = Self.icons[pattern] {
                let colors: [Character: Color] = ["#": Color(red: 0.97, green: 0.96, blue: 0.86), "X": Color(red: 0.1, green: 0.12, blue: 0.1), "R": Color(red: 0.85, green: 0.28, blue: 0.23), "O": Color(red: 0.96, green: 0.41, blue: 0.12), "Y": Color(red: 0.98, green: 0.82, blue: 0.28), "B": Color(red: 0.36, green: 0.67, blue: 0.88), "G": Color(red: 0.15, green: 0.36, blue: 0.20), "P": Color(red: 0.95, green: 0.57, blue: 0.72)]
                for (y, line) in sprite.enumerated() {
                    for (x, character) in line.enumerated() {
                        if let color = colors[character] { dot(x + 4, y + 8, color) }
                    }
                }
                return
            }
            switch pattern {
            case "Flowers":
                for (x, y) in [(4,8), (8,8), (12,8), (6,12), (10,12), (4,16), (8,16), (12,16)] {
                    for (dx, dy) in [(-1,0),(1,0),(0,-1),(0,1)] { dot(x+dx, y+dy, .white.opacity(0.72)) }
                    dot(x, y, Color(red: 0.95, green: 0.78, blue: 0.27))
                }
            case "Stripes":
                for y in stride(from: 7, to: 18, by: 3) { context.fill(Path(CGRect(x: 0, y: Double(y)*row, width: size.width, height: row)), with: .color(.white.opacity(0.3))) }
            case "Checker":
                for y in 7..<18 { for x in 3..<13 where (x+y)%2 == 0 { dot(x, y, .white.opacity(0.26)) } }
            case "Stars":
                for (x,y) in [(4,8), (8,8), (12,8), (6,12), (10,12), (4,16), (8,16), (12,16)] { for (dx,dy) in [(0,0),(-1,0),(1,0),(0,-1),(0,1)] { dot(x+dx,y+dy,.white.opacity(0.65)) } }
            case "Polka dots":
                for y in stride(from: 8, through: 16, by: 3) {
                    for x in stride(from: y % 2 == 0 ? 4 : 6, through: 12, by: 4) { dot(x, y, .white.opacity(0.65)) }
                }
            case "Zigzag":
                for y in stride(from: 7, through: 16, by: 4) {
                    for x in 2..<14 { dot(x, y + [0,1,2,1][x % 4], .white.opacity(0.45)) }
                }
            case "Waves":
                for y in stride(from: 7, through: 16, by: 4) {
                    for x in 2..<14 { dot(x, y + [0,0,1,2,2,1][x % 6], .white.opacity(0.6)); dot(x, y + [0,0,1,2,2,1][x % 6] + 1, .black.opacity(0.12)) }
                }
            case "Plaid":
                for y in 7..<18 { for x in 2..<14 {
                    if x % 4 == 0 || y % 4 == 0 { dot(x, y, .white.opacity(0.35)) }
                    if x % 4 == 2 || y % 4 == 2 { dot(x, y, .black.opacity(0.2)) }
                } }
            case "Bolts":
                for (x,y) in [(5,7),(10,8),(5,12),(10,13)] {
                    for (dx,dy) in [(1,0),(0,1),(0,2),(1,2),(1,3),(0,4)] { dot(x+dx,y+dy,Color(red: 0.98, green: 0.83, blue: 0.3)) }
                }
            case "Camo":
                for y in 7..<18 { for x in 2..<14 {
                    let patch = ((x / 2) * 17 + (y / 2) * 11 + (x / 3) * (y / 3)) % 5
                    if patch < 2 { dot(x,y,.black.opacity(0.3)) }
                    else if patch == 3 { dot(x,y,Color(red: 0.88, green: 0.85, blue: 0.65).opacity(0.5)) }
                } }
            default: break
            }
        }.accessibilityHidden(true)
    }
}
struct BucketCaption: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let bucket: Bucket
    let count: Int
    var p: Palette
    @AppStorage("bucketLabelPlacement") private var labelPlacement = "Below"
    @AppStorage("bucketShowCounts") private var showCounts = true
    var body: some View {
        VStack(spacing: 4) {
            if labelPlacement == "Below" {
                Text(bucket.name).font(.system(.subheadline, design: .monospaced, weight: .bold)).foregroundStyle(p.ink).lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2).multilineTextAlignment(.center)
            }
            if showCounts { Text("\(count) \(count == 1 ? "link" : "links")").font(.system(.caption, design: .monospaced)).foregroundStyle(p.ink.opacity(0.6)) }
        }.frame(maxWidth: .infinity)
    }
}
struct SwingingPail: View {
    let bucket: Bucket
    let palette: Palette
    let driveAngle: Double
    let itemCount: Int
    @AppStorage("bucketLabelPlacement") private var labelPlacement = "Below"
    @AppStorage("bucketSwing") private var swingStyle = "Standard"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var pailWidth = 128.0
    @State private var pendulum = BucketPendulum()
    @State private var running = false
    @State private var scrollForce = 0.0
    var vertical = false
    private var motion: BucketMotionParameters { BucketMotionParameters(id: bucket.id, count: itemCount) }
    private var drive: Double { driveAngle * (vertical ? motion.direction : 1) * (swingStyle == "Still" ? 0 : swingStyle == "Subtle" ? 0.55 : swingStyle == "Loose" ? 1.4 : 1) }
    var body: some View {
        PailView(color: palette.bucketColor(bucket), ink: palette.ink, name: labelPlacement == "On bucket" ? bucket.name : "", retro: true, pattern: bucket.style ?? "Plain", lidded: bucket.archived == true)
            .frame(width: min(160, pailWidth), height: min(160, pailWidth) * 157 / 128)
            .rotationEffect(.degrees(reduceMotion ? 0 : pendulum.angle), anchor: UnitPoint(x: 0.5, y: 0.07))
            .onChange(of: drive) { old, new in
                guard !reduceMotion else { return }
                scrollForce = new
                if abs(new) > 0.01 { if !running { pendulum.jostle(new, motion: motion) }; running = true }
            }
            .onAppear { scrollForce = drive; if abs(drive) > 0.01 && !reduceMotion { running = true } }
            .task(id: running) {
                guard running, !reduceMotion else { return }
                var last = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 16_666_667) } catch { return }
                    guard !reduceMotion else { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    var next = pendulum
                    next.advance(seconds: now - last, drive: scrollForce, motion: motion)
                    last = now
                    // No implicit animation: each frame is the actual pendulum position.
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) { pendulum = next }
                    if abs(scrollForce) < 0.01 && next.resting { running = false; return }
                }
            }
            .onChange(of: reduceMotion) { _, reduced in if reduced { running = false; pendulum = BucketPendulum() } }
            .onDisappear { running = false; pendulum = BucketPendulum() }
    }
}
struct UtilityPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
struct RaisedSaveStyle: ButtonStyle {
    var p: Palette
    var color: Color
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .background(color, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(p.edge, lineWidth: 1.5))
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.35), lineWidth: 1).padding(3)
            }
            .offset(y: down ? 3 : -2)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(p.shadow).offset(y: 3)
            }
            .animation(.easeOut(duration: 0.08), value: down)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { MechanicalClick.play(); UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            }
    }
}
struct CassetteTabStyle: ButtonStyle {
    var p: Palette
    var color: Color
    var selected: Bool
    var greenKey = false
    func makeBody(configuration: Configuration) -> some View {
        let down = selected || configuration.isPressed
        configuration.label.foregroundStyle(greenKey ? Color(red: 0.10, green: 0.14, blue: 0.10) : p.ink)
            .scaleEffect(configuration.isPressed ? 0.94 : selected ? 0.97 : 1)
            .background {
                Rectangle().fill(color
                    .shadow(.inner(color: .black.opacity(down ? 0.32 : 0.15), radius: 0, x: 0, y: down ? 3 : -3))
                    .shadow(.inner(color: p.keyHighlight, radius: 0, x: 0, y: down ? -2 : 2)))
            }
            .offset(y: down ? 2 : -3)
            .background { Rectangle().fill(p.shadow).padding(.vertical, -3) }
            .animation(.easeOut(duration: 0.08), value: down)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { MechanicalClick.play(); UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            }
    }
}
struct WindowStyle: ViewModifier {
    var p: Palette
    var color: Color
    func body(content: Content) -> some View { content.background(color).clipShape(RoundedRectangle(cornerRadius: p.radius)).overlay(RoundedRectangle(cornerRadius: p.radius).stroke(p.border, lineWidth: p.look == .retro ? 1.5 : 1)).shadow(color: p.look == .retro ? p.shadow : .clear, radius: 0, x: 3, y: 3) }
}
@MainActor enum ThemeTransition {
    private static weak var currentCover: UIView?
    static func change(_ apply: () -> Void) {
        currentCover?.removeFromSuperview()
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow), let cover = window.snapshotView(afterScreenUpdates: false) else { apply(); return }
        cover.frame = window.bounds
        cover.isUserInteractionEnabled = false
        cover.accessibilityElementsHidden = true
        window.addSubview(cover)
        currentCover = cover
        apply()
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.2 : 1.1, delay: 0.05, options: [.curveEaseInOut, .beginFromCurrentState]) { cover.alpha = 0 } completion: { _ in cover.removeFromSuperview() }
    }
}
@main struct BucketsApp: App {
    @State private var library = Library()
    var body: some Scene { WindowGroup { LibraryView(library: library) } }
}
struct LibraryView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Bindable var library: Library
    @AppStorage("colorMode") private var colorMode = "System"
    @AppStorage("accent") private var accent = 0
    @AppStorage("automaticPreviews") private var automaticPreviews = true
    @AppStorage("hasSavedFirstItem") private var hasSavedFirstItem = false
    @State private var showExport = false
    @State private var showImport = false
    @State private var exportDocument = LibraryBackupDocument()
    @State private var pendingImport: LibraryData?
    @State private var backupNotice: String?
    @State private var filter = "Home"
    @State private var activeTab = "Library"
    @State private var selectedBucket: UUID?
    @State private var search = ""
    @FocusState private var searchFocused: Bool
    @State private var showAdd = false
    @State private var showCreate = false
    @State private var draggedBucketID: UUID?
    @State private var draggedLinkID: UUID?
    @State private var editingBucket: Bucket?
    @State private var deletingBucket: Bucket?
    @State private var deletingLink: SavedLink?
    @State private var showThemes = false
    @State private var showPrivacy = false
    @State private var showBucketGame = false
    @State private var showTrash = false
    @State private var showBucket = false
    @State private var isSelecting = false
    @State private var selectedLinks: Set<UUID> = []
    @State private var showBulkMove = false
    @State private var bulkDestination: UUID?
    @State private var confirmBulkDelete = false
    @State private var editing: SavedLink?
    @State private var watching: SavedLink?
    @State private var sortAZ = false
    @State private var showArchived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swingAngle = 0.0
    @State private var swingGeneration = 0
    var p: Palette { Palette(look: .retro) }
    var accentColor: Color { accent == 0 ? (p.look == .modern ? Color(white: 0.78) : p.bucketColor(0)) : accent == 1 ? Color(red: 0.56, green: 0.62, blue: 0.39) : Palette.colors[3] }
    private var isHome: Bool { activeTab == "Library" && selectedBucket == nil && filter == "Home" && !showArchived }
    var links: [SavedLink] {
        let result = library.data.links.filter { link in
            (selectedBucket == nil || link.bucketID == selectedBucket) && (showArchived ? library.data.isArchived(link.bucketID) : !library.data.isArchived(link.bucketID)) && (filter != "The Spill" || link.bucketID == nil) && (filter != "Favorites" || link.favorite) && (search.isEmpty || [link.title, link.url, link.note, link.tags, library.bucket(link.bucketID)?.name ?? ""].joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
        if isHome { return Array(result.sorted { $0.createdAt > $1.createdAt }.prefix(5)) }
        return sortAZ ? result.sorted { $0.title.localizedCompare($1.title) == .orderedAscending } : result
    }
    private func moveLinkAccessibly(_ link: SavedLink, offset: Int) {
        if isHome { filter = "All links" }
        sortAZ = false
        let visible = links
        guard let index = visible.firstIndex(where: { $0.id == link.id }), visible.indices.contains(index + offset) else { return }
        library.beginMove(); library.data.moveLink(link.id, to: visible[index + offset].id); library.finishMove()
    }
    private func selectTab(_ tab: String) {
        searchFocused = false
        isSelecting = false; selectedLinks = []
        showArchived = false
        activeTab = tab
        selectedBucket = nil
        search = ""
        filter = tab == "The Spill" ? "The Spill" : tab == "Library" ? "Home" : "All links"
        if tab == "Search" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if activeTab == "Search" { searchFocused = true } } }
    }
    private var selectionBar: some View {
        VStack(spacing: 8) {
            HStack { Text("\(selectedLinks.count) selected"); Spacer(); Button(selectedLinks.count == links.count ? "Clear" : "Select all") { selectedLinks = selectedLinks.count == links.count ? [] : Set(links.map(\.id)) } }
            HStack {
                Button { bulkDestination = selectedBucket; showBulkMove = true } label: { Label("Move", systemImage: "folder") }
                Spacer()
                Menu {
                    Button("Favorite") { library.data.favoriteLinks(selectedLinks, value: true); isSelecting = false; selectedLinks = [] }
                    Button("Remove favorites") { library.data.favoriteLinks(selectedLinks, value: false); isSelecting = false; selectedLinks = [] }
                } label: { Label("Favorite", systemImage: "star") }
                Spacer()
                Button(role: .destructive) { confirmBulkDelete = true } label: { Label("Delete", systemImage: "trash") }
            }.disabled(selectedLinks.isEmpty)
        }.font(.system(.caption, design: .monospaced, weight: .bold)).padding(14).background(p.paper).overlay(RoundedRectangle(cornerRadius: 6).stroke(p.edge)).padding(.horizontal, 14)
    }
    private var quickDropTray: some View {
        let ids = library.recentBuckets + library.data.buckets.map(\.id)
        let targets = ids.reduce(into: [Bucket]()) { result, id in
            if result.count < 6, !result.contains(where: { $0.id == id }), let bucket = library.bucket(id), !library.data.isArchived(id), draggedBucketID.map({ !library.data.descendants(of: $0).contains(id) }) ?? true { result.append(bucket) }
        }
        return HStack(spacing: 8) {
            Image(systemName: draggedBucketID == nil ? "tray.and.arrow.down" : "folder.badge.plus").font(.system(size: 20)).frame(width: 30)
                .accessibilityLabel(draggedBucketID == nil ? "Move link into a bucket" : "Nest bucket inside a bucket")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(targets) { bucket in
                        VStack(spacing: 3) {
                            PailView(color: p.bucketColor(bucket), ink: p.ink).frame(width: 16, height: 20)
                            Text(bucket.name).lineLimit(1)
                        }.font(.system(.caption2, design: .monospaced)).frame(width: 90, height: 48).background(p.paper, in: RoundedRectangle(cornerRadius: 5))
                            .modifier(BucketDropTarget(bucket: bucket, library: library, draggedBucket: $draggedBucketID, draggedLink: $draggedLinkID, alwaysInside: true))
                    }
                }
            }
        }.padding(.horizontal, 10).frame(height: 61).background(p.background, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(p.edge, lineWidth: 1.5)).padding(.horizontal, 14).padding(.bottom, 2)
            .accessibilityElement(children: .contain).accessibilityIdentifier("quickDropTray")
    }

    private var bottomBar: some View {
        HStack(alignment: .center, spacing: 0) {
            tabButton("Library", symbol: "square.stack")
            tabButton("Search", symbol: "magnifyingglass")
            Button { searchFocused = false; showCreate = true } label: {
                Image(systemName: "plus").font(.system(size: 25, weight: .bold)).frame(maxWidth: .infinity).frame(height: 52)
            }.buttonStyle(CassetteTabStyle(p: p, color: accentColor, selected: false, greenKey: true))
                .overlay(alignment: .trailing) { Rectangle().fill(p.ink.opacity(0.3)).frame(width: 1) }.accessibilityLabel("Add link or bucket")
            tabButton("The Spill", symbol: "tray")
            tabButton("Settings", symbol: "slider.horizontal.3")
        }.foregroundStyle(p.ink).padding(.top, 3).padding(.bottom, 6).clipShape(RoundedRectangle(cornerRadius: 6))
            .modifier(FloatingBarSurface(p: p))
            .padding(.horizontal, 14).padding(.bottom, 2)
    }
    private func tabButton(_ title: String, symbol: String) -> some View {
        Button { selectTab(title) } label: {
            VStack(spacing: 3) {
                Group {
                    if title == "The Spill" {
                        PailView(color: p.keyFace, ink: p.ink, monochrome: true).frame(width: 19, height: 23).rotationEffect(.degrees(90))
                    } else if title == "Library" {
                        PailView(color: p.keyFace, ink: p.ink, monochrome: true).frame(width: 19, height: 23)
                    } else { Image(systemName: symbol).font(.system(size: 19, weight: activeTab == title ? .semibold : .regular)) }
                }
                    .frame(width: 42, height: 30)
                Text(title).font(.system(size: 10, weight: activeTab == title ? .bold : .medium))
            }.frame(maxWidth: .infinity).frame(height: 52).contentShape(Rectangle())
        }.buttonStyle(CassetteTabStyle(p: p, color: p.keyFace, selected: activeTab == title)).overlay(alignment: .trailing) { if title != "Settings" { Rectangle().fill(p.ink.opacity(0.3)).frame(width: 1) } }
            .accessibilityAddTraits(activeTab == title ? .isSelected : [])
    }
    private var bucketRail: some View {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(library.data.buckets.filter { $0.parentID == nil && !library.data.isArchived($0.id) }) { bucket in
                                Button { selectedBucket = selectedBucket == bucket.id ? nil : bucket.id; filter = "All links" } label: {
                                    VStack(alignment: .center, spacing: 8) {
                                        SwingingPail(bucket: bucket, palette: p, driveAngle: swingAngle, itemCount: library.data.totalLinks(in: bucket.id))
                                        BucketCaption(bucket: bucket, count: library.data.totalLinks(in: bucket.id), p: p)
                                    }.frame(maxWidth: .infinity).padding(.top, 24).padding(.bottom, 16)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(selectedBucket == bucket.id ? p.paper.opacity(0.7) : .clear))
                                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selectedBucket == bucket.id ? p.border : .clear, lineWidth: 1))
                                }.buttonStyle(UtilityPressStyle()).containerRelativeFrame(.horizontal, count: dynamicTypeSize.isAccessibilitySize ? 1 : 2, spacing: 12)
                                    .overlay(NativeDragSource(begin: { bucketDrag(bucket) }, end: endDragging, tap: { selectedBucket = bucket.id; filter = "All links" }))
                                    .modifier(BucketDropTarget(bucket: bucket, library: library, draggedBucket: $draggedBucketID, draggedLink: $draggedLinkID))
                                    .accessibilityAction(named: "Move earlier") { moveBucketAccessibly(bucket, offset: -1) }
                                    .accessibilityAction(named: "Move later") { moveBucketAccessibly(bucket, offset: 1) }
                                    .accessibilityLabel(bucket.name).accessibilityValue("\(library.data.totalLinks(in: bucket.id)) links")
                                    .overlay(alignment: .topTrailing) { bucketOptions(bucket) }
                            }

                        }.scrollTargetLayout().padding(.vertical, 12)
                    }
                    .scrollClipDisabled()
                    .scrollTargetBehavior(.viewAligned)
                    .modifier(BucketScrollObserver { delta in
                        guard abs(delta) > 0.1, !reduceMotion else { return }
                        let input = max(-18, min(18, Double(delta) * 2.2))
                        swingAngle = swingAngle * 0.55 + input * 0.45
                        settleSwing()
                    })
    }
    private var bucketGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 240 : 140), spacing: 16)], spacing: 24) {
            ForEach(library.data.buckets.filter { (showArchived && selectedBucket == nil ? (library.data.isArchived($0.id) && !library.data.isArchived($0.parentID)) : $0.parentID == selectedBucket) && (showArchived ? library.data.isArchived($0.id) : !library.data.isArchived($0.id)) }) { bucket in
                Button { selectedBucket = bucket.id; filter = "All links" } label: {
                    VStack(spacing: 8) {
                        SwingingPail(bucket: bucket, palette: p, driveAngle: swingAngle, itemCount: library.data.totalLinks(in: bucket.id), vertical: true)
                        BucketCaption(bucket: bucket, count: library.data.totalLinks(in: bucket.id), p: p)
                    }.frame(maxWidth: .infinity).padding(.vertical, 12).contentShape(Rectangle())
                }.buttonStyle(UtilityPressStyle()).accessibilityLabel("Open \(bucket.name)")
                    .overlay(NativeDragSource(begin: { bucketDrag(bucket) }, end: endDragging, tap: { selectedBucket = bucket.id; filter = "All links" }))
                    .modifier(BucketDropTarget(bucket: bucket, library: library, draggedBucket: $draggedBucketID, draggedLink: $draggedLinkID))
                    .overlay(alignment: .topTrailing) { bucketOptions(bucket) }
                    .accessibilityAction(named: "Move earlier") { moveBucketAccessibly(bucket, offset: -1) }
                    .accessibilityAction(named: "Move later") { moveBucketAccessibly(bucket, offset: 1) }
            }

        }
    }
    private func endDragging() { draggedBucketID = nil; draggedLinkID = nil }
    private func bucketDrag(_ bucket: Bucket) -> NSItemProvider {
        searchFocused = false
        library.beginMove(); draggedLinkID = nil; draggedBucketID = bucket.id
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return NSItemProvider(object: "bucket:\(bucket.id.uuidString)" as NSString)
    }
    private func linkDrag(_ link: SavedLink) -> NSItemProvider {
        searchFocused = false
        sortAZ = false; library.beginMove(); draggedBucketID = nil; draggedLinkID = link.id
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        return NSItemProvider(object: "link:\(link.id.uuidString)" as NSString)
    }
    private func moveBucketAccessibly(_ bucket: Bucket, offset: Int) {
        let siblings = library.data.buckets.filter { $0.parentID == bucket.parentID }
        guard let index = siblings.firstIndex(where: { $0.id == bucket.id }), siblings.indices.contains(index + offset) else { return }
        library.beginMove(); library.data.moveBucket(bucket.id, to: siblings[index + offset].id); library.finishMove()
    }
    private func bucketOptions(_ bucket: Bucket) -> some View {
        Menu { bucketActions(bucket) } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).background(p.paper, in: RoundedRectangle(cornerRadius: 5)) }.accessibilityLabel("Options for \(bucket.name)")
    }
    @ViewBuilder private func bucketActions(_ bucket: Bucket) -> some View {
        Button(bucket.archived == true ? "Open lid — restore" : "Put a lid on — archive", systemImage: bucket.archived == true ? "archivebox.fill" : "archivebox") {
            if let index = library.data.buckets.firstIndex(where: { $0.id == bucket.id }) { library.data.buckets[index].archived = bucket.archived != true }
        }
        Button("Edit bucket", systemImage: "pencil") { editingBucket = bucket }
        Button("Delete bucket", systemImage: "trash", role: .destructive) { deletingBucket = bucket }
    }
    private var matchingBuckets: [Bucket] {
        guard !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return library.data.buckets.filter { $0.name.localizedCaseInsensitiveContains(search) && (showArchived || !library.data.isArchived($0.id)) }
    }
    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Settings").font(.system(.title2, design: .monospaced, weight: .bold)).accessibilityAddTraits(.isHeader)
            Button { showThemes = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "paintpalette").font(.title3)
                    VStack(alignment: .leading, spacing: 5) { Text("Appearance").font(.headline); Text("Icon color · Light & dark").font(.caption).foregroundStyle(.secondary) }
                    Spacer(); Image(systemName: "chevron.right").font(.caption)
                }.padding(18).modifier(WindowStyle(p: p, color: p.paper))
            }.buttonStyle(UtilityPressStyle())
            VStack(alignment: .leading, spacing: 14) {
                Text("Your library").font(.headline)
                HStack { Text("Saved links"); Spacer(); Text("\(library.data.links.count)") }
                HStack { Text("Buckets"); Spacer(); Text("\(library.data.buckets.count)") }
                Divider()
                Label("Saved on this iPhone", systemImage: "iphone").font(.subheadline.weight(.medium))
                Text("Your library works offline. New previews, websites, and video playback need an internet connection. Cloud sync is not included.").font(.caption).foregroundStyle(.secondary)
            }.font(.subheadline).padding(18).modifier(WindowStyle(p: p, color: p.paper))
            RetroSheetPanel(title: "Previews") {
                Toggle("Automatic link previews", isOn: $automaticPreviews).tint(p.bucketColor(0))
                Text("Turn this off to avoid new website requests for previews. Saved previews stay available.").font(.caption).foregroundStyle(.secondary)
            }
            RetroSheetPanel(title: "Backup") {
                Button("Export library") { exportDocument = LibraryBackupDocument(library: library.data); showExport = true }
                Button("Import backup") { showImport = true }
                Text("Backups include links, buckets, and cached previews. Import adds missing items and keeps your current edits.").font(.caption).foregroundStyle(.secondary)
            }
            Button { showTrash = true } label: {
                HStack { Image(systemName: "trash"); Text("Trash"); Spacer(); Text("\(library.trashEntries.count)"); Image(systemName: "chevron.right") }.font(.system(.subheadline, design: .monospaced, weight: .semibold)).padding(18).modifier(WindowStyle(p: p, color: p.paper))
            }.buttonStyle(UtilityPressStyle()).accessibilityIdentifier("openTrash")
            RetroSheetPanel(title: "Support & privacy") {
                Link("Email support", destination: URL(string: "mailto:info@nathanbupte.com")!)
                Button("Privacy information") { showPrivacy = true }
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")").font(.caption).foregroundStyle(.secondary)
            }
            Button { showBucketGame = true } label: {
                HStack { Image(systemName: "gamecontroller"); Text("Bucket Toss"); Spacer(); Image(systemName: "chevron.right") }
                    .font(.system(.caption, design: .monospaced, weight: .bold)).padding(.vertical, 12)
            }.buttonStyle(UtilityPressStyle()).accessibilityHint("Play a short offline bucket-tossing game")
        }
    }
    private func openLink(_ link: SavedLink) {
        if isSelecting { if selectedLinks.contains(link.id) { selectedLinks.remove(link.id) } else { selectedLinks.insert(link.id) }; return }
        guard URL(string: link.url) != nil else { return }
        watching = link
    }
    private var contentHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            if activeTab == "Library", let id = selectedBucket {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        Button { selectedBucket = nil; filter = "All buckets" } label: { Label("Buckets", systemImage: "arrow.left") }
                        ForEach(Array(library.data.path(to: id).dropLast())) { bucket in
                            Image(systemName: "chevron.right").font(.caption2)
                            Button(bucket.name) { selectedBucket = bucket.id; filter = "All links" }
                        }
                    }.font(.system(.caption, design: .monospaced, weight: .semibold)).padding(.vertical, 4)
                }
            }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(selectedBucket.flatMap { library.bucket($0)?.name } ?? (showArchived ? "Lidded buckets" : filter == "All buckets" ? "All buckets" : filter == "The Spill" ? "The Spill" : filter == "Favorites" ? "Favorites" : activeTab == "Search" ? "Search" : "Library"))
                        .font(.system(.title2, design: .monospaced, weight: .bold)).accessibilityAddTraits(.isHeader)
                    if filter != "All buckets" && !isHome {
                        let count = selectedBucket.map { library.data.totalLinks(in: $0) } ?? links.count
                        Text("\(count) \(count == 1 ? "link" : "links")").font(.system(.caption, design: .monospaced)).foregroundStyle(p.ink.opacity(0.6))
                    }
                }
                Spacer()
                if isSelecting { Button("Done") { isSelecting = false; selectedLinks = [] }.font(.system(.caption, design: .monospaced, weight: .bold)) }
                Menu {
                    if !links.isEmpty && filter != "All buckets" && !isHome { Button("Select links", systemImage: "checkmark.circle") { isSelecting = true; selectedLinks = [] } }
                    if let bucket = library.bucket(selectedBucket) { bucketActions(bucket) }
                    if activeTab != "The Spill" {
                        if selectedBucket == nil {
                            if activeTab == "Library" { Button("Home", systemImage: "house") { filter = "Home" }; Button("All buckets", systemImage: "square.stack") { filter = "All buckets" } }
                            Button("All links", systemImage: "link") { filter = "All links" }
                        }
                        Button(filter == "Favorites" ? "Show all links" : "Favorites only", systemImage: "star") { filter = filter == "Favorites" ? "All links" : "Favorites" }
                        Button(sortAZ ? "Use saved order" : "Sort by title", systemImage: "arrow.up.arrow.down") { sortAZ.toggle() }
                    }
                    if activeTab == "Library" {
                        Button(showArchived ? "Open buckets" : "Lidded buckets", systemImage: "archivebox") { showArchived.toggle(); selectedBucket = nil; filter = "All buckets" }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).frame(width: 44, height: 44)
                        .background(p.paper, in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(p.edge.opacity(0.5)))
                }.accessibilityLabel("View and bucket options")
            }
        }
    }
    private func deleteChosenBucket() {
        guard let bucket = deletingBucket else { return }
        library.deleteBucket(bucket.id)
        if selectedBucket == bucket.id { selectedBucket = bucket.parentID; filter = "All buckets" }
        deletingBucket = nil
    }
    private func deleteChosenLink() {
        if let link = deletingLink { library.deleteLinks([link.id]) }
        deletingLink = nil
    }
    private func settleSwing() {
        swingGeneration += 1
        let generation = swingGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            if swingGeneration == generation { swingAngle = 0 }
        }
    }
    private var libraryScrollContent: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !hasSavedFirstItem && library.data.buckets.isEmpty && library.data.links.isEmpty && activeTab == "Library" {
                        Text("Tap + to save a link or create a bucket.").font(.system(.subheadline, design: .monospaced)).foregroundStyle(p.ink.opacity(0.7))
                    }
                    if let notice = library.moveNotice {
                        HStack { Text(notice); Spacer(); Button("Undo") { library.undoMove() }.fontWeight(.bold) }.font(.system(.subheadline, design: .monospaced)).padding(12).modifier(WindowStyle(p: p, color: p.paper))
                    }
                    if activeTab == "Settings" {
                        settingsContent
                    } else {
                    if !isHome { contentHeader }
                    if isHome {
                        HStack {
                            Text("Buckets").font(.system(.headline, design: .monospaced))
                            Spacer()
                            Button("View all") { filter = "All buckets" }.font(.system(.caption, design: .monospaced, weight: .bold)).frame(minHeight: 44)
                        }
                        bucketRail
                        if !links.isEmpty {
                            HStack {
                                Text("Recent links").font(.system(.headline, design: .monospaced))
                                Spacer()
                                Button("All links") { filter = "All links" }.font(.system(.caption, design: .monospaced, weight: .bold)).frame(minHeight: 44)
                            }
                        }
                    }
                    if activeTab == "Search" {
                    HStack { Image(systemName: "magnifyingglass"); TextField("Search links, notes, tags…", text: $search).focused($searchFocused).submitLabel(.search).onSubmit { searchFocused = false }.font(.subheadline).autocorrectionDisabled(); if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear search") } }.padding(13).background(p.paper).clipShape(RoundedRectangle(cornerRadius: p.radius)).overlay(RoundedRectangle(cornerRadius: p.radius).stroke(searchFocused ? p.ink : p.border.opacity(0.4), lineWidth: searchFocused ? 1.5 : 1))
                    }
                    if let bucket = library.bucket(selectedBucket), filter != "All buckets", library.data.buckets.contains(where: { $0.parentID == bucket.id && !library.data.isArchived($0.id) }) { bucketGrid }
                    if activeTab == "Search" && !matchingBuckets.isEmpty {
                        Text("BUCKETS").font(.system(.caption, design: .monospaced, weight: .bold))
                        ForEach(matchingBuckets) { bucket in
                            Button { searchFocused = false; activeTab = "Library"; search = ""; selectedBucket = bucket.id; filter = "All links" } label: {
                                HStack { PailView(color: p.bucketColor(bucket), ink: p.ink).frame(width: 30, height: 38); Text(bucket.name).font(.system(.subheadline, design: .monospaced, weight: .bold)); Spacer(); Image(systemName: "chevron.right") }.padding(12).modifier(WindowStyle(p: p, color: p.paper))
                            }.buttonStyle(UtilityPressStyle()).contextMenu { bucketActions(bucket) }
                        }
                    }
                    if activeTab == "Library" && filter == "All buckets" {
                        bucketGrid
                    } else {
                    LazyVStack(spacing: 12) {
                        ForEach(links) { link in
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(alignment: .top, spacing: 6) {
                                    if isSelecting {
                                        Button { openLink(link) } label: { Image(systemName: selectedLinks.contains(link.id) ? "checkmark.circle.fill" : "circle").font(.system(size: 22, weight: .semibold)).frame(width: 44, height: 44) }
                                            .accessibilityLabel("\(selectedLinks.contains(link.id) ? "Deselect" : "Select") \(link.title)")
                                    }
                                    Button { openLink(link) } label: {
                                        HStack(alignment: .top, spacing: 10) {
                                            LinkThumbnail(link: link, color: p.bucketColor(library.bucket(link.bucketID)))
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(URL(string: link.url)?.host()?.replacingOccurrences(of: "www.", with: "") ?? "Link").font(.caption2).opacity(0.6)
                                                Text(link.title).font(.system(.headline, design: .monospaced, weight: .semibold)).multilineTextAlignment(.leading)
                                                if !link.note.isEmpty { Text(link.note).font(.caption).foregroundStyle(p.ink.opacity(0.65)).lineLimit(2).multilineTextAlignment(.leading) }
                                                else if let summary = link.previewDescription { Text(summary).font(.caption).foregroundStyle(p.ink.opacity(0.65)).lineLimit(2).multilineTextAlignment(.leading) }
                                            }.frame(maxWidth: .infinity, alignment: .leading)
                                        }.padding(.vertical, 12).padding(.leading, 12).contentShape(Rectangle())
                                    }.buttonStyle(UtilityPressStyle()).accessibilityLabel("\(isSelecting ? "Select" : "Open") \(link.title)").accessibilityHint(link.note.isEmpty ? (link.previewDescription ?? "") : link.note)
                                    .overlay { if !isSelecting { NativeDragSource(begin: { linkDrag(link) }, end: endDragging, tap: { openLink(link) }) } }
                                    if !isSelecting {
                                    Button {
                                        if let idx = library.data.links.firstIndex(where: { $0.id == link.id }) { library.data.links[idx].favorite.toggle() }
                                    } label: {
                                        Image(systemName: link.favorite ? "star.fill" : "star").font(.system(size: 20)).foregroundStyle(link.favorite ? Color.orange : p.ink.opacity(0.6)).frame(width: 44, height: 44)
                                    }.padding(.top, 5).padding(.trailing, 4).accessibilityLabel(link.favorite ? "Remove favorite" : "Favorite")
                                    }
                                }
                                if !isSelecting { HStack {
                                    if selectedBucket == nil { Text(library.bucket(link.bucketID)?.name ?? "The Spill").font(.caption2).padding(.horizontal, 8).padding(.vertical, 5).background(p.bucketColor(library.bucket(link.bucketID)).opacity(0.20)).clipShape(RoundedRectangle(cornerRadius: 4)) }
                                    Spacer()
                                    if let url = URL(string: link.url) {
                                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up").font(.system(size: 20)).frame(width: 44, height: 44) }.accessibilityLabel("Share \(link.title)")
                                    }
                                    Button { editing = link } label: {
                                        Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).frame(width: 44, height: 44)
                                    }.buttonStyle(UtilityPressStyle()).accessibilityLabel("Edit details for \(link.title)")
                                }.padding(.horizontal, 12).padding(.bottom, 4) }
                            }.modifier(WindowStyle(p: p, color: p.paper))
                            .overlay(RoundedRectangle(cornerRadius: p.radius).stroke(isSelecting && selectedLinks.contains(link.id) ? p.bucketColor(0) : .clear, lineWidth: 3))
                            .task(id: link.url) { await library.refreshPreview(link.id) }
                            .onDrop(of: [UTType.text.identifier], delegate: LinkReorderDrop(link: link, library: library, draggedID: $draggedLinkID, allowsReorder: !isHome))
                            .accessibilityAction(named: "Move earlier") { moveLinkAccessibly(link, offset: -1) }
                            .accessibilityAction(named: "Move later") { moveLinkAccessibly(link, offset: 1) }
                        }
                    }.padding(.trailing, 4)
                    }
                    }
                }.padding(.horizontal, 12).padding(.vertical, 10)
            }.modifier(BucketScrollObserver(vertical: true) { delta in
                guard activeTab == "Library", filter == "All buckets" || selectedBucket != nil, !reduceMotion else { return }
                swingAngle = max(-28, min(28, Double(delta) * 2.5)); settleSwing()
            }).scrollDismissesKeyboard(.interactively).background(p.background).foregroundStyle(p.ink)
    }
    var body: some View {
        NavigationStack {
            AnyView(libraryScrollContent
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 12) {
                    PailView(color: Palette.colors[0], ink: p.ink, retro: true).frame(width: 27, height: 30)
                    Text("BUCKETS").font(.system(size: 23, weight: .black, design: .monospaced)).tracking(-1)
                    Spacer()
                }.foregroundStyle(p.ink).padding(.horizontal, 14).padding(.vertical, 8).background(p.background).overlay(alignment: .bottom) { Rectangle().fill(p.edge).frame(height: 1) }
            }
            .safeAreaInset(edge: .bottom, spacing: 8) {
                VStack(spacing: 10) {
                    if isSelecting { selectionBar }
                    if draggedBucketID != nil || draggedLinkID != nil { quickDropTray } else { bottomBar }
                }
            }
            .task { library.importSharedLinks(); if !library.data.buckets.isEmpty || !library.data.links.isEmpty { hasSavedFirstItem = true } }
            .onChange(of: library.data.links.count) { _, count in if count > 0 { hasSavedFirstItem = true } }
            .onChange(of: library.data.buckets.count) { _, count in if count > 0 { hasSavedFirstItem = true } }
            .modifier(BackupControls(library: library, showExport: $showExport, showImport: $showImport, exportDocument: $exportDocument, pendingImport: $pendingImport, backupNotice: $backupNotice))
            .onChange(of: scenePhase) { _, phase in if phase == .active { library.importSharedLinks() } else { endDragging() } }
            .onChange(of: library.data.buckets) { _, buckets in
                if let id = selectedBucket, !buckets.contains(where: { $0.id == id }) { selectedBucket = nil; filter = "All buckets" }
            }
            .onOpenURL { url in
                guard url.scheme == "buckets" else { return }
                if url.host == "save" { showAdd = true }
                else if url.host == "spill" { selectTab("The Spill") }
                else if url.host == "bucket", let id = UUID(uuidString: url.lastPathComponent) { selectTab("Library"); showArchived = library.data.isArchived(id); selectedBucket = id }
                else { selectTab("Library") }
            }
            .onChange(of: selectedBucket) { _, _ in isSelecting = false; selectedLinks = [] }
            .onChange(of: filter) { _, _ in isSelecting = false; selectedLinks = [] }
            .sensoryFeedback(.selection, trigger: activeTab)
            .sensoryFeedback(.selection, trigger: selectedBucket)
            .sensoryFeedback(.selection, trigger: filter)
            .sensoryFeedback(.selection, trigger: colorMode)
            )
            .sheet(isPresented: $showBulkMove) {
                VStack(spacing: 20) {
                    RetroSheetHeader(title: "Move \(selectedLinks.count) links") { showBulkMove = false }
                    RetroSheetPanel(title: "Drop it in") { RetroBucketPicker(buckets: library.data.buckets.filter { !library.data.isArchived($0.id) }, selection: $bulkDestination) }.padding(.horizontal, 20)
                    Button("Move links") { library.beginMove(); library.data.moveLinks(selectedLinks, into: bulkDestination); library.finishMove(into: bulkDestination); selectedLinks = []; isSelecting = false; showBulkMove = false }.buttonStyle(RetroSheetSaveStyle()).padding(.horizontal, 20)
                    Spacer()
                }.background(p.background).presentationDetents([.medium, .large])
            }
            .confirmationDialog("Delete \(selectedLinks.count) links?", isPresented: $confirmBulkDelete, titleVisibility: .visible) { Button("Delete selected links", role: .destructive) { library.deleteLinks(selectedLinks); selectedLinks = []; isSelecting = false } }
            .sheet(isPresented: $showAdd) { LinkEditor(library: library, existing: nil, p: p, initialBucket: selectedBucket, useLastDestination: activeTab != "The Spill") }
            .sheet(item: $editing) { LinkEditor(library: library, existing: $0, p: p, initialBucket: nil) }
            .sheet(item: $watching) { VideoWatchView(link: $0, palette: p) }
            .sheet(isPresented: $showBucket) { BucketEditor(library: library, p: p, initialParent: selectedBucket) }
            .sheet(item: $editingBucket) { BucketEditor(library: library, p: p, existing: $0) }
            .sheet(isPresented: $showCreate) {
                AddChoiceView(onLink: { showCreate = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { showAdd = true } }, onBucket: { showCreate = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { showBucket = true } })
                    .presentationDetents([.height(280)]).presentationDragIndicator(.visible)
            }
            .confirmationDialog("Delete bucket? It goes to Trash. Links move to The Spill; nested buckets are kept.", isPresented: Binding(get: { deletingBucket != nil }, set: { if !$0 { deletingBucket = nil } }), titleVisibility: .visible) {
                Button("Delete bucket", role: .destructive, action: deleteChosenBucket)
            }
            .confirmationDialog("Delete this saved link?", isPresented: Binding(get: { deletingLink != nil }, set: { if !$0 { deletingLink = nil } }), titleVisibility: .visible) {
                Button("Delete link", role: .destructive, action: deleteChosenLink)
            }
            .preferredColorScheme(colorMode == "System" ? nil : colorMode == "Dark" ? .dark : .light)
            .sheet(isPresented: $showTrash) { LibraryTrashView(library: library, p: p) }
            .sheet(isPresented: $showBucketGame) { BucketTossView(p: p) }
            .sheet(isPresented: $showPrivacy) { PrivacyDetailsView(p: p) }
            .sheet(isPresented: $showThemes) { AppearanceView(colorMode: Binding(get: { colorMode }, set: { value in ThemeTransition.change { colorMode = value } }), p: p) }
            .alert("Storage issue", isPresented: Binding(get: { library.storageError != nil }, set: { if !$0 { library.storageError = nil } })) { Button("OK") { library.storageError = nil } } message: { Text(library.storageError ?? "") }
        }.tint(p.ink)
    }
}
struct BackupControls: ViewModifier {
    var library: Library
    @Binding var showExport: Bool
    @Binding var showImport: Bool
    @Binding var exportDocument: LibraryBackupDocument
    @Binding var pendingImport: LibraryData?
    @Binding var backupNotice: String?
    func body(content: Content) -> some View {
        content
            .fileExporter(isPresented: $showExport, document: exportDocument, contentType: .json, defaultFilename: "Buckets-backup") { result in
                if case .failure(let error) = result { backupNotice = "Could not export: \(error.localizedDescription)" }
            }
            .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let file = try FileHandle(forReadingFrom: url); defer { try? file.close() }
                    pendingImport = try BackupCodec.decode(file.read(upToCount: 50_000_001) ?? Data())
                } catch { backupNotice = "Could not import this backup: \(error.localizedDescription)" }
            }
            .confirmationDialog("Import backup?", isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }), titleVisibility: .visible) {
                Button("Add missing items") { if let imported = pendingImport { library.data = BackupCodec.merge(imported, into: library.data); backupNotice = "Backup imported. Your existing items were kept." }; pendingImport = nil }
            } message: { Text("This backup has \(pendingImport?.buckets.count ?? 0) buckets and \(pendingImport?.links.count ?? 0) links. Items already in your library keep their current edits.") }
            .alert("Backup", isPresented: Binding(get: { backupNotice != nil }, set: { if !$0 { backupNotice = nil } })) { Button("OK") { backupNotice = nil } } message: { Text(backupNotice ?? "") }
    }
}
// Own the drag lifecycle rather than modifying SwiftUI's internal interaction delegates.
struct NativeDragSource: UIViewRepresentable {
    var begin: () -> NSItemProvider
    var end: () -> Void
    var tap: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(); view.backgroundColor = .clear
        let interaction = UIDragInteraction(delegate: context.coordinator)
        interaction.isEnabled = true
        view.addInteraction(interaction)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped)))
        view.isAccessibilityElement = false
        return view
    }
    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) { coordinator.cancel() }
    func updateUIView(_ view: UIView, context: Context) { context.coordinator.source = self }
    final class Coordinator: NSObject, UIDragInteractionDelegate {
        var source: NativeDragSource
        private weak var activeSession: (any UIDragSession)?
        private weak var sourceView: UIView?
        private var edgeScroll: CADisplayLink?
        init(_ source: NativeDragSource) { self.source = source }
        @objc func tapped() { source.tap() }
        func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: UIDragSession) -> [UIDragItem] { [UIDragItem(itemProvider: source.begin())] }
        func dragInteraction(_ interaction: UIDragInteraction, sessionAllowsMoveOperation session: UIDragSession) -> Bool { true }
        func dragInteraction(_ interaction: UIDragInteraction, sessionIsRestrictedToDraggingApplication session: UIDragSession) -> Bool { true }
        func dragInteraction(_ interaction: UIDragInteraction, sessionWillBegin session: UIDragSession) {
            activeSession = session; sourceView = interaction.view
            let clock = CADisplayLink(target: self, selector: #selector(scrollAtEdge(_:)))
            clock.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            clock.add(to: .main, forMode: .common); edgeScroll = clock
        }
        @objc private func scrollAtEdge(_ clock: CADisplayLink) {
            guard let session = activeSession, let window = sourceView?.window else { stopEdgeScroll(); return }
            let point = session.location(in: window)
            var ancestor = sourceView?.superview
            while let view = ancestor {
                defer { ancestor = view.superview }
                guard let scroll = view as? UIScrollView, scroll.isScrollEnabled else { continue }
                let rect = scroll.convert(scroll.bounds, to: window).intersection(window.bounds)
                guard !rect.isNull, rect.insetBy(dx: -16, dy: -16).contains(point) else { continue }
                func velocity(_ position: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
                    let edge: CGFloat = min(48, (high - low) / 4)
                    if position < low + edge { return -min(1, max(0, (low + edge - position) / edge)) }
                    if position > high - edge { return min(1, max(0, (position - high + edge) / edge)) }
                    return 0
                }
                let inset = scroll.adjustedContentInset
                let minX = -inset.left, minY = -inset.top
                let maxX = max(minX, scroll.contentSize.width - scroll.bounds.width + inset.right)
                let maxY = max(minY, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
                let step = CGFloat(clock.targetTimestamp - clock.timestamp) * 320
                let x = scroll.contentSize.width > scroll.bounds.width ? velocity(point.x, rect.minX, rect.maxX) * step : 0
                let y = scroll.contentSize.height > scroll.bounds.height ? velocity(point.y, rect.minY, rect.maxY) * step : 0
                if x != 0 || y != 0 { scroll.setContentOffset(CGPoint(x: min(maxX, max(minX, scroll.contentOffset.x + x)), y: min(maxY, max(minY, scroll.contentOffset.y + y))), animated: false) }
            }
        }
        func cancel() { stopEdgeScroll() }
        private func stopEdgeScroll() { edgeScroll?.invalidate(); edgeScroll = nil; activeSession = nil; sourceView = nil }
        func dragInteraction(_ interaction: UIDragInteraction, session: UIDragSession, didEndWith operation: UIDropOperation) { stopEdgeScroll(); source.end() }
        func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: UIDragSession) -> UITargetedDragPreview? {
            guard let view = interaction.view, let window = view.window else { return nil }
            let rect = view.convert(view.bounds, to: window)
            let renderer = UIGraphicsImageRenderer(size: rect.size)
            let image = renderer.image { context in
                context.cgContext.translateBy(x: -rect.minX, y: -rect.minY)
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            let preview = UIImageView(image: image)
            let parameters = UIDragPreviewParameters(); parameters.backgroundColor = .clear
            return UITargetedDragPreview(view: preview, parameters: parameters, target: UIDragPreviewTarget(container: window, center: CGPoint(x: rect.midX, y: rect.midY)))
        }
    }
}
struct BucketDropTarget: ViewModifier {
    let bucket: Bucket
    let library: Library
    @Binding var draggedBucket: UUID?
    @Binding var draggedLink: UUID?
    var alwaysInside = false
    @State private var size = CGSize(width: 154, height: 180)
    @State private var droppingInside = false
    @State private var hoverToken: UUID?
    @State private var reordered = false
    func body(content: Content) -> some View {
        content.background(GeometryReader { geometry in
            Color.clear.onAppear { size = geometry.size }.onChange(of: geometry.size) { _, value in size = value }
        })
        .overlay {
            if droppingInside || reordered {
                RoundedRectangle(cornerRadius: 6).stroke(Color.green, lineWidth: 3)
                    .overlay(alignment: .bottom) { Text(droppingInside ? "DROP INSIDE" : "REORDER").font(.system(.caption2, design: .monospaced, weight: .black)).padding(5).background(RetroSheetTheme().paper).clipShape(RoundedRectangle(cornerRadius: 3)) }
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.text.identifier], delegate: BucketDestinationDrop(bucket: bucket, library: library, size: size, alwaysInside: alwaysInside, draggedBucket: $draggedBucket, draggedLink: $draggedLink, droppingInside: $droppingInside, hoverToken: $hoverToken, reordered: $reordered))
    }
}
struct BucketDestinationDrop: DropDelegate {
    let bucket: Bucket
    let library: Library
    let size: CGSize
    let alwaysInside: Bool
    @Binding var draggedBucket: UUID?
    @Binding var draggedLink: UUID?
    @Binding var droppingInside: Bool
    @Binding var hoverToken: UUID?
    @Binding var reordered: Bool
    private func isLink(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: [UTType.text.identifier]) && draggedLink != nil }
    func validateDrop(info: DropInfo) -> Bool {
        guard info.hasItemsConforming(to: [UTType.text.identifier]) else { return false }
        if isLink(info) { return library.data.links.contains { $0.id == draggedLink } }
        guard let id = draggedBucket, let source = library.data.buckets.first(where: { $0.id == id }) else { return false }
        if id == bucket.id {
            guard !alwaysInside, let previous = library.undoData, previous.buckets.map(\.id) != library.data.buckets.map(\.id) else { return false }
        }
        if alwaysInside { return !library.data.descendants(of: id).contains(bucket.id) }
        return source.parentID == bucket.parentID
    }
    private func updateTarget(_ info: DropInfo) {
        guard validateDrop(info: info) else { droppingInside = false; return }
        droppingInside = alwaysInside || isLink(info)
        if !droppingInside, !reordered, let id = draggedBucket, id != bucket.id {
            reordered = true
            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.18)) { library.data.moveBucket(id, to: bucket.id) }
            library.finishMove()
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
    func dropEntered(info: DropInfo) { reordered = false; updateTarget(info) }
    func dropExited(info: DropInfo) { hoverToken = nil; droppingInside = false; reordered = false }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard validateDrop(info: info) else { droppingInside = false; return DropProposal(operation: .forbidden) }
        updateTarget(info)
        return DropProposal(operation: .move)
    }
    func performDrop(info: DropInfo) -> Bool {
        guard validateDrop(info: info) else { droppingInside = false; return false }
        var moved = false
        withAnimation(.easeInOut(duration: 0.18)) {
            if isLink(info), let id = draggedLink { moved = library.data.dropLink(id, into: bucket.id) }
            else if let id = draggedBucket {
                if alwaysInside { moved = library.data.nestBucket(id, inside: bucket.id) }
                else if library.data.buckets.first(where: { $0.id == id })?.parentID == bucket.parentID { if !reordered { library.data.moveBucket(id, to: bucket.id) }; moved = true }
            }
        }
        draggedBucket = nil; draggedLink = nil; droppingInside = false; hoverToken = nil; reordered = false
        if moved { library.finishMove(into: bucket.id); UIImpactFeedbackGenerator(style: .medium).impactOccurred(); MechanicalClick.play() }
        return moved
    }
}
struct LinkReorderDrop: DropDelegate {
    let link: SavedLink
    let library: Library
    @Binding var draggedID: UUID?
    var allowsReorder = true
    func validateDrop(info: DropInfo) -> Bool {
        guard allowsReorder, let id = draggedID, library.data.links.contains(where: { $0.id == id }) else { return false }
        // Reordering moves the lifted item's placeholder beneath the pointer.
        // Accept that final landing only if the order actually changed.
        if id == link.id {
            guard let previous = library.undoData, previous.links.map(\.id) != library.data.links.map(\.id) else { return false }
        }
        return info.hasItemsConforming(to: [UTType.text.identifier])
    }
    func dropEntered(info: DropInfo) {
        guard validateDrop(info: info), let id = draggedID, id != link.id else { return }
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.18)) { library.data.moveLink(id, to: link.id) }
        UISelectionFeedbackGenerator().selectionChanged()
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: validateDrop(info: info) ? .move : .forbidden) }
    func performDrop(info: DropInfo) -> Bool { let valid = validateDrop(info: info); if valid { library.finishMove() }; draggedID = nil; return valid }
}
struct LinkEditor: View {
    @Environment(\.dismiss) private var dismiss
    var library: Library
    var existing: SavedLink?
    var p: Palette
    @State private var url: String
    @State private var title: String
    @State private var note: String
    @State private var tags: String
    @State private var bucketID: UUID?
    @State private var refreshing = false
    @State private var previewStatus: String?
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var duplicate: SavedLink?
    init(library: Library, existing: SavedLink?, p: Palette, initialBucket: UUID?, useLastDestination: Bool = true) {
        self.library = library; self.existing = existing; self.p = p
        _url = State(initialValue: existing?.url ?? ""); _title = State(initialValue: existing?.title ?? ""); _note = State(initialValue: existing?.note ?? ""); _tags = State(initialValue: existing?.tags ?? ""); _bucketID = State(initialValue: existing != nil ? existing?.bucketID : initialBucket ?? (useLastDestination ? UserDefaults(suiteName: SharedStore.group)?.string(forKey: "lastShareBucket").flatMap(UUID.init(uuidString:)).flatMap { id in library.data.isArchived(id) ? nil : library.bucket(id)?.id } : nil))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    RetroSheetPanel(title: "Link") {
                        TextField("https://…", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Divider()
                        TextField("Give it a name (optional)", text: $title)
                    }
                    RetroSheetPanel(title: "Drop it in") {
                        RetroBucketPicker(buckets: library.data.buckets.filter { !library.data.isArchived($0.id) }, selection: $bucketID)
                        if existing == nil && !library.recentBuckets.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(library.recentBuckets.compactMap { library.bucket($0) }.filter { !library.data.isArchived($0.id) }.prefix(4)) { bucket in
                                        Button { bucketID = bucket.id } label: { Label(bucket.name, systemImage: bucketID == bucket.id ? "checkmark" : "folder").lineLimit(1).padding(10).background(p.background, in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(p.edge, lineWidth: bucketID == bucket.id ? 2 : 1)) }.buttonStyle(.plain).accessibilityLabel("Save in \(bucket.name)")
                                    }
                                }
                            }.accessibilityLabel("Recent destinations")
                        }
                        Divider()
                        TextField("Tags, separated by commas", text: $tags)
                    }
                    RetroSheetPanel(title: "Notes") { TextField("Add a note…", text: $note, axis: .vertical).lineLimit(3...6).accessibilityIdentifier("linkNote") }
                    if let error { Text(error).font(.system(.caption, design: .monospaced)).foregroundStyle(.red) }
                    if let existing {
                        Button(refreshing ? "Refreshing…" : "Refresh preview") {
                            refreshing = true; previewStatus = nil
                            Task {
                                await library.refreshPreview(existing.id, force: true)
                                refreshing = false
                                previewStatus = library.data.links.first { $0.id == existing.id }?.previewFetchedAt == nil ? "Couldn’t load a new preview. Try again later." : "Preview refreshed."
                            }
                        }.font(.system(.caption, design: .monospaced)).padding(.vertical, 8).disabled(refreshing)
                        if let previewStatus { Text(previewStatus).font(.caption).foregroundStyle(.secondary) }
                    }
                    if existing != nil { Button("Delete link", role: .destructive) { confirmDelete = true }.font(.system(.caption, design: .monospaced)) }
                    Text("Saved on this iPhone.").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                }.padding(20).padding(.bottom, 12)
            }.scrollDismissesKeyboard(.interactively).background(p.background)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) { RetroSheetHeader(title: existing == nil ? "Save link" : "Edit link") { dismiss() } }
            .safeAreaInset(edge: .bottom, spacing: 0) { Button { saveLink() } label: { Label(existing == nil ? "Save link" : "Save changes", systemImage: "plus") }.buttonStyle(RetroSheetSaveStyle()).padding(14).background(p.background) }
            .alert("Already in Buckets", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } })) {
                Button("Keep both") { duplicate = nil; saveLink(allowDuplicate: true) }
                Button("Cancel", role: .cancel) { duplicate = nil }
            } message: { Text("\(duplicate?.title ?? "This link") is already saved in \(library.bucket(duplicate?.bucketID)?.name ?? "The Spill").") }
            .confirmationDialog("Delete this saved link?", isPresented: $confirmDelete, titleVisibility: .visible) { Button("Delete link", role: .destructive) { if let existing { library.deleteLinks([existing.id]) }; dismiss() } }
        }.tint(p.ink)
    }
    private func saveLink(allowDuplicate: Bool = false) {
        var raw = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") { raw = "https://" + raw }
        guard let parsed = URL(string: raw), ["https", "http"].contains(parsed.scheme?.lowercased() ?? ""), let host = parsed.host, host.contains(".") else { error = "Enter a valid website link, like https://example.com."; return }
        if !allowDuplicate, let found = library.data.duplicate(of: parsed.absoluteString, excluding: existing?.id) { duplicate = found; return }
        var link = existing ?? SavedLink(title: "", url: raw)
        let automaticTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (existing?.usesAutomaticTitle == true && title == existing?.title)
        link.usesAutomaticTitle = automaticTitle
        if link.url != parsed.absoluteString { link.previewFetchedAt = nil; link.previewImage = nil; link.previewDescription = nil; link.previewTitle = nil }
        link.url = parsed.absoluteString; link.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : title.trimmingCharacters(in: .whitespacesAndNewlines); link.note = note; link.tags = tags; link.bucketID = bucketID
        if let idx = library.data.links.firstIndex(where: { $0.id == link.id }) { library.data.links[idx] = link } else { library.data.links.insert(link, at: 0) }
        library.rememberDestination(bucketID)
        let id = link.id; Task { await library.refreshPreview(id) }
        dismiss()
    }
}
struct BucketEditor: View {
    @AppStorage("bucketLabelPlacement") private var labelPlacement = "Below"
    @Environment(\.dismiss) private var dismiss
    var library: Library
    var p: Palette
    var existing: Bucket?
    @State private var name: String
    @State private var stylesExpanded = false
    @State private var style: String
    @State private var colorsExpanded = false
    @State private var customColorHex: String?
    @State private var color: Int
    @State private var parentID: UUID?
    @State private var archived: Bool
    @State private var confirmDelete = false
    init(library: Library, p: Palette, existing: Bucket? = nil, initialParent: UUID? = nil) {
        self.library = library; self.p = p; self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _color = State(initialValue: existing?.color ?? 0)
        _customColorHex = State(initialValue: existing?.customColorHex)
        _style = State(initialValue: existing?.style ?? "Plain")
        _parentID = State(initialValue: existing?.parentID ?? initialParent)
        _archived = State(initialValue: existing?.archived ?? false)
    }
    private var selectedColor: Color { Palette.customColor(customColorHex) ?? p.bucketColor(color) }
    private var colorBinding: Binding<Color> { Binding(get: { selectedColor }, set: { selected in
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        if UIColor(selected).getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            customColorHex = String(format: "%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
        }
    }) }
    private var parents: [Bucket] { let excluded = existing.map { library.data.descendants(of: $0.id) } ?? []; return library.data.buckets.filter { !excluded.contains($0.id) } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    PailView(color: selectedColor, ink: p.ink, name: labelPlacement == "On bucket" ? name : "", pattern: style, lidded: archived).frame(width: 100, height: 124)
                    if labelPlacement == "Below" && !name.isEmpty { Text(name).font(.system(.subheadline, design: .monospaced, weight: .bold)) }
                    RetroSheetPanel(title: "Bucket") {
                        TextField("Bucket name", text: $name)
                    }
                    RetroSheetPanel(title: "Color") {
                        Button { withAnimation(.easeInOut(duration: 0.18)) { colorsExpanded.toggle() } } label: {
                            HStack {
                                RoundedRectangle(cornerRadius: 4).fill(selectedColor).frame(width: 26, height: 26).overlay(RoundedRectangle(cornerRadius: 4).stroke(p.edge))
                                Text(customColorHex == nil ? Palette.colorNames[max(0, min(color, Palette.colorNames.count - 1))] : "Custom").fontWeight(.bold)
                                Spacer()
                                Image(systemName: colorsExpanded ? "chevron.up" : "chevron.down")
                            }.padding(.vertical, 5).contentShape(Rectangle())
                        }.buttonStyle(UtilityPressStyle()).accessibilityLabel("Choose bucket color")
                        if colorsExpanded {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 8) {
                                ForEach(Array(Palette.colorNames.enumerated()), id: \.offset) { index, name in
                                    Button {
                                        color = index; customColorHex = nil
                                        withAnimation(.easeInOut(duration: 0.18)) { colorsExpanded = false }
                                        UISelectionFeedbackGenerator().selectionChanged()
                                    } label: {
                                        RoundedRectangle(cornerRadius: 5).fill(p.bucketColor(index)).frame(height: 44)
                                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(p.edge, lineWidth: 1))
                                            .overlay { if customColorHex == nil && color == index { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Color.black).padding(4).background(.white.opacity(0.8), in: Circle()) } }
                                    }.buttonStyle(UtilityPressStyle()).accessibilityLabel(name).accessibilityAddTraits(customColorHex == nil && color == index ? .isSelected : [])
                                }
                            }
                            ColorPicker("Custom color", selection: colorBinding, supportsOpacity: false)
                        }
                    }
                    RetroSheetPanel(title: "Style") {
                        Button { withAnimation(.easeInOut(duration: 0.18)) { stylesExpanded.toggle() } } label: {
                            HStack(spacing: 10) {
                                PailView(color: selectedColor, ink: p.ink, pattern: style).frame(width: 25, height: 31)
                                Text(style).font(.system(.subheadline, design: .monospaced, weight: .bold))
                                Spacer()
                                Image(systemName: stylesExpanded ? "chevron.up" : "chevron.down")
                            }.frame(maxWidth: .infinity).padding(.vertical, 5).contentShape(Rectangle())
                        }.buttonStyle(UtilityPressStyle()).accessibilityLabel("\(stylesExpanded ? "Collapse" : "Choose") style: \(style)")
                        if stylesExpanded {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(BucketPattern.styles, id: \.self) { pattern in
                                Button { style = pattern; withAnimation(.easeInOut(duration: 0.18)) { stylesExpanded = false }; UISelectionFeedbackGenerator().selectionChanged() } label: {
                                    VStack(spacing: 6) {
                                        PailView(color: selectedColor, ink: p.ink, pattern: pattern).frame(width: 48, height: 60)
                                        Text(pattern).font(.system(.caption2, design: .monospaced, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                                    }.frame(maxWidth: .infinity).padding(.vertical, 9)
                                        .background(style == pattern ? selectedColor.opacity(0.18) : Color.clear)
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(style == pattern ? p.ink : p.edge.opacity(0.3), lineWidth: style == pattern ? 2 : 1))
                                }.buttonStyle(UtilityPressStyle()).accessibilityLabel(pattern).accessibilityAddTraits(style == pattern ? .isSelected : [])
                            }
                        }
                    }
                    }
                    RetroSheetPanel(title: "Lid") {
                        Toggle("Lid on — archive this bucket", isOn: $archived).tint(p.bucketColor(0))
                        Text("Keeps links and nested buckets together in Lidded buckets.").font(.caption).foregroundStyle(.secondary)
                    }
                    RetroSheetPanel(title: "Location") {
                        RetroBucketPicker(buckets: parents, selection: $parentID, rootTitle: "All buckets — top level")
                    }
                    Button(existing == nil ? "Create bucket" : "Save bucket") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let existing, let index = library.data.buckets.firstIndex(where: { $0.id == existing.id }) {
                            library.data.buckets[index].name = trimmed; library.data.buckets[index].color = color; library.data.buckets[index].customColorHex = customColorHex; library.data.buckets[index].parentID = parentID; library.data.buckets[index].style = style; library.data.buckets[index].archived = archived
                        } else { library.data.buckets.append(Bucket(name: trimmed, symbol: "square.stack", color: color, customColorHex: customColorHex, parentID: parentID, style: style, archived: archived)) }
                        dismiss()
                    }.buttonStyle(RetroSheetSaveStyle()).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if existing != nil { Button("Delete bucket", role: .destructive) { confirmDelete = true }.font(.system(.caption, design: .monospaced)) }
                }.padding(20)
            }.background(p.background).toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) { RetroSheetHeader(title: existing == nil ? "New bucket" : "Edit bucket") { dismiss() } }
                .confirmationDialog("Delete bucket? It goes to Trash. Links move to The Spill; nested buckets are kept.", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete bucket", role: .destructive) { if let existing { library.deleteBucket(existing.id) }; dismiss() }
                }
        }.tint(p.ink)
    }
}
struct FloatingBarSurface: ViewModifier {
    var p: Palette
    func body(content: Content) -> some View {
        content.background {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(p.shadow).offset(x: 2, y: 3)
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(p.paper.opacity(0.98))
        }
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(p.edge, lineWidth: 1.25))
    }
}
struct BucketTossView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("bucketTossBest") private var best = 0
    @State private var game = BucketTossGame()
    @State private var aim = CGSize.zero
    let p: Palette
    private var message: String {
        switch game.phase {
        case .ready: return "Flick up. Catch the hook."
        case .flying: return "Make it hang."
        case .caught: return "HOOKED!"
        case .missed: return "Missed. Try another toss."
        case .finished: return "Round over."
        }
    }
    var body: some View {
        VStack(spacing: 14) {
            RetroSheetHeader(title: "Bucket Toss", closeTitle: "Done") { dismiss() }
            HStack {
                Text("Score \(game.score)"); Spacer(); Text("Best \(best)"); Spacer(); Text("\(game.lives) lives")
            }.font(.system(.caption, design: .monospaced, weight: .bold)).padding(.horizontal, 20)
            GeometryReader { geometry in
                let sx = geometry.size.width / 360, sy = geometry.size.height / 480
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(p.paper)
                    // Stepped hardware and a fixed ceiling keep the workshop feel.
                    Rectangle().fill(p.edge).frame(height: 8).position(x: geometry.size.width / 2, y: 18 * sy)
                    Path { path in
                        path.move(to: CGPoint(x: 180 * sx, y: 22 * sy))
                        path.addLine(to: CGPoint(x: game.hookX * sx, y: 88 * sy))
                    }.stroke(p.ink, lineWidth: 3)
                    Path { path in
                        let x = game.hookX * sx, y = game.hookY * sy
                        path.move(to: CGPoint(x: x, y: y - 12))
                        path.addLine(to: CGPoint(x: x, y: y + 6))
                        path.addLine(to: CGPoint(x: x + 9, y: y + 6))
                        path.addLine(to: CGPoint(x: x + 9, y: y - 2))
                    }.stroke(p.ink, style: StrokeStyle(lineWidth: 5, lineCap: .square, lineJoin: .miter))
                    RoundedRectangle(cornerRadius: 3).fill(p.shadow).frame(width: 110 * sx, height: 8).position(x: 180 * sx, y: 455 * sy)
                    if game.phase != .finished {
                        PailView(color: p.bucketColor(game.score % 4), ink: p.ink, pattern: "Plain")
                            .frame(width: 54 * sx, height: 68 * sy)
                            .rotationEffect(.degrees(game.phase == .caught ? sin(game.time * 3) * (reduceMotion ? 0 : 8) : game.phase == .flying ? game.vx * 0.03 : 0), anchor: UnitPoint(x: 0.5, y: 0.07))
                            .position(x: game.x * sx, y: game.y * sy)
                    }
                    if game.phase == .ready && aim != .zero {
                        Path { path in
                            let start = CGPoint(x: 180 * sx, y: 414 * sy)
                            path.move(to: start); path.addLine(to: CGPoint(x: start.x + aim.width, y: start.y + aim.height))
                        }.stroke(p.bucketColor(0), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).stroke(p.edge, lineWidth: 2))
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 8).onChanged { value in if game.phase == .ready { aim = value.translation } }.onEnded { value in
                        guard game.phase == .ready else { return }
                        let horizontal = Double(value.predictedEndTranslation.width / sx) * 1.8
                        let upward = max(0, -Double(value.predictedEndTranslation.height / sy)) * 2.6
                        aim = .zero
                        guard value.translation.height < -12 else { return }
                        game.toss(horizontal: horizontal, upward: upward)
                        MechanicalClick.play(); UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    })
                    .accessibilityElement(children: .ignore).accessibilityLabel("Bucket Toss play area")
                    .accessibilityValue("Score \(game.score), \(game.lives) lives remaining")
                    .accessibilityHint("Use the assisted toss button to play without flick gestures")
            }.frame(minHeight: 220, maxHeight: .infinity).padding(.horizontal, 20)
            VStack(spacing: 8) {
                Text(message).font(.system(.subheadline, design: .monospaced, weight: .bold)).accessibilityAddTraits(.updatesFrequently)
                Text("\(game.weight < 1.2 ? "Light" : game.weight < 1.5 ? "Medium" : "Heavy") bucket · 3 misses end the round")
                    .font(.system(.caption2, design: .monospaced)).foregroundStyle(p.ink.opacity(0.65))
                if game.phase == .finished {
                    Button("Play again") { game = BucketTossGame(); game.reducedMotion = reduceMotion }.buttonStyle(RetroSheetSaveStyle())
                } else {
                    Button("Assisted toss") { game.assistedToss(); MechanicalClick.play() }.buttonStyle(RetroSheetSaveStyle()).disabled(game.phase != .ready)
                }
            }.padding(.horizontal, 20).padding(.bottom, 20)
        }.foregroundStyle(p.ink).background(p.background)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                game.reducedMotion = reduceMotion
                var last = ProcessInfo.processInfo.systemUptime
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 16_666_667) } catch { return }
                    let now = ProcessInfo.processInfo.systemUptime
                    let old = game.phase
                    var next = game; next.advance(now - last); last = now
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) { game = next }
                    if game.score > best { best = game.score }
                    if old != game.phase && (game.phase == .caught || game.phase == .missed) {
                        MechanicalClick.play(); UIImpactFeedbackGenerator(style: game.phase == .caught ? .medium : .light).impactOccurred()
                    }
                }
            }
            .onChange(of: reduceMotion) { _, value in game.reducedMotion = value }
    }
}
struct PrivacyDetailsView: View {
    @Environment(\.dismiss) private var dismiss
    let p: Palette
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                RetroSheetPanel(title: "On your iPhone") { Text("Your links, notes, tags, favorites, buckets, settings, and cached previews are stored locally. The app, widgets, and share extension use a shared local container. Exported backups go to your chosen Files location, which may sync through its own provider.") }
                RetroSheetPanel(title: "Website connections") { Text("Previews request metadata and images from the saved website. Opening pages and videos connects to their providers, who may receive your IP address and requested URL and use cookies under their own privacy policies.") }
                RetroSheetPanel(title: "Accounts & analytics") { Text("Buckets has no account system, cloud library, advertising SDK, or analytics SDK. Your notes and bucket names are not uploaded to a Buckets server.") }
                RetroSheetPanel(title: "Deleting data") { Text("Deleted buckets and links remain in the on-device Trash so you can restore them in Settings. Deleting a bucket moves its direct links to The Spill and keeps nested buckets. Uninstalling the app removes the local library, Trash, and offline change journal. Exported backup files remain wherever you saved them.") }
                RetroSheetPanel(title: "Contact") { Text("Support emails include the information you choose to send. We use that information to respond. Email us with privacy questions or to request deletion of support correspondence, subject to legal retention requirements."); Link("info@nathanbupte.com", destination: URL(string: "mailto:info@nathanbupte.com")!) }
            }.padding(20)
        }.background(p.background).safeAreaInset(edge: .top, spacing: 0) { RetroSheetHeader(title: "Privacy", closeTitle: "Done") { dismiss() } }.tint(p.ink)
    }
}
struct AppearanceView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bucketLabelPlacement") private var labelPlacement = "Below"
    @AppStorage("bucketShowCounts") private var showCounts = true
    @AppStorage("bucketSwing") private var swingStyle = "Standard"
    @Binding var colorMode: String
    @State private var iconName = UIApplication.shared.alternateIconName ?? "Green"
    @State private var iconError: String?
    var p: Palette
    var body: some View {
        NavigationStack { Form {
            Section("Display") {
                Picker("Mode", selection: $colorMode) { ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) } }.pickerStyle(.segmented)
            }
            Section("Buckets") {
                Picker("Names", selection: $labelPlacement) { Text("Below").tag("Below"); Text("On bucket").tag("On bucket") }.pickerStyle(.segmented)
                Toggle("Show link counts", isOn: $showCounts).tint(p.bucketColor(0))
                Picker("Swing", selection: $swingStyle) { ForEach(["Still", "Subtle", "Standard", "Loose"], id: \.self) { Text($0) } }.pickerStyle(.segmented)
            }
            Section("App icon color") {
                HStack(spacing: 12) {
                    ForEach(Array(["Green", "Olive", "Steel", "Yellow"].enumerated()), id: \.offset) { index, name in
                        Button {
                            UIApplication.shared.setAlternateIconName(name == "Green" ? nil : name) { error in
                                if let error { iconError = error.localizedDescription }
                                else { iconName = name }
                            }
                        } label: {
                            VStack(spacing: 7) {
                                PailView(color: Palette.colors[index], ink: Color(red: 0.13, green: 0.14, blue: 0.13)).frame(width: 42, height: 50)
                                Text(name).font(.caption)
                                Image(systemName: iconName == name ? "checkmark.circle.fill" : "circle").font(.caption)
                            }.frame(maxWidth: .infinity).padding(.vertical, 8)
                        }.buttonStyle(UtilityPressStyle()).accessibilityLabel("\(name) app icon")
                    }
                }
                if let iconError { Text(iconError).font(.caption).foregroundStyle(.red) }
            }
            Section { Text("Buckets keeps its pixel style in every mode. Settings are saved on this iPhone.").font(.caption).foregroundStyle(.secondary) }
        }.scrollContentBackground(.hidden).background(p.background).navigationTitle("Appearance").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }.tint(p.ink)
            .preferredColorScheme(colorMode == "System" ? nil : colorMode == "Dark" ? .dark : .light)
    }
}


enum VideoSource: Equatable {
    case embed(URL)
    case file(URL)
    case website(URL)
    static func resolve(_ url: URL) -> VideoSource? {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let host = (url.host ?? "").lowercased()
        let parts = url.pathComponents.filter { $0 != "/" }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com") || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com") {
            var videoID: String?
            if host == "youtu.be" { videoID = parts.first }
            else if parts.first == "watch" { videoID = query.first { $0.name == "v" }?.value }
            else if ["shorts", "embed", "live"].contains(parts.first ?? ""), parts.count > 1 { videoID = parts[1] }
            guard let videoID, videoID.count == 11, videoID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
            var components = URLComponents(string: "https://www.youtube.com/embed/\(videoID)")!
            components.queryItems = [URLQueryItem(name: "playsinline", value: "1"), URLQueryItem(name: "rel", value: "0")]
            if let start = query.first(where: { ["t", "start"].contains($0.name) })?.value {
                let seconds = timestamp(start)
                if seconds > 0 { components.queryItems?.append(URLQueryItem(name: "start", value: String(seconds))) }
            }
            return components.url.map(VideoSource.embed)
        }
        if host == "vimeo.com" || host.hasSuffix(".vimeo.com") {
            if let id = parts.last(where: { !$0.isEmpty && $0.allSatisfy(\.isNumber) }), var components = URLComponents(string: "https://player.vimeo.com/video/\(id)") {
                if let hash = query.first(where: { $0.name == "h" })?.value ?? (parts.last?.allSatisfy(\.isNumber) == false ? parts.last : nil) { components.queryItems = [URLQueryItem(name: "h", value: hash)] }
                return components.url.map(VideoSource.embed)
            }
        }
        if host == "instagram.com" || host.hasSuffix(".instagram.com") {
            if parts.count >= 2, ["p", "reel", "reels", "tv"].contains(parts[0]), parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) {
                let kind = parts[0] == "reels" ? "reel" : parts[0]
                return URL(string: "https://www.instagram.com/\(kind)/\(parts[1])/embed/").map(VideoSource.embed)
            }
            return .website(url)
        }
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com") {
            if let index = parts.firstIndex(where: { $0 == "video" || $0 == "photo" }), parts.count > index + 1 {
                let id = parts[index + 1]
                if id.count >= 10, id.count <= 24, id.allSatisfy({ $0.isASCII && $0.isNumber }) {
                    return URL(string: "https://www.tiktok.com/player/v1/\(id)?controls=1&description=1&music_info=1&autoplay=0").map(VideoSource.embed)
                }
            }
            // Short share URLs need the original site's redirect before an ID is available.
            return .website(url)
        }
        if ["mp4", "mov", "m4v", "m3u8"].contains(url.pathExtension.lowercased()) { return .file(url) }
        if ["tiktok.com", "instagram.com", "facebook.com", "fb.watch", "x.com", "twitter.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return .website(url) }
        return nil
    }
    private static func timestamp(_ raw: String) -> Int {
        if let seconds = Int(raw) { return max(0, min(seconds, 604800)) }
        var total = 0, digits = ""
        for character in raw {
            if character.isNumber { digits.append(character) }
            else if let value = Int(digits) {
                total += min(value, 604800) * (character == "h" ? 3600 : character == "m" ? 60 : 1)
                digits = ""
            }
        }
        return min(total + (Int(digits) ?? 0), 604800)
    }
}
enum LinkArtwork {
    static func symbol(for raw: String) -> String {
        guard let url = URL(string: raw) else { return "link" }
        let host = (url.host ?? "").lowercased()
        if VideoSource.resolve(url) != nil { return host.contains("instagram") ? "camera" : "play.rectangle.fill" }
        if host.contains("github") || host.contains("gitlab") { return "chevron.left.forwardslash.chevron.right" }
        if host.contains("spotify") || host.contains("soundcloud") || host.contains("music.apple") { return "music.note" }
        if host.contains("maps") { return "map" }
        if host.contains("amazon") || host.contains("etsy") || host.contains("ebay") { return "bag" }
        if host.contains("wikipedia") || host.contains("notion") || host.contains("docs.") || url.pathExtension == "pdf" { return "doc.text" }
        if host.contains("unsplash") || host.contains("pinterest") || host.contains("flickr") { return "photo.on.rectangle" }
        if host.contains("reddit") || host.contains("discord") { return "bubble.left.and.bubble.right" }
        if host.contains("news") || host.contains("substack") || host.contains("medium") { return "newspaper" }
        return "globe"
    }
}
struct AddChoiceView: View {
    @Environment(\.dismiss) private var dismiss
    var onLink: () -> Void
    var onBucket: () -> Void
    private let theme = RetroSheetTheme()
    var body: some View {
        VStack(spacing: 20) {
            RetroSheetHeader(title: "Add to Buckets") { dismiss() }
            VStack(spacing: 16) {
                Button(action: onLink) { Label("Save a link", systemImage: "link") }.buttonStyle(RetroSheetSaveStyle())
                Button(action: onBucket) { Label("Add a bucket", systemImage: "square.stack") }.buttonStyle(RetroSheetSaveStyle())
            }.padding(.horizontal, 20)
            Spacer(minLength: 0)
        }.background(theme.background)
    }
}
@MainActor final class RetroBrowserModel: NSObject, ObservableObject, WKNavigationDelegate {
    let web: WKWebView
    @Published var loading = true
    @Published var canBack = false
    @Published var canForward = false
    @Published var error: String?
    init(url: URL) {
        let config = WKWebViewConfiguration(); config.allowsInlineMediaPlayback = true; config.allowsPictureInPictureMediaPlayback = true
        web = WKWebView(frame: .zero, configuration: config)
        super.init(); web.navigationDelegate = self; web.load(URLRequest(url: url))
    }
    private func update() { loading = web.isLoading; canBack = web.canGoBack; canForward = web.canGoForward }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { error = nil; update() }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { update() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError problem: Error) { if (problem as NSError).code != NSURLErrorCancelled { error = problem.localizedDescription; loading = false }; update() }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        guard ["https", "http", "about"].contains(scheme) else { decisionHandler(.cancel); return }
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request); decisionHandler(.cancel) } else { decisionHandler(.allow) }
    }
}
struct RetroBrowserSurface: UIViewRepresentable {
    let model: RetroBrowserModel
    func makeUIView(context: Context) -> WKWebView { model.web }
    func updateUIView(_ web: WKWebView, context: Context) {}
    static func dismantleUIView(_ web: WKWebView, coordinator: ()) { web.stopLoading(); web.loadHTMLString("", baseURL: nil) }
}
struct RetroBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var model: RetroBrowserModel
    let url: URL
    private let theme = RetroSheetTheme()
    init(url: URL) { self.url = url; _model = StateObject(wrappedValue: RetroBrowserModel(url: url)) }
    var body: some View {
        VStack(spacing: 0) {
            RetroSheetHeader(title: "Browser", closeTitle: "Done") { dismiss() }
            HStack { Image(systemName: "lock.shield"); Text(model.web.url?.host ?? url.host ?? "Website").lineLimit(1); Spacer(); if model.loading { ProgressView() } }.font(.system(.caption, design: .monospaced)).padding(12).background(theme.paper)
            if let error = model.error { Text(error).font(.caption).padding(12).foregroundStyle(.red) }
            RetroBrowserSurface(model: model)
            HStack(spacing: 24) {
                Button { model.web.goBack() } label: { Image(systemName: "arrow.left") }.disabled(!model.canBack)
                Button { model.web.goForward() } label: { Image(systemName: "arrow.right") }.disabled(!model.canForward)
                Button { model.web.reload() } label: { Image(systemName: "arrow.clockwise") }
                Spacer()
                ShareLink(item: model.web.url ?? url) { Image(systemName: "square.and.arrow.up") }
                Button { openURL(model.web.url ?? url) } label: { Image(systemName: "safari") }.accessibilityLabel("Open in Safari")
            }.font(.title3).padding(18).background(theme.paper).overlay(alignment: .top) { Rectangle().fill(theme.ink).frame(height: 1.5) }
        }.background(theme.background).foregroundStyle(theme.ink).tint(theme.ink)
    }
}
struct InAppVideoWebsite: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
struct EmbeddedVideo: UIViewRepresentable {
    let url: URL
    @Binding var error: String?
    var allowScroll = false
    func makeCoordinator() -> Coordinator { Coordinator(error: $error) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.scrollView.isScrollEnabled = allowScroll
        web.isOpaque = false
        web.backgroundColor = .black
        var request = URLRequest(url: url)
        // YouTube requires the installed app's identity as the embed referrer.
        request.setValue("https://" + (Bundle.main.bundleIdentifier ?? "com.buckets.demo").lowercased(), forHTTPHeaderField: "Referer")
        web.load(request)
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {}
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) { web.stopLoading(); web.loadHTMLString("", baseURL: nil) }
    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var error: String?
        init(error: Binding<String?>) { _error = error }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError problem: Error) { if (problem as NSError).code != NSURLErrorCancelled { error = "The player could not load. Check your connection or open the original page." } }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError problem: Error) { if (problem as NSError).code != NSURLErrorCancelled { error = "The player could not load. Open the original page to try there." } }
    }
}
struct VideoWatchView: View {
    @Environment(\.dismiss) private var dismiss
    let link: SavedLink
    let palette: Palette
    @State private var player: AVPlayer?
    @State private var error: String?
    @State private var originalPage = false
    private var url: URL? { URL(string: link.url) }
    private var source: VideoSource? { url.flatMap(VideoSource.resolve) }
    private func isSocialEmbed(_ url: URL) -> Bool {
        let host = url.host ?? ""
        return host.hasSuffix(".instagram.com") || host.hasSuffix(".tiktok.com")
    }
    var body: some View {
        NavigationStack {
            if let url, source == nil || { if case .website = source { return true }; return false }() {
                RetroBrowserView(url: url).toolbar(.hidden, for: .navigationBar)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if case .embed(let embedURL) = source {
                            EmbeddedVideo(url: embedURL, error: $error, allowScroll: isSocialEmbed(embedURL))
                                .frame(height: isSocialEmbed(embedURL) ? 550 : 250).background(.black)
                        } else if case .file = source {
                            VideoPlayer(player: player).frame(height: 250).background(.black)
                        }
                        Text(link.title).font(.system(size: 24, weight: .bold, design: .monospaced))
                        if !link.note.isEmpty { Text(link.note).font(.subheadline) }
                        if let error { Text(error).font(.caption).foregroundStyle(.red) }
                        Button { originalPage = true } label: { Label("Open original page", systemImage: "safari") }.buttonStyle(RetroSheetSaveStyle())
                        Text("Private posts, sign-in requirements, or disabled embeds may need the original page.").font(.caption).foregroundStyle(.secondary)
                    }.padding(20)
                }.background(palette.background).foregroundStyle(palette.ink)
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) { RetroSheetHeader(title: "Watch", closeTitle: "Done") { dismiss() } }
                .sheet(isPresented: $originalPage) { if let url { RetroBrowserView(url: url) } }
                .onAppear { if case .file(let url) = source, player == nil { player = AVPlayer(url: url) } }
                .onDisappear { player?.pause(); player = nil }
            }
        }.tint(palette.ink)
    }
}

struct LibraryTrashView: View {
    @Environment(\.dismiss) private var dismiss
    var library: Library
    var p: Palette
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Deleted buckets and links stay here until you restore them. Deleting a bucket keeps its links and nested buckets.").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                if library.trashEntries.isEmpty { Text("Nothing in Trash.").font(.system(.body, design: .monospaced)).padding(.vertical, 24) }
                ForEach(library.trashEntries) { entry in
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) { Text(entry.name).font(.system(.subheadline, design: .monospaced, weight: .bold)); Text(entry.deletedAt, style: .date).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Restore") { library.restoreTrash(entry) }.font(.system(.caption, design: .monospaced, weight: .bold)).buttonStyle(UtilityPressStyle()).padding(8)
                    }.padding(16).modifier(WindowStyle(p: p, color: p.paper))
                }
            }.padding(20)
        }.background(p.background).safeAreaInset(edge: .top, spacing: 0) { RetroSheetHeader(title: "Trash", closeTitle: "Done") { dismiss() } }.tint(p.ink)
    }
}
