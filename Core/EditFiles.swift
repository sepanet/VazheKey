import Foundation

// Local to the owning target. Neither edited text nor document IDs go into
// the shared app group. Only edits requested by the user create a record.
struct EditFiles {
    let directory: URL
    static var local: EditFiles? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return EditFiles(directory: base.appendingPathComponent("VazheEdits", isDirectory: true))
    }

    private func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(key)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, key: String) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
            var folder = directory
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try folder.setResourceValues(attributes)
            options.insert(.completeFileProtection)
        #endif
        try JSONEncoder().encode(value).write(to: directory.appendingPathComponent(key), options: options)
    }

    func read(_ document: UUID) -> DocumentEdits? {
        guard let item = load(DocumentEdits.self, key: document.uuidString),
            item.position.document == document
        else { return nil }
        return item
    }

    func save(_ changes: DocumentEdits) throws {
        let name = changes.position.document.uuidString
        try write(changes, key: name)
        var recent = load([UUID].self, key: "recent") ?? []
        recent.removeAll { $0 == changes.position.document }
        recent.insert(changes.position.document, at: 0)
        let keep = Array(recent.prefix(8))
        try write(keep, key: "recent")
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            if let id = UUID(uuidString: file.lastPathComponent), !keep.contains(id) {
                try remove(id.uuidString)
            }
        }
    }

    func clear(_ document: UUID) throws {
        try remove(document.uuidString)
        if var recent = load([UUID].self, key: "recent") {
            recent.removeAll { $0 == document }
            try write(recent, key: "recent")
        }
    }

    var workspace: WorkspaceEdits? { load(WorkspaceEdits.self, key: "workspace") }
    func saveWorkspace(_ value: WorkspaceEdits?) throws {
        if let value { try write(value, key: "workspace") } else { try remove("workspace") }
    }

    private func remove(_ name: String) throws {
        let path = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: path.path) { try FileManager.default.removeItem(at: path) }
    }
}
