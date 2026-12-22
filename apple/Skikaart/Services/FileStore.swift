import Foundation

/// Bestandsopslag in `Documents/skikaart/` — zelfde mappenstructuur en JSON-formaat als de React Native-app.
public actor FileStore {
    public static let shared = FileStore()

    private let rootURL: URL
    private let fm = FileManager.default
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            self.rootURL = docs.appendingPathComponent("skikaart", isDirectory: true)
        }
    }

    public func url(for relativePath: String) -> URL {
        rootURL.appendingPathComponent(relativePath)
    }

    func modificationDate(_ relativePath: String) -> Date? {
        try? url(for: relativePath).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    public func exists(_ relativePath: String) -> Bool {
        fm.fileExists(atPath: url(for: relativePath).path)
    }

    public func readData(_ relativePath: String) -> Data? {
        try? Data(contentsOf: url(for: relativePath))
    }

    public func writeData(_ data: Data, to relativePath: String) throws {
        let dest = url(for: relativePath)
        try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: dest, options: .atomic)
        if let top = relativePath.split(separator: "/").first.map(String.init), Self.downloads.contains(top) {
            excludeFromBackup(top)
        }
    }

    // Opnieuw te downloaden gegevens horen niet in de iCloud-reservekopie. Skidagen, favorieten en familie wel.
    static let downloads: Set<String> = ["dem", "areas", "places-v2", "ski-areas.json", "ski-area-shapes.json", "style-offline-base.json"]
    private var excludedFolders: Set<String> = []

    /// Een map houdt zijn markering, een bestand verliest haar bij elke nieuwe versie.
    private func excludeFromBackup(_ name: String) {
        guard !excludedFolders.contains(name) else { return }
        var item = url(for: name)
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: item.path, isDirectory: &isFolder) else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        guard (try? item.setResourceValues(values)) != nil else { return }
        if isFolder.boolValue { excludedFolders.insert(name) }
    }

    /// Voor gegevens die een eerdere versie al had gedownload.
    func excludeDownloadsFromBackup() {
        for name in Self.downloads { excludeFromBackup(name) }
    }

    public func readString(_ relativePath: String) -> String? {
        guard let data = readData(relativePath) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func writeString(_ text: String, to relativePath: String) throws {
        guard let data = text.data(using: .utf8) else { return }
        try writeData(data, to: relativePath)
    }

    public func readJSON<T: Decodable>(_ relativePath: String, as type: T.Type = T.self) -> T? {
        guard let data = readData(relativePath) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    public func writeJSON<T: Encodable>(_ value: T, to relativePath: String) throws {
        let data = try encoder.encode(value)
        try writeData(data, to: relativePath)
    }

    public func delete(_ relativePath: String) {
        try? fm.removeItem(at: url(for: relativePath))
    }
}
