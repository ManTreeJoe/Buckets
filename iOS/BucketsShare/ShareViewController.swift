import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

@MainActor final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let view = ShareCaptureView(items: extensionContext?.inputItems as? [NSExtensionItem] ?? [], finish: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) })
        let host = UIHostingController(rootView: view)
        addChild(host); self.view.addSubview(host.view); host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([host.view.leadingAnchor.constraint(equalTo: self.view.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: self.view.trailingAnchor), host.view.topAnchor.constraint(equalTo: self.view.topAnchor), host.view.bottomAnchor.constraint(equalTo: self.view.bottomAnchor)])
        host.didMove(toParent: self)
    }
}
struct ShareCaptureView: View {
    var items: [NSExtensionItem]
    var finish: () -> Void
    @State private var url: URL?
    @State private var title = ""
    @State private var note = ""
    @State private var showNewBucket = false
    @State private var createdBuckets: [Bucket] = []
    @State private var snapshot = SharedStore.captureLibrary()
    @State private var bucketID: UUID?
    @State private var loading = true
    @State private var saved = false
    @State private var error: String?
    @State private var duplicate: SavedLink?
    private var buckets: [Bucket] { snapshot.buckets.filter { !snapshot.isArchived($0.id) } }
    private let theme = RetroSheetTheme()
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if loading { ProgressView("Picking up your link…") }
                    if saved { RetroSheetPanel(title: "Saved") { Label("Dropped into Buckets", systemImage: "checkmark.circle.fill").foregroundStyle(theme.green) } }
                    else if let url {
                        RetroSheetPanel(title: "Link") {
                            Text(url.absoluteString).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            Divider()
                            TextField("Name", text: $title)
                        }
                        RetroSheetPanel(title: "Drop it in") {
                            RetroBucketPicker(buckets: buckets, selection: $bucketID)
                            Button { showNewBucket = true } label: { Label("New bucket", systemImage: "plus") }.font(.system(.subheadline, design: .monospaced, weight: .bold)).padding(.vertical, 8)
                        }
                        RetroSheetPanel(title: "Note (optional)") { TextField("Why keep it?", text: $note, axis: .vertical).lineLimit(2...4) }
                    }
                    if let error { Text(error).font(.system(.caption, design: .monospaced)).foregroundStyle(.red) }
                }.padding(20).padding(.bottom, 12)
            }.scrollDismissesKeyboard(.interactively).background(theme.background)
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) { RetroSheetHeader(title: "Save to Buckets", closeTitle: saved ? "Done" : "Cancel", close: finish) }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if let url, !saved {
                        Button { save(url) } label: { Label("Save link", systemImage: "plus") }.buttonStyle(RetroSheetSaveStyle()).padding(20).background(theme.background)
                    }
                }
                .tint(theme.ink)
        }.task { await load() }
        .sheet(isPresented: $showNewBucket) {
            ShareBucketComposer(buckets: buckets, initialParent: bucketID) { bucket in
                createdBuckets.append(bucket); snapshot.buckets.append(bucket); bucketID = bucket.id
            }
        }
        .alert("Already in Buckets", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } })) {
            Button("Keep both") { duplicate = nil; if let url { save(url, allowDuplicate: true) } }
            Button("Cancel", role: .cancel) { duplicate = nil }
        } message: { Text("\(duplicate?.title ?? "This link") is already saved. Keep another copy?") }

    }
    private func load() async {
        if let raw = UserDefaults(suiteName: SharedStore.group)?.string(forKey: "lastShareBucket"), let id = UUID(uuidString: raw), buckets.contains(where: { $0.id == id }) { bucketID = id }
        title = items.compactMap { $0.attributedContentText?.string }.first ?? ""
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            for type in [UTType.url.identifier, UTType.plainText.identifier] where provider.hasItemConformingToTypeIdentifier(type) {
                let item: NSSecureCoding? = await withCheckedContinuation { continuation in
                    provider.loadItem(forTypeIdentifier: type, options: nil) { value, _ in continuation.resume(returning: value) }
                }
                let candidate: URL?
                if let value = item as? URL { candidate = ["http", "https"].contains(value.scheme?.lowercased() ?? "") ? value : nil }
                else if let value = item as? String { candidate = SharedStore.webURL(in: value) }
                else { candidate = nil }
                if let candidate { url = candidate; if title.isEmpty || title == candidate.absoluteString { title = candidate.host ?? "Saved link" }; loading = false; return }
            }
        }
        if let candidate = SharedStore.webURL(in: title) { url = candidate; title = candidate.host ?? "Saved link" }
        else { error = "No web link found. Share a page or text containing a link." }
        loading = false
    }
    private func save(_ url: URL, allowDuplicate: Bool = false) {
        if !allowDuplicate {
            let data = SharedStore.captureLibrary()
            if let found = data.duplicate(of: url.absoluteString) { duplicate = found; return }
        }
        do {
            try SharedStore.enqueue(SavedLink(title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? url.host ?? "Saved link" : title, url: url.absoluteString, note: note, bucketID: bucketID), buckets: createdBuckets)
            UserDefaults(suiteName: SharedStore.group)?.set(bucketID?.uuidString, forKey: "lastShareBucket")
            saved = true; UINotificationFeedbackGenerator().notificationOccurred(.success); WidgetCenter.shared.reloadAllTimelines()
        } catch { self.error = "Could not save this link. Please try again." }
    }
}

struct ShareBucketComposer: View {
    let buckets: [Bucket]
    var initialParent: UUID?
    let onCreate: (Bucket) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var parentID: UUID?
    @State private var color = 0
    private let theme = RetroSheetTheme()
    private let colors: [Color] = [.init(red: 0.22, green: 0.55, blue: 0.34), .init(red: 0.75, green: 0.79, blue: 0.69), .init(red: 0.67, green: 0.74, blue: 0.78), .init(red: 0.9, green: 0.73, blue: 0.29)]
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                RetroSheetPanel(title: "Bucket name") { TextField("Name your bucket", text: $name).textInputAutocapitalization(.words).accessibilityIdentifier("shareBucketName") }
                RetroSheetPanel(title: "Location") { RetroBucketPicker(buckets: buckets, selection: $parentID, rootTitle: "All buckets — top level") }
                RetroSheetPanel(title: "Color") {
                    HStack(spacing: 14) {
                        ForEach(0..<4) { index in
                            Button { color = index } label: {
                                RoundedRectangle(cornerRadius: 5).fill(colors[index]).frame(height: 44).overlay { if color == index { Image(systemName: "checkmark").foregroundStyle(.black) } }.overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.edge, lineWidth: 1.5))
                            }.buttonStyle(.plain).accessibilityLabel(["Green", "Olive", "Steel", "Yellow"][index]).accessibilityAddTraits(color == index ? .isSelected : [])
                        }
                    }
                }
                Button("Create bucket") {
                    let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                    guard !trimmed.isEmpty else { return }
                    onCreate(Bucket(name: trimmed, symbol: "square.stack", color: color, parentID: parentID, style: "Plain")); dismiss()
                }.buttonStyle(RetroSheetSaveStyle()).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(20)
        }.background(theme.background).safeAreaInset(edge: .top, spacing: 0) { RetroSheetHeader(title: "New bucket", closeTitle: "Cancel") { dismiss() } }.tint(theme.ink)
            .onAppear { parentID = initialParent }
    }
}
