import CoreGraphics
import Foundation
import Testing
import UIKit

@testable import Poppo

// Poppo のキーボードの板の上の端の印 (Shared/KeyboardView.swift の KeyboardMarkerView) を、画面の画像から見つける処理
// (poppoKeyboardTopEdge(image:)) を確かめる。
// 取り込みの映像は、描いた色そのままでは届かない (縮む・圧縮される・色の表し方が変わる) ため、画像を崩しても見つかることと、
// キーボードが映っていない画面 (チャットの画面の見本・緑がかった青の吹き出し・システムのキーボード) を印とみなさないことの両側を見る

/// テストのバンドル (見本の画像が入っている) を `Bundle(for:)` で引くための型。
/// テストは本体アプリの中で動き、`Bundle.main` は本体アプリを指すため、テストのバンドルにある class が要る
nonisolated private final class KeyboardMarkerTestBundleLocator {}

/// 印の検出を確かめる画面の発言
private let keyboardMarkerTestMessages = [
    ClosedLoopChatMessage(speakerName: "Mira Solberg", timeText: "10:42 AM", text: "Can you review the new onboarding flow today?", isFromUser: false),
    ClosedLoopChatMessage(speakerName: "Kenji Arai", timeText: "10:45 AM", text: "Sure, I will take a look after lunch.", isFromUser: true),
]

/// キーボードに出す読み取り結果の見本
private let keyboardMarkerTestReading = LatestReading(
    capturedAt: Date(timeIntervalSinceReferenceDate: 1000),
    messages: [
        TranslatedMessage(originalText: "Can you review the new onboarding flow today?", translatedText: "今日、新しいオンボーディングの流れを見てもらえますか？")
    ],
    replySuggestions: [ReplySuggestion(text: "Sounds good, thanks!", meaning: "いいですね、ありがとう！")]
)

/// 画面の形・外観・キーボードの組の画面を描いて、画像にして返す
private func keyboardMarkerTestFrame(
    layout: ClosedLoopChatLayout,
    isDarkMode: Bool,
    keyboard: ClosedLoopKeyboardKind?,
    keyboardVisibleFraction: Double
) async throws -> CGImage {
    var screen = ClosedLoopScreen(
        chatTitle: "#design-team",
        layout: layout,
        messages: keyboardMarkerTestMessages,
        draftText: "",
        keyboard: keyboard,
        isDarkMode: isDarkMode
    )
    screen.keyboardVisibleFraction = keyboardVisibleFraction
    let renderer = ClosedLoopFrameRenderer(screen: screen, keyboardReading: keyboardMarkerTestReading, now: Date(timeIntervalSinceReferenceDate: 1060))
    defer {
        renderer.invalidate()
    }
    return try #require(
        await renderer.renderFrame(
            screen: screen,
            keyboardReading: keyboardMarkerTestReading,
            keyboardScreens: [],
            keyboardScreenThumbnails: [:],
            now: Date(timeIntervalSinceReferenceDate: 1060)
        )
    )
}

/// 取り込みの映像が届くまでに起きうる、画像の崩れ方
nonisolated enum KeyboardMarkerImageDegradation: String, CaseIterable, Sendable {
    /// 崩さない
    case none
    /// 粗い JPEG にする (動画にした時の圧縮に近い、色のにじみとブロックの乱れ)
    case jpeg
    /// 幅 390 画素 (3 分の 1 ほど) に縮める
    case downscaled
    /// 幅 390 画素に縮めてから粗い JPEG にする
    case downscaledJPEG
    /// sRGB の値を、広い色域 (Display P3) の値として読ませる (色が濃い方へずれる)
    case srgbValuesReadAsDisplayP3
    /// 広い色域 (Display P3) に直した値を、sRGB の値として読ませる (色が薄い方へずれる)
    case displayP3ValuesReadAsSRGB
}

/// image を width の幅に縮めた画像を、colorSpace の色の表し方で描き直して返す
private func redrawnImage(image: CGImage, width: Int, colorSpace: CGColorSpace) throws -> CGImage {
    let height = image.height * width / image.width
    let context = try #require(
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    )
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
}

/// image を粗い JPEG にしてから読み直した画像を返す
private func jpegImage(image: CGImage) throws -> CGImage {
    // 0.3: 文字の縁のにじみとブロックの乱れが目で見て分かる粗さ。取り込みの動画 (H.264) の圧縮より粗い側に倒す
    try #require(UIImage(cgImage: image).jpegData(compressionQuality: 0.3).flatMap { UIImage(data: $0) }?.cgImage)
}

