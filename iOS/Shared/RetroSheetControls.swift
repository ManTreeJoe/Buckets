import SwiftUI
import AudioToolbox

struct RetroSheetTheme {
    private func adaptive(_ light: UIColor, _ dark: UIColor) -> Color { Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light }) }
    var ink: Color { adaptive(UIColor(red: 0.13, green: 0.14, blue: 0.13, alpha: 1), UIColor(red: 0.91, green: 0.91, blue: 0.87, alpha: 1)) }
    var paper: Color { adaptive(UIColor(red: 0.97, green: 0.97, blue: 0.93, alpha: 1), UIColor(red: 0.16, green: 0.18, blue: 0.18, alpha: 1)) }
    var background: Color { adaptive(UIColor(red: 0.91, green: 0.91, blue: 0.87, alpha: 1), UIColor(red: 0.09, green: 0.10, blue: 0.105, alpha: 1)) }
    var edge: Color { adaptive(UIColor(red: 0.23, green: 0.25, blue: 0.23, alpha: 1), UIColor(red: 0.37, green: 0.41, blue: 0.40, alpha: 1)) }
    var shadow: Color { Color(red: 0.045, green: 0.055, blue: 0.05) }
    var keyFace: Color { adaptive(UIColor(red: 0.97, green: 0.97, blue: 0.93, alpha: 1), UIColor(red: 0.23, green: 0.26, blue: 0.25, alpha: 1)) }
    var keyHighlight: Color { adaptive(UIColor(white: 1, alpha: 0.8), UIColor(white: 1, alpha: 0.18)) }
    var green: Color { Color(red: 0.22, green: 0.55, blue: 0.34) }

}
struct RetroSheetPanel<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    private let theme = RetroSheetTheme()
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased()).font(.system(.caption, design: .monospaced, weight: .bold)).tracking(1)
            VStack(alignment: .leading, spacing: 14) { content }
                .font(.system(.subheadline, design: .monospaced))
                .padding(15).frame(maxWidth: .infinity, alignment: .leading)
                .background { RoundedRectangle(cornerRadius: 6).fill(theme.shadow).offset(x: 3, y: 3); RoundedRectangle(cornerRadius: 6).fill(theme.paper) }
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.edge, lineWidth: 1.5))
        }.foregroundStyle(theme.ink)
    }
}
struct RetroSheetSaveStyle: ButtonStyle {
    private let theme = RetroSheetTheme()
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(.headline, design: .monospaced, weight: .bold))
            .foregroundStyle(Color(red: 0.10, green: 0.14, blue: 0.10))
            .frame(maxWidth: .infinity).padding(.vertical, 15)
            .background(theme.green, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.edge, lineWidth: 1.5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(.white.opacity(0.3), lineWidth: 1).padding(3))
            .offset(y: configuration.isPressed ? 3 : 0)
            .background(RoundedRectangle(cornerRadius: 7).fill(theme.shadow).offset(y: 4))
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { MechanicalClick.play(); UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            }
    }
}
struct RetroSheetHeader: View {
    var title: String
    var closeTitle = "Cancel"
    var close: () -> Void
    private let theme = RetroSheetTheme()
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(.title2, design: .monospaced, weight: .black)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(closeTitle, action: close).font(.system(.caption, design: .monospaced, weight: .bold)).padding(.horizontal, 12).padding(.vertical, 10)
                .background(theme.paper, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.edge, lineWidth: 1))
                .buttonStyle(.plain)
        }.foregroundStyle(theme.ink).padding(20).background(theme.background)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.edge).frame(height: 1.5) }
    }
}

// A bundled mechanical key sound uses system-sound playback and respects silent mode.
enum MechanicalClick {
    private static let sound: SystemSoundID = {
        var id: SystemSoundID = 0
        if let url = Bundle.main.url(forResource: "CassetteClick", withExtension: "wav") { AudioServicesCreateSystemSoundID(url as CFURL, &id) }
        return id
    }()
    static func play() { if sound != 0 { AudioServicesPlaySystemSound(sound) } }
}

