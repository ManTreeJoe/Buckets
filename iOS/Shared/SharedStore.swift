import Foundation

struct Bucket: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var symbol: String
    var color: Int
    var customColorHex: String?
    var parentID: UUID?
    var style: String?
    var archived: Bool?
}
struct SavedLink: Identifiable, Codable {
    var id = UUID()
    var title: String
    var url: String
    var note: String = ""
    var tags: String = ""
    var bucketID: UUID?
    var favorite = false
    var createdAt = Date()
    var usesAutomaticTitle: Bool?
    var previewTitle: String?
    var previewDescription: String?
    var previewImage: Data?
    var previewFetchedAt: Date?
}
struct LibraryData: Codable {
    var buckets: [Bucket]
    var links: [SavedLink]
}

enum SharedStore {
    static let group = "group.com.buckets.demo"
    static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
    static func snapshot() -> LibraryData {
        guard let root = container, let bytes = try? Data(contentsOf: root.appendingPathComponent("snapshot.json")), let data = try? JSONDecoder().decode(LibraryData.self, from: bytes) else { return LibraryData(buckets: [], links: []) }
        return data
    }
    static func publish(_ data: LibraryData) throws {
        guard let root = container else { return }
        try JSONEncoder().encode(data).write(to: root.appendingPathComponent("snapshot.json"), options: .atomic)
    }
    struct Capture: Codable {
        var link: SavedLink
        var buckets: [Bucket]
    }
    static func enqueue(_ link: SavedLink, buckets: [Bucket] = []) throws {
        guard let root = container else { throw CocoaError(.fileWriteNoPermission) }
        let folder = root.appendingPathComponent("pending", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // One atomic capture preserves newly created buckets together with their link.
        try JSONEncoder().encode(Capture(link: link, buckets: buckets)).write(to: folder.appendingPathComponent(link.id.uuidString + ".json"), options: .atomic)
    }
    static func pendingCaptures() -> [(URL, Capture)] {
        guard let root = container, let files = try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("pending"), includingPropertiesForKeys: nil) else { return [] }
        return files.compactMap { file in
            guard file.pathExtension == "json", let bytes = try? Data(contentsOf: file) else { return nil }
            if let capture = try? JSONDecoder().decode(Capture.self, from: bytes) { return (file, capture) }
            if let link = try? JSONDecoder().decode(SavedLink.self, from: bytes) { return (file, Capture(link: link, buckets: [])) }
            return nil
        }.sorted { $0.1.link.createdAt < $1.1.link.createdAt }
    }
    static func pending() -> [(URL, SavedLink)] { pendingCaptures().map { ($0.0, $0.1.link) } }
    static func captureLibrary() -> LibraryData {
        var result = snapshot()
        for (_, capture) in pendingCaptures() { result.importCapture(capture) }
        return result
    }
    static func webURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url).first { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
    }
}

extension LibraryData {
    mutating func moveLinks(_ ids: Set<UUID>, into bucketID: UUID?) {
        guard bucketID == nil || buckets.contains(where: { $0.id == bucketID }) else { return }
        for index in links.indices where ids.contains(links[index].id) { links[index].bucketID = bucketID }
    }
    mutating func favoriteLinks(_ ids: Set<UUID>, value: Bool) { for index in links.indices where ids.contains(links[index].id) { links[index].favorite = value } }
    mutating func deleteLinks(_ ids: Set<UUID>) { links.removeAll { ids.contains($0.id) } }

    mutating func restoreOrganization(from previous: LibraryData) {
        let oldBuckets = Dictionary(uniqueKeysWithValues: previous.buckets.enumerated().map { ($0.element.id, $0.offset) })
        let oldLinks = Dictionary(uniqueKeysWithValues: previous.links.enumerated().map { ($0.element.id, $0.offset) })
        var restored = self
        for index in restored.buckets.indices {
            if let old = previous.buckets.first(where: { $0.id == restored.buckets[index].id }) {
                restored.buckets[index].parentID = old.parentID.flatMap { id in restored.buckets.contains { $0.id == id } ? id : nil }
            }
        }
        for index in restored.links.indices {
            if let old = previous.links.first(where: { $0.id == restored.links[index].id }) { restored.links[index].bucketID = old.bucketID.flatMap { id in restored.buckets.contains { $0.id == id } ? id : nil } }
        }
        restored.buckets.sort { (oldBuckets[$0.id] ?? Int.max) < (oldBuckets[$1.id] ?? Int.max) }
        restored.links.sort { (oldLinks[$0.id] ?? Int.max) < (oldLinks[$1.id] ?? Int.max) }
        self = restored
    }

