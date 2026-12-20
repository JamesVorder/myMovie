import SwiftUI
import AVFoundation

@main struct MyMovie: App {
    var body: some Scene {
        Window("myMovie", id: "editor") { Editor() }
    }
}

struct Editor: View {
    @State private var items = [Item]()
    @State private var selection: UUID?
    @State private var draft: Item?
    @State private var position = 0
    @State private var fps: Int32 = 30
    @State private var message = "Reading recording dates…"
    @State private var busy = false
    @State private var job: AVAssetExportSession?
    @State private var progress = 0.0
    var index: Int? { items.firstIndex { $0.id == selection } }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Timeline").font(.title.bold())
                Text("\(items.count) items · \(Int(items.reduce(0) { $0 + $1.seconds }) / 60) min")
                    .foregroundStyle(.secondary)
                Spacer()
                Menu("Sort clips") {
                    Button("Oldest first") { sort(false) }
                    Button("Newest first") { sort(true) }
                }.fixedSize()
                Menu("Add title") {
                    Button("At start") { add(0) }
                    if let i = index {
                        Button("Before selection") { add(i) }
                        Button("After selection") { add(i + 1) }
                    }
                    Button("At end") { add(items.count) }
                }.fixedSize()
            }.disabled(busy || items.isEmpty)
            List(selection: $selection) {
                ForEach(items) { item in
                    HStack {
                        Image(systemName: item.url == nil ? "textformat" : "film")
                            .foregroundStyle(item.url == nil ? Color.orange : Color.secondary)
                        Text(item.title).lineLimit(1)
                        Spacer()
                        if let date = item.date { Text(date.formatted()).foregroundStyle(.secondary) }
                        Text(String(format: "%.1f s", item.seconds)).monospacedDigit().frame(width: 80, alignment: .trailing)
                    }.padding(.vertical, 4).tag(item.id)
                }.onMove { from, to in items.move(fromOffsets: from, toOffset: to) }
            }.disabled(busy)
            HStack {
                Text("Drag rows to reorder").foregroundStyle(.secondary)
                Spacer()
                if let i = index {
                    Button("↑") { items.swapAt(i, i-1) }.disabled(i == 0)
                    Button("↓") { items.swapAt(i, i+1) }.disabled(i+1 == items.count)
                    if let url = items[i].url {
                        Button("Open clip") { NSWorkspace.shared.open(url) }
                    } else {
                        Button("Edit title") { position = i; draft = items[i] }
                        Button("Remove title") { selection = nil; items.remove(at: i) }
                    }
                }
            }.disabled(busy)
            Divider()
            HStack {
                Text(message).textSelection(.enabled)
                Spacer()
                if busy {
                    ProgressView(value: progress).frame(width: 140)
                    Button("Cancel") { job?.cancelExport() }.disabled(job == nil)
                } else {
                    Picker("1080p", selection: $fps) {
                        Text("30 fps").tag(Int32(30))
                        Text("60 fps").tag(Int32(60))
                    }.fixedSize()
                    Button("Export movie…", action: exportMovie).buttonStyle(.borderedProminent).disabled(items.isEmpty)
                }
            }
        }
        .padding(20).frame(minWidth: 740, minHeight: 520)
        .task {
            guard items.isEmpty else { return }
            do {
                let source = try await Task.detached { try clips() }.value
                if let data = UserDefaults.standard.data(forKey: "timeline"),
                   let saved = try? JSONDecoder().decode([Item].self, from: data),
                   Set(saved.compactMap(\.url)) == Set(source.compactMap(\.url)) {
                    items = saved
                } else { items = source }
                message = "Timeline saves automatically"
            } catch { message = error.localizedDescription }
        }
        .onChange(of: try? JSONEncoder().encode(items)) { data in
            if !items.isEmpty { UserDefaults.standard.set(data, forKey: "timeline") }
        }
        .sheet(item: $draft) { item in
            CardForm(item: item) { edited in
                if items.indices.contains(position), items[position].id == edited.id { items[position] = edited }
                else { items.insert(edited, at: position) }
                selection = edited.id
                draft = nil
            }
        }
    }

    func add(_ at: Int) {
        position = at
        draft = Item(title: "", seconds: 4)
    }

    func sort(_ reverse: Bool) {
        var ordered = items.filter { $0.url != nil }.sorted { ($0.date!, $0.title) < ($1.date!, $1.title) }
        if reverse { ordered.reverse() }
        var iterator = ordered.makeIterator()
        items = items.map { $0.url == nil ? $0 : iterator.next()! }
    }

    func exportMovie() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.quickTimeMovie]
        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = "My Movie.mov"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.deletingLastPathComponent().resolvingSymlinksInPath().path != folder.resolvingSymlinksInPath().path,
              !FileManager.default.fileExists(atPath: url.path) else {
            message = "Choose a new filename outside the source folder."
            return
        }
        busy = true
        message = "Preparing movie…"
        progress = 0
        Task { @MainActor in
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? fm.removeItem(at: dir); busy = false; job = nil }
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: false)
                let session = try await prepare(items, fps: fps, output: url, temp: dir)
                job = session
                message = "Exporting…"
                let monitor = Task { @MainActor in
                    while !Task.isCancelled {
                        progress = Double(session.progress)
                        message = "Exporting \(Int(progress * 100))%"
                        try? await Task.sleep(nanoseconds: 500_000_000)
                    }
                }
                await session.export()
                monitor.cancel()
                if session.status == .completed {
                    message = "Saved \(url.lastPathComponent)"
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } else if session.status == .cancelled { message = "Cancelled" }
                else { throw session.error ?? Problem("Export failed") }
            } catch { message = error.localizedDescription }
        }
    }
}

