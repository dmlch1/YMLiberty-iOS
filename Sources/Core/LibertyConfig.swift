import Foundation
import CoreGraphics

/// Конфигурация твика YMLiberty (хранится в UserDefaults приложения).
@objcMembers
public final class LibertyConfig: NSObject {
    public static let shared = LibertyConfig()

    private enum Keys {
        static let isEnabled = "ymliberty.isEnabled"
        static let useYMLibertyDB = "ymliberty.useYMLibertyDB"
        static let useFckCensorDB = "ymliberty.useFckCensorDB"
        static let enableMetadataSpoofing = "ymliberty.enableMetadataSpoofing"
        static let enableDebugLogging = "ymliberty.enableDebugLogging"
        static let ymLibertyListURL = "ymliberty.ymLibertyListURL"
        static let fckCensorListURL = "ymliberty.fckCensorListURL"
        static let fckCensorTracksBaseURL = "ymliberty.fckCensorTracksBaseURL"
        static let reportAPIURL = "ymliberty.reportAPIURL"
        static let refreshInterval = "ymliberty.refreshInterval"
        static let buttonPosX = "ymliberty.buttonPosX"
        static let buttonPosY = "ymliberty.buttonPosY"
        static let excludedTrackIDs = "ymliberty.excludedTrackIDs"
    }

    private let defaults: UserDefaults

    public static let defaultYMLibertyListURL = "https://raw.githubusercontent.com/gagayhhad-tech/ym-liberty-db/refs/heads/main/list.json"
    public static let defaultFckCensorListURL = "https://raw.githubusercontent.com/Hazzz895/FckCensorData/main/list_v2.json"
    public static let defaultFckCensorTracksBaseURL = "https://raw.githubusercontent.com/Hazzz895/FckCensorData/main/tracks"
    public static let defaultReportAPIURL = "https://ym-liberty-bot.vercel.app/api/bot"

    private override init() {
        self.defaults = UserDefaults.standard
        super.init()
        registerDefaults()
    }

    private func registerDefaults() {
        defaults.register(defaults: [
            Keys.isEnabled: true,
            Keys.useYMLibertyDB: true,
            Keys.useFckCensorDB: true,
            Keys.enableMetadataSpoofing: true,
            Keys.enableDebugLogging: true,
            Keys.ymLibertyListURL: Self.defaultYMLibertyListURL,
            Keys.fckCensorListURL: Self.defaultFckCensorListURL,
            Keys.fckCensorTracksBaseURL: Self.defaultFckCensorTracksBaseURL,
            Keys.reportAPIURL: Self.defaultReportAPIURL,
            Keys.refreshInterval: TimeInterval(300),
            Keys.buttonPosX: Double(-1),
            Keys.buttonPosY: Double(-1),
            Keys.excludedTrackIDs: [String]()
        ])
    }

    public var isEnabled: Bool {
        get { defaults.bool(forKey: Keys.isEnabled) }
        set { defaults.set(newValue, forKey: Keys.isEnabled) }
    }

    public var useYMLibertyDB: Bool {
        get { defaults.bool(forKey: Keys.useYMLibertyDB) }
        set { defaults.set(newValue, forKey: Keys.useYMLibertyDB) }
    }

    public var useFckCensorDB: Bool {
        get { defaults.bool(forKey: Keys.useFckCensorDB) }
        set { defaults.set(newValue, forKey: Keys.useFckCensorDB) }
    }

    public var enableMetadataSpoofing: Bool {
        get { defaults.bool(forKey: Keys.enableMetadataSpoofing) }
        set { defaults.set(newValue, forKey: Keys.enableMetadataSpoofing) }
    }

    public var enableDebugLogging: Bool {
        get { defaults.bool(forKey: Keys.enableDebugLogging) }
        set { defaults.set(newValue, forKey: Keys.enableDebugLogging) }
    }

    public var ymLibertyListURL: URL? {
        let raw = defaults.string(forKey: Keys.ymLibertyListURL) ?? Self.defaultYMLibertyListURL
        return URL(string: raw)
    }

    public var fckCensorListURL: URL? {
        let raw = defaults.string(forKey: Keys.fckCensorListURL) ?? Self.defaultFckCensorListURL
        return URL(string: raw)
    }

    public var fckCensorTracksBaseURL: URL? {
        let raw = defaults.string(forKey: Keys.fckCensorTracksBaseURL) ?? Self.defaultFckCensorTracksBaseURL
        return URL(string: raw)
    }

    public var reportAPIURL: URL? {
        let raw = defaults.string(forKey: Keys.reportAPIURL) ?? Self.defaultReportAPIURL
        return URL(string: raw)
    }

    public var refreshInterval: TimeInterval {
        get {
            let value = defaults.double(forKey: Keys.refreshInterval)
            return value > 0 ? value : 300
        }
        set { defaults.set(max(30, newValue), forKey: Keys.refreshInterval) }
    }

    public var savedButtonPosition: CGPoint? {
        get {
            let x = defaults.double(forKey: Keys.buttonPosX)
            let y = defaults.double(forKey: Keys.buttonPosY)
            guard x >= 0, y >= 0 else { return nil }
            return CGPoint(x: x, y: y)
        }
        set {
            if let point = newValue {
                defaults.set(Double(point.x), forKey: Keys.buttonPosX)
                defaults.set(Double(point.y), forKey: Keys.buttonPosY)
            } else {
                defaults.set(Double(-1), forKey: Keys.buttonPosX)
                defaults.set(Double(-1), forKey: Keys.buttonPosY)
            }
        }
    }

    // MARK: - Локальный чёрный список (исключения треков)

    public var excludedTrackIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: Keys.excludedTrackIDs) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: Keys.excludedTrackIDs) }
    }

    public func isTrackExcluded(_ trackID: String) -> Bool {
        excludedTrackIDs.contains(trackID)
    }

    public func toggleTrackExclusion(_ trackID: String) {
        var current = excludedTrackIDs
        if current.contains(trackID) {
            current.remove(trackID)
        } else {
            current.insert(trackID)
        }
        excludedTrackIDs = current
    }
}