    func path(to id: UUID) -> [Bucket] {
        var result: [Bucket] = []; var current: UUID? = id; var seen: Set<UUID> = []
        while let value = current, seen.insert(value).inserted, let bucket = buckets.first(where: { $0.id == value }) { result.insert(bucket, at: 0); current = bucket.parentID }
        return result
    }
    func isArchived(_ id: UUID?) -> Bool { guard let id else { return false }; return path(to: id).contains { $0.archived == true } }
    static func canonicalURL(_ raw: String) -> String {
        guard var value = URLComponents(string: raw) else { return raw }
        value.host = value.host?.lowercased(); value.scheme = value.scheme?.lowercased()
        value.fragment = nil
        if value.path == "/" { value.path = "" }
        value.queryItems = value.queryItems?.filter { !$0.name.lowercased().hasPrefix("utm_") && !["fbclid", "gclid"].contains($0.name.lowercased()) }.sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        if value.queryItems?.isEmpty == true { value.queryItems = nil }
        return value.string ?? raw
    }
    func duplicate(of url: String, excluding id: UUID? = nil) -> SavedLink? { let key = Self.canonicalURL(url); return links.first { $0.id != id && Self.canonicalURL($0.url) == key } }

    func descendants(of id: UUID) -> Set<UUID> {
        var found: Set<UUID> = [id]
        var pending = [id]
        while let parent = pending.popLast() {
            for bucket in buckets where bucket.parentID == parent && !found.contains(bucket.id) { found.insert(bucket.id); pending.append(bucket.id) }
        }
        return found
    }
    func totalLinks(in id: UUID) -> Int { let ids = descendants(of: id); return links.filter { $0.bucketID.map(ids.contains) ?? false }.count }
    @discardableResult mutating func nestBucket(_ id: UUID, inside target: UUID) -> Bool {
        guard let index = buckets.firstIndex(where: { $0.id == id }), buckets.contains(where: { $0.id == target }), !descendants(of: id).contains(target) else { return false }
        buckets[index].parentID = target
        return true
    }
    @discardableResult mutating func dropLink(_ id: UUID, into target: UUID) -> Bool {
        guard let index = links.firstIndex(where: { $0.id == id }), buckets.contains(where: { $0.id == target }) else { return false }
        links[index].bucketID = target
        return true
    }
    mutating func moveLink(_ id: UUID, to target: UUID) {
        guard id != target, let from = links.firstIndex(where: { $0.id == id }), let to = links.firstIndex(where: { $0.id == target }) else { return }
        links.insert(links.remove(at: from), at: to)
    }
    mutating func moveBucket(_ id: UUID, to target: UUID) {
        guard id != target, let source = buckets.first(where: { $0.id == id }), let destination = buckets.first(where: { $0.id == target }), source.parentID == destination.parentID else { return }
        let slots = buckets.indices.filter { buckets[$0].parentID == source.parentID }
        var siblings = slots.map { buckets[$0] }
        guard let from = siblings.firstIndex(where: { $0.id == id }), let to = siblings.firstIndex(where: { $0.id == target }) else { return }
        siblings.insert(siblings.remove(at: from), at: to)
        for (index, slot) in slots.enumerated() { buckets[slot] = siblings[index] }
    }
    mutating func deleteBucket(_ id: UUID) {
        let parent = buckets.first { $0.id == id }?.parentID
        for index in links.indices where links[index].bucketID == id { links[index].bucketID = nil }
        for index in buckets.indices where buckets[index].parentID == id { buckets[index].parentID = parent }
        buckets.removeAll { $0.id == id }
    }
}
struct BucketMotionParameters {
    let id: UUID
    let count: Int
    var seed: UInt64 { id.uuidString.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 } }
    var mass: Double {
        let links = Double(min(200, max(0, count)))
        // Everyday buckets stay lively; larger collections gain weight gradually.
        return 1 + links * 0.02 + 3 * (1 - exp(-max(0, links - 10) / 60))
    }
    var stiffness: Double { 48 + Double(seed % 35) }
    var damping: Double { (2.1 + Double((seed >> 8) % 16) / 10) * sqrt(mass) }
    var strength: Double { (0.7 + Double((seed >> 16) % 60) / 100) / pow(mass, 0.42) }
    var direction: Double { seed % 2 == 0 ? 1 : -1 }
    var delay: UInt64 { (12 + (seed >> 24) % 100) * 1_000_000 }
}

