import AVFoundation
@main struct Test {
    static func main() async throws {
        print(Face.all.count, Face.filters)
        precondition(Face.all.allSatisfy { !$0.tags.isEmpty })
        precondition(Face("Georgia-Italic").matches("geo", tags: ["Serif", "Italic"]))
        precondition(!Face("Helvetica").matches("", tags: ["Sans serif", "Italic"]))
        precondition(Face("SnellRoundhand").tags.contains("Script"))
        let legacy = try JSONDecoder().decode(Item.self, from: Data("""
        {"id":"00000000-0000-0000-0000-000000000000","title":"Old","seconds":4}
        """.utf8))
        precondition(legacy.style == nil && legacy.subtitle == nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let detail = Style(font: "Georgia-Italic", points: 76, ink: 0xffcc00, accent: 0xee0044, effect: .retro)
        for (name, style) in Style.presets {
            let original = Item(title: "Summer 2026", seconds: 4, style: style, subtitle: "July in Colorado", subtitleStyle: detail)
            let data = try encoder.encode(original)
            let restored = try JSONDecoder().decode(Item.self, from: data)
            precondition(restored.subtitleStyle?.font == "Georgia-Italic" && restored.style?.font == style.font)
            let roundTrip = try encoder.encode(restored)
            precondition(roundTrip == data)
            let image = try renderCard(restored)
            precondition(image.width == 1920 && image.height == 1080)
            print(name, "passed")
        }
        let all = try clips()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let out = dir.appendingPathComponent("test.mov")
        let full = try await prepare(all, fps: 30, output: out, temp: dir)
        let timeline = Project(items: all, fps: 30)
        precondition(abs(timeline.duration - full.asset.duration.seconds) < 0.05)
        print(all.count, Project.clock(timeline.duration), timeline.estimatedBytes)
        precondition(Project.clock(3599.99) == "01:00:00.0")
        precondition(Project(items: [], fps: 60).estimatedBytes == 0)
        var first = all.first!, last = all.last!
        first.seconds = 1
        last.seconds = 1
        let cardItem = Item(title: "Summer 2026", seconds: 2.4, style: Style.presets[3].1,
                            subtitle: "July in Colorado", subtitleStyle: detail, fadeIn: 0.5, fadeOut: 0.7)
        var timing = cardItem
        timing.seconds = 1
        precondition(!timing.validTiming)
        timing.fadeIn = nil
        precondition(timing.validTiming)
        timing.fadeIn = 0.5
        timing.fadeOut = nil
        precondition(timing.validTiming)
        let file = dir.appendingPathComponent("demo.mymovie.json")
        let original = Project(items: [last, cardItem, first], fps: 30)
        precondition(original.titleDuration == 2.4 && Project.clock(original.duration) == "00:00:04.4")
        precondition(original.estimatedBytes == 5_940_000)
        precondition(Project(items: original.items, fps: 60).estimatedBytes == 8_910_000)
        try original.save(to: file)
        let data = try Data(contentsOf: file)
        let reopened = try Project.read(data)
        precondition(reopened == original && data.count < 10000)
        var changed = reopened
        changed.items.removeFirst()
        changed.items.append(try importClip(last.url!))
        changed.fps = 60
        try changed.save(to: file)
        let updated = try Project.read(Data(contentsOf: file))
        precondition(updated == changed && updated.items.last?.url == last.url)
        let empty = Project(items: [], fps: 60)
        try empty.save(to: file)
        let blank = try Project.read(Data(contentsOf: file))
        precondition(blank == empty)
        print("Project round trip passed", data.count, "bytes")
        let job = try await prepare(reopened.items, fps: reopened.fps, output: out, temp: dir)
        await job.export()
        guard job.status == .completed else { throw job.error ?? Problem("Export failed") }
        let a = AVURLAsset(url: out)
        precondition(abs(a.duration.seconds - 4.4) < 0.04 && !a.tracks(withMediaType: .audio).isEmpty)
        let generator = AVAssetImageGenerator(asset: a)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for frame in [15,32,60,100,117] {
            let image = try generator.copyCGImage(at: CMTime(value: Int64(frame), timescale: 30), actualTime: nil)
            precondition(image.width == 1920 && image.height == 1080)
            if [32,60,100].contains(frame) {
                var pixels = [UInt8](repeating: 0, count: 192 * 108)
                pixels.withUnsafeMutableBytes { p in
                    let c = CGContext(data: p.baseAddress, width: 192, height: 108, bitsPerComponent: 8,
                        bytesPerRow: 192, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
                    c.draw(image, in: CGRect(x: 0, y: 0, width: 192, height: 108))
                }
                print("Frame", frame, "peak", pixels.max()!)
                if frame == 60 {
                    precondition(pixels.max()! > 180 && pixels.filter { $0 < 40 }.count > 15000)
                } else { precondition(pixels.max()! < 90) }
            }
        }
        let destination = dir.appendingPathComponent("final.mov")
        let incomplete = dir.appendingPathComponent("broken.mov")
        try Data("incomplete".utf8).write(to: incomplete)
        do {
            try publishMovie(incomplete, to: destination, expected: job.asset.duration, needsAudio: true)
            fatalError("Accepted incomplete movie")
        } catch is Problem {}
        precondition(!FileManager.default.fileExists(atPath: destination.path))
        try publishMovie(out, to: destination, expected: job.asset.duration, needsAudio: true)
        precondition(AVURLAsset(url: destination).isPlayable)
        let scratch = dir.appendingPathComponent("scratch")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        let partial = dir.appendingPathComponent(".partial.mov")
        let cancelled = try await prepare([all[0]], fps: 30, output: partial, temp: scratch)
        let running = Task { await cancelled.export() }
        for _ in 0..<100 {
            if cancelled.progress > 0 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        cancelled.cancelExport()
        await running.value
        precondition(cancelled.status == .cancelled)
        precondition(cleanupExport(staged: partial, temporaryDirectory: scratch) == nil)
        precondition(!FileManager.default.fileExists(atPath: partial.path))
        precondition(!FileManager.default.fileExists(atPath: scratch.path))
        precondition(FileManager.default.fileExists(atPath: destination.path))
        print("Export and cancellation passed")
    }
}
