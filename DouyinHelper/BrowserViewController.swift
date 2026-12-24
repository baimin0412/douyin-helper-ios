import UIKit
import WebKit
import SwiftUI

struct BrowserView: UIViewControllerRepresentable {
    let rawText: String
    func makeUIViewController(context: Context) -> BrowserViewController {
        BrowserViewController(rawText: rawText)
    }
    func updateUIViewController(_ uiViewController: BrowserViewController, context: Context) {}
}

/// 与 Android 版「视频助手 · 网页版」一致的内置无弹窗浏览器
final class BrowserViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {

    private let rawText: String

    private var webView: WKWebView!
    private var statusView: UITextView!
    private var headerView: UIView!
    private var gradientLayer: CAGradientLayer!
    private var toastLabel: UILabel!
    private var statusHeightConstraint: NSLayoutConstraint!
    private var headerHeightConstraint: NSLayoutConstraint!

    private var currentUrl = ""
    private var targetVideoId = ""
    private var serverCleanUrl = ""
    private var sharePageUrl = ""
    private var cleanRefetched = false
    private var retrySaveOnce = true
    private var captchaWarned = false
    private var videoDetected = false
    private var switched = false
    private var currentVideoUrl = ""
    private var playwmApiUrl = ""
    private var lockedVideoUrl = ""
    private var playingDurationMs: Int64 = 0
    private var playingWidth = 0
    private var playingHeight = 0
    private var isSaving = false

    private var pollTimer: Timer?
    private var watchdogWork: DispatchWorkItem?

    init(rawText: String) {
        self.rawText = rawText
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.961, green: 0.969, blue: 0.984, alpha: 1)

        setupHeader()
        setupStatusView()
        setupWebView()
        setupToast()

        guard let url = DouyinDownloader.extractUrl(rawText) else {
            setStatus("链接无效，请返回重新粘贴")
            showToast("链接无效")
            return
        }
        setStatus("正在定位视频…")
        Task {
            let result = await DouyinDownloader.resolveTarget(url)
            await MainActor.run {
                targetVideoId = result.videoId
                serverCleanUrl = result.serverCleanUrl
                sharePageUrl = result.sharePageUrl
                currentUrl = result.target
                loadPage()
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        headerHeightConstraint.constant = view.safeAreaInsets.top + 54
        gradientLayer.frame = headerView.bounds
        toastLabel.preferredMaxLayoutWidth = view.bounds.width * 0.85
        setStatus(statusView.text ?? "")
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopTimers()
    }

    // MARK: - UI 搭建

    private func setupHeader() {
        headerView = UIView()
        headerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerView)

        gradientLayer = CAGradientLayer()
        gradientLayer.colors = [
            UIColor(red: 0.357, green: 0.431, blue: 0.961, alpha: 1).cgColor,
            UIColor(red: 0.243, green: 0.318, blue: 0.784, alpha: 1).cgColor,
            UIColor(red: 0.0, green: 0.761, blue: 0.659, alpha: 1).cgColor
        ]
        gradientLayer.startPoint = CGPoint(x: 0, y: 0)
        gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        headerView.layer.addSublayer(gradientLayer)

        let titleStack = UIStackView()
        titleStack.axis = .vertical
        titleStack.spacing = 2
        titleStack.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(titleStack)

        let title = UILabel()
        title.text = "视频助手 · 网页版"
        title.font = .systemFont(ofSize: 14, weight: .bold)
        title.textColor = .white
        titleStack.addArrangedSubview(title)

        let subtitle = UILabel()
        subtitle.text = "电脑网页 · 无水印"
        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = UIColor.white.withAlphaComponent(0.85)
        titleStack.addArrangedSubview(subtitle)

        let saveBtn = UIButton(type: .system)
        saveBtn.setTitle("保存视频", for: .normal)
        saveBtn.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        saveBtn.setTitleColor(UIColor(red: 0.357, green: 0.431, blue: 0.961, alpha: 1), for: .normal)
        saveBtn.backgroundColor = .white
        saveBtn.layer.cornerRadius = 12
        saveBtn.translatesAutoresizingMaskIntoConstraints = false
        saveBtn.addTarget(self, action: #selector(saveBtnTapped), for: .touchUpInside)
        headerView.addSubview(saveBtn)

        headerHeightConstraint = headerView.heightAnchor.constraint(equalToConstant: 54)
        NSLayoutConstraint.activate([
            headerHeightConstraint,
            titleStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 18),
            titleStack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 27),
            titleStack.trailingAnchor.constraint(lessThanOrEqualTo: saveBtn.leadingAnchor, constant: -12),
            saveBtn.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            saveBtn.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 27),
            saveBtn.widthAnchor.constraint(equalToConstant: 84),
            saveBtn.heightAnchor.constraint(equalToConstant: 34),
            headerView.topAnchor.constraint(equalTo: view.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    private func setupStatusView() {
        statusView = UITextView()
        statusView.isEditable = false
        statusView.isSelectable = false
        statusView.isScrollEnabled = true
        statusView.font = .systemFont(ofSize: 12)
        statusView.textColor = UIColor(red: 0.478, green: 0.514, blue: 0.580, alpha: 1)
        statusView.backgroundColor = .white
        statusView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        statusView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusView)

        statusHeightConstraint = statusView.heightAnchor.constraint(equalToConstant: 34)
        NSLayoutConstraint.activate([
            statusView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            statusView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusHeightConstraint
        ])
    }

    private func setupWebView() {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.userContentController.add(self, name: "dyLog")

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.customUserAgent = JSConstants.desktopUA
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: statusView.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func setupToast() {
        toastLabel = UILabel()
        toastLabel.font = .systemFont(ofSize: 13, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        toastLabel.textAlignment = .center
        toastLabel.numberOfLines = 0
        toastLabel.layer.cornerRadius = 10
        toastLabel.clipsToBounds = true
        toastLabel.alpha = 0
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastLabel)
        NSLayoutConstraint.activate([
            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -30),
            toastLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.85)
        ])
    }