// Integrates a damped pendulum exactly for a constant scroll force during each frame.
struct BucketPendulum {
    var angle = 0.0
    var velocity = 0.0
    var resting: Bool { abs(angle) < 0.08 && abs(velocity) < 0.12 }
    mutating func jostle(_ delta: Double, motion: BucketMotionParameters) {
        velocity = max(-100, min(100, velocity + delta * motion.strength * 0.45))
    }
    mutating func advance(seconds: Double, drive: Double, motion: BucketMotionParameters) {
        let dt = max(0, min(seconds, 0.05))
        let target = drive * motion.strength
        let decay = motion.damping / (2 * motion.mass)
        let frequency = sqrt(max(0.001, motion.stiffness / motion.mass - decay * decay))
        let displacement = angle - target
        let coefficient = (velocity + decay * displacement) / frequency
        let cosine = cos(frequency * dt), sine = sin(frequency * dt), envelope = exp(-decay * dt)
        angle = target + envelope * (displacement * cosine + coefficient * sine)
        velocity = envelope * ((coefficient * frequency - decay * displacement) * cosine - (displacement * frequency + decay * coefficient) * sine)
        if abs(angle) > 38 { angle = max(-38, min(38, angle)); velocity *= 0.35 }
        if abs(drive) < 0.01 && resting { angle = 0; velocity = 0 }
    }
}

enum PageSummary {
    static func fetch(_ url: URL) async -> String? {
        var request = URLRequest(url: url); request.timeoutInterval = 8
        guard let (data, response) = try? await URLSession.shared.data(for: request), data.count < 2_000_000,
              let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode), response.mimeType == "text/html",
              let html = String(data: data, encoding: .utf8) else { return nil }
        return parse(html)
    }
    static func parse(_ html: String) -> String? {
        guard let tags = try? NSRegularExpression(pattern: "<meta\\b[^>]*>", options: .caseInsensitive), let attributes = try? NSRegularExpression(pattern: #"([\w:-]+)\s*=\s*["']([^"']*)["']"#) else { return nil }
        var fallback: String?
        for match in tags.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            let tag = (html as NSString).substring(with: match.range)
            var values: [String: String] = [:]
            for attribute in attributes.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) { values[(tag as NSString).substring(with: attribute.range(at: 1)).lowercased()] = (tag as NSString).substring(with: attribute.range(at: 2)) }
            let key = (values["property"] ?? values["name"] ?? "").lowercased()
            guard let content = values["content"], ["og:description", "description"].contains(key) else { continue }
            let text = content.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            if key == "og:description" { return String(text.prefix(500)) }
            fallback = String(text.prefix(500))
        }
        return fallback
    }
}

