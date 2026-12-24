import SwiftUI
import UIKit

private let cPageBg = Color(red: 0.961, green: 0.969, blue: 0.984)      // #F5F7FB
private let cCardBg = Color.white
private let cPrimary = Color(red: 0.357, green: 0.431, blue: 0.961)     // #5B6EF5
private let cDark = Color(red: 0.243, green: 0.318, blue: 0.784)        // #3E51C8
private let cAccent = Color(red: 0.0, green: 0.761, blue: 0.659)        // #00C2A8
private let cTextPrimary = Color(red: 0.122, green: 0.141, blue: 0.188) // #1F2430
private let cTextSecondary = Color(red: 0.478, green: 0.514, blue: 0.580) // #7A8394
private let cDivider = Color(red: 0.910, green: 0.922, blue: 0.949)     // #E8EBF2
private let cTipBg = Color(red: 1.0, green: 0.957, blue: 0.878)         // #FFF4E0
private let cTipBorder = Color(red: 1.0, green: 0.878, blue: 0.659)     // #FFE0A8
private let cTipText = Color(red: 0.541, green: 0.427, blue: 0.0)       // #8A6D00

private let brandGradient = LinearGradient(
    colors: [cPrimary, cDark, cAccent],
    startPoint: .topLeading, endPoint: .bottomTrailing)

private struct BottomRoundedShape: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(roundedRect: rect,
                                byRoundingCorners: [.bottomLeft, .bottomRight],
                                cornerRadii: CGSize(width: radius, height: radius))
        return Path(path.cgPath)
    }
}

struct HomeView: View {
    let onOpen: (String) -> Void

    @State private var linkText = ""
    @State private var statusText = "如遇抖音安全验证，手动完成一次后本机一般会记住。"
    @State private var toastText = ""
    @State private var lastUsedClipText: String? = nil

    init() {
        UITextView.appearance().backgroundColor = .clear
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 0) {
                    headerView
                        .padding(.bottom, -18)

                    // 主操作卡片
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            Image(systemName: "link")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(cPrimary)
                            Text("视频链接")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(cTextPrimary)
                        }

                        TextEditor(text: $linkText)
                            .font(.system(size: 14))
                            .foregroundColor(cTextPrimary)
                            .padding(10)
                            .frame(minHeight: 88, maxHeight: 130)
                            .background(Color(red: 0.969, green: 0.976, blue: 0.992))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(cDivider, lineWidth: 1))
                            .cornerRadius(12)
                            .padding(.top, 12)

                        Button {
                            pasteAndOpen()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 16, weight: .bold))
                                Text("粘贴并打开视频")
                                    .font(.system(size: 17, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(brandGradient)
                            .cornerRadius(16)
                            .shadow(color: cPrimary.opacity(0.28), radius: 8, y: 4)
                        }
                        .padding(.top, 16)
                    }
                    .padding(20)
                    .background(cCardBg)
                    .cornerRadius(16)
                    .shadow(color: Color.black.opacity(0.07), radius: 12, y: 6)
                    .padding(.horizontal, 18)

                    // 使用步骤卡片
                    VStack(alignment: .leading, spacing: 0) {
                        Text("怎么用")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(cTextPrimary)

                        stepRow(number: "1", text: "在抖音点「分享 → 复制链接」")
                        stepRow(number: "2", text: "回到这里，点一次「粘贴并打开视频」")
                        stepRow(number: "3", text: "播放后点右上角「保存视频」，完成自动退出")
                    }
                    .padding(20)
                    .background(cCardBg)
                    .cornerRadius(16)
                    .shadow(color: Color.black.opacity(0.05), radius: 8, y: 3)
                    .padding(.horizontal, 18)
                    .padding(.top, 16)

                    // 状态提示条
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 15))
                            .foregroundColor(cTipText)
                            .padding(.top, 1)
                        Text(statusText)
                            .font(.system(size: 12))
                            .foregroundColor(cTipText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .background(cTipBg)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(cTipBorder, lineWidth: 1))
                    .cornerRadius(12)
                    .padding(.horizontal, 18)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(cPageBg.ignoresSafeArea())

            if !toastText.isEmpty {
                Text(toastText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.78))
                    .cornerRadius(10)
                    .padding(.bottom, 30)
                    .transition(.opacity)
            }
        }
        .onAppear { maybeFillClipboard() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            maybeFillClipboard()
        }
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.20))
                        .overlay(Circle().stroke(Color.white.opacity(0.40), lineWidth: 1))
                        .frame(width: 48, height: 48)
                    ZStack {
                        Circle().fill(Color.white).frame(width: 28, height: 28)
                        Path { p in
                            p.move(to: CGPoint(x: 11.5, y: 8.5))
                            p.addLine(to: CGPoint(x: 18, y: 14))
                            p.addLine(to: CGPoint(x: 11.5, y: 19.5))
                            p.close()
                        }
                        .fill(cPrimary)
                        .frame(width: 28, height: 28)
                    }
                }
                Text("视频助手 · 网页版")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundColor(.white)
            }

            Text("无弹窗看视频 · 一键保存")
                .font(.system(size: 13))
                .foregroundColor(Color.white.opacity(0.90))
                .padding(.top, 12)

            Text("电脑网页 · 无水印")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.20))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.40), lineWidth: 1))
                .cornerRadius(20)
                .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 46, leading: 26, bottom: 38, trailing: 26))
        .background(brandGradient)
        .clipShape(BottomRoundedShape(radius: 28))
    }

    private func stepRow(number: String, text: String) -> some View {
        HStack(spacing: 12) {
            Text(number)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(brandGradient)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(cTextSecondary)
        }
        .padding(.top, 16)
    }

    private func clipboardText() -> String? {
        UIPasteboard.general.string
    }

    private func maybeFillClipboard() {
        if !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        guard let text = clipboardText(), text != lastUsedClipText else { return }
        if DouyinDownloader.extractUrl(text) != nil {
            linkText = text
            lastUsedClipText = text
            statusText = "已自动读取剪贴板链接，点「粘贴并打开」即可。"
        }
    }

    private func pasteAndOpen() {
        let clip = clipboardText()
        let input = linkText
        var raw: String? = nil
        var fromClip = false

        if let c = clip, !c.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           DouyinDownloader.extractUrl(c) != nil {
            raw = c
            fromClip = true
        } else if DouyinDownloader.extractUrl(input) != nil {
            raw = input
        }

        guard let finalRaw = raw else {
            showToast("没读到链接，请先复制抖音分享文本")
            statusText = "未识别到链接，请先复制抖音分享文本，或手动填入链接。"
            return
        }

        lastUsedClipText = finalRaw
        linkText = ""
        statusText = fromClip ? "已读取剪贴板链接并打开" : "已打开视频"
        onOpen(finalRaw)
    }

    private func showToast(_ msg: String) {
        toastText = msg
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if toastText == msg { toastText = "" }
        }
    }
}
