import Foundation
import MediaPlayer
import os.log

// MARK: - Модели баз данных

public struct YMLibertyRemoteList: Decodable {
    public let tracks: [String: String]
}

public struct FckCensorRemoteList: Decodable {
    public let sources: [FckCensorSource]
}

public struct FckCensorSource: Decodable {
    public let supportedVersions: String?
    public let tracks: [String: FckCensorTrackOverride]?
}

public struct FckCensorTrackOverride: Decodable {
    public let title: String?
    public let coverUri: String?
    public let artists: [FckCensorArtistOverride]?
    public let audioUrl: String?
}

public struct FckCensorArtistOverride: Decodable {
    public let id: String?
    public let name: String?

    private enum CodingKeys: String, CodingKey {
        case id, name
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let strID = try? container.decode(String.self, forKey: .id) {
            self.id = strID
        } else if let intID = try? container.decode(Int.self, forKey: .id) {
            self.id = String(intID)
        } else {
            self.id = nil
        }
        self.name = try? container.decode(String.self, forKey: .name)
    }
}

public struct LibertyDatabaseStats {
    public let ymLibertyCount: Int
    public let fckCensorCount: Int
    public let additionalCount: Int
    public let manualCount: Int
    public let totalUniqueCount: Int
    public let lastUpdatedAt: Date?
    public let isRefreshing: Bool
}

public struct LibertyCurrentTrackInfo {
    public let trackID: String?
    public let playingArtist: String?
    public let playingTitle: String?
    public let statusLabel: String
    public let isReplaced: Bool
    public let isExcluded: Bool
    public let hasManualOverride: Bool
    public let lastReplacedTrackID: String?
    public let lastReplacedSource: String?
}

// MARK: - Менеджер объединённой базы (YM Liberty DB + FckCensorData)

@objc(LibertyDatabase)
@objcMembers
public final class LibertyDatabase: NSObject {
    public static let shared = LibertyDatabase()
    public static let didUpdateNotification = Notification.Name("YMLibertyDatabaseDidUpdate")

    private let logger = Logger(subsystem: "com.ymliberty.tweak", category: "Database")
    private let lock = NSLock()
    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private var ymLibertyTracks: [String: String] = [:]
    private var fckCensorAudioTracks: [String: String] = [:]
    private var fckCensorTracks: [String: FckCensorTrackOverride] = [:]
    private var additionalTracks: [String: String] = [:]

    private var recentTrackIDs: [String] = []
    private let maxRecentTrackIDs = 20

    private var lastTrackID: String?
    private var lastTrackSource: String = "Ожидание трека"
    private var lastTrackReplaced = false
    private var lastReplacedTrackID: String?
    private var lastReplacedSource: String?
    private var replacedTrackSources: [String: String] = [:]

    private var logBuffer: [String] = []
    private let maxLogEntries = 80

    private var lastUpdatedAt: Date?
    private var isRefreshingFlag = false
    private var refreshTimer: DispatchSourceTimer?