struct RetroBucketPicker: View {
    let buckets: [Bucket]
    @Binding var selection: UUID?
    var rootTitle = "The Spill — organize later"
    @State private var isOpen = false
    @State private var expanded: Set<UUID> = []
    private let theme = RetroSheetTheme()
    private var rows: [(bucket: Bucket, depth: Int)] {
        var result: [(Bucket, Int)] = []
        var visited: Set<UUID> = []
        func appendChildren(_ parent: UUID?, depth: Int) {
            for bucket in buckets where bucket.parentID == parent && !visited.contains(bucket.id) {
                visited.insert(bucket.id)
                result.append((bucket, depth))
                if expanded.contains(bucket.id) { appendChildren(bucket.id, depth: depth + 1) }
            }
        }
        appendChildren(nil, depth: 0)
        return result
    }
    private func revealSelection() {
        var parent = buckets.first { $0.id == selection }?.parentID
        var visited: Set<UUID> = []
        while let id = parent, visited.insert(id).inserted {
            expanded.insert(id)
            parent = buckets.first { $0.id == id }?.parentID
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            Button {
                revealSelection()
                withAnimation(.easeInOut(duration: 0.18)) { isOpen.toggle() }
                MechanicalClick.play()
            } label: {
                HStack {
                    Image(systemName: "folder")
                    Text(buckets.first { $0.id == selection }?.name ?? rootTitle).multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                }.padding(13).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Destination: \(buckets.first { $0.id == selection }?.name ?? rootTitle)")
            if isOpen {
                Rectangle().fill(theme.ink.opacity(0.5)).frame(height: 1)
                ScrollView {
                    VStack(spacing: 0) {
                        Button { selection = nil } label: {
                            HStack { Image(systemName: "tray"); Text(rootTitle); Spacer(); if selection == nil { Image(systemName: "checkmark") } }.padding(13).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        ForEach(rows, id: \.bucket.id) { row in
                            let hasChildren = buckets.contains { $0.parentID == row.bucket.id }
                            HStack(spacing: 0) {
                                Button {
                                    selection = row.bucket.id
                                    if hasChildren { withAnimation(.easeInOut(duration: 0.18)) { expanded.insert(row.bucket.id) } }
                                    UISelectionFeedbackGenerator().selectionChanged()
                                } label: {
                                    HStack(spacing: 9) {
                                        Image(systemName: expanded.contains(row.bucket.id) ? "folder.fill" : "folder")
                                        Text(row.bucket.name).multilineTextAlignment(.leading)
                                        Spacer()
                                        if selection == row.bucket.id { Image(systemName: "checkmark").foregroundStyle(theme.green) }
                                    }.padding(.leading, 13 + CGFloat(row.depth) * 18).padding(.vertical, 13).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityAddTraits(selection == row.bucket.id ? .isSelected : [])
                                if hasChildren {
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            if expanded.contains(row.bucket.id) { expanded.remove(row.bucket.id) } else { expanded.insert(row.bucket.id) }
                                        }
                                    } label: { Image(systemName: expanded.contains(row.bucket.id) ? "chevron.down" : "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle()) }
                                    .buttonStyle(.plain).accessibilityLabel("\(expanded.contains(row.bucket.id) ? "Collapse" : "Expand") \(row.bucket.name)")
                                } else { Color.clear.frame(width: 13) }
                            }.background(selection == row.bucket.id ? theme.green.opacity(0.13) : Color.clear)
                            Rectangle().fill(theme.ink.opacity(0.12)).frame(height: 1)
                        }
                    }
                }.frame(maxHeight: 280)
                Button("Done") { withAnimation { isOpen = false } }
                    .font(.system(.caption, design: .monospaced, weight: .bold)).frame(maxWidth: .infinity).padding(12)
                    .background(theme.ink.opacity(0.08)).buttonStyle(.plain)
            }
        }.font(.system(.subheadline, design: .monospaced, weight: .semibold))
            .foregroundStyle(theme.ink).background(theme.paper)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(theme.edge, lineWidth: 1.5))
    }
}
