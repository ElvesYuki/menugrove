import Foundation

public struct PreferenceStore {
    private let file: URL
    private let directory: URL
    private var backup: URL { directory.appendingPathComponent("preferences.backup.json") }

    public init(directory: URL) {
        self.directory = directory
        file = directory.appendingPathComponent("preferences.json")
    }

    private func decode(_ data: Data) throws -> Preferences {
        let value = try JSONDecoder().decode(Preferences.self, from: data)
        let proxy = value.proxy
        let valid: Bool
        switch proxy.source {
        case .manual, .automatic: valid = proxy.manual.valid
        case .controller: valid = (1...65535).contains(proxy.controllerPort)
        case .file: valid = proxy.imported?.valid == true
        case .system: valid = true
        }
        guard valid, proxy.bypass != .custom || !proxy.manual.bypass.utf8.contains(0),
              Set(value.apps.map(\.id)).count == value.apps.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return value
    }

    private func readPrimary() throws -> Data? {
        do { return try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            if FileManager.default.fileExists(atPath: backup.path) { throw error }
            return nil
        }
    }

    public func load() throws -> Preferences? {
        try readPrimary().map(decode)
    }

    public var hasBackup: Bool { (try? decode(Data(contentsOf: backup))) != nil }

    public func ensureBackup() throws {
        guard !hasBackup else { return }
        let current = try Data(contentsOf: file)
        _ = try decode(current)
        try current.write(to: backup, options: .atomic)
    }

    public func save(_ prefs: Preferences) throws {
        let data = try JSONEncoder().encode(prefs)
        _ = try decode(data)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Never rotate an unreadable primary into a good backup.
        if let previous = try readPrimary() {
            if try decode(previous) == prefs {
                try ensureBackup()
                return
            }
            try previous.write(to: backup, options: .atomic)
            try data.write(to: file, options: .atomic)
        } else {
            try data.write(to: file, options: .atomic)
            try data.write(to: backup, options: .atomic)
        }
    }

    public func recover(fromBackup: Bool) throws -> Preferences {
        let data = try fromBackup ? Data(contentsOf: backup) : JSONEncoder().encode(Preferences())
        let prefs = try decode(data)
        if FileManager.default.fileExists(atPath: file.path) {
            let archive = directory.appendingPathComponent("preferences.original-\(UUID().uuidString).json")
            try FileManager.default.copyItem(at: file, to: archive)
        }
        // If restoring redundancy fails, keep the original primary untouched.
        if !fromBackup && !hasBackup { try data.write(to: backup, options: .atomic) }
        try data.write(to: file, options: .atomic)
        return prefs
    }
}
