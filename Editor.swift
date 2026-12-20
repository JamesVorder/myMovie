import SwiftUI
import AVFoundation

final class AppDelegate: NSObject, NSApplicationDelegate {
    var exportTask: Task<Void, Never>?
    var session: AVAssetExportSession?
    private var quitAfterCleanup = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard exportTask != nil else { return .terminateNow }
        if quitAfterCleanup { return .terminateCancel }
        let alert = NSAlert()
        alert.messageText = "Quit while exporting?"
        alert.informativeText = "Quitting will cancel this export and remove the unfinished movie. Your project and source clips will stay intact."
        alert.addButton(withTitle: "Keep Exporting")
        alert.addButton(withTitle: "Cancel Export and Quit").hasDestructiveAction = true
        let choice = alert.runModal()
        guard exportTask != nil else { return .terminateNow }
        if choice == .alertSecondButtonReturn {
            quitAfterCleanup = true
            cancelExport()
        }
        return .terminateCancel
    }

    func cancelExport() {
        exportTask?.cancel()
        session?.cancelExport()
    }

    func finished(cleanupError: Error?) {
        exportTask = nil
        session = nil
        let quit = quitAfterCleanup
        quitAfterCleanup = false
        if let cleanupError {
            NSAlert(error: cleanupError).runModal()
        }
        if quit { NSApp.terminate(nil) }
    }
}

@main struct MyMovie: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Window("myMovie", id: "editor") { Editor(delegate: delegate) }
    }
}

