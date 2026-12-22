import Foundation

@main enum LibraryChecks {
    static func main() throws {
let bucket = Bucket(name: "Tools", symbol: "hammer", color: 0)
let link = SavedLink(title: "Reference", url: "https://example.com", note: "camera setup for church", tags: "sony, video", bucketID: bucket.id, favorite: true)
let original = LibraryData(buckets: [bucket], links: [link])
let encoded = try JSONEncoder().encode(original)
let decoded = try JSONDecoder().decode(LibraryData.self, from: encoded)
precondition(decoded.links[0].id == link.id)
precondition(decoded.links[0].bucketID == decoded.buckets[0].id)
precondition(decoded.links[0].note == link.note)
precondition(decoded.links[0].favorite)
precondition(decoded.links[0].tags == link.tags)
precondition(decoded.links[0].createdAt == link.createdAt)
let customBucket = Bucket(name: "Custom", symbol: "", color: 0, customColorHex: "13A2E8")
let customRestored = try JSONDecoder().decode(Bucket.self, from: JSONEncoder().encode(customBucket))
precondition(customRestored.customColorHex == "13A2E8")
precondition(decoded.buckets[0].customColorHex == nil)
var batch = LibraryData(buckets: [bucket], links: [link, SavedLink(title: "Other", url: "https://example.org")])
let otherID = batch.links[1].id
batch.moveLinks(Set([link.id, otherID]), into: bucket.id)
precondition(batch.links.allSatisfy { $0.bucketID == bucket.id })
batch.favoriteLinks(Set([otherID]), value: true)
precondition(batch.links[1].favorite)
batch.moveLinks(Set([otherID]), into: UUID())
precondition(batch.links[1].bucketID == bucket.id)
batch.deleteLinks(Set([otherID]))
precondition(batch.links.count == 1 && batch.links[0].id == link.id)
precondition(PageSummary.parse("<meta content='A &amp; B' property='og:description'>") == "A & B")
precondition(PageSummary.parse("<META name='description' content='Fallback'><meta property='og:description' content='Preferred'>") == "Preferred")
var previewLink = link; previewLink.previewTitle = "Fetched title"; previewLink.previewDescription = "Description"; previewLink.previewImage = Data([1, 2, 3]); previewLink.usesAutomaticTitle = true
let previewRestored = try JSONDecoder().decode(SavedLink.self, from: JSONEncoder().encode(previewLink))
precondition(previewRestored.previewImage == Data([1, 2, 3]) && previewRestored.previewDescription == "Description" && previewRestored.usesAutomaticTitle == true)
let backupBytes = try BackupCodec.encode(original)
let backupRestored = try BackupCodec.decode(backupBytes)
precondition(backupRestored.links[0].id == link.id)
var editedCurrent = original; editedCurrent.links[0].note = "Keep current edits"
let mergedBackup = BackupCodec.merge(backupRestored, into: editedCurrent)
precondition(mergedBackup.links.count == 1 && mergedBackup.links[0].note == "Keep current edits")
let legacyBackup = try BackupCodec.decode(encoded)
precondition(legacyBackup.links[0].id == link.id)
var cycleBucket = bucket; cycleBucket.parentID = bucket.id
let invalid = LibraryData(buckets: [cycleBucket], links: [])
do { _ = try BackupCodec.decode(BackupCodec.encode(invalid)); preconditionFailure("Cyclic backup must be rejected") } catch { }
let missing = LibraryData(buckets: [], links: [link])
do { _ = try BackupCodec.decode(BackupCodec.encode(missing)); preconditionFailure("Missing bucket reference must be rejected") } catch { }
for weightLevel in 0..<4 {
    var game = BucketTossGame(); game.score = weightLevel
    game.assistedToss()
    for _ in 0..<70 { game.advance(1.0/60) }
    precondition(game.score == weightLevel + 1 && game.lives == 3)
}
var missedGame = BucketTossGame()
for _ in 0..<3 {
    missedGame.toss(horizontal: 420, upward: 650)
    let originalVelocity = missedGame.vy
    missedGame.toss(horizontal: 0, upward: 1000)
    precondition(missedGame.vy == originalVelocity)
    for _ in 0..<220 { missedGame.advance(1.0/60) }
}
precondition(missedGame.phase == .finished && missedGame.lives == 0)
var reducedGame = BucketTossGame(); reducedGame.reducedMotion = true; reducedGame.assistedToss()
for _ in 0..<70 { reducedGame.advance(1.0/60) }
precondition(reducedGame.score == 1)
print("Bucket Toss catches, weight levels, failed rounds, and assisted/reduced-motion play passed")
print("Backup round-trip, merge preservation, legacy import, and corrupt hierarchy checks passed")
print("Bulk actions, description parsing, and cached preview persistence passed")
print("Library persistence round-trip passed: IDs, bucket membership, favorites, tags, notes, dates")

precondition(SharedStore.webURL(in: "Check this https://example.com/video?id=123 next")?.absoluteString == "https://example.com/video?id=123")
precondition(SharedStore.webURL(in: "Just notes, no link") == nil)
precondition(SharedStore.webURL(in: "file:///private/test") == nil)
precondition(SharedStore.webURL(in: "javascript:alert(1)") == nil)
precondition(SharedStore.webURL(in: "https://instagram.com/reel/ABC/")?.host == "instagram.com")
print("Shared text URL capture passed: URL extraction and unsupported schemes")
let parent = Bucket(name: "Parent", symbol: "book", color: 0)
let child = Bucket(name: "Child", symbol: "book", color: 1, parentID: parent.id)
let grandchild = Bucket(name: "Grandchild", symbol: "book", color: 2, parentID: child.id)
let keep = SavedLink(title: "Keep me", url: "https://example.com", bucketID: parent.id)
let nested = SavedLink(title: "Nested", url: "https://example.com/nested", bucketID: grandchild.id)
var tree = LibraryData(buckets: [parent, child, grandchild], links: [keep, nested])
precondition(tree.descendants(of: parent.id) == Set([parent.id, child.id, grandchild.id]))
precondition(tree.totalLinks(in: parent.id) == 2)
tree.deleteBucket(parent.id)
precondition(tree.links.count == 2 && tree.links[0].bucketID == nil)
precondition(tree.buckets.first { $0.id == child.id }?.parentID == nil)
precondition(tree.buckets.first { $0.id == grandchild.id }?.parentID == child.id)
let emptyMotion = BucketMotionParameters(id: parent.id, count: 0)
let fullMotion = BucketMotionParameters(id: parent.id, count: 30)
let everydayMotion = BucketMotionParameters(id: parent.id, count: 11)
precondition(everydayMotion.mass < 1.3)
precondition(everydayMotion.strength > emptyMotion.strength * 0.9)
precondition(fullMotion.mass > everydayMotion.mass && fullMotion.mass < 2.5)
precondition(fullMotion.strength > emptyMotion.strength * 0.65)
let crowdedMotion = BucketMotionParameters(id: parent.id, count: 100)
precondition(crowdedMotion.mass > fullMotion.mass && crowdedMotion.mass < 6)
for count in 0..<200 { precondition(BucketMotionParameters(id: parent.id, count: count + 1).mass > BucketMotionParameters(id: parent.id, count: count).mass) }
precondition(BucketMotionParameters(id: parent.id, count: 10000).mass == BucketMotionParameters(id: parent.id, count: 200).mass)
precondition(BucketMotionParameters(id: child.id, count: 0).seed != emptyMotion.seed)
var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(parent)) as! [String: Any]
legacy.removeValue(forKey: "parentID")
let decodedLegacy = try JSONDecoder().decode(Bucket.self, from: JSONSerialization.data(withJSONObject: legacy))
precondition(decodedLegacy.parentID == nil && decodedLegacy.id == parent.id)
print("Nested buckets, safe deletion, legacy data, and independent heavy swing checks passed")

let sibling = Bucket(name: "Sibling", symbol: "book", color: 0)
var ordering = LibraryData(buckets: [parent, child, sibling, grandchild], links: [keep, nested])
ordering.moveBucket(parent.id, to: sibling.id)
precondition(ordering.buckets.map(\.id) == [sibling.id, child.id, parent.id, grandchild.id])
ordering.moveBucket(parent.id, to: child.id)
precondition(ordering.buckets[0].id == sibling.id)
ordering.moveLink(keep.id, to: nested.id)
precondition(ordering.links.map(\.id) == [nested.id, keep.id])
precondition(ordering.links[0].bucketID == grandchild.id)
precondition(ordering.totalLinks(in: parent.id) == 2)
let restored = try JSONDecoder().decode(LibraryData.self, from: JSONEncoder().encode(ordering))
precondition(restored.buckets.map(\.id) == ordering.buckets.map(\.id) && restored.links.map(\.id) == ordering.links.map(\.id))
precondition(!ordering.nestBucket(parent.id, inside: grandchild.id))
precondition(!ordering.nestBucket(parent.id, inside: parent.id))
precondition(ordering.nestBucket(sibling.id, inside: parent.id))
precondition(ordering.dropLink(keep.id, into: sibling.id))
precondition(ordering.totalLinks(in: parent.id) == 2)
precondition(ordering.buckets.first { $0.id == sibling.id }?.parentID == parent.id)
precondition(ordering.links.first { $0.id == keep.id }?.bucketID == sibling.id)
precondition(ordering.path(to: grandchild.id).map(\.id) == [parent.id, child.id, grandchild.id])
let beforeMove = ordering
ordering.dropLink(nested.id, into: sibling.id)
ordering.nestBucket(child.id, inside: sibling.id)
let newLink = SavedLink(title: "Added later", url: "https://example.org/new")
ordering.links.append(newLink)
ordering.links[0].note = "Edited after move"
ordering.restoreOrganization(from: beforeMove)
precondition(ordering.links.first { $0.id == nested.id }?.bucketID == grandchild.id)
precondition(ordering.buckets.first { $0.id == child.id }?.parentID == parent.id)
precondition(ordering.links.contains { $0.id == newLink.id })
precondition(ordering.links[0].note == "Edited after move")
let parentIndex = ordering.buckets.firstIndex { $0.id == parent.id }!
ordering.buckets[parentIndex].archived = true
precondition(ordering.isArchived(grandchild.id) && ordering.isArchived(sibling.id))
ordering.buckets[parentIndex].archived = false
precondition(!ordering.isArchived(grandchild.id))
precondition(ordering.duplicate(of: "https://example.com/?utm_source=test#section")?.id == keep.id)
precondition(ordering.duplicate(of: "https://example.com/?id=2") == nil)
precondition(ordering.duplicate(of: "https://example.com", excluding: keep.id) == nil)
precondition(LibraryData.canonicalURL("https://example.com?a=1&b=2") == LibraryData.canonicalURL("https://example.com?b=2&a=1"))
var swing = BucketPendulum()
swing.jostle(24, motion: emptyMotion)
for _ in 0..<12 { swing.advance(seconds: 1.0/60, drive: 24, motion: emptyMotion) }
precondition(abs(swing.angle) > 0.5)
var crossed = false; var previousAngle = swing.angle
for _ in 0..<240 {
    swing.advance(seconds: 1.0/60, drive: 0, motion: emptyMotion)
    if previousAngle * swing.angle < 0 { crossed = true }
    previousAngle = swing.angle
}
precondition(crossed, "Pendulum should keep swinging through center after release")
for _ in 0..<900 { swing.advance(seconds: 1.0/60, drive: 0, motion: emptyMotion) }
precondition(swing.resting && swing.angle == 0 && swing.velocity == 0)
var heavy = BucketPendulum(angle: 15)
var light = BucketPendulum(angle: 15)
for _ in 0..<20 { heavy.advance(seconds: 1.0/60, drive: 0, motion: fullMotion); light.advance(seconds: 1.0/60, drive: 0, motion: emptyMotion) }
precondition(heavy.angle > light.angle, "Heavy buckets should return more slowly")
print("Momentum continues through center, settles completely, and slows with weight")
print("Undo preserves later edits, breadcrumbs, inherited archive, and URL duplicate checks passed")
print("Drag nesting and link moves preserve counts and reject hierarchy cycles")
print("Bucket and link reordering preserves membership and saved order; nested counts passed")

var shareData = LibraryData(buckets: [], links: [])
let shareParent = Bucket(name: "Shared parent", symbol: "square.stack", color: 0)
let shareChild = Bucket(name: "Shared child", symbol: "square.stack", color: 2, parentID: shareParent.id)
let shareLink = SavedLink(title: "From another app", url: "https://example.com/shared", note: "Saved with a new bucket", bucketID: shareChild.id)
let captureBytes = try JSONEncoder().encode(SharedStore.Capture(link: shareLink, buckets: [shareParent, shareChild]))
let capture = try JSONDecoder().decode(SharedStore.Capture.self, from: captureBytes)
shareData.importCapture(capture); shareData.importCapture(capture)
precondition(shareData.buckets.count == 2 && shareData.links.count == 1)
precondition(shareData.links[0].bucketID == shareChild.id && shareData.buckets[1].parentID == shareParent.id)
var journal = LibrarySyncJournal()
try journal.record(shareData)
precondition(journal.pending.count == 3)
shareData.links[0].note = "Changed offline"
try journal.record(shareData)
let key = "link/" + shareLink.id.uuidString.lowercased()
precondition(journal.pending[key]?.baseRevision == 0)
shareData.links.removeAll()
try journal.record(shareData)
precondition(journal.pending[key]?.deleted == true)
let journalCopy = try JSONDecoder().decode(LibrarySyncJournal.self, from: JSONEncoder().encode(journal))
precondition(journalCopy.pending[key]?.deleted == true)
let owner = UUID(); try journal.bindAccount(owner)
do { try journal.bindAccount(UUID()); preconditionFailure("Must reject account mixing") } catch {}
print("Share captures preserve new nested buckets, link membership and notes without duplicate replay")
print("Offline journal persists deletions, coalesces edits and rejects account mixing")

var trashData = LibraryData(buckets: [shareParent, shareChild], links: [shareLink])
let trashEntry = LibraryTrashEntry.bucket(shareParent.id, in: trashData)!
trashData.deleteBucket(shareParent.id)
precondition(trashData.buckets[0].parentID == nil)
let persistedTrash = try JSONDecoder().decode(LibraryTrashEntry.self, from: JSONEncoder().encode(trashEntry))
trashData.restoreTrash(persistedTrash)
precondition(trashData.buckets.first(where: { $0.id == shareChild.id })?.parentID == shareParent.id)
precondition(trashData.totalLinks(in: shareParent.id) == 1)
print("Persistent Trash restores nested buckets and recursive counts")
    }
}
