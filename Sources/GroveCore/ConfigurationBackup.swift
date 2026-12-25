import Foundation

package struct ConfigurationSnapshot: Identifiable, Codable, Sendable {
    package let id: UUID
    package let date: Date
    package let preferences: Preferences
}

package enum ConfigurationError: LocalizedError {
    case invalid, missing(String), stale, history
    package var errorDescription: String? {
        switch self {
        case .invalid: L("配置无效、版本不支持或文件过大。")
        case .missing(let id): L("本机未找到可用的 {0}，未更改配置。", id)
        case .stale: L("配置已变化或尚未保存，请重新预览。")
        case .history: L("无法读取快照。请退出后另存并移走 preference-history.json。")
        }
    }
}

extension PreferenceStore {
    package func contains(_ url: URL) -> Bool {
        // Also protect case aliases on the default macOS file system and symlinked parents.
        let base = directory.standardizedFileURL.resolvingSymlinksInPath().path.lowercased() + "/"
        let parent = url.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath()
        return (parent.path.lowercased() + "/").hasPrefix(base) ||
            url.resolvingSymlinksInPath().standardizedFileURL.path.lowercased().hasPrefix(base)
    }

    private var historyFile: URL { directory.appending(path: "preference-history.json") }

    package func history() throws -> [ConfigurationSnapshot] {
        do {
            let data = try Data(contentsOf: historyFile)
            let snapshots = try JSONDecoder().decode([ConfigurationSnapshot].self, from: data)
            guard snapshots.count <= 5, Set(snapshots.map(\.id)).count == snapshots.count else { throw ConfigurationError.history }
            for snapshot in snapshots { _ = try decode(JSONEncoder().encode(snapshot.preferences)) }
            return snapshots
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile { return [] }
        catch { throw ConfigurationError.history }
    }

    func checkpoint(_ previous: Preferences) throws {
        var snapshots = try history()
        guard snapshots.first?.preferences != previous else { return }
        snapshots.insert(ConfigurationSnapshot(id: UUID(), date: Date(), preferences: previous), at: 0)
        try JSONEncoder().encode(Array(snapshots.prefix(5))).write(to: historyFile, options: .atomic)
    }

    private struct Archive: Codable {
        let version: Int
        let configuration: Preferences
    }

    package static let archiveLimit = 2 * 1024 * 1024

    package func export(_ preferences: Preferences) throws -> Data {
        var value = preferences
        for i in value.apps.indices { value.apps[i].path = "" }
        let data = try JSONEncoder().encode(Archive(version: 1, configuration: value))
        _ = try imported(data) { _ in "" }
        return data
    }

    package func imported(_ data: Data, resolve: (String) -> String?) throws -> Preferences {
        guard data.count <= Self.archiveLimit,
              let archive = try? JSONDecoder().decode(Archive.self, from: data), archive.version == 1,
              archive.configuration.apps.count <= 512, archive.configuration.presets.count <= 512,
              var value = try? decode(JSONEncoder().encode(archive.configuration)),
              value.proxy.imported.map({ $0.host == "127.0.0.1" && $0.valid }) ?? true,
              value.proxy.manual.valid, (1...65535).contains(value.proxy.controllerPort) else { throw ConfigurationError.invalid }
        for i in value.apps.indices {
            let id = value.apps[i].id
            guard !id.isEmpty, id.utf8.count <= 255, id.rangeOfCharacter(from: .controlCharacters) == nil,
                  !id.contains("/"), !id.contains("\\") else { throw ConfigurationError.invalid }
            guard let path = resolve(id) else { throw ConfigurationError.missing(id) }
            value.apps[i].path = path
        }
        return value
    }

    package func replace(_ next: Preferences, expected: Preferences) throws {
        guard (try load() ?? Preferences()) == expected else { throw ConfigurationError.stale }
        guard next != expected else { return }
        if !FileManager.default.fileExists(atPath: file.path) { try save(expected) }
        try save(next)
    }
}
