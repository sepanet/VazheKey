import Security
import SwiftUI
import UserNotifications

extension Color {
    static let lagoon = Color(red: 0.015, green: 0.46, blue: 0.42)
    static let mintKey = Color(red: 0.40, green: 0.94, blue: 0.79)
    static let night = Color(red: 0.055, green: 0.105, blue: 0.16)
}

enum Store {
    static var folder: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SharedGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    static func read<T: Decodable>(_ name: String, fallback: T) -> T {
        guard let url = folder?.appendingPathComponent(name),
            let data = try? Data(contentsOf: url),
            let result = try? JSONDecoder().decode(T.self, from: data)
        else { return fallback }
        return result
    }

    @discardableResult
    static func write<T: Encodable>(_ value: T, _ name: String) -> Bool {
        guard let url = folder?.appendingPathComponent(name) else { return false }
        do {
            try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtection])
            var file = url
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try? file.setResourceValues(flags)
            return true
        } catch { return false }
    }

    static func remove(_ name: String) {
        if let file = folder?.appendingPathComponent(name) { try? FileManager.default.removeItem(at: file) }
    }
    static var mic: MicStatus? {
        let status: MicStatus? = read("mic-state", fallback: nil)
        return status?.live(at: Date()) == true ? status : nil
    }
    static var settings: Preferences { read("settings", fallback: Preferences()) }
    static var launch: MicLaunch? { read("mic-launch", fallback: nil) }
    static var clips: [Clip] { Shelf.visible(read("clips", fallback: [Clip]())) }
    static var voice: String { read("voice", fallback: "") }
}

enum Vault {
    private static func query(_ id: String) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "KeyGroup") as? String else { throw EditError.key }
        return [
            kSecClass as String: kSecClassGenericPassword, kSecAttrAccessGroup as String: group,
            kSecAttrService as String: "VazheKey.API", kSecAttrAccount as String: id,
        ]
    }

    static func set(_ key: String, id: String) throws {
        var item = try query(id)
        if key.isEmpty {
            let code = SecItemDelete(item as CFDictionary)
            guard code == errSecSuccess || code == errSecItemNotFound else { throw EditError.key }
            return
        }
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw EditError.key }
    }

    static func key(_ id: String) throws -> String {
        var item = try query(id)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(item as CFDictionary, &result)
        if code == errSecItemNotFound { return "" }
        guard code == errSecSuccess, let bytes = result as? Data else { throw EditError.key }
        return String(decoding: bytes, as: UTF8.self)
    }
}

struct HelpTip: View {
    let title: String
    let bodyText: String
    @State private var expanded = false

    init(_ title: String, _ detail: String) {
        self.title = title
        self.bodyText = detail
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            Text(bodyText).lineSpacing(4).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
        } label: {
            Label(title, systemImage: "questionmark.circle").fontWeight(.medium)
        }
        .font(.footnote).multilineTextAlignment(.leading)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

// Keep language and style independent of the app settings screen. The
// extension's local copy also works when App Group writes are unavailable.
extension Store {
    static var writing: WritingPreferences {
        let shared = read("writing-options", fallback: WritingPreferences())
        guard let data = UserDefaults.standard.data(forKey: "writing-options"),
            let local = try? JSONDecoder().decode(WritingPreferences.self, from: data),
            local.saved > shared.saved
        else { return shared }
        return local
    }

    static func remember(_ preferences: WritingPreferences, share: Bool) {
        var next = preferences
        next.saved = Date()
        if let data = try? JSONEncoder().encode(next) {
            UserDefaults.standard.set(data, forKey: "writing-options")
        }
        if share { write(next, "writing-options") }
    }
}

enum MicAlert {
    static func clear() {
        guard Store.settings.dictationAlerts == true else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [MicLaunch.alertID])
        center.removeDeliveredNotifications(withIdentifiers: [MicLaunch.alertID])
    }

    // The user explicitly opts in from the containing app. Tapping the
    // notification opens the app through iOS. The alert cannot start audio.
    static func offer(_ item: MicLaunch) async -> Bool {
        guard Store.settings.dictationAlerts == true else { return false }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized, settings.alertSetting == .enabled,
            Store.launch?.id == item.id, item.valid(for: Store.settings.speechServer, at: Date())
        else { return false }
        let content = UNMutableNotificationContent()
        content.title = "باز کردن VazheKey برای دیکته"
        content.body =
            item.server?.live == true
            ? "برای شروع ضبط و ارسال زنده به OpenAI تا ۴۵ ثانیه روی اعلان بزنید."
            : "برای شروع ضبط تا ۴۵ ثانیه روی اعلان بزنید."
        do {
            try await center.add(UNNotificationRequest(identifier: MicLaunch.alertID, content: content, trigger: nil))
            if Store.launch == nil { clear() }
            return true
        } catch { return false }
    }
}

// A fresh identifier invalidates any queued writes after clearing or
// disabling learning. The aggregate never enters the settings JSON.
enum LearningStore {
    private static let queue = DispatchQueue(label: "VazheKey.learning", qos: .utility)
    static func name(_ id: UUID) -> String { "learned-" + id.uuidString }
    static func load(_ id: UUID) -> PersonalVocabulary {
        Store.read(name(id), fallback: PersonalVocabulary())
    }
    static func save(_ memory: PersonalVocabulary, id: UUID) {
        queue.async {
            guard Store.settings.learningID == id else { return }
            Store.write(memory, name(id))
            if Store.settings.learningID != id { Store.remove(name(id)) }
        }
    }
}