struct Editor: View {
    let delegate: AppDelegate
    @State private var items = [Item]()
    @State private var selection: UUID?
    @State private var draft: Item?
    @State private var position = 0
    @State private var fps: Int32 = 30
    @State private var message = "Opening workspace…"
    @State private var busy = false
    @State private var progress: Double?
    @State private var projectURL: URL?
    @State private var saved: Project?
    @State private var ready = false
    @State private var missing = Set<UUID>()
    var project: Project { Project(items: items, fps: fps) }
    var index: Int? { items.firstIndex { $0.id == selection } }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button("Open project…", action: openProject).keyboardShortcut("o")
                Button("Save") { saveProject(false) }.keyboardShortcut("s")
                Button("Save As…") { saveProject(true) }.keyboardShortcut("s", modifiers: [.command, .shift])
                Text((projectURL?.lastPathComponent ?? "Untitled") + (saved == project ? "" : " •"))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Add clips…") { chooseClips() }.keyboardShortcut("i")
            }.disabled(!ready || busy)
            if !items.isEmpty {
                MovieSummary(project: project, missing: missing.count)
            }
            HStack {
                Text("Timeline").font(.title.bold())
                Spacer()
                Menu("Sort clips") {
                    Button("Oldest first") { sort(false) }
                    Button("Newest first") { sort(true) }
                }.fixedSize().disabled(items.isEmpty)
                Menu("Add title") {
                    Button("At start") { add(0) }
                    if let i = index {
                        Button("Before selection") { add(i) }
                        Button("After selection") { add(i + 1) }
                    }
                    Button("At end") { add(items.count) }
                }.fixedSize()
            }.disabled(busy || !ready)
            List(selection: $selection) {
                ForEach(items) { item in
                    HStack {
                        Image(systemName: item.url == nil ? "textformat" : "film")
                            .foregroundStyle(item.url == nil ? Color.orange : Color.secondary)
                        if missing.contains(item.id) { Text("Missing").foregroundStyle(.red) }
                        Text(item.title).lineLimit(1).help(item.url?.path ?? item.title)
                        Spacer()
                        if item.url == nil {
                            Button { editCard(item.id) } label: {
                                Label("Edit", systemImage: "pencil")
                            }.buttonStyle(.borderless).help("Edit title card")
                        }
                        if let date = item.date { Text(date.formatted()).foregroundStyle(.secondary) }
                        Text(String(format: "%.1f s", item.seconds)).monospacedDigit().frame(width: 80, alignment: .trailing)
                    }.padding(.vertical, 4).tag(item.id)
                }.onMove { from, to in items.move(fromOffsets: from, toOffset: to) }
            }
            .overlay {
                if ready && items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "film.stack").font(.largeTitle).foregroundStyle(.secondary)
                        Text("Start your movie").font(.title2.bold())
                        Text("Choose clips to arrange by recording date, or open a saved project.")
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("Add clips…") { chooseClips() }.buttonStyle(.borderedProminent)
                            Button("Open project…", action: openProject)
                        }
                    }
                }
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let id = ids.first, items.contains(where: { $0.id == id && $0.url == nil }) {
                    Button("Edit title card…") { editCard(id) }
                }
            } primaryAction: { ids in
                if let id = ids.first { editCard(id) }
            }
            .disabled(busy)
            HStack {
                if !items.isEmpty { Text("Drag rows to reorder").foregroundStyle(.secondary) }
                Spacer()
                if let i = index {
                    Button("↑") { items.swapAt(i, i-1) }.disabled(i == 0)
                    Button("↓") { items.swapAt(i, i+1) }.disabled(i+1 == items.count)
                    if let url = items[i].url {
                        if missing.contains(items[i].id) {
                            Button("Replace…") { chooseClips(replacing: i) }
                        } else {
                            Button("Open clip") { NSWorkspace.shared.open(url) }
                        }
                        Button("Remove clip") { selection = nil; items.remove(at: i) }
                            .help("Remove from this timeline only")
                    } else {
                        Button("Edit title") { editCard(items[i].id) }
                        Button("Remove title") { selection = nil; items.remove(at: i) }
                    }
                }
            }.disabled(busy)
            Divider()
            if busy {
                VStack(spacing: 10) {
                    HStack {
                        Text(message).font(.headline)
                        Spacer()
                        if let progress {
                            Text(progress, format: .percent.precision(.fractionLength(1)))
                                .font(.title3.bold()).monospacedDigit()
                        }
                        Button("Cancel export") { delegate.cancelExport() }
                    }
                    ProgressView(value: progress, total: 1)
                        .progressViewStyle(.linear).controlSize(.large)
                        .accessibilityLabel(message)
                }.padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            } else {
                HStack {
                    Text(message).textSelection(.enabled)
                    Spacer()
                    Picker("1080p", selection: $fps) {
                        Text("30 fps").tag(Int32(30))
                        Text("60 fps").tag(Int32(60))
                    }.fixedSize()
                    Button("Export movie…", action: exportMovie).buttonStyle(.borderedProminent).disabled(items.isEmpty || !missing.isEmpty)
                }
            }
        }
        .padding(20).frame(minWidth: 740, minHeight: 520)
        .task {
            guard !ready else { return }
            do {
                let restored = try Project.restore(from: .standard)
                items = restored.items
                fps = restored.fps
                if items.isEmpty { saved = restored }
                message = items.isEmpty ? "" : "Save a project to keep a named copy"
            } catch { message = error.localizedDescription }
            ready = true
            refreshMissing()
        }
        .onChange(of: project) { _, value in
            guard ready else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: "workspace")
            refreshMissing()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshMissing()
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

    func refreshMissing() {
        missing = Set(items.filter { item in
            guard let url = item.url else { return false }
            return !FileManager.default.isReadableFile(atPath: url.path)
        }.map(\.id))
    }

    func chooseClips(replacing index: Int? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.quickTimeMovie, .mpeg4Movie, .movie]
        panel.allowsMultipleSelection = index == nil
        guard panel.runModal() == .OK else { return }
        do {
            let new = try panel.urls.map(importClip).sorted { ($0.date!, $0.title) < ($1.date!, $1.title) }
            guard let first = new.first else { return }
            if let index { items[index] = first }
            else { items.insert(contentsOf: new, at: self.index.map { $0 + 1 } ?? items.count) }
            selection = first.id
            message = index == nil ? "Added \(new.count) clip(s)" : "Replaced clip"
        } catch { message = error.localizedDescription }
    }

    @discardableResult
    func saveProject(_ asCopy: Bool) -> Bool {
        var destination = projectURL
        if asCopy || destination == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "My Movie.mymovie.json"
            guard panel.runModal() == .OK else { return false }
            destination = panel.url
        }
        guard let url = destination else { return false }
        do {
            try project.save(to: url)
            saved = project
            projectURL = url
            message = "Saved \(url.lastPathComponent)"
            return true
        } catch { message = error.localizedDescription; return false }
    }

    func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let next = try Project.read(Data(contentsOf: url))
            if saved != project && next != project {
                let alert = NSAlert()
                alert.messageText = "Save the current timeline before opening another project?"
                alert.addButton(withTitle: "Save")
                alert.addButton(withTitle: "Cancel")
                alert.addButton(withTitle: "Discard Changes")
                switch alert.runModal() {
                case .alertFirstButtonReturn:
                    guard saveProject(false), projectURL != url else { return }
                case .alertThirdButtonReturn: break
                default: return
                }
            }
            items = next.items
            fps = next.fps
            selection = nil
            saved = next
            projectURL = url
            refreshMissing()
            message = missing.isEmpty ? "Project opened" : "Select missing clips to replace or remove them"
        } catch { message = error.localizedDescription }
    }

    func editCard(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id && $0.url == nil }) else { return }
        selection = id
        position = i
        draft = items[i]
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
        let name = projectURL?.deletingPathExtension().lastPathComponent ?? "My Movie"
        panel.nameFieldStringValue = (name.hasSuffix(".mymovie") ? String(name.dropLast(8)) : name) + ".mov"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            message = "Choose a new filename to keep the existing file intact."
            return
        }
        busy = true
        message = "Preparing movie…"
        progress = nil
        delegate.exportTask = Task { @MainActor in
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let staged = url.deletingLastPathComponent().appendingPathComponent(".myMovie-\(UUID().uuidString).mov")
            defer {
                busy = false
                let failure = cleanupExport(staged: staged, temporaryDirectory: dir)
                delegate.finished(cleanupError: failure)
            }
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: false)
                let session = try await prepare(items, fps: fps, output: staged, temp: dir)
                try Task.checkCancellation()
                delegate.session = session
                message = "Exporting " + url.lastPathComponent
                progress = 0
                let monitor = Task { @MainActor in
                    while !Task.isCancelled {
                        progress = Double(session.progress)
                        try? await Task.sleep(nanoseconds: 500_000_000)
                    }
                }
                await session.export()
                monitor.cancel()
                try Task.checkCancellation()
                if session.status == .completed {
                    message = "Checking movie playback…"
                    progress = nil
                    await Task.yield()
                    try Task.checkCancellation()
                    try publishMovie(staged, to: url, expected: session.asset.duration,
                                     needsAudio: !session.asset.tracks(withMediaType: .audio).isEmpty)
                    message = "Saved \(url.lastPathComponent)"
                    if let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                        message += " · " + ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                    }
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } else if session.status == .cancelled { message = "Cancelled" }
                else { throw session.error ?? Problem("Export failed") }
            } catch is CancellationError { message = "Cancelled" }
            catch { message = error.localizedDescription }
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

    @State private var playback: Date?

    private func fade(_ label: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Toggle(label, isOn: Binding(get: { value.wrappedValue != nil }, set: { enabled in
                value.wrappedValue = enabled ? min(0.5, floor(item.seconds * 4) / 10) : nil
            }))
            if let seconds = value.wrappedValue {
                Stepper(String(format: "%.1f s", seconds), value: Binding(
                    get: { value.wrappedValue ?? 0.5 },
                    set: { value.wrappedValue = ($0 * 10).rounded() / 10 }),
                    in: 0.1...10, step: 0.1).monospacedDigit()
            }
        }.fixedSize()
    }

    private func opacity(at date: Date) -> Double {
        guard let playback else { return 1 }
        let t = max(0, date.timeIntervalSince(playback))
        if let start = item.fadeIn, t < start { return t / start }
        if let end = item.fadeOut { return max(0, min(1, (item.seconds - t) / end)) }
        return 1
    }

    private var timing: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Total duration")
                Slider(value: Binding(get: { item.seconds }, set: { item.seconds = ($0 * 10).rounded() / 10 }),
                       in: 0.5...120, step: 0.1)
                Stepper(String(format: "%.1f s", item.seconds), value: Binding(
                    get: { item.seconds }, set: { item.seconds = ($0 * 10).rounded() / 10 }),
                    in: 0.5...120, step: 0.1).fixedSize().monospacedDigit()
            }
            HStack {
                fade("Fade in", $item.fadeIn)
                Spacer()
                fade("Fade out", $item.fadeOut)
                Spacer()
                if item.validTiming {
                    Text(String(format: "%.1f s fully visible", item.hold)).foregroundStyle(.secondary)
                } else {
                    Text("Shorten fades").foregroundStyle(.red)
                }
            }
        }
        .onChange(of: item) { playback = nil }
    }

    var body: some View {
        let empty = item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let image = preview(empty: empty)
        let active = editingSubtitle ? $subtitleStyle : $style
        VStack(spacing: 16) {
            HStack {
                Text("Title card").font(.title2.bold())
                Spacer()
                Button(playback == nil ? "Preview timing" : "Stop preview") {
                    playback = playback == nil ? Date() : nil
                }.disabled(!item.validTiming || image == nil)
            }
            ScrollView {
                VStack(spacing: 14) {
                    timing
                    if let image {
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: playback == nil)) { tick in
                            Image(decorative: image, scale: 1).resizable().frame(width: 560, height: 315)
                                .opacity(opacity(at: tick.date)).background(.black)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .task(id: playback) {
                            guard playback != nil else { return }
                            do {
                                try await Task.sleep(for: .seconds(item.seconds))
                                playback = nil
                            } catch { return }
                        }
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
                }.buttonStyle(.borderedProminent).disabled(empty || image == nil || !item.validTiming)
            }
        }.frame(width: 590, height: min(680, (NSScreen.main?.visibleFrame.height ?? 800) - 130)).padding(20)
    }
}

struct MovieSummary: View {
    let project: Project
    let missing: Int

    func stat(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }
    }

    var body: some View {
        let titles = project.items.filter { $0.url == nil }.count
        let estimate = ByteCountFormatter.string(fromByteCount: project.estimatedBytes, countStyle: .file)
        HStack {
            stat("Total runtime", Project.clock(project.duration))
            Spacer()
            stat("Clips · \(project.items.count - titles)", Project.clock(project.duration - project.titleDuration))
            Spacer()
            stat("Title cards · \(titles)", Project.clock(project.titleDuration))
            Spacer()
            stat("MOV · 1080p", "\(project.fps) fps")
            Spacer()
            stat("Estimated size", "≈ \(estimate)")
                .help("Based on sample exports. Motion, detail and static titles affect the final size.")
            if missing > 0 {
                Text("\(missing) missing").foregroundStyle(.red).help("Totals include missing clips.")
            }
        }.padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}
