import Foundation
import ObjectiveC

@_silgen_name("YMLibertyWriteBootLog")
private func ymlibertyWriteBootLog(_ message: NSString)

/// Перехватчик сетевых запросов Яндекс Музыки (`URLProtocol`).
/// Фиксирует `trackId` при запросах `download-info` / `get-file-info`.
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
        return path.contains("download-info") || path.contains("get-file-info")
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

        // Создаём изолированную ephemeral-сессию с bypass-меткой (без рекурсии)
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

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, http.statusCode >= 400, let url = request.url {
            let method = request.httpMethod ?? "GET"
            let host = url.host ?? ""
            let path = url.path
            // Логируем только метод/хост/путь/код ответа — БЕЗ заголовков, кук, токенов и тел запросов
            LibertyDatabase.shared.log("HTTP \(http.statusCode) \(method) \(host)\(path)")
            ymlibertyWriteBootLog("[HTTP] \(http.statusCode) \(method) \(host)\(path)" as NSString)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        receivedData.append(data)
        client?.urlProtocol(self, didLoad: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            client?.urlProtocol(self, didFailWithError: error)
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
        internalSession?.finishTasksAndInvalidate()
        internalSession = nil
    }
}
