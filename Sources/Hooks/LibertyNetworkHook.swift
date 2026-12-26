import Foundation

/// Перехватчик сетевых запросов Яндекс Музыки (`URLProtocol`).
/// 1. Фиксирует `trackId` при запросах `download-info` / `get-file-info`.
/// 2. Позволяет подменять метаданные трека (название, обложку) из `list_v2.json`.
@objc(LibertyNetworkHook)
@objcMembers
public final class LibertyNetworkHook: NSObject {
    public static func install() {
        URLProtocol.registerClass(LibertyURLProtocol.self)
    }

    /// Вызывается из Obj-C swizzling `NSURLSessionConfiguration.protocolClasses`
    /// чтобы наш URLProtocol гарантированно попадал в кастомные сессии Яндекс Музыки.
    @objc(injectProtocolClassInto:)
    public static func injectProtocolClass(into existing: [AnyClass]?) -> [AnyClass] {
        var classes = existing ?? []
        if !classes.contains(where: { $0 === LibertyURLProtocol.self }) {
            classes.insert(LibertyURLProtocol.self, at: 0)
        }
        return classes
    }
}

private final class LibertyURLProtocol: URLProtocol, URLSessionDataDelegate {
    private static let handledKey = "com.ymliberty.urlprotocol.handled"

    private var internalTask: URLSessionDataTask?
    private var receivedData = Data()

    override class func canInit(with request: URLRequest) -> Bool {
        guard LibertyConfig.shared.isEnabled else { return false }
        guard URLProtocol.property(forKey: handledKey, in: request) == nil else { return false }
        guard let url = request.url, let host = url.host?.lowercased() else { return false }

        // Перехватываем только API-запросы Яндекс Музыки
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
            return
        }
        URLProtocol.setProperty(true, forKey: Self.handledKey, in: mutableRequest)

        // Регистрируем trackId до прихода ответа, чтобы AVURLAsset знал, какой трек сейчас запускается
        if let url = request.url,
           let trackID = LibertyDatabase.shared.extractTrackID(from: url) {
            LibertyDatabase.shared.registerRequestedTrackID(trackID)
        }

        let config = URLSessionConfiguration.default
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        internalTask = session.dataTask(with: mutableRequest as URLRequest)
        internalTask?.resume()
    }

    override func stopLoading() {
        internalTask?.cancel()
        internalTask = nil
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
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
    }
}