/// image を degradation の崩れ方で崩した画像を返す
private func degradedImage(image: CGImage, degradation: KeyboardMarkerImageDegradation) throws -> CGImage {
    let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let displayP3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
    switch degradation {
    case .none:
        return image
    case .jpeg:
        return try jpegImage(image: image)
    case .downscaled:
        return try redrawnImage(image: image, width: 390, colorSpace: srgb)
    case .downscaledJPEG:
        return try jpegImage(image: try redrawnImage(image: image, width: 390, colorSpace: srgb))
    case .srgbValuesReadAsDisplayP3:
        return try #require(try redrawnImage(image: image, width: image.width, colorSpace: srgb).copy(colorSpace: displayP3))
    case .displayP3ValuesReadAsSRGB:
        return try #require(try redrawnImage(image: image, width: image.width, colorSpace: displayP3).copy(colorSpace: srgb))
    }
}

/// 画面の形と外観の組
private nonisolated let keyboardMarkerTestAppearances: [(layout: ClosedLoopChatLayout, isDarkMode: Bool)] = [(.thread, false), (.thread, true), (.bubble, false), (.bubble, true)]

/// Poppo のキーボードが出きった画面は、画像を崩しても、印が板の上の端の位置に見つかること
@Test(arguments: KeyboardMarkerImageDegradation.allCases)
func poppoKeyboardTopEdgeFindsMarkerInDegradedFrames(degradation: KeyboardMarkerImageDegradation) async throws {
    for appearance in keyboardMarkerTestAppearances {
        let keyboardTopEdge = poppoKeyboardTopEdge(
            image: try degradedImage(
                image: try await keyboardMarkerTestFrame(layout: appearance.layout, isDarkMode: appearance.isDarkMode, keyboard: .poppo, keyboardVisibleFraction: 1),
                degradation: degradation
            )
        )
        // 板の上の端は、画面の下の端から、板の高さとシステムの帯の高さだけ上にある
        let expectedTopEdge = (closedLoopScreenSize.height - closedLoopKeyboardDockHeight - keyboardPanelHeight) / closedLoopScreenSize.height
        print("KEYBOARD_MARKER degradation=\(degradation.rawValue) layout=\(appearance.layout) dark=\(appearance.isDarkMode) edge=\(keyboardTopEdge.map { "\($0)" } ?? "nil") expected=\(expectedTopEdge)")
        // 0.01: 印の高さ (4 point) と上の余白 (2 point) を合わせた 6 point (画面の高さの 0.7%) より少し広い幅
        #expect(abs(try #require(keyboardTopEdge) - expectedTopEdge) < 0.01, "\(appearance.layout) dark=\(appearance.isDarkMode)")
    }
}

/// Poppo のキーボードが出てくる動きの途中 (下の端から 4 割だけ見えている) の画面でも、画像を崩しても、印が見つかること
@Test(arguments: KeyboardMarkerImageDegradation.allCases)
func poppoKeyboardTopEdgeFindsMarkerInSlidingKeyboardFrames(degradation: KeyboardMarkerImageDegradation) async throws {
    for appearance in keyboardMarkerTestAppearances {
        let frame = try await keyboardMarkerTestFrame(layout: appearance.layout, isDarkMode: appearance.isDarkMode, keyboard: .poppo, keyboardVisibleFraction: 0.4)
        #expect(frame.width > 0)
        #expect(poppoKeyboardTopEdge(image: try degradedImage(image: frame, degradation: degradation)) != nil, "\(appearance.layout) dark=\(appearance.isDarkMode)")
    }
}

/// キーボードが出ていない画面と、システムのキーボードが出ている画面は、画像を崩しても、印が見つからないこと
@Test(arguments: KeyboardMarkerImageDegradation.allCases)
func poppoKeyboardTopEdgeFindsNoMarkerWithoutPoppoKeyboard(degradation: KeyboardMarkerImageDegradation) async throws {
    for appearance in keyboardMarkerTestAppearances {
        for keyboard in [nil, ClosedLoopKeyboardKind.systemKana, .systemQwerty] {
            let frame = try await keyboardMarkerTestFrame(layout: appearance.layout, isDarkMode: appearance.isDarkMode, keyboard: keyboard, keyboardVisibleFraction: 1)
            #expect(frame.width > 0)
            #expect(
                poppoKeyboardTopEdge(image: try degradedImage(image: frame, degradation: degradation)) == nil,
                "\(appearance.layout) dark=\(appearance.isDarkMode) keyboard=\(String(describing: keyboard))"
            )
        }
    }
}

/// チャットの画面の画像の見本 (PoppoTests/ChatScreenSamples/。キーボードは映っていない) は、どれも印が見つからないこと
@Test func poppoKeyboardTopEdgeFindsNoMarkerInChatScreenSamples() throws {
    let sampleURLs = try #require(Bundle(for: KeyboardMarkerTestBundleLocator.self).urls(forResourcesWithExtension: "png", subdirectory: nil))
        .filter { $0.lastPathComponent.hasPrefix("chat-screen-sample-") }
    // 見本が 1 枚も引けていない時は、何も確かめていない
    #expect(sampleURLs.count >= 6)
    for sampleURL in sampleURLs {
        #expect(poppoKeyboardTopEdge(image: try #require(UIImage(contentsOfFile: sampleURL.path())?.cgImage)) == nil, "\(sampleURL.lastPathComponent)")
    }
}

