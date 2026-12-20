import Foundation
import AVFoundation

struct Project: Codable, Equatable {
    var version = 1
    var items: [Item]
    var fps: Int32

    static func restore(from defaults: UserDefaults) throws -> Project {
        if let data = defaults.data(forKey: "workspace") {
            return try read(data)
        }
        if let data = defaults.data(forKey: "timeline") {
            return Project(items: try JSONDecoder().decode([Item].self, from: data), fps: 30)
        }
        return Project(items: [], fps: 30)
    }

    func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    static func read(_ data: Data) throws -> Project {
        let project = try JSONDecoder().decode(Project.self, from: data)
        guard project.version == 1, [30, 60].contains(project.fps),
              Set(project.items.map(\.id)).count == project.items.count else {
            throw Problem("Unsupported or invalid project")
        }
        for item in project.items {
            let valid = item.url.map { $0.isFileURL && item.date != nil && item.seconds > 0 && item.seconds < 1e9 }
                ?? item.validTiming
            guard valid, [item.style, item.subtitleStyle].compactMap({ $0 }).allSatisfy({ (24...280).contains($0.points) }) else {
                throw Problem("Invalid timeline entry: \(item.title)")
            }
        }
        return project
    }
}

func importClip(_ url: URL) throws -> Item {
    let asset = AVURLAsset(url: url)
    guard asset.duration.seconds.isFinite, asset.duration.seconds > 0,
          !asset.tracks(withMediaType: .video).isEmpty else {
        throw Problem("Cannot read video in \(url.lastPathComponent)")
    }
    let date = asset.creationDate?.dateValue ?? (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    return Item(title: url.lastPathComponent, seconds: asset.duration.seconds, url: url, date: date)
}

extension Project {
    var duration: Double { items.reduce(0) { $0 + $1.seconds } }
    var titleDuration: Double { items.filter { $0.url == nil }.reduce(0) { $0 + $1.seconds } }

    static func clock(_ seconds: Double) -> String {
        let ticks = Int((seconds * 10).rounded())
        return String(format: "%02ld:%02ld:%02ld.%ld", ticks / 36000, ticks / 600 % 60,
                      ticks / 10 % 60, ticks % 10)
    }

    // Measured combined video and audio rates from 15 seconds of camera footage.
    var estimatedBytes: Int64 {
        let mbps = fps == 60 ? 16.2 : 10.8
        return Int64((duration * mbps * 125_000).rounded())
    }
}
