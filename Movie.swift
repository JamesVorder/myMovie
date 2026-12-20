import AppKit
import AVFoundation

let folder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Desktop/July 25 2025 -July 25 2026 Videos")

struct Item: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var seconds: Double
    var url: URL?
    var date: Date?
    var style: Style?
    var subtitle: String?
    var subtitleStyle: Style?
    var fadeIn: Double?
    var fadeOut: Double?

    var hold: Double { seconds - (fadeIn ?? 0) - (fadeOut ?? 0) }
    var validTiming: Bool {
        (0.5...120).contains(seconds) && hold >= 0.09999 &&
            [fadeIn, fadeOut].compactMap { $0 }.allSatisfy { (0.1...10).contains($0) }
    }
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func clips() throws -> [Item] {
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    let items = try files.filter { $0.pathExtension.lowercased() == "mov" }.map(importClip)
    guard !items.isEmpty else { throw Problem("No MOV files in \(folder.path)") }
    return items.sorted { ($0.date!, $0.title) < ($1.date!, $1.title) }
}

let size = CGSize(width: 1920, height: 1080)

func card(_ item: Item, at url: URL) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1920, AVVideoHeightKey: 1080])
    let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
        sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                      kCVPixelBufferWidthKey as String: 1920, kCVPixelBufferHeightKey as String: 1080])
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? Problem("Cannot create card") }
    writer.startSession(atSourceTime: .zero)
    var buffer: CVPixelBuffer?
    guard let pool = adapter.pixelBufferPool,
          CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == 0, let pixel = buffer else {
        throw Problem("Cannot allocate card frame")
    }
    try draw(item, into: pixel)
    for frame in 0..<Int((item.seconds * 30).rounded()) {
        try Task.checkCancellation()
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? Problem("Card failed") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        guard adapter.append(pixel, withPresentationTime: CMTime(value: Int64(frame), timescale: 30))
        else { throw writer.error ?? Problem("Cannot write card") }
    }
    writer.endSession(atSourceTime: CMTime(seconds: item.seconds, preferredTimescale: 30))
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? Problem("Card failed") }
}

func draw(_ item: Item, into pixel: CVPixelBuffer) throws {
    CVPixelBufferLockBaseAddress(pixel, [])
    defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
    guard let context = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: 1920, height: 1080,
        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue |
            CGImageAlphaInfo.premultipliedFirst.rawValue) else { throw Problem("Cannot draw title") }
    context.draw(try renderCard(item), in: CGRect(origin: .zero, size: size))
}

func prepare(_ items: [Item], fps: Int32, output: URL, temp: URL) async throws -> AVAssetExportSession {
    let movie = AVMutableComposition()
    let video = movie.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
    let audio = movie.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
    var instructions = [AVMutableVideoCompositionInstruction]()
    var cursor = CMTime.zero
    for item in items {
        try Task.checkCancellation()
        let url = item.url ?? temp.appendingPathComponent("\(item.id).mov")
        if item.url == nil { try await card(item, at: url) }
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first, track.naturalSize.width > 0, track.naturalSize.height > 0 else {
            throw Problem("Missing or unreadable video in \(item.title)")
        }
        let range = CMTimeRange(start: .zero, duration: min(track.timeRange.end,
            CMTime(seconds: item.seconds, preferredTimescale: 60000)))
        try video.insertTimeRange(range, of: track, at: cursor)
        let bounds = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
        let scale = min(size.width / bounds.width, size.height / bounds.height)
        let transform = track.preferredTransform
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: size.width/2 - bounds.midX * scale,
                                             y: size.height/2 - bounds.midY * scale))
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: video)
        layer.setTransform(transform, at: cursor)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: cursor, duration: range.duration)
        if item.url == nil {
            instruction.backgroundColor = CGColor.black
            if let seconds = item.fadeIn {
                let duration = CMTime(seconds: seconds, preferredTimescale: 600)
                layer.setOpacityRamp(fromStartOpacity: 0, toEndOpacity: 1,
                                     timeRange: CMTimeRange(start: cursor, duration: duration))
            }
            if let seconds = item.fadeOut {
                let duration = CMTime(seconds: seconds, preferredTimescale: 600)
                layer.setOpacityRamp(fromStartOpacity: 1, toEndOpacity: 0,
                                     timeRange: CMTimeRange(start: cursor + range.duration - duration, duration: duration))
            }
        }
        instruction.layerInstructions = [layer]
        instructions.append(instruction)
        if let sound = asset.tracks(withMediaType: .audio).first {
            let part = range.intersection(sound.timeRange)
            if part.duration > .zero { try audio.insertTimeRange(part, of: sound, at: cursor + part.start) }
        }
        cursor = cursor + range.duration
    }
    let settings = AVMutableVideoComposition()
    settings.renderSize = size
    settings.frameDuration = CMTime(value: 1, timescale: fps)
    settings.instructions = instructions
    if audio.segments.isEmpty { movie.removeTrack(audio) }
    guard let session = AVAssetExportSession(asset: movie, presetName: AVAssetExportPreset1920x1080)
    else { throw Problem("1080p export unavailable") }
    session.videoComposition = settings
    session.outputURL = output
    session.outputFileType = .mov
    return session
}

// Keep incomplete containers out of the destination until QuickTime can read them.
func publishMovie(_ staged: URL, to destination: URL, expected: CMTime, needsAudio: Bool) throws {
    let asset = AVURLAsset(url: staged)
    guard asset.isPlayable, !asset.tracks(withMediaType: .video).isEmpty,
          !needsAudio || !asset.tracks(withMediaType: .audio).isEmpty,
          abs(asset.duration.seconds - expected.seconds) < 0.2 else {
        throw Problem("The exported movie failed playback or duration checks. Please export again.")
    }
    try FileManager.default.moveItem(at: staged, to: destination)
}

func cleanupExport(staged: URL, temporaryDirectory: URL) -> Error? {
    var failure: Error?
    for file in [staged, temporaryDirectory] where FileManager.default.fileExists(atPath: file.path) {
        do { try FileManager.default.removeItem(at: file) }
        catch { failure = error }
    }
    return failure
}