    // MARK: - 页面加载与脚本注入

    private func installUserScripts() {
        let cc = webView.configuration.userContentController
        cc.removeAllUserScripts()
        let escapedId = targetVideoId.replacingOccurrences(of: "'", with: "")
        cc.addUserScript(WKUserScript(source: "window.__dyTargetId='\(escapedId)';",
                                      injectionTime: .atDocumentStart, forMainFrameOnly: false))
        cc.addUserScript(WKUserScript(source: JSConstants.hookFetchJS,
                                      injectionTime: .atDocumentStart, forMainFrameOnly: false))
        cc.addUserScript(WKUserScript(source: JSConstants.jsHideOpenBtn,
                                      injectionTime: .atDocumentEnd, forMainFrameOnly: false))
    }

    private func loadPage() {
        guard !currentUrl.isEmpty, let url = URL(string: currentUrl) else { return }
        // 打开新视频必须清空上一视频残留地址，避免下载到上一个视频
        videoDetected = false
        lockedVideoUrl = ""
        currentVideoUrl = ""
        playwmApiUrl = ""
        retrySaveOnce = true
        captchaWarned = false
        installUserScripts()
        setStatus("无水印版正在加载…")
        startWatchdog()
        startPoll()
        webView.load(URLRequest(url: url))
    }

    private func stopTimers() {
        pollTimer?.invalidate()
        pollTimer = nil
        watchdogWork?.cancel()
        watchdogWork = nil
    }