struct CardForm: View {
    @Environment(\.dismiss) var dismiss
    @State var item: Item
    @State private var style: Style
    @State private var subtitleStyle: Style
    @State private var editingSubtitle = false
    @FocusState private var focusedSubtitle: Bool?
    let save: (Item) -> Void

    init(item: Item, save: @escaping (Item) -> Void) {
        _item = State(initialValue: item)
        let initial = item.style ?? Style()
        _style = State(initialValue: initial)
        _subtitleStyle = State(initialValue: item.subtitleStyle ?? initial.defaultSubtitle)
        self.save = save
    }

    func color(_ target: Binding<Style>, _ key: WritableKeyPath<Style, Int>) -> Binding<Color> {
        Binding(get: { Color(nsColor: rgb(target.wrappedValue[keyPath: key])) }, set: { value in
            guard let c = NSColor(value).usingColorSpace(.sRGB) else { return }
            func byte(_ v: CGFloat) -> Int { Int((255 * min(1, max(0, v))).rounded()) }
            target.wrappedValue[keyPath: key] = byte(c.redComponent) << 16 | byte(c.greenComponent) << 8 | byte(c.blueComponent)
        })
    }

    private func preview(empty: Bool) -> CGImage? {
        var copy = item
        copy.style = style
        copy.subtitleStyle = subtitleStyle
        if empty { copy.title = "Your title" }
        return try? renderCard(copy)
    }

    var body: some View {
        let empty = item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let image = preview(empty: empty)
        let active = editingSubtitle ? $subtitleStyle : $style
        VStack(spacing: 16) {
            HStack {
                Text("Title card").font(.title2.bold())
                Spacer()
                Stepper("\(Int(item.seconds)) seconds", value: $item.seconds, in: 1...30).fixedSize()
            }
            ScrollView {
                VStack(spacing: 14) {
                    if let image {
                        Image(decorative: image, scale: 1).resizable().frame(width: 560, height: 315)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else { Text("Please shorten the title").frame(height: 315) }
                    TextField("Enter title", text: $item.title, axis: .vertical)
                        .lineLimit(1...4).textFieldStyle(.roundedBorder).font(.title3)
                        .focused($focusedSubtitle, equals: false)
                    TextField("Subtitle (optional)", text: Binding(
                        get: { item.subtitle ?? "" },
                        set: { item.subtitle = $0.isEmpty ? nil : $0 }), axis: .vertical)
                        .lineLimit(1...3).textFieldStyle(.roundedBorder)
                        .focused($focusedSubtitle, equals: true)
                    Picker("Format", selection: $editingSubtitle) {
                        Text("Title").tag(false)
                        Text("Subtitle").tag(true)
                    }.pickerStyle(.segmented)
                        .onChange(of: focusedSubtitle) { _, field in
                            if let field { editingSubtitle = field }
                        }
                        .onChange(of: editingSubtitle) { _, selected in
                            if focusedSubtitle != selected { focusedSubtitle = nil }
                        }
                    HStack {
                        ForEach(Style.presets.indices, id: \.self) { i in
                            let preset = Style.presets[i]
                            Button {
                                if editingSubtitle {
                                    subtitleStyle = preset.1.defaultSubtitle
                                    subtitleStyle.font = preset.1.font
                                    subtitleStyle.effect = preset.1.effect
                                    subtitleStyle.accent = preset.1.accent
                                } else {
                                    style = preset.1
                                }
                            } label: {
                                Text(preset.0).font(.custom(preset.1.font, size: 15))
                                    .foregroundStyle(Color(nsColor: rgb(preset.1.ink)))
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(Color(nsColor: rgb(preset.1.background)), in: RoundedRectangle(cornerRadius: 7))
                            }.buttonStyle(.plain)
                        }
                    }
                    HStack {
                        FontBrowser(font: active.font).frame(width: 260)
                        Slider(value: active.points, in: 24...280, step: 2) { Text("Size") }
                        Text("\(Int(active.wrappedValue.points))").monospacedDigit()
                    }
                    Picker("Effect", selection: active.effect) {
                        ForEach(Effect.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    HStack {
                        ColorPicker("Text", selection: color(active, \.ink), supportsOpacity: false)
                        ColorPicker("Effect", selection: color(active, \.accent), supportsOpacity: false).disabled(active.wrappedValue.effect == .plain)
                        Spacer()
                        ColorPicker("Background", selection: color($style, \.background), supportsOpacity: false)
                        Toggle("Gradient", isOn: $style.gradient)
                        ColorPicker("End", selection: color($style, \.end), supportsOpacity: false).disabled(!style.gradient)
                    }
                }.padding(4)
            }
            HStack {
                Text("Both lines shrink to fit.").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    var result = item
                    result.style = style
                    result.subtitleStyle = subtitleStyle
                    save(result)
                }.buttonStyle(.borderedProminent).disabled(empty || image == nil)
            }
        }.frame(width: 590, height: min(680, (NSScreen.main?.visibleFrame.height ?? 800) - 130)).padding(20)
    }
}
