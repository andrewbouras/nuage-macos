//
//  EventLogger.swift
//  Nuage
//
//  Muse listening log, see README-MUSE.md.
//

import Foundation
import SoundCloud

/// Appends playback events as JSON lines to `~/Library/Application Support/NuageMuse/events-YYYY-MM-DD.jsonl`.
/// Local only. Logging must never interfere with playback, so every failure is ignored.
final class EventLogger: @unchecked Sendable {

    static let shared = EventLogger()

    /// Identifies the current launch of the app.
    let sessionID = UUID().uuidString

    let directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("NuageMuse", isDirectory: true)

    /// Serializes all file access, so writes never interleave and never run on the main thread.
    private let queue = DispatchQueue(label: "NuageMuse.EventLogger", qos: .utility)

    private let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = .current
        return formatter
    }()

    private let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private init() {}

    /// Logs `event` in the background. `fields` may only contain strings, numbers, booleans and nil.
    func log(_ event: String, _ fields: [String: Any?] = [:]) {
        let date = Date()
        queue.async { self.write(event, fields, at: date) }
    }

    /// Logs `event` before returning, e.g. right before the app quits.
    func logAndWait(_ event: String, _ fields: [String: Any?] = [:]) {
        let date = Date()
        queue.sync { self.write(event, fields, at: date) }
    }

    private func write(_ event: String, _ fields: [String: Any?], at date: Date) {
        var object: [String: Any] = [
            "event": event,
            "ts": timestampFormatter.string(from: date),
            "session_id": sessionID
        ]
        for (key, value) in fields {
            object[key] = EventLogger.jsonValue(value)
        }

        guard JSONSerialization.isValidJSONObject(object),
              var line = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        line.append(0x0A)

        let url = directory.appendingPathComponent("events-\(dayFormatter.string(from: date)).jsonl")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        }
        catch {
            // Playback continues without logging
        }
    }

    private static func jsonValue(_ value: Any?) -> Any {
        switch value {
        case let number as Double:
            return number.isFinite ? (number * 10).rounded() / 10 : NSNull()
        case let number as Float:
            return jsonValue(Double(number))
        case let value as String: return value
        case let value as Bool: return value
        case let value as Int: return value
        default: return NSNull()
        }
    }

    /// The fields describing `track`.
    static func fields(for track: Track) -> [String: Any?] {
        return [
            "track_id": track.id,
            "title": track.title,
            "artist": track.user.username,
            "duration_s": Double(track.duration),
            "permalink_url": track.permalinkURL.absoluteString
        ]
    }

}