/// Poppo のキーボードの印の、明るい色 (isOn が true) か暗い色 (false) を CGColor にして返す
func keyboardMarkerCGColor(isOn: Bool) -> CGColor {
    let color = isOn ? keyboardMarkerOnColor : keyboardMarkerOffColor
    return CGColor(srgbRed: color.red / 255, green: color.green / 255, blue: color.blue / 255, alpha: 1)
}

/// 幅いっぱいの画面を描く context に、Poppo のキーボードの印と同じ横の位置と幅で、色 (colors。左から) を並べて塗る。
/// y は印の下の端 (CGContext は下の端が原点)、height は印の高さ (どちらも画素)
func fillKeyboardMarkerShape(context: CGContext, colors: [CGColor], y: CGFloat, height: CGFloat) {
    for (index, color) in colors.enumerated() {
        context.setFillColor(color)
        context.fill(
            CGRect(
                x: CGFloat(context.width) * (0.5 - keyboardMarkerWidthRatio / 2 + keyboardMarkerWidthRatio * CGFloat(index) / CGFloat(colors.count)),
                y: y,
                width: CGFloat(context.width) * keyboardMarkerWidthRatio / CGFloat(colors.count),
                height: height
            )
        )
    }
}

/// 印の 2 色で塗った帯や吹き出しがあっても、印の並びでなければ、印が見つからないこと
/// (印の明るい色だけの帯・暗い色だけの帯・印と明暗が逆の並び・印の色の吹き出しが並ぶ画面)
@Test func poppoKeyboardTopEdgeFindsNoMarkerInMarkerColoredShapes() throws {
    let width = 1206
    let height = 2622
    let onColor = keyboardMarkerCGColor(isOn: true)
    let offColor = keyboardMarkerCGColor(isOn: false)
    /// 白い画面に draw で描いた画像を返す
    func image(draw: (CGContext) -> Void) throws -> CGImage {
        let context = try #require(
            CGColorSpace(name: CGColorSpace.sRGB).flatMap {
                CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: $0, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            }
        )
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw(context)
        return try #require(context.makeImage())
    }
    /// color の 1 色で塗った、画面の幅いっぱいの帯がある画像を返す
    func bandImage(color: CGColor) throws -> CGImage {
        try image { context in
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 1000, width: width, height: 200))
        }
    }
    /// 印と同じ位置・同じ大きさに、12 個の色 (colors。左から) を並べた画像を返す
    func markerShapedImage(colors: [CGColor]) throws -> CGImage {
        try image { context in
            fillKeyboardMarkerShape(context: context, colors: colors, y: 1000, height: 12)
        }
    }
    #expect(poppoKeyboardTopEdge(image: try bandImage(color: onColor)) == nil)
    #expect(poppoKeyboardTopEdge(image: try bandImage(color: offColor)) == nil)
    // 印の並びそのものは見つかる (下の「見つからない」が、図形の位置や大きさのせいでないことを確かめる)
    #expect(poppoKeyboardTopEdge(image: try markerShapedImage(colors: keyboardMarkerBits.map { $0 ? onColor : offColor })) != nil)
    // 明暗が逆の並び
    #expect(poppoKeyboardTopEdge(image: try markerShapedImage(colors: keyboardMarkerBits.map { $0 ? offColor : onColor })) == nil)
    // 印と同じ明暗の並びで、青が足りない色 (緑。緑と赤の差だけが印の色と同じ)
    #expect(
        poppoKeyboardTopEdge(
            image: try markerShapedImage(
                colors: keyboardMarkerBits.map { $0 ? CGColor(srgbRed: 43 / 255, green: 181 / 255, blue: 50 / 255, alpha: 1) : CGColor(srgbRed: 10 / 255, green: 75 / 255, blue: 15 / 255, alpha: 1) }
            )
        ) == nil
    )
    // 印と同じ明暗の並びで、緑と赤の差が足りない色 (紫がかった青。青と赤の差だけが印の色と同じ)
    #expect(
        poppoKeyboardTopEdge(
            image: try markerShapedImage(
                colors: keyboardMarkerBits.map { $0 ? CGColor(srgbRed: 170 / 255, green: 181 / 255, blue: 230 / 255, alpha: 1) : CGColor(srgbRed: 65 / 255, green: 75 / 255, blue: 120 / 255, alpha: 1) }
            )
        ) == nil
    )
    // 印の色の吹き出しが並ぶ画面
    #expect(
        poppoKeyboardTopEdge(
            image: try image { context in
                for row in 0..<8 {
                    context.setFillColor(row.isMultiple(of: 2) ? onColor : offColor)
                    context.fill(CGRect(x: row.isMultiple(of: 2) ? 400 : 60, y: 300 + row * 260, width: 740, height: 180))
                }
            }
        ) == nil
    )
}
