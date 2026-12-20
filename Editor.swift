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
    let save: (Item) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Title card").font(.title2.bold())
            TextField("Enter title", text: $item.title, axis: .vertical)
                .textFieldStyle(.plain).multilineTextAlignment(.center).font(.title)
                .foregroundStyle(.white).padding().frame(width: 440, height: 248).background(.black)
            HStack {
                Stepper("\(Int(item.seconds)) seconds", value: $item.seconds, in: 1...30)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(item) }.buttonStyle(.borderedProminent)
                    .disabled(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24)
    }
}
