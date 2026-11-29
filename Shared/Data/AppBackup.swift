import Foundation
import UniformTypeIdentifiers

extension UTType {
    /// A full backup of the app's own data (`.barkeepbackup`, JSON inside).
    static let appBackup = UTType(exportedAs: "com.connorbyrne.housepour.backup", conformingTo: .json)
}

/// Everything the app keeps that isn't the shipped deck: house drinks and our
/// specs, study history and the shift log — so a new phone, or a reinstall,
/// starts where the old one left off. Photos aren't included (they can be
/// large and are saved to the photo library when shared); the backup says so.
struct AppBackup: Codable {
    static let formatID = "barkeeps-bible.backup"
    static let currentVersion = 1

    var format: String
    var version: Int
    var createdAt: Date
    var customDrinks: [CustomDrink]
    var reviewStates: [String: ReviewState]
    var shiftLog: [MadeDrink]

    init(customDrinks: [CustomDrink], reviewStates: [String: ReviewState], shiftLog: [MadeDrink], createdAt: Date = Date()) {
        self.format = Self.formatID
        self.version = Self.currentVersion
        self.createdAt = createdAt
        self.customDrinks = customDrinks
        self.reviewStates = reviewStates
        self.shiftLog = shiftLog
    }

    var summary: String {
        "\(customDrinks.count) house drink\(customDrinks.count == 1 ? "" : "s"), \(reviewStates.count) cards studied, \(shiftLog.count) logged drink\(shiftLog.count == 1 ? "" : "s")"
    }
}

enum AppBackupError: LocalizedError, Equatable {
    case notABackup
    case newerVersion

    var errorDescription: String? {
        switch self {
        case .notABackup: return "That file isn't a backup from this app."
        case .newerVersion: return "This backup was made with a newer version of the app. Update the app, then restore it."
        }
    }
}

enum AppBackupCodec {
    static func encode(_ backup: AppBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(backup)
    }

    static func decode(_ data: Data) throws -> AppBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(AppBackup.self, from: data), backup.format == AppBackup.formatID else {
            throw AppBackupError.notABackup
        }
        if backup.version > AppBackup.currentVersion { throw AppBackupError.newerVersion }
        return backup
    }

    static func writeTemporaryFile(_ backup: AppBackup) throws -> URL {
        let stamp = ISO8601DateFormatter.string(from: backup.createdAt, timeZone: .current, formatOptions: [.withFullDate])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Barkeep's Bible backup \(stamp).barkeepbackup")
        try encode(backup).write(to: url, options: .atomic)
        return url
    }
}

@MainActor
enum AppBackupRestore {
    /// Replaces the app's own data with the backup's.
    static func restore(_ backup: AppBackup, customDrinks: CustomDrinkStore, reviewStore: ReviewStore, shiftLog: ShiftLogStore) {
        customDrinks.replaceAll(backup.customDrinks)
        reviewStore.replaceAll(backup.reviewStates)
        shiftLog.replaceAll(backup.shiftLog)
    }
}
