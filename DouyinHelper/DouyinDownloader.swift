import Foundation
import AVFoundation
import Photos

/// 与 Android 版一致的链接解析 + 无水印地址预取 + 下载/校验逻辑
enum DouyinDownloader {

    static let desktopUA = JSConstants.desktopUA
    static let mobileUA = JSConstants.mobileUA

    struct ResolveResult {
        let target: String      // 直连视频页 https://www.douyin.com/video/<id>
        let videoId: String
        let serverCleanUrl: String
        let sharePageUrl: String
    }

    struct CandidateResult {
        let fileURL: URL
        let note: String
    }

    enum DownloadError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self {
            case .message(let s): return s
            }
        }
    }

    // MARK: - 通用请求

    /// 不自动跟随 302 的会话：用于手动跟随短链并保留完整分享页 Location
    private static let noRedirectDelegate = NoRedirectDelegate()
    private static let noRedirectSession = URLSession(
        configuration: ephemeralConfig(), delegate: noRedirectDelegate, delegateQueue: nil)
    private static let normalSession = URLSession(configuration: .default)

    private static func ephemeralConfig() -> URLSessionConfiguration {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        return cfg
    }

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func request(_ url: String, method: String = "GET",
                                headers: [String: String] = [:],
                                timeout: TimeInterval = 15,
                                followRedirects: Bool = true) async throws -> (Data, HTTPURLResponse) {
        guard let u = URL(string: url) else { throw DownloadError.message("地址无效") }
        var req = URLRequest(url: u)
        req.httpMethod = method
        req.timeoutInterval = timeout
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let session = followRedirects ? normalSession : noRedirectSession
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw DownloadError.message("响应异常") }
        return (data, http)
    }

    // MARK: - 链接识别

    /// 从任意分享文本里抓出第一个 http(s) 链接
    static func extractUrl(_ text: String?) -> String? {
        guard let text = text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let pattern = "https?://[^\\s，。、；\"'<>]+"
        guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
        return String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "。，；. "))
    }

    static func videoId(_ raw: String) -> String? {
        let pattern = "/(?:share/)?video/(\\d+)"
        guard let range = raw.range(of: pattern, options: .regularExpression) else { return nil }
        let m = String(raw[range])
        let digits = m.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
        return digits.last
    }

    // MARK: - 解析短链 + SSR 预取无水印地址

    /// 对应 Android resolveTarget() + fetchCleanUrl()
    static func resolveTarget(_ url: String) async -> ResolveResult {
        var target = url
        var sharePageUrl = ""
        var serverCleanUrl = ""
        var finalUrl = url

        do {
            var cur = url
            for _ in 0...5 {
                let (_, http) = try await request(cur, headers: ["User-Agent": mobileUA],
                                                  timeout: 10, followRedirects: false)
                if (300...399).contains(http.statusCode),
                   let loc = http.value(forHTTPHeaderField: "Location"), !loc.isEmpty {
                    let next: String
                    if loc.hasPrefix("http") {
                        next = loc
                    } else if let base = URL(string: cur), let rel = URL(string: loc, relativeTo: base) {
                        next = rel.absoluteString
                    } else {
                        break
                    }
                    if next.contains("iesdouyin.com/share/video/") && sharePageUrl.isEmpty {
                        sharePageUrl = next
                    }
                    cur = next
                    finalUrl = next
                } else {
                    finalUrl = cur
                    break
                }
            }
            if let id = videoId(finalUrl), !id.isEmpty {
                target = "https://www.douyin.com/video/\(id)"
                serverCleanUrl = await fetchCleanUrl(id, sharePageUrl: sharePageUrl)
                return ResolveResult(target: target, videoId: id,
                                     serverCleanUrl: serverCleanUrl, sharePageUrl: sharePageUrl)
            }
        } catch {
            // 解析失败就退回原链接，交给 WKWebView 自己跳转
        }
        return ResolveResult(target: target, videoId: "",
                             serverCleanUrl: serverCleanUrl, sharePageUrl: sharePageUrl)
    }

    /// 从分享页 SSR 提取 video_id，构造无水印合流 play 地址
    static func fetchCleanUrl(_ awemeId: String, sharePageUrl: String) async -> String {
        var pages: [String] = []
        if sharePageUrl.hasPrefix("http") { pages.append(sharePageUrl) }
        pages.append("https://www.iesdouyin.com/share/video/\(awemeId)/")

        for page in pages {
            for agent in [mobileUA, desktopUA] {
                do {
                    let (data, _) = try await request(page, headers: ["User-Agent": agent],
                                                      timeout: 15, followRedirects: true)
                    guard let html = String(data: data, encoding: .utf8) ??
                            String(data: data, encoding: .isoLatin1) else { continue }
                    if let vid = firstCapture(html, pattern: "\"play_addr\"\\s*:\\s*\\{[^}]*?\"uri\"\\s*:\\s*\"([^\"]+)\"")
                        ?? firstCapture(html, pattern: "playwm/\\?[^\"\\s]*?video_id=([^\"&\\s]+)"),
                       vid.hasPrefix("v") {
                        return "https://aweme.snssdk.com/aweme/v1/play/?video_id=\(vid)&ratio=720p&line=0"
                    }
                    if let alt = firstCapture(html, pattern: "https://[^\"\\s]*?/aweme/v1/playwm/\\?[^\"\\s<]+") {
                        let clean = alt.replacingOccurrences(of: "playwm", with: "play")
                        if clean.hasPrefix("http") { return clean }
                    }
                } catch { }
            }
        }
        return ""
    }

    private static func firstCapture(_ text: String, pattern: String) -> String? {
        guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
        let matched = String(text[range])
        // 捕获组：用 NSRegularExpression 精确取 group 1
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = matched as NSString
        guard let m = regex.firstMatch(in: matched, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    // MARK: - 下载与指纹校验

    static func isVideoCdn(_ u: String) -> Bool {
        let s = u.lowercased()
        if s.contains(".m3u8") { return false }
        if s.contains("image") || s.contains("/thumb/") { return false }
        if s.contains("/audio/") || s.contains("audio_only") || s.contains(".m4a") ||
            s.contains(".mp3") || s.contains("&type=audio") || s.contains("music") { return false }
        return s.contains("douyinvod.com") || s.contains("/video/tos/") ||
            s.contains("byteimg.com") || s.contains("ixigua.com") ||
            s.contains("aweme.snssdk.com/aweme/v1/play") ||
            (s.contains(".mp4") && !s.contains("image"))
    }

    static func hasWatermarkMark(_ finalURL: String) -> Bool {
        let low = finalURL.lowercased()
        return low.contains("playwm") || low.contains("logo_type") ||
            low.contains("aweme_search_suffix") || low.contains("lr=")
    }

    /// 单地址流式下载到临时文件；返回 (本地文件URL, 最终重定向URL)
    static func saveOne(url: String, fileName: String) async throws -> (URL, String) {
        guard let u = URL(string: url) else { throw DownloadError.message("地址无效") }
        var req = URLRequest(url: u)
        req.timeoutInterval = 60
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("https://www.douyin.com/", forHTTPHeaderField: "Referer")

        let isCleanPrefetch = url.contains("aweme.snssdk.com/aweme/v1/play/")
        let session: URLSession
        if isCleanPrefetch {
            let cfg = ephemeralConfig()
            cfg.timeoutIntervalForRequest = 20
            cfg.timeoutIntervalForResource = 300
            session = URLSession(configuration: cfg)
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 20
            cfg.timeoutIntervalForResource = 300
            session = URLSession(configuration: cfg)
        }
        defer { session.finishTasksAndInvalidate() }

        let (bytes, response) = try await session.bytes(from: req)
        guard let http = response as? HTTPURLResponse else {
            throw DownloadError.message("响应异常")
        }
        if !(200...299).contains(http.statusCode) {
            throw DownloadError.message("HTTP \(http.statusCode) ctype=\(http.value(forHTTPHeaderField: "Content-Type") ?? "-") len=\(http.value(forHTTPHeaderField: "Content-Length") ?? "-")")
        }
        let finalUrl = response.url?.absoluteString ?? url
        if hasWatermarkMark(finalUrl) {
            throw DownloadError.message("返回带水印流")
        }

        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: fileURL)
        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        for try await chunk in bytes {
            try handle.write(contentsOf: chunk)
        }
        return (fileURL, finalUrl)
    }

    static func firstVideoIdInUrl(_ url: String) -> String? {
        firstCapture(url, pattern: "video_id=([^&\\s\"]+)")
    }

    /// 比对下载文件与浏览器正在播放的视频指纹
    static func checkFingerprint(fileURL: URL, dur: Int64, w: Int, h: Int,
                                 trustedSource: Bool) -> (Bool, String) {
        let asset = AVURLAsset(url: fileURL)
        let fdur = Int64(asset.duration.seconds * 1000)
        let vTracks = asset.tracks(withMediaType: .video)
        let size = vTracks.first?.naturalSize ?? .zero
        let fw = Int(size.width.rounded())
        let fh = Int(size.height.rounded())

        if vTracks.isEmpty && fdur > 0 {
            return (false, "纯音频无画面(\(fdur)ms)换地址")
        }
        if dur <= 0 && w <= 0 { return (true, "文件\(fdur)ms/\(fw)x\(fh)，无指纹放行") }
        let tol: Int64 = 8000
        let durOk = dur <= 0 || fdur <= 0 || abs(fdur - dur) <= tol
        let sizeOk = trustedSource || w <= 0 || h <= 0 || fw <= 0 || fh <= 0 ||
            (abs(fw - w) <= 4 && abs(fh - h) <= 4)
        let ok = durOk && sizeOk
        return (ok, "文件\(fdur)ms/\(fw)x\(fh) vs 播放\(dur)ms/\(w)x\(h)")
    }

    /// 静默保存到「照片」；若相册权限被拒，则退回「文件」App 可见的文档目录
    @MainActor
    static func saveToLibrary(fileURL: URL, fileName: String) async throws -> String {
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            }
            return "已保存到「照片」：\(fileName)"
        } catch {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let target = docs.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: fileURL, to: target)
            return "已保存到「文件」App（本 App 目录）：\(fileName)"
        }
    }

    static func friendlyError(_ error: Error) -> String {
        let ns = error as NSError
        if let e = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            let s = e.localizedFailureReason ?? e.localizedDescription
            return s
        }
        return ns.localizedFailureReason ?? ns.localizedDescription
    }
}
