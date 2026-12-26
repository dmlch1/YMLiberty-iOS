import Foundation
import ObjectiveC

@_silgen_name("YMLibertyWriteBootLog")
private func ymlibertyWriteBootLog(_ message: NSString)

/// Перехватчик сетевых запросов Яндекс Музыки (`URLProtocol`).
/// Перехватывает `get-file-info` / `get-file-info-batch` и подменяет `downloadInfo` прямо в JSON-ответе,
/// отключая AES-шифрование (`transport: "raw"`, удаление `key`).
@objc(LibertyNetworkHook)
@objcMembers
public final class LibertyNetworkHook: NSObject {
    private static let bypassSessionToken = NSObject()
    private static let bypassSessionKey = Unmanaged.passUnretained(bypassSessionToken).toOpaque()

    public static func install() {
        URLProtocol.registerClass(LibertyURLProtocol.self)
    }

    @objc(injectProtocolClassInto:)
    public static func injectProtocolClass(into existing: [AnyClass]?) -> [AnyClass] {
        var classes = existing ?? []
        if !classes.contains(where: { $0 === LibertyURLProtocol.self }) {
            classes.insert(LibertyURLProtocol.self, at: 0)
        }
        return classes
    }

    @objc(isBypassSession:)
    public static func isBypassSession(_ config: URLSessionConfiguration) -> Bool {
        (objc_getAssociatedObject(config, bypassSessionKey) as? NSNumber)?.boolValue ?? false
    }