    private func startWatchdog() {
        watchdogWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.videoDetected else { return }
            Task {
                let v = await self.evalJS(JSConstants.jsCheckCaptcha)
                await MainActor.run {
                    if v == "1" {
                        self.setStatus("出现安全验证，请手动滑动一次（本机完成一次后一般不再弹）")
                        self.showToast("请手动完成滑块验证")
                    } else {
                        self.setStatus("加载较慢，请稍候；若一直无画面可重新打开一次")
                    }
                }
            }
        }
        watchdogWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
    }

    private func startPoll() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task {
                let has = await self.evalJS(JSConstants.jsHasVideo)
                if has == "1" {
                    await MainActor.run {
                        if !self.videoDetected {
                            self.videoDetected = true
                            Task { _ = await self.evalJS(JSConstants.jsAutoPlay) }
                        }
                        if self.lockedVideoUrl.isEmpty {
                            Task {
                                let raw = await self.evalJS(JSConstants.jsPlayingInfo)
                                let info = self.parsePlayingInfo(raw)
                                await MainActor.run {
                                    if info.url.hasPrefix("http") && self.lockedVideoUrl.isEmpty {
                                        self.lockedVideoUrl = info.url
                                        self.playingDurationMs = info.dur
                                        self.playingWidth = info.w
                                        self.playingHeight = info.h
                                        self.setStatus("视频已就绪，可点「保存视频」")
                                    }
                                }
                            }
                        }
                    }
                }
                if !self.captchaWarned {
                    let v = await self.evalJS(JSConstants.jsCheckCaptcha)
                    if v == "1" {
                        await MainActor.run {
                            self.captchaWarned = true
                            self.setStatus("出现安全验证，请手动滑动一次（完成一次后本机一般不再弹）")
                            self.showToast("请手动完成滑块验证")
                        }
                    }
                }
            }
        }
    }

    private func evalJS(_ js: String) async -> String {
        await withCheckedContinuation { cont in
            DispatchQueue.main.async {
                self.webView.evaluateJavaScript(js) { result, _ in
                    if let s = result as? String {
                        cont.resume(returning: s)
                    } else if let n = result as? NSNumber {
                        cont.resume(returning: n.stringValue)
                    } else {
                        cont.resume(returning: "")
                    }
                }
            }
        }
    }

    private func parsePlayingInfo(_ raw: String) -> (url: String, dur: Int64, w: Int, h: Int) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2 && s.hasPrefix("\"") && s.hasSuffix("\"") {
            s = String(s.dropFirst().dropLast())
        }
        s = s.replacingOccurrences(of: "\\/", with: "/")
        let p = s.components(separatedBy: "|")
        return (p.first ?? "",
                Int64(p.dropFirst().first ?? "") ?? 0,
                Int(p.dropFirst(2).first ?? "") ?? 0,
                Int(p.dropFirst(3).first ?? "") ?? 0)
    }

    // MARK: - 保存视频

    @objc private func saveBtnTapped() {
        saveCurrentVideo()
    }

    private func saveCurrentVideo() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            let raw = await evalJS(JSConstants.jsSaveSnapshot)
            let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "\\u0026", with: "&")
                .components(separatedBy: "|")
            let cleanJs = parts.first ?? ""
            let liveUrl = parts.dropFirst().first ?? ""
            let dur = Int64(parts.dropFirst(2).first ?? "") ?? 0
            let w = Int(parts.dropFirst(3).first ?? "") ?? 0
            let h = Int(parts.dropFirst(4).first ?? "") ?? 0

            // 打开时预取失败时，点保存现场再补取一次无水印地址
            if serverCleanUrl.isEmpty && !targetVideoId.isEmpty && !cleanRefetched {
                cleanRefetched = true
                let clean = await DouyinDownloader.fetchCleanUrl(targetVideoId, sharePageUrl: sharePageUrl)
                await MainActor.run {
                    serverCleanUrl = clean
                    isSaving = false
                    saveCurrentVideo()
                }
                return
            }

            // 有确定无水印地址时只收无水印候选，绝不静默回退到带水印流
            var candidates: [String] = []
            func add(_ s: String) { if s.hasPrefix("http") && !candidates.contains(s) { candidates.append(s) } }

            add(serverCleanUrl)
            if cleanJs.hasPrefix("http") {
                if let vid = DouyinDownloader.firstVideoIdInUrl(cleanJs), vid.hasPrefix("v") {
                    add("https://aweme.snssdk.com/aweme/v1/play/?video_id=\(vid)&ratio=720p&line=0")
                } else if cleanJs.contains("/aweme/v1/play/") && !DouyinDownloader.hasWatermarkMark(cleanJs) {
                    add(cleanJs)
                }
            }
            if candidates.isEmpty {
                // 彻底拿不到无水印地址时才用去水印后的播放器地址兜底
                if let c = toNoWatermark(liveUrl) { add(c) }
                add(currentVideoUrl)
                if candidates.isEmpty {
                    await MainActor.run {
                        isSaving = false
                        setStatus("还没抓到地址，请让视频播放几秒后再点保存")
                        showToast("请先让视频播放几秒")
                    }
                    return
                }
                await MainActor.run { showToast("无水印地址暂不可用，正在尝试兜底") }
            }
            await MainActor.run { startDownload(candidates, dur: dur, w: w, h: h) }
        }
    }

    private func toNoWatermark(_ url: String) -> String? {
        if url.contains("playwm") { return url.replacingOccurrences(of: "playwm", with: "play") }
        if playwmApiUrl.hasPrefix("http") && playwmApiUrl.contains("playwm") {
            setStatus("已生成无水印地址，正在保存…")
            return playwmApiUrl.replacingOccurrences(of: "playwm", with: "play")
        }
        return nil
    }

    private func startDownload(_ urls: [String], dur: Int64, w: Int, h: Int) {
        setStatus("正在保存…")
        let name = "douyin_video_\(Int(Date().timeIntervalSince1970 * 1000)).mp4"
        Task {
            var lastError = "未知错误"
            var saved = false
            var savedFile: URL?
            var diag = ""

            for (idx, url) in urls.enumerated() {
                let kind: String
                if url.contains("playwm") { kind = "playwm" }
                else if url.contains("play/") { kind = "play" }
                else if url.contains(".m3u8") { kind = "m3u8" }
                else if url.contains(".mp4") { kind = "mp4" }
                else { kind = "other" }

                do {
                    let (fileURL, _) = try await DouyinDownloader.saveOne(url: url, fileName: name)
                    let trusted = (url == serverCleanUrl)
                    let check = DouyinDownloader.checkFingerprint(
                        fileURL: fileURL, dur: dur, w: w, h: h, trustedSource: trusted)
                    if check.0 {
                        saved = true
                        savedFile = fileURL
                        diag += "#\(idx + 1) \(kind) OK \(check.1)\n"
                        break
                    } else {
                        diag += "#\(idx + 1) \(kind) 视频不符(\(check.1))，换地址\n"
                        lastError = "抓到的视频与正在播放的不一致"
                        try? FileManager.default.removeItem(at: fileURL)
                    }
                } catch {
                    lastError = DouyinDownloader.friendlyError(error)
                    diag += "#\(idx + 1) \(kind) \(lastError)\n"
                    try? FileManager.default.removeItem(
                        at: FileManager.default.temporaryDirectory.appendingPathComponent(name))
                }
            }

            let detail = diag.trimmingCharacters(in: .whitespacesAndNewlines)
            await MainActor.run {
                isSaving = false
                if saved, let fileURL = savedFile {
                    setStatus("正在写入相册…\n\(detail)")
                    Task {
                        do {
                            let note = try await DouyinDownloader.saveToLibrary(fileURL: fileURL, fileName: name)
                            try? FileManager.default.removeItem(at: fileURL)
                            await MainActor.run {
                                setStatus("\(note)，正在关闭…")
                                showToast("视频已保存")
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { exit(0) }
                            }
                        } catch {
                            let err = DouyinDownloader.friendlyError(error)
                            await MainActor.run {
                                setStatus("保存失败:\(err)\n\(detail)")
                                showToast("保存失败：\(err)")
                            }
                        }
                    }
                } else if retrySaveOnce && !targetVideoId.isEmpty {
                    retrySaveOnce = false
                    setStatus("无水印地址失效，正在重新获取…\n\(detail)")
                    showToast("正在重新获取无水印地址")
                    Task {
                        let clean = await DouyinDownloader.fetchCleanUrl(
                            targetVideoId, sharePageUrl: sharePageUrl)
                        await MainActor.run {
                            serverCleanUrl = clean
                            saveCurrentVideo()
                        }
                    }
                } else {
                    setStatus("保存失败:\(lastError)\n\(detail)")
                    showToast("保存失败：\(lastError)")
                }
            }
        }
    }

    // MARK: - 状态提示

    private func setStatus(_ text: String) {
        statusView.text = text
        let fit = statusView.sizeThatFits(CGSize(width: max(view.bounds.width, 320), height: .greatestFiniteMagnitude))
        statusHeightConstraint.constant = min(max(fit.height + 4, 34), 96)
        statusView.scrollRangeToVisible(NSRange(location: (statusView.text ?? "").count, length: 0))
    }

    private func showToast(_ msg: String) {
        toastLabel.text = msg
        toastLabel.preferredMaxLayoutWidth = view.bounds.width * 0.85
        UIView.animate(withDuration: 0.2, animations: { self.toastLabel.alpha = 1 }) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                UIView.animate(withDuration: 0.2) { self.toastLabel.alpha = 0 }
            }
        }
    }

    // MARK: - WKNavigationDelegate / WKUIDelegate

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = (navigationAction.request.url?.scheme ?? "").lowercased()
        if !["http", "https", "about", "data", "blob"].contains(scheme) {
            setStatus("已拦截 App 跳转（不会弹窗）")
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            _ = await evalJS(JSConstants.jsHideOpenBtn)
            let pageUrl = webView.url?.absoluteString ?? ""
            let lower = pageUrl.lowercased()
            await MainActor.run {
                if lower.contains("verify") || lower.contains("captcha") {
                    setStatus("出现安全验证，请手动滑动完成（本机之后一般不再弹）")
                } else if videoDetected {
                    setStatus("视频已就绪，可点「保存视频」")
                }
                if !switched && pageUrl.contains("iesdouyin.com"),
                   let id = DouyinDownloader.videoId(pageUrl), !id.isEmpty {
                    switched = true
                    targetVideoId = id
                    currentUrl = "https://www.douyin.com/video/\(id)"
                    loadPage()
                }
            }
        }
    }

    /// 屏蔽页面 alert/confirm 弹窗，保持无打扰体验
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        completionHandler()
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(false)
    }
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        completionHandler(nil)
    }
}

// MARK: - WKScriptMessageHandler（保留扩展点）
extension BrowserViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {}
}
