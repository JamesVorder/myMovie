import SwiftUI

struct Face: Identifiable {
    let id: String
    let name: String
    let tags: [String]

    init(_ id: String) {
        self.id = id
        let font = NSFont(name: id, size: 20) ?? NSFont.systemFont(ofSize: 20, weight: .semibold)
        name = id == "System" ? id : font.displayName ?? id
        let traits = font.fontDescriptor.symbolicTraits
        let family = (font.familyName ?? id).lowercased()
        func matches(_ terms: String...) -> Bool { terms.contains { family.contains($0) } }
        var labels = [String]()
        // The high four bits encode the OpenType family class.
        let category = (traits.rawValue >> 28) & 15
        if matches("script", "handwriting", "chancery", "roundhand", "brush", "snell", "zapfino", "noteworthy", "savoye", "bradley", "signpainter", "trattatello") || category == 10 {
            labels.append("Script")
        } else if category == 12 || matches("symbol", "dingbat", "emoji", "webdings", "wingdings") {
            labels.append("Symbols")
        } else if category == 9 || matches("papyrus", "chalkduster", "copperplate", "phosphate", "herculanum", "party let") {
            labels.append("Display")
        } else if id == "System" || category == 8 || matches("sans", "helvetica", "avenir", "arial", "futura", "verdana", "tahoma", "gothic") {
            labels.append("Sans serif")
        } else if [1,2,3,4,5,7].contains(category) || matches("serif", "georgia", "baskerville", "times", "palatino", "didot", "garamond", "courier") {
            labels.append("Serif")
        }
        if traits.contains(.monoSpace) || matches("mono", "courier", "menlo", "monaco") { labels.append("Monospace") }
        if labels.isEmpty { labels.append("Other") }
        if traits.contains(.bold) { labels.append("Bold") }
        if traits.contains(.italic) { labels.append("Italic") }
        if traits.contains(.condensed) { labels.append("Condensed") }
        tags = labels
    }

    static let all = (["System"] + NSFontManager.shared.availableFonts.sorted()).map(Face.init)
    static let filters = Set(all.flatMap(\.tags)).sorted()

    func matches(_ query: String, tags selected: Set<String>) -> Bool {
        selected.isSubset(of: tags) && (query.isEmpty || name.localizedCaseInsensitiveContains(query)
            || id.localizedCaseInsensitiveContains(query))
    }
}

struct FontBrowser: View {
    @Binding var font: String
    @State private var open = false
    @State private var query = ""
    @State private var tags = Set<String>()

    var body: some View {
        Button {
            open = true
        } label: {
            HStack {
                Text(Face(font).name).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
            }
        }.popover(isPresented: $open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Search fonts", text: $query).textFieldStyle(.roundedBorder)
                    Button("Clear") { tags.removeAll(); query = "" }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 98))], spacing: 6) {
                    ForEach(Face.filters, id: \.self) { tag in
                        Toggle(tag, isOn: Binding(get: { tags.contains(tag) }, set: { on in
                            if on { tags.insert(tag) } else { tags.remove(tag) }
                        })).toggleStyle(.button)
                    }
                }
                let results = Face.all.filter { $0.matches(query, tags: tags) }
                Text("\(results.count) fonts · Match all selected tags").foregroundStyle(.secondary)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(results) { face in
                                Button {
                                    font = face.id
                                    open = false
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(face.name).font(face.id == "System" ? .system(size: 22, weight: .semibold) : .custom(face.id, size: 22))
                                            Text(face.name + "   ·   " + face.tags.joined(separator: " · "))
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if face.id == font { Image(systemName: "checkmark") }
                                    }.padding(8).contentShape(Rectangle())
                                        .background(face.id == font ? Color.accentColor.opacity(0.15) : .clear)
                                }.buttonStyle(.plain).id(face.id)
                                Divider()
                            }
                        }
                    }.onAppear { proxy.scrollTo(font, anchor: .center) }
                }
            }.padding(16).frame(width: 474, height: 480)
        }
    }
}