    fileprivate static func markBypassSession(_ config: URLSessionConfiguration) {
        objc_setAssociatedObject(config, bypassSessionKey, true as NSNumber, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}

private final class LibertyURLProtocol: URLProtocol, URLSessionDataDelegate {
    private static let handledKey = "com.ymliberty.urlprotocol.handled"

    private var internalTask: URLSessionDataTask?
    private var internalSession: URLSession?
    private var receivedResponse: URLResponse?
    private var receivedData = Data()

    override class func canInit(with request: URLRequest) -> Bool {
        guard LibertyConfig.shared.isEnabled else { return false }
        guard URLProtocol.property(forKey: handledKey, in: request) == nil else { return false }
        guard let url = request.url,
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host?.lowercased() else {
            return false
        }

        guard host.contains("api.music.yandex.net") || host.contains("music.yandex.ru") else {
            return false
        }

        let path = url.path.lowercased()
        return path.contains("get-file-info") || path.contains("download-info")
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let mutableRequest = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else {
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        URLProtocol.setProperty(true, forKey: Self.handledKey, in: mutableRequest)

        if let url = request.url,
           let trackID = LibertyDatabase.shared.extractTrackID(from: url) {
            LibertyDatabase.shared.registerRequestedTrackID(trackID)
        }

        let config = URLSessionConfiguration.ephemeral
        LibertyNetworkHook.markBypassSession(config)
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        internalSession = session
        internalTask = session.dataTask(with: mutableRequest as URLRequest)
        internalTask?.resume()
    }

    override func stopLoading() {
        internalTask?.cancel()
        internalTask = nil
        internalSession?.invalidateAndCancel()
        internalSession = nil
    }

    // MARK: - Переписывание JSON-ответа get-file-info

    private func rewriteSingleDownloadInfo(_ info: [String: Any], fallbackTrackID: String?) -> ([String: Any], Bool) {
        let tid: String?
        if let v = info["trackId"] {
            tid = String(describing: v)
        } else {
            tid = fallbackTrackID
        }
        guard let trackID = tid, !trackID.isEmpty else {
            return (info, false)
        }

        // Логируем только безопасную схему (без ключей/токенов)
        let keysList = info.keys.sorted().joined(separator: ",")
        let origTransport = String(describing: info["transport"] ?? "<nil>")
        let origCodec = String(describing: info["codec"] ?? "<nil>")
        ymlibertyWriteBootLog("[FILE_INFO] tid=\(trackID) transport=\(origTransport) codec=\(origCodec) keys=[\(keysList)]" as NSString)

        guard let match = LibertyDatabase.shared.resolveReplacementInfo(for: trackID) else {
            return (info, false)
        }

        var updated = info
        let replacementStr = match.url.absoluteString
        updated["url"] = replacementStr
        updated["urls"] = [replacementStr]
        updated["transport"] = "raw"
        updated["codec"] = "mp3"
        updated.removeValue(forKey: "key")
        updated.removeValue(forKey: "decryptionKey")
        updated.removeValue(forKey: "size")

        LibertyDatabase.shared.markTrackReplaced(trackID: trackID, sourceName: match.sourceName)
        ymlibertyWriteBootLog("[REPLACED] tid=\(trackID) src=\(match.sourceName) -> \(replacementStr)" as NSString)
        return (updated, true)
    }

    private func rewriteResponseDataIfNeeded(_ data: Data) -> Data {
        guard LibertyConfig.shared.isEnabled else { return data }
        guard let jsonObj = try? JSONSerialization.jsonObject(with: data, options: []),
              var root = jsonObj as? [String: Any],
              var result = root["result"] as? [String: Any] else {
            return data
        }

        let urlFallbackID = request.url.flatMap { LibertyDatabase.shared.extractTrackID(from: $0) }
        var didModify = false

        // 1. Одиночный get-file-info -> result.downloadInfo
        if let single = result["downloadInfo"] as? [String: Any] {
            let (newInfo, changed) = rewriteSingleDownloadInfo(single, fallbackTrackID: urlFallbackID)
            if changed {
                result["downloadInfo"] = newInfo
                didModify = true
            }
        }

        // 2. Пакетный get-file-info-batch -> result.downloadInfos
        if let batch = result["downloadInfos"] as? [[String: Any]] {
            var newBatch: [[String: Any]] = []
            newBatch.reserveCapacity(batch.count)
            for item in batch {
                let (newItem, changed) = rewriteSingleDownloadInfo(item, fallbackTrackID: nil)
                newBatch.append(newItem)
                if changed { didModify = true }
            }
            if didModify {
                result["downloadInfos"] = newBatch
            }
        }

        // 3. Прямой fallback: result сам является объектом downloadInfo
        if !didModify, result["url"] != nil || result["urls"] != nil {
            let (newResult, changed) = rewriteSingleDownloadInfo(result, fallbackTrackID: urlFallbackID)
            if changed {
                result = newResult
                didModify = true
            }
        }

        if !didModify {
            let resKeys = result.keys.sorted().joined(separator: ",")
            ymlibertyWriteBootLog("[FILE_INFO_SCHEMA] tid=\(urlFallbackID ?? "<nil>") path=\(request.url?.path ?? "") resultKeys=[\(resKeys)]" as NSString)
        }

        guard didModify else { return data }
        root["result"] = result
        return (try? JSONSerialization.data(withJSONObject: root, options: [])) ?? data
    }

    private func sanitizedResponse(for original: URLResponse, contentLength: Int) -> URLResponse {
        guard let http = original as? HTTPURLResponse, let url = http.url else {
            return original
        }
        var headers: [String: String] = [:]
        for (k, v) in http.allHeaderFields {
            let key = String(describing: k)
            let lower = key.lowercased()
            // Удаляем Content-Encoding (тело уже распаковано URLSession) и обновляем Content-Length
            if lower == "content-encoding" || lower == "content-length" || lower == "transfer-encoding" {
                continue
            }
            headers[key] = String(describing: v)
        }
        headers["Content-Length"] = String(contentLength)
        return HTTPURLResponse(url: url, statusCode: http.statusCode, httpVersion: "HTTP/1.1", headerFields: headers) ?? original
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        self.receivedResponse = response
        if let http = response as? HTTPURLResponse, http.statusCode >= 400, let url = request.url {
            let method = request.httpMethod ?? "GET"
            let host = url.host ?? ""
            let path = url.path
            LibertyDatabase.shared.log("HTTP \(http.statusCode) \(method) \(host)\(path)")
            ymlibertyWriteBootLog("[HTTP] \(http.statusCode) \(method) \(host)\(path)" as NSString)
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        receivedData.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer {
            internalSession?.finishTasksAndInvalidate()
            internalSession = nil
        }

        if let error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }

        var outputData = receivedData
        if let http = receivedResponse as? HTTPURLResponse, (200...299).contains(http.statusCode) {
            outputData = rewriteResponseDataIfNeeded(receivedData)
        }

        if let resp = receivedResponse {
            let cleanResp = sanitizedResponse(for: resp, contentLength: outputData.count)
            client?.urlProtocol(self, didReceive: cleanResp, cacheStoragePolicy: .notAllowed)
        }
        if !outputData.isEmpty {
            client?.urlProtocol(self, didLoad: outputData)
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}
