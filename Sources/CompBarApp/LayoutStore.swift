import Foundation

struct MenuBarLayout {
    var hiddenBundleIDs: Set<String> = []
    var hiddenSystemItems: Set<SystemMenuItem> = []

    var isEmpty: Bool { hiddenBundleIDs.isEmpty && hiddenSystemItems.isEmpty }
}

struct LayoutStore {
    static let defaultFileURL = URL.applicationSupportDirectory
        .appending(path: "CompBar", directoryHint: .isDirectory)
        .appending(path: "layout.json", directoryHint: .notDirectory)

    private struct Layout: Codable {
        let version: Int
        let hiddenBundleIDs: [String]
        let hiddenSystemItems: [String]?
    }

    private enum Failure: LocalizedError {
        case invalidLayout
        case unsupportedVersion(Int)

        var errorDescription: String? {
            switch self {
            case .invalidLayout:
                "Не удалось прочитать сохранённую раскладку CompBar."
            case let .unsupportedVersion(version):
                "CompBar не поддерживает версию раскладки \(version)."
            }
        }
    }

    private static let currentVersion = 1
    private let fileURL: URL

    init(fileURL: URL = LayoutStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    func load() throws -> MenuBarLayout {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return MenuBarLayout()
        }

        guard let layout = try? JSONDecoder().decode(Layout.self, from: data) else {
            throw Failure.invalidLayout
        }
        guard layout.version == Self.currentVersion else {
            throw Failure.unsupportedVersion(layout.version)
        }
        let savedSystemIDs = layout.hiddenSystemItems ?? []
        let systemItems = savedSystemIDs.compactMap(SystemMenuItem.init(rawValue:))
        guard systemItems.count == savedSystemIDs.count else { throw Failure.invalidLayout }
        return MenuBarLayout(hiddenBundleIDs: Set(layout.hiddenBundleIDs), hiddenSystemItems: Set(systemItems))
    }

    func save(_ selection: MenuBarLayout) throws {
        // Keep unreadable or newer layouts intact so they can be recovered.
        _ = try load()
        let layout = Layout(
            version: Self.currentVersion,
            hiddenBundleIDs: selection.hiddenBundleIDs.sorted(),
            hiddenSystemItems: selection.hiddenSystemItems.map(\.rawValue).sorted()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(layout)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}
