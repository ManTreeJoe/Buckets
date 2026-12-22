import WidgetKit
import SwiftUI

struct BucketsEntry: TimelineEntry {
    var date: Date
    var data: LibraryData
}
struct BucketsProvider: TimelineProvider {
    func placeholder(in context: Context) -> BucketsEntry { BucketsEntry(date: .now, data: LibraryData(buckets: [Bucket(name: "Ideas", symbol: "lightbulb", color: 0)], links: [])) }
    func getSnapshot(in context: Context, completion: @escaping (BucketsEntry) -> Void) { completion(entry()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BucketsEntry>) -> Void) { completion(Timeline(entries: [entry()], policy: .after(.now.addingTimeInterval(900)))) }
    private func entry() -> BucketsEntry {
        var data = SharedStore.captureLibrary()
        data.links += SharedStore.pending().map(\.1).filter { link in !data.links.contains { $0.id == link.id } }
        return BucketsEntry(date: .now, data: data)
    }
}
struct WidgetPail: View {
    var color: Color = Color(red: 0.22, green: 0.55, blue: 0.34)
    var tipped = false
    var body: some View {
        Canvas { context, size in
            let outline: [(CGFloat,CGFloat)] = [(1,6),(15,6),(15,9),(14,9),(14,14),(13,14),(13,17),(12,17),(12,18),(10,18),(10,19),(6,19),(6,18),(4,18),(4,17),(3,17),(3,14),(2,14),(2,9),(1,9)]
            let handle: [(CGFloat,CGFloat)] = [(3,6),(3,3),(4,3),(4,2),(5,2),(5,1),(11,1),(11,2),(12,2),(12,3),(13,3),(13,6),(11,6),(11,3),(10,3),(10,2),(6,2),(6,3),(5,3),(5,6)]
            let inside: [(CGFloat,CGFloat)] = [(3,7),(13,7),(13,11),(12,11),(12,16),(11,16),(11,17),(5,17),(5,16),(4,16),(4,11),(3,11)]
            func path(_ points: [(CGFloat,CGFloat)]) -> Path { Path { p in for (i, point) in points.enumerated() { let q = CGPoint(x: point.0 / 16 * size.width, y: point.1 / 20 * size.height); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }; p.closeSubpath() } }
            context.fill(path(outline), with: .color(Color(red: 0.13, green: 0.14, blue: 0.13)))
            context.fill(path(handle), with: .color(Color(red: 0.13, green: 0.14, blue: 0.13)))
            context.fill(path(inside), with: .color(color))
            context.fill(Path(CGRect(x: size.width * 0.25, y: size.height * 0.4, width: size.width / 16, height: size.height * 0.2)), with: .color(.white.opacity(0.3)))
        }.rotationEffect(.degrees(tipped ? 90 : 0)).accessibilityHidden(true)
    }
}
struct QuickSaveWidget: Widget {
    let kind = "BucketsQuickSave"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BucketsProvider()) { entry in
            VStack(alignment: .leading, spacing: 8) {
                HStack { Text("BUCKETS").font(.system(.caption, design: .monospaced, weight: .black)); Spacer(); Image(systemName: "plus").font(.title3.bold()) }
                WidgetPail().frame(width: 42, height: 52)
                Spacer(minLength: 0)
                Text("Drop a link").font(.system(.headline, design: .monospaced, weight: .bold))
                Text("\(entry.data.links.count) saved").font(.caption).foregroundStyle(.secondary)
            }.widgetURL(URL(string: "buckets://save"))
                .containerBackground(for: .widget) { Color(red: 0.91, green: 0.91, blue: 0.87) }
                .foregroundStyle(Color(red: 0.13, green: 0.14, blue: 0.13))
        }.configurationDisplayName("Drop a link").description("Open Buckets ready to save a link.").supportedFamilies([.systemSmall])
    }
}
struct LibraryWidget: Widget {
    let kind = "BucketsLibrary"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BucketsProvider()) { entry in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Link(destination: URL(string: "buckets://library")!) { Text("BUCKETS").font(.system(.headline, design: .monospaced, weight: .black)) }
                    Spacer()
                    Link(destination: URL(string: "buckets://save")!) { Image(systemName: "plus").font(.title3.bold()).padding(6).background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 7)) }.accessibilityLabel("Save a link")
                }
                HStack(spacing: 12) {
                    ForEach(Array(entry.data.buckets.prefix(3))) { bucket in
                        Link(destination: URL(string: "buckets://bucket/\(bucket.id.uuidString)")!) {
                            VStack(spacing: 3) { WidgetPail().frame(width: 32, height: 40); Text(bucket.name).font(.system(size: 11, weight: .bold, design: .monospaced)).lineLimit(1); Text("\(entry.data.totalLinks(in: bucket.id))").font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
                        }
                    }
                    Link(destination: URL(string: "buckets://spill")!) {
                        VStack(spacing: 3) { WidgetPail(tipped: true).frame(width: 32, height: 40); Text("The Spill").font(.system(size: 11, weight: .bold, design: .monospaced)); Text("\(entry.data.links.filter { $0.bucketID == nil }.count)").font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
                    }
                }
            }.containerBackground(for: .widget) { Color(red: 0.91, green: 0.91, blue: 0.87) }
                .foregroundStyle(Color(red: 0.13, green: 0.14, blue: 0.13))
        }.configurationDisplayName("Your buckets").description("Jump into a bucket, The Spill, or save a new link.").supportedFamilies([.systemMedium])
    }
}
@main struct BucketsWidgetBundle: WidgetBundle {
    var body: some Widget { QuickSaveWidget(); LibraryWidget() }
}