enum BackupCodec {
    private struct Envelope: Codable { var version: Int; var library: LibraryData }
    static func encode(_ library: LibraryData) throws -> Data { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; let bytes = try encoder.encode(Envelope(version: 1, library: library)); guard bytes.count <= 50_000_000 else { throw NSError(domain: "BucketsBackup", code: 1, userInfo: [NSLocalizedDescriptionKey: "This library exceeds the 50 MB backup limit."]) }; return bytes }
    static func decode(_ bytes: Data) throws -> LibraryData {
        guard bytes.count <= 50_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let decoder = JSONDecoder()
        let library: LibraryData
        if let envelope = try? decoder.decode(Envelope.self, from: bytes) { guard envelope.version == 1 else { throw CocoaError(.fileReadCorruptFile) }; library = envelope.library }
        else { library = try decoder.decode(LibraryData.self, from: bytes) }
        let ids = Set(library.buckets.map(\.id))
        guard ids.count == library.buckets.count, Set(library.links.map(\.id)).count == library.links.count else { throw CocoaError(.fileReadCorruptFile) }
        for bucket in library.buckets {
            var seen: Set<UUID> = [bucket.id]; var parent = bucket.parentID
            while let id = parent {
                guard ids.contains(id), seen.insert(id).inserted else { throw CocoaError(.fileReadCorruptFile) }
                parent = library.buckets.first { $0.id == id }?.parentID
            }
        }
        guard library.links.allSatisfy({ link in
            guard let url = URL(string: link.url), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return false }
            return link.bucketID == nil || ids.contains(link.bucketID!)
        }) else { throw CocoaError(.fileReadCorruptFile) }
        return library
    }
    static func merge(_ imported: LibraryData, into current: LibraryData) -> LibraryData {
        var result = current
        let buckets = Set(current.buckets.map(\.id)), links = Set(current.links.map(\.id))
        result.buckets += imported.buckets.filter { !buckets.contains($0.id) }
        result.links += imported.links.filter { !links.contains($0.id) }
        return result
    }
}

struct BucketTossGame {
    enum Phase { case ready, flying, caught, missed, finished }
    var phase = Phase.ready
    var score = 0
    var lives = 3
    var time = 0.0
    var pause = 0.0
    var x = 180.0
    var y = 414.0
    var vx = 0.0
    var vy = 0.0
    var reducedMotion = false
    var weight: Double { 1 + Double(score % 4) * 0.22 }
    var hookX: Double { 180 + sin(time * (0.9 + Double(min(score, 12)) * 0.04)) * (reducedMotion ? 22 : 88) }
    let hookY = 100.0
    mutating func toss(horizontal: Double, upward: Double) {
        guard phase == .ready else { return }
        vx = max(-420, min(420, horizontal)) / sqrt(weight)
        vy = -max(650, min(1000, upward)) / sqrt(weight)
        phase = .flying
    }
    mutating func assistedToss() {
        guard phase == .ready else { return }
        let flight = 0.65
        let target = 180 + sin((time + flight) * (0.9 + Double(min(score, 12)) * 0.04)) * (reducedMotion ? 22 : 88)
        vx = (target - x) / flight
        vy = (hookY + 30 - y - 450 * flight * flight) / flight
        phase = .flying
    }
    mutating func advance(_ seconds: Double) {
        let dt = min(0.035, max(0, seconds)); time += dt
        switch phase {
        case .ready, .finished: break
        case .flying:
            x += vx * dt; y += vy * dt + 450 * dt * dt; vy += 900 * dt
            if hypot(x - hookX, y - 30 - hookY) < 19 && vy > -140 {
                score += 1; phase = .caught; pause = 0.85; x = hookX; y = hookY + 30
            } else if y > 500 || x < -60 || x > 420 { lives -= 1; phase = .missed; pause = 0.55 }
        case .caught, .missed:
            if phase == .caught { x = hookX; y = hookY + 30 }
            pause -= dt
            if pause <= 0 { if lives == 0 { phase = .finished } else { phase = .ready; x = 180; y = 414; vx = 0; vy = 0 } }
        }
    }
}

extension LibraryData {
    mutating func importCapture(_ capture: SharedStore.Capture) {
        for var bucket in capture.buckets where !buckets.contains(where: { $0.id == bucket.id }) {
            if let parent = bucket.parentID, !buckets.contains(where: { $0.id == parent }) { bucket.parentID = nil }
            buckets.append(bucket)
        }
        if !links.contains(where: { $0.id == capture.link.id }) {
            var incoming = capture.link
            if let id = incoming.bucketID, !buckets.contains(where: { $0.id == id }) { incoming.bucketID = nil }
            links.append(incoming)
        }
    }
}