    private var cacheDirectoryURL: URL? {
        guard let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = cachesDir.appendingPathComponent("YMLiberty", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private override init() {
        super.init()
    }

    public func bootstrap() {
        log("Инициализация YMLibertyTweak")
        loadFromDiskCache()
        refreshNow()
        startPeriodicRefresh()
    }

    public func stats() -> LibertyDatabaseStats {
        let manual = LibertyConfig.shared.manualOverrides
        lock.lock()
        let ymCount = ymLibertyTracks.count
        let fckCount = max(fckCensorAudioTracks.count, fckCensorTracks.count)
        let addCount = additionalTracks.count
        var uniqueIDs = Set(ymLibertyTracks.keys)
        uniqueIDs.formUnion(fckCensorAudioTracks.keys)
        uniqueIDs.formUnion(fckCensorTracks.keys)
        uniqueIDs.formUnion(additionalTracks.keys)
        uniqueIDs.formUnion(manual.keys)
        let updated = lastUpdatedAt
        let refreshing = isRefreshingFlag
        lock.unlock()

        return LibertyDatabaseStats(
            ymLibertyCount: ymCount,
            fckCensorCount: fckCount,
            additionalCount: addCount,
            manualCount: manual.count,
            totalUniqueCount: uniqueIDs.count,
            lastUpdatedAt: updated,
            isRefreshing: refreshing
        )
    }

    public static func currentNowPlaying() -> (artist: String?, title: String?) {
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        let artist = (info?[MPMediaItemPropertyArtist] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (info?[MPMediaItemPropertyTitle] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (
            artist?.isEmpty == true ? nil : artist,
            title?.isEmpty == true ? nil : title
        )
    }

    public func currentTrackInfo() -> LibertyCurrentTrackInfo {
        lock.lock()
        let tid = lastTrackID
        let replacedSource = tid.flatMap { replacedTrackSources[$0] }
        let label = replacedSource ?? lastTrackSource
        let replaced = (replacedSource != nil) || lastTrackReplaced
        let lastRepID = lastReplacedTrackID
        let lastRepSrc = lastReplacedSource
        lock.unlock()

        let nowPlaying = Self.currentNowPlaying()
        let excluded = tid.map { LibertyConfig.shared.isTrackExcluded($0) } ?? false
        let hasManual = tid.map { LibertyConfig.shared.manualOverrideURL(for: $0) != nil } ?? false
        return LibertyCurrentTrackInfo(
            trackID: tid,
            playingArtist: nowPlaying.artist,
            playingTitle: nowPlaying.title,
            statusLabel: excluded ? "В исключениях (Яндекс)" : label,
            isReplaced: replaced && !excluded,
            isExcluded: excluded,
            hasManualOverride: hasManual,
            lastReplacedTrackID: lastRepID,
            lastReplacedSource: lastRepSrc
        )
    }

    public func getLogs() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return logBuffer
    }

    public func clearLogs() {
        lock.lock()
        logBuffer.removeAll()
        lock.unlock()
        notifyUpdate()
    }

    public func clearCacheAndRefresh() {
        if let dir = cacheDirectoryURL {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("ym_liberty_list.json"))
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("fckcensor_list.json"))
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("fckcensor_list_v2.json"))
            try? FileManager.default.removeItem(at: dir.appendingPathComponent("fckcensor_additional.json"))
        }
        lock.lock()
        ymLibertyTracks.removeAll()
        fckCensorAudioTracks.removeAll()
        fckCensorTracks.removeAll()
        additionalTracks.removeAll()
        lock.unlock()
        log("Кэш баз очищен, запускаем полную перезагрузку")
        notifyUpdate()
        refreshNow()
    }

