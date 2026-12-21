import Photos
import UIKit

/// 写真ライブラリの一番新しいスクリーンショットを、利用者が今撮ったものとして読むまでの、撮ってからの秒数の上限。
/// 写真ライブラリが変わった知らせは、スクリーンショットの保存のほか、写真の追加・削除でも届くため、前に撮ったスクリーンショットを読まないよう、撮った時刻で絞る。
/// 10 秒: 実機 (ビルド 23、2026-12-21) では、スクリーンショットを 1 回撮った時に、背面の本体アプリへ知らせが 0.4 秒の間隔で 2 回届いた
/// (開発者メニューの控え。撮った時刻は控えておらず、撮ってから届くまでの秒数は測っていない)。
/// 保存と知らせが遅れた時にも読めるよう、その間隔より十分に長くし、前に撮ったスクリーンショットを別の写真の変化で読まない短さにした見積もり
nonisolated let takenScreenshotMaximumAge: TimeInterval = 10

/// 写真ライブラリの一番新しいスクリーンショット (PHAsset の creationDate を撮った時刻として扱う。スクリーンショットで撮った時刻と同じになるかは実機で確かめていない。識別子は localIdentifier) を、利用者が今撮ったものとして読むかを返す。
/// 撮った時刻が分からない時 (creationDate が nil)・撮ってから takenScreenshotMaximumAge 秒より経っている時 (now は今の時刻) は読まない。
/// 今の取り込みを始める (captureStartedAt) より前に撮ったものも読まない (取り込みを始める前の画面を、取り込みの読み取り結果にしないため)。
/// 前に読んだスクリーンショット (識別子が handledLocalIdentifier と同じ) も読まない (1 回のスクリーンショットで、写真ライブラリが変わった知らせは複数回届くため)
nonisolated func isNewlyTakenScreenshot(
    creationDate: Date?, localIdentifier: String, handledLocalIdentifier: String?, captureStartedAt: Date, now: Date
) -> Bool {
    guard let creationDate, localIdentifier != handledLocalIdentifier, creationDate >= captureStartedAt else {
        return false
    }
    return now.timeIntervalSince(creationDate) <= takenScreenshotMaximumAge
}

/// 取り込み中に利用者が撮ったスクリーンショットを、写真ライブラリが変わった知らせから見つけて渡す。
/// 取り込み中の本体アプリは背面にいて、スクリーンショットを撮った知らせ (UIApplication.userDidTakeScreenshotNotification) は届かず、
/// キーボード拡張にも届かないが、写真ライブラリが変わった知らせは背面の本体アプリに届く
/// (実機のビルド 23 で 2026-12-21 に測った。開発者メニューの「スクリーンショットの検知の控え」)。
/// 写真ライブラリの observer の登録を持ち続けるため class にし、PHPhotoLibraryChangeObserver が NSObjectProtocol を求めるため NSObject を継ぐ
@MainActor final class TakenScreenshotReceiver: NSObject, PHPhotoLibraryChangeObserver {
    /// 最後に渡したスクリーンショットの識別子 (PHAsset.localIdentifier)。まだ渡していない時は nil。同じスクリーンショットを 2 回渡さないために持つ
    private var handledLocalIdentifier: String?
    /// start に渡された、今の取り込みの回と始めた時刻を返す処理 (取り込み中でない時は nil を返し、その時は写真ライブラリを読まない) と、
    /// 利用者が今撮ったスクリーンショットの画像・撮った時刻・見つけた時の取り込みの回を渡して呼ぶ処理。まだ登録していない間は nil
    private var handlers: (capturingCapture: @MainActor () -> (count: Int, startedAt: Date)?, onScreenshot: @MainActor (CGImage, Date, Int) -> Void)?

    /// すべての写真へのアクセスが許可されていて、まだ登録していない時に、写真ライブラリが変わった知らせを受け取る登録をする。
    /// capturingCapture は今の取り込みの回と始めた時刻を返す処理 (取り込み中でない時は nil)、
    /// onScreenshot は利用者が今撮ったスクリーンショットの画像・撮った時刻・見つけた時の取り込みの回を渡して呼ぶ処理。
    /// 許可されていない時は登録せず、許可も求めない (許可は、最初の画面の「スクリーンショット」の導線が求める)。
    /// 選んだ写真だけが許可されている時も登録しない (新しく撮ったスクリーンショットは、利用者が選び直すまで選んだ写真に入らず読めない見込みのため。実機では確かめていない)。
    /// 起動した後に許可された時に受け取り始めるよう、本体アプリの画面の状態が変わるたびに呼ぶ。何度呼んでも登録は 1 回で、2 回目からの処理は使わない
    func start(
        capturingCapture: @escaping @MainActor () -> (count: Int, startedAt: Date)?, onScreenshot: @escaping @MainActor (CGImage, Date, Int) -> Void
    ) {
        guard handlers == nil, screenshotAccess(authorizationStatus: PHPhotoLibrary.authorizationStatus(for: .readWrite)) == .allowed else {
            return
        }
        handlers = (capturingCapture, onScreenshot)
        PHPhotoLibrary.shared().register(self)
    }

    /// 写真ライブラリが変わった時に、写真ライブラリが決めた queue で呼ばれる (PHPhotoLibraryChangeObserver)。main へ移して扱う
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            await receivePhotoLibraryChange()
        }
    }

    /// 写真ライブラリが変わった知らせを受け取った時に、取り込み中で、一番新しいスクリーンショットが利用者が今撮ったもの
    /// (isNewlyTakenScreenshot) なら、その画像を読み出して、撮った時刻・見つけた時の取り込みの回と一緒に onScreenshot に渡す
    /// (読み出している間に取り込みが終わったかは、渡された側が回で見分ける)。
    /// 端末に無い画像 (iCloud にだけある) は取りに行かず、読み出せない時は何もしない (今撮ったスクリーンショットは端末にあるため)。
    /// 読み出している間に、もっと新しいスクリーンショットを見つけていた時も渡さない (先に撮った画面の結果で、後に撮った画面の結果を上書きしないため)
    private func receivePhotoLibraryChange() async {
        guard let handlers, let capturingCapture = handlers.capturingCapture(), let screenshot = fetchRecentScreenshots(limit: 1, mediaKinds: .screenshots).first,
            let screenshotCreationDate = screenshot.creationDate,
            isNewlyTakenScreenshot(
                creationDate: screenshotCreationDate,
                localIdentifier: screenshot.localIdentifier,
                handledLocalIdentifier: handledLocalIdentifier,
                captureStartedAt: capturingCapture.startedAt,
                now: Date()
            )
        else {
            return
        }
        handledLocalIdentifier = screenshot.localIdentifier
        guard
            case .success(let loadedImage) = await loadScreenshotImage(
                asset: screenshot,
                targetSize: PHImageManagerMaximumSize,
                contentMode: .default,
                isNetworkAccessAllowed: false,
                progressHandler: nil
            ),
            let image = loadedImage.cgImage, handledLocalIdentifier == screenshot.localIdentifier
        else {
            return
        }
        handlers.onScreenshot(image, screenshotCreationDate, capturingCapture.count)
    }
}