// Device-local outbox for future Supabase sync; deliberately does not make requests.
struct LibrarySyncDocument: Codable, Equatable {
    var kind: String
    var id: UUID
    var payload: Data
    var position: Int
}
struct LibrarySyncOperation: Codable {
    var document: LibrarySyncDocument
    var operationID = UUID()
    var deleted: Bool
    var baseRevision: Int64
}
struct LibrarySyncJournal: Codable {
    var version = 1
    var accountID: UUID?
    var observed: [String: LibrarySyncDocument] = [:]
    var pending: [String: LibrarySyncOperation] = [:]
    var revisions: [String: Int64] = [:]
    static func documents(_ library: LibraryData) throws -> [String: LibrarySyncDocument] {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        var result: [String: LibrarySyncDocument] = [:]
        func append<T: Encodable>(_ value: T, id: UUID, kind: String, position: Int) throws {
            var object = try JSONSerialization.jsonObject(with: encoder.encode(value)) as! [String: Any]
            for key in ["id", "parentID", "bucketID"] { if let value = object[key] as? String { object[key] = value.lowercased() } }
            for key in ["previewTitle", "previewDescription", "previewImage", "previewFetchedAt"] { object.removeValue(forKey: key) }
            let payload = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            result[kind + "/" + id.uuidString.lowercased()] = LibrarySyncDocument(kind: kind, id: id, payload: payload, position: position)
        }
        for (index, bucket) in library.buckets.enumerated() { try append(bucket, id: bucket.id, kind: "bucket", position: index) }
        for (index, link) in library.links.enumerated() { try append(link, id: link.id, kind: "link", position: index) }
        return result
    }
    mutating func record(_ library: LibraryData) throws {
        let current = try Self.documents(library)
        for key in Set(observed.keys).union(current.keys) where observed[key] != current[key] {
            guard let document = current[key] ?? observed[key] else { continue }
            pending[key] = LibrarySyncOperation(document: document, deleted: current[key] == nil, baseRevision: pending[key]?.baseRevision ?? revisions[key] ?? 0)
        }
        observed = current
    }
    mutating func bindAccount(_ id: UUID) throws {
        guard accountID == nil || accountID == id else { throw NSError(domain: "BucketsSync", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose which local library to use before switching sync accounts."]) }
        accountID = id
    }
}

struct LibraryTrashEntry: Identifiable, Codable {
    var id = UUID()
    var deletedAt = Date()
    var name: String
    var buckets: [Bucket] = []
    var links: [SavedLink] = []
    var memberships: [SavedLink] = []
    var children: [Bucket] = []
    static func bucket(_ id: UUID, in library: LibraryData) -> LibraryTrashEntry? {
        guard let bucket = library.buckets.first(where: { $0.id == id }) else { return nil }
        return LibraryTrashEntry(name: bucket.name, buckets: [bucket], memberships: library.links.filter { $0.bucketID == id }, children: library.buckets.filter { $0.parentID == id })
    }
}
extension LibraryData {
    mutating func restoreTrash(_ entry: LibraryTrashEntry) {
        for var bucket in entry.buckets where !buckets.contains(where: { $0.id == bucket.id }) {
            if let parent = bucket.parentID, !buckets.contains(where: { $0.id == parent }) || descendants(of: bucket.id).contains(parent) { bucket.parentID = nil }
            buckets.append(bucket)
        }
        for var link in entry.links where !links.contains(where: { $0.id == link.id }) {
            if let id = link.bucketID, !buckets.contains(where: { $0.id == id }) { link.bucketID = nil }
            links.insert(link, at: 0)
        }
        for original in entry.memberships {
            if let index = links.firstIndex(where: { $0.id == original.id && $0.bucketID == nil }), let bucket = original.bucketID, buckets.contains(where: { $0.id == bucket }) { links[index].bucketID = bucket }
        }
        for child in entry.children {
            guard let parent = child.parentID, let oldParent = entry.buckets.first(where: { $0.id == parent }), let index = buckets.firstIndex(where: { $0.id == child.id && $0.parentID == oldParent.parentID }), !descendants(of: child.id).contains(parent) else { continue }
            buckets[index].parentID = parent
        }
    }
}