    public func refreshNow() {
        lock.lock()
        if isRefreshingFlag {
            lock.unlock()
            return
        }
        isRefreshingFlag = true
        lock.unlock()
        notifyUpdate()

        let group = DispatchGroup()

        if let ymURL = LibertyConfig.shared.ymLibertyListURL {
            group.enter()
            fetchRawData(from: ymURL) { [weak self] data in
                if let data {
                    self?.applyYMLibertyData(data, saveToDisk: true)
                }
                group.leave()
            }
        }

        if let fckURL = LibertyConfig.shared.fckCensorListURL {
            group.enter()
            fetchRawData(from: fckURL) { [weak self] data in
                if let data {
                    self?.applyFckCensorData(data, saveToDisk: true)
                }
                group.leave()
            }
        }

        if let addURL = LibertyConfig.shared.additionalListURL {
            group.enter()
            fetchRawData(from: addURL) { [weak self] data in
                if let data {
                    self?.applyAdditionalData(data, saveToDisk: true)
                }
                group.leave()
            }
        }

        group.notify(queue: .global(qos: .utility)) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.isRefreshingFlag = false
            self.lastUpdatedAt = Date()
            self.lock.unlock()
            self.notifyUpdate()
        }
    }

    /// Автоматическая отправка репорта о цензуре на сервер YM Liberty Bot.
    public func sendCensorshipReport(trackID: String, completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = LibertyConfig.shared.reportAPIURL else {
            completion(.failure(NSError(domain: "YMLiberty", code: -1, userInfo: [NSLocalizedDescriptionKey: "Неверный URL API репортов"])))
            return
        }

        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("YMLiberty-iOS/1.0", forHTTPHeaderField: "User-Agent")

        let nowPlaying = Self.currentNowPlaying()
        var payload: [String: Any] = [
            "trackId": trackID,
            "source": "ymliberty-ios",
            "action": "report_censor"
        ]
        if let artist = nowPlaying.artist { payload["artist"] = artist }
        if let title = nowPlaying.title { payload["title"] = title }
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        let label = [nowPlaying.artist, nowPlaying.title].compactMap { $0 }.joined(separator: " — ")
        log("Отправка репорта: trackId=\(trackID) \(label.isEmpty ? "" : "(\(label))")...")

        URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
            DispatchQueue.main.async {
                if let error {
                    self?.log("Ошибка отправки репорта: \(error.localizedDescription)")
                    completion(.failure(error))
                    return
                }
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if (200...299).contains(code) {
                    self?.log("Репорт для trackId=\(trackID) успешно отправлен (HTTP \(code))")
                    completion(.success("Репорт отправлен (HTTP \(code))"))
                } else {
                    self?.log("Сервер репортов ответил HTTP \(code)")
                    completion(.failure(NSError(domain: "YMLiberty", code: code, userInfo: [NSLocalizedDescriptionKey: "Сервер ответил HTTP \(code)"])))
                }
            }
        }.resume()
    }

    private func fetchRawData(from url: URL, completion: @escaping (Data?) -> Void) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("YMLiberty-iOS/1.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            if let error {
                self?.log("Ошибка загрузки \(url.lastPathComponent): \(error.localizedDescription)")
                completion(nil)
                return
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let data else {
                self?.log("Некорректный HTTP-ответ для \(url.lastPathComponent)")
                completion(nil)
                return
            }
            completion(data)
        }.resume()
    }

    private func startPeriodicRefresh() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        let interval = LibertyConfig.shared.refreshInterval
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            self?.refreshNow()
        }
        timer.resume()
        self.refreshTimer = timer
    }

    private func loadFromDiskCache() {
        guard let dir = cacheDirectoryURL else { return }
        if let ymData = try? Data(contentsOf: dir.appendingPathComponent("ym_liberty_list.json")) {
            applyYMLibertyData(ymData, saveToDisk: false)
        }
        if let fckData = try? Data(contentsOf: dir.appendingPathComponent("fckcensor_list.json")) {
            applyFckCensorData(fckData, saveToDisk: false)
        } else if let fckData = try? Data(contentsOf: dir.appendingPathComponent("fckcensor_list_v2.json")) {
            applyFckCensorData(fckData, saveToDisk: false)
        }
        if let addData = try? Data(contentsOf: dir.appendingPathComponent("fckcensor_additional.json")) {
            applyAdditionalData(addData, saveToDisk: false)
        }
    }

    private func applyYMLibertyData(_ data: Data, saveToDisk: Bool) {
        do {
            let decoded = try JSONDecoder().decode(YMLibertyRemoteList.self, from: data)
            lock.lock()
            self.ymLibertyTracks = decoded.tracks
            lock.unlock()

            if saveToDisk, let dir = cacheDirectoryURL {
                try? data.write(to: dir.appendingPathComponent("ym_liberty_list.json"), options: .atomic)
            }
            log("YM Liberty DB обновлена: \(decoded.tracks.count) треков")
        } catch {
            log("Ошибка парсинга ym-liberty-db/list.json: \(error.localizedDescription)")
        }
    }

    private func applyFckCensorData(_ data: Data, saveToDisk: Bool) {
        // Сначала пробуем плоский формат list.json (trackId -> прямой URL аудиофайла, ~1516 треков)
        if let flat = try? JSONDecoder().decode(YMLibertyRemoteList.self, from: data) {
            lock.lock()
            self.fckCensorAudioTracks = flat.tracks
            lock.unlock()

            if saveToDisk, let dir = cacheDirectoryURL {
                try? data.write(to: dir.appendingPathComponent("fckcensor_list.json"), options: .atomic)
            }
            log("FckCensorData обновлена: \(flat.tracks.count) треков")
            return
        }

        // Fallback: формат list_v2.json (метаданные/переопределения)
        do {
            let decoded = try JSONDecoder().decode(FckCensorRemoteList.self, from: data)
            var merged: [String: FckCensorTrackOverride] = [:]
            for source in decoded.sources {
                if let tracks = source.tracks {
                    for (trackID, override) in tracks {
                        merged[trackID] = override
                    }
                }
            }

            lock.lock()
            self.fckCensorTracks = merged
            lock.unlock()

            if saveToDisk, let dir = cacheDirectoryURL {
                try? data.write(to: dir.appendingPathComponent("fckcensor_list_v2.json"), options: .atomic)
            }
            log("FckCensorData (v2) обновлена: \(merged.count) треков")
        } catch {
            log("Ошибка парсинга FckCensorData: \(error.localizedDescription)")
        }
    }

    private func applyAdditionalData(_ data: Data, saveToDisk: Bool) {
        if let flat = try? JSONDecoder().decode(YMLibertyRemoteList.self, from: data) {
            lock.lock()
            self.additionalTracks = flat.tracks
            lock.unlock()

            if saveToDisk, let dir = cacheDirectoryURL {
                try? data.write(to: dir.appendingPathComponent("fckcensor_additional.json"), options: .atomic)
            }
            log("YMCustomDB обновлена: \(flat.tracks.count) треков")
        }
    }

    private func notifyUpdate() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didUpdateNotification, object: nil)
        }
    }

    // MARK: - Связка trackId и подмена URL

    public func registerRequestedTrackID(_ trackID: String) {
        guard !trackID.isEmpty else { return }
        lock.lock()
        recentTrackIDs.removeAll { $0 == trackID }
        recentTrackIDs.insert(trackID, at: 0)
        if recentTrackIDs.count > maxRecentTrackIDs {
            recentTrackIDs.removeLast()
        }
        if let existingSource = replacedTrackSources[trackID] {
            lastTrackID = trackID
            lastTrackSource = existingSource
            lastTrackReplaced = true
        } else {
            lastTrackID = trackID
            lastTrackSource = "Штатный поток Яндекса"
            lastTrackReplaced = false
        }
        lock.unlock()
        log("API запрос трека trackId=\(trackID)")
        notifyUpdate()
    }

    public func resolveReplacementInfo(for trackID: String) -> (url: URL, sourceName: String)? {
        let config = LibertyConfig.shared
        guard config.isEnabled else { return nil }
        guard !config.isTrackExcluded(trackID) else {
            log("Трек \(trackID) в списке исключений — пропускаем")
            return nil
        }

        // Высший приоритет: ручная подмена пользователя
        if let manualStr = config.manualOverrideURL(for: trackID), let manualURL = URL(string: manualStr) {
            return (manualURL, "Ручная подмена")
        }

        lock.lock()
        let ymURLString = ymLibertyTracks[trackID]
        let fckURLString = fckCensorAudioTracks[trackID]
        let fckOverride = fckCensorTracks[trackID]
        let addURLString = additionalTracks[trackID]
        lock.unlock()

        if config.useYMLibertyDB, let ymURLString, let url = URL(string: ymURLString) {
            return (url, "Подменён (YM Liberty)")
        }

        if config.useFckCensorDB {
            if let fckURLString, let url = URL(string: fckURLString) {
                return (url, "Подменён (FckCensor)")
            }
            if let fckOverride {
                if let customAudio = fckOverride.audioUrl, let customURL = URL(string: customAudio) {
                    return (customURL, "Подменён (FckCensor)")
                }
                if let base = config.fckCensorTracksBaseURL {
                    return (base.appendingPathComponent(trackID), "Подменён (FckCensor)")
                }
            }
        }

        if config.useAdditionalDB, let addURLString, let url = URL(string: addURLString) {
            return (url, "Подменён (YMCustomDB)")
        }

        return nil
    }

    public func markTrackReplaced(trackID: String, sourceName: String) {
        lock.lock()
        lastTrackID = trackID
        lastTrackSource = sourceName
        lastTrackReplaced = true
        lastReplacedTrackID = trackID
        lastReplacedSource = sourceName
        replacedTrackSources[trackID] = sourceName
        lock.unlock()
        log("ПОДМЕНА trackId=\(trackID) -> \(sourceName)")
        notifyUpdate()
    }

    private func resolveReplacement(for trackID: String) -> (url: URL, sourceName: String)? {
        resolveReplacementInfo(for: trackID)
    }

    @objc(resolveAudioURLFor:)
    public func resolveAudioURL(for originalURL: URL) -> URL? {
        guard LibertyConfig.shared.isEnabled else { return nil }

        let host = originalURL.host?.lowercased() ?? ""
        let isYandexAudioHost = host.contains("yandex.net")
            || host.contains("yandex.ru")
            || host.contains("strm.yandex")

        guard isYandexAudioHost else { return nil }

        let candidateID: String?
        if let extractedID = extractTrackID(from: originalURL) {
            candidateID = extractedID
        } else {
            lock.lock()
            candidateID = recentTrackIDs.first
            lock.unlock()
        }

        guard let trackID = candidateID else { return nil }

        if let match = resolveReplacement(for: trackID) {
            lock.lock()
            lastTrackID = trackID
            lastTrackSource = match.sourceName
            lastTrackReplaced = true
            replacedTrackSources[trackID] = match.sourceName
            lock.unlock()
            log("ПОДМЕНА trackId=\(trackID) -> \(match.sourceName)")
            notifyUpdate()
            return match.url
        }

        return nil
    }

    public func extractTrackID(from url: URL) -> String? {
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let queryItems = components.queryItems {
            for item in queryItems where item.name == "trackId" || item.name == "track-id" {
                if let val = item.value, val.allSatisfy(\.isNumber), !val.isEmpty {
                    return val
                }
            }
        }

        let pathComponents = url.pathComponents
        if let tracksIndex = pathComponents.firstIndex(of: "tracks"),
           tracksIndex + 1 < pathComponents.count {
            let candidate = pathComponents[tracksIndex + 1]
            let digitsOnly = candidate.split(separator: ":").first.map(String.init) ?? candidate
            if digitsOnly.allSatisfy(\.isNumber), !digitsOnly.isEmpty {
                return digitsOnly
            }
        }

        return nil
    }

    public func log(_ message: String) {
        let timestamp = timeFormatter.string(from: Date())
        let line = "[\(timestamp)] \(message)"

        lock.lock()
        logBuffer.append(line)
        if logBuffer.count > maxLogEntries {
            logBuffer.removeFirst(logBuffer.count - maxLogEntries)
        }
        lock.unlock()

        if LibertyConfig.shared.enableDebugLogging {
            logger.info("[YMLiberty] \(message, privacy: .public)")
        }
    }
}
