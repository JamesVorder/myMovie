import AppKit
import AVFoundation

let folder = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Desktop/July 25 2025 -July 25 2026 Videos")

struct Item: Identifiable, Codable {
    var id = UUID()
    var title: String
    var seconds: Double
    var url: URL?
    var date: Date?
}

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func clips() throws -> [Item] {
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    let items = try files.filter { $0.pathExtension.lowercased() == "mov" }.map { url in
        let asset = AVURLAsset(url: url)
        guard let date = asset.creationDate?.dateValue, asset.duration.seconds > 0 else {
            throw Problem("Missing recording date or duration in \(url.lastPathComponent)")
        }
        return Item(title: url.lastPathComponent, seconds: asset.duration.seconds, url: url, date: date)
    }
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
    try draw(item.title, into: pixel)
    for frame in 0..<Int(item.seconds * 30) {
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

func draw(_ title: String, into pixel: CVPixelBuffer) throws {
    CVPixelBufferLockBaseAddress(pixel, [])
    defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
    guard let context = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: 1920, height: 1080,
        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue |
            CGImageAlphaInfo.premultipliedFirst.rawValue) else { throw Problem("Cannot draw title") }
    context.setFillColor(CGColor.black)
    context.fill(CGRect(origin: .zero, size: size))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    for points in stride(from: 96, through: 24, by: -4) {
        let text = NSAttributedString(string: title, attributes: [.paragraphStyle: style,
            .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: CGFloat(points), weight: .semibold)])
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let bounds = text.boundingRect(with: CGSize(width: 1640, height: 10000), options: options)
        if bounds.height < 850 && bounds.width <= 1641 {
            text.draw(with: CGRect(x: 140, y: 540 - ceil(bounds.height)/2, width: 1640,
                                   height: ceil(bounds.height)), options: options)
            return
        }
    }
    throw Problem("Please shorten the title")
}

func prepare(_ items: [Item], fps: Int32, output: URL, temp: URL) async throws -> AVAssetExportSession {
    let movie = AVMutableComposition()
    let video = movie.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
    let audio = movie.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
    var cursor = CMTime.zero
    for item in items {
        let url = item.url ?? temp.appendingPathComponent("\(item.id).mov")
        if item.url == nil { try await card(item, at: url) }
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first, track.naturalSize == size else {
            throw Problem("Expected 1080p video in \(item.title)")
        }
        let range = CMTimeRange(start: .zero, duration: min(track.timeRange.end,
            CMTime(seconds: item.seconds, preferredTimescale: 60000)))
        try video.insertTimeRange(range, of: track, at: cursor)
        if item.url != nil {
            guard let sound = asset.tracks(withMediaType: .audio).first else { throw Problem("Missing audio in \(item.title)") }
            let part = range.intersection(sound.timeRange)
            try audio.insertTimeRange(part, of: sound, at: cursor + part.start)
        }
        cursor = cursor + range.duration
    }
    let settings = AVMutableVideoComposition()
    settings.renderSize = size
    settings.frameDuration = CMTime(value: 1, timescale: fps)
    let instruction = AVMutableVideoCompositionInstruction()
    instruction.timeRange = CMTimeRange(start: .zero, duration: cursor)
    instruction.layerInstructions = [AVMutableVideoCompositionLayerInstruction(assetTrack: video)]
    settings.instructions = [instruction]
    guard let session = AVAssetExportSession(asset: movie, presetName: AVAssetExportPreset1920x1080)
    else { throw Problem("1080p export unavailable") }
    session.videoComposition = settings
    session.outputURL = output
    session.outputFileType = .mov
    return session
}
