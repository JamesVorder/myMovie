import AVFoundation
@main struct Test {
    static func main() async throws {
        let all = try clips()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let out = dir.appendingPathComponent("test.mov")
        let full = try await prepare(all, fps: 30, output: out, temp: dir)
        print(all.count, full.asset.duration.seconds)
        var first = all.first!, last = all.last!
        first.seconds = 1
        last.seconds = 1
        let job = try await prepare([last, Item(title: "Summer 2026", seconds: 2), first],
                                    fps: 30, output: out, temp: dir)
        await job.export()
        guard job.status == .completed else { throw job.error ?? Problem("Export failed") }
        let a = AVURLAsset(url: out)
        precondition(abs(a.duration.seconds - 4) < 0.1 && !a.tracks(withMediaType: .audio).isEmpty)
        let generator = AVAssetImageGenerator(asset: a)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        for frame in [15,60,105] {
            let image = try generator.copyCGImage(at: CMTime(value: Int64(frame), timescale: 30), actualTime: nil)
            precondition(image.width == 1920 && image.height == 1080)
            if frame == 60 {
                var pixels = [UInt8](repeating: 0, count: 192 * 108)
                pixels.withUnsafeMutableBytes { p in
                    let c = CGContext(data: p.baseAddress, width: 192, height: 108, bitsPerComponent: 8,
                        bytesPerRow: 192, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
                    c.draw(image, in: CGRect(x: 0, y: 0, width: 192, height: 108))
                }
                precondition(pixels.max()! > 180 && pixels.filter { $0 < 20 }.count > 18000)
            }
        }
        print("Export passed")
    }
}
