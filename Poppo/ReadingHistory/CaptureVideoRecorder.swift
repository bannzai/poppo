import AVFoundation
import CoreGraphics
import CoreVideo

/// 取り込み (captureRecording) で読んだ画面の、recorder が書いている動画の中の位置を返す。shownAt は、その画面が動画に映っている時刻
/// (頼まれた時の映像を読んだ時は読んだ時刻: 画面を受け取った時刻より後に読んだ時も、次の画面を書くまで動画にはその画面が映るため。
/// 前に残した画面を読んだ時は、その画面を受け取った時刻)。
/// その画面が動画に無い見込みの時 (recorder が無い・大きさの上限に達した・書けなくなった・やめた後の時刻の画面・
/// 待っても書けなかった画面の時刻: recorder.skippedSecondsFromStart) は、秒数 (secondsFromStart) を nil にする
/// (秒数を持たせると、動画を開いた時に、その時点の画面ではなく最後に書いた画面が出るため。取り込みの id は残し、どの取り込みで読んだ時点かは分かるようにする)
func captureVideoRecordingPosition(captureRecording: CaptureRecording, recorder: CaptureVideoRecorder?, shownAt: Date) -> RecordingPosition {
    let secondsFromStart = shownAt.timeIntervalSince(captureRecording.startedAt)
    return RecordingPosition(
        captureRecordingID: captureRecording.id,
        secondsFromStart: recorder.flatMap { recorder in
            !recorder.skippedSecondsFromStart.contains(secondsFromStart)
                && (recorder.stopReason == nil || recorder.lastSecondsFromStart.map({ secondsFromStart <= $0 }) == true)
                ? secondsFromStart : nil
        }
    )
}

/// 取り込み 1 回の動画を、取り込み中に画像にした画面から 1 本のファイルに書くもの (CaptureRecording の動画)。
/// ScreenCaptureKit の録画 (SCRecordingOutput) を使わず、取り込みの controller が受け取った画面を書くのは、取り込みの実体を差し替えた時
/// (録画を取り込みの代わりに流すテストと開発者メニュー) にも同じ書き方で動画ができるようにするため。
/// 書けなくなった時 (書き込みの失敗・大きさの上限) は、それ以降の画面を書かずに、そこまでの動画を残す
final class CaptureVideoRecorder {
    /// 動画のファイルの場所
    let fileURL: URL
    /// 動画のファイルの大きさの上限 (バイト)。書いた後のファイルがこの大きさに達したら、それ以降の画面を書かない
    let maxFileSize: Int
    /// 書けなくなった理由。書けている間は nil
    private(set) var stopReason: CaptureVideoRecorderStopReason?
    /// 書いているもの。最初の画面を受け取るまで (画面の大きさが決まるまで) は nil
    private var writer: AVAssetWriter?
    /// writer に画面を渡す口。writer と同時に作る
    private var pixelBufferReceiver: AVAssetWriterInput.PixelBufferReceiver?
    /// 最後に書いた画面の、動画の先頭からの秒数。まだ書いていない時は nil
    private(set) var lastSecondsFromStart: Double?
    /// 待っても書けなかった画面 (appendWaitingForWriter が false を返した画面) の、動画の先頭からの秒数。
    /// その秒数の動画には前に書いた別の画面が映るため、その画面を読んだ時点に動画の中の位置を持たせないために使う
    /// (captureVideoRecordingPosition(captureRecording:recorder:shownAt:))。最後に書いた画面と同じ秒数は、その画面が動画にあるため入れない。
    /// 待っても書けなかった後に、同じ秒数の画面を書けた時 (append) は除く
    private(set) var skippedSecondsFromStart: Set<Double> = []
    /// 動画の縦横 (画素)。最初の画面を受け取った時に決める (それまでは 0)
    private var writerSize = (width: 0, height: 0)

    /// fileURL に、maxFileSize バイトまで動画を書く。ファイルは最初の画面を受け取った時に作る (前のファイルがあれば消す)
    init(fileURL: URL, maxFileSize: Int) {
        self.fileURL = fileURL
        self.maxFileSize = maxFileSize
    }

    /// image を、動画の先頭から secondsFromStart 秒の画面として書き、書けたかを返す。
    /// 前に書いた画面より前か同じ秒数の時 (端末の時計が戻った時)、書けなくなった後、前の画面を符号化している途中の時は書かずに false を返す
    @discardableResult
    func append(image: CGImage, secondsFromStart: Double) -> Bool {
        guard stopReason == nil, lastSecondsFromStart.map({ secondsFromStart > $0 }) ?? (secondsFromStart >= 0) else {
            return false
        }
        if writer == nil {
            do {
                try startWriting(firstImage: image)
            } catch {
                stopReason = .failed(screenCaptureFailureDescription(error: error))
                return false
            }
        }
        guard let writer, let pixelBufferReceiver else {
            return false
        }
        guard writer.status == .writing else {
            stopReason = .failed(captureVideoWriterFailureDescription(writer: writer))
            return false
        }
        guard let pixelBuffer = makePixelBuffer(image: image, width: writerSize.width, height: writerSize.height) else {
            return false
        }
        do {
            // 受け取れない間 (前の画面を符号化している途中。false が返る) は、この画面を書かずに次の画面を待つ。
            // 画面は多くても 2 秒に 1 枚で、待たずに捨てても動画のその画面が前の画面のまま続くだけのため
            guard
                try pixelBufferReceiver.appendImmediately(
                    CVReadOnlyPixelBuffer(unsafeBuffer: pixelBuffer),
                    with: CMTime(seconds: secondsFromStart, preferredTimescale: captureVideoTimescale)
                )
            else {
                return false
            }
        } catch {
            stopReason = .failed(screenCaptureFailureDescription(error: error))
            return false
        }
        lastSecondsFromStart = secondsFromStart
        skippedSecondsFromStart.remove(secondsFromStart)
        if let fileSize = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int, fileSize >= maxFileSize {
            stopReason = .reachedMaxFileSize
        }
        return true
    }

    /// image を、動画の先頭から secondsFromStart 秒の画面として、受け取られるまで (前の画面の符号化が終わるまで) 書き直し、書けたかを返す。
    /// 見本の動画とテストで決めた秒数の画面を確実に書くためと、取り込みが終わる時に最後の画面を書くためと、
    /// 取り込みの途中で、キーボードに残した画面か、対象を選び直す時の最後の画面を、
    /// append で書けなかった時に書くために使う (取り込みの途中のほかの画面は、待たずに append で書く)。
    /// 書けなくなった時と、timeout だけ待っても受け取られない時 (待っている間に後の秒数の画面が先に書かれた時を含む) は false を返し、
    /// その秒数を skippedSecondsFromStart に入れる
    func appendWaitingForWriter(image: CGImage, secondsFromStart: Double, timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while stopReason == nil, ContinuousClock.now < deadline {
            if append(image: image, secondsFromStart: secondsFromStart) {
                return true
            }
            // 10 ミリ秒: 符号化が終わるのを見直す間隔。短くしても受け取られるまでに見直す回数が増えるだけのため
            try? await Task.sleep(for: .milliseconds(10))
        }
        if secondsFromStart != lastSecondsFromStart {
            skippedSecondsFromStart.insert(secondsFromStart)
        }
        return false
    }

    /// 動画を、先頭から secondsFromStart 秒で終わるように閉じる (最後の画面はその秒まで出る)。一度も画面を書いていない時はファイルを作らない。
    /// 閉じた後は書かない。閉じられなかった時は stopReason に理由を入れる (書けた所までのファイルは残る)
    func finish(secondsFromStart: Double) async {
        guard let writer, writer.status == .writing else {
            return
        }
        pixelBufferReceiver?.finish()
        writer.endSession(atSourceTime: CMTime(seconds: max(secondsFromStart, lastSecondsFromStart ?? 0), preferredTimescale: captureVideoTimescale))
        await writer.finishWriting()
        if writer.status != .completed {
            stopReason = .failed(captureVideoWriterFailureDescription(writer: writer))
        }
        self.writer = nil
        pixelBufferReceiver = nil
        if stopReason == nil {
            stopReason = .finished
        }
    }

    /// 動画を書くのをやめ、書いた所までのファイルを消す (利用者が履歴を全部消した時)。この後は書かない
    func cancel() {
        // SDK の AVAssetWriter.h: 「If an output file was created by the receiver during the writing process, -cancelWriting will delete the file.」
        // 「this method will block until writing is canceled」のため、戻った後にファイルが書き足されることはない
        writer?.cancelWriting()
        writer = nil
        pixelBufferReceiver = nil
        stopReason = .cancelled
    }

    /// 最初の画面 (firstImage) の縦横の比で、動画を書き始める。書き始められない時はエラーを投げる
    private func startWriting(firstImage: CGImage) throws {
        try? FileManager.default.removeItem(at: fileURL)
        let size = captureVideoSize(imageWidth: firstImage.width, imageHeight: firstImage.height)
        let writer = try AVAssetWriter(outputURL: fileURL, fileType: .mov)
        // 10 秒: 取り込み中に本体アプリが終了しても、10 秒ほど前までの動画を見られるようにするため (fragment ごとにファイルへ書き出される)。
        // 2 秒に 1 枚の画面を 58 秒まで渡すと、閉じる前のファイルは 50 秒まで再生できた (iOS 27.0 の simulator の実測。下の AVVideoProfileLevelKey と組で成り立つ)。
        // 短くするほど書き出しの回数が増える。取り込みを止めずにアプリが終了した時に失う長さとして許せる値として置いた
        writer.movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: captureVideoTimescale)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: size.width,
                AVVideoHeightKey: size.height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: captureVideoAverageBitRate,
                    // Baseline: 指定しない時と Main では、iOS 27.0 の simulator の符号化が 13 枚ほど (2 秒に 1 枚で 26 秒分) を受け取るまで書き出しを始めず、
                    // movieFragmentInterval を 2 秒に縮めても、終了の 26〜28 秒前までしか残らなかった。Baseline ではこの遅れが無かった (どちらも実測)
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264BaselineAutoLevel,
                    // 10 秒: 「この時点の動画を見る」でその位置へ飛ぶ時に、前の鍵の画面 (keyframe) から復号する画面の数を少なくするため。
                    // 画面は多くても 2 秒に 1 枚のため、10 秒ごとでも鍵の画面は 5 枚に 1 枚以下に収まる
                    AVVideoMaxKeyFrameIntervalDurationKey: 10,
                ],
            ]
        )
        guard writer.canAdd(input) else {
            throw CocoaError(.fileWriteUnknown)
        }
        // 画面の画素の入れ物は makePixelBuffer が作るため、入れ物の決まり (pixelBufferAttributes) は渡さない
        let pixelBufferReceiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        // 書き始めたファイルも、読み取った時点の記録と同じく端末のバックアップから外す (画面に相手の発言が映るため)。
        // ディレクトリにも同じ値を付けているため、ここで付けられなくても録画は続ける (値の意味と Apple の文書の出典は prepareReadingHistoryDirectory)
        try? (fileURL as NSURL).setResourceValue(true, forKey: .isExcludedFromBackupKey)
        self.writer = writer
        self.pixelBufferReceiver = pixelBufferReceiver
        writerSize = size
    }
}

/// CaptureVideoRecorder が画面を書けなくなった理由
enum CaptureVideoRecorderStopReason: Equatable {
    /// 取り込みが終わって、動画を閉じた
    case finished
    /// 動画のファイルが大きさの上限 (maxFileSize) に達した
    case reachedMaxFileSize
    /// 書けなかった。値はエラーの種類と説明
    case failed(String)
    /// 利用者が履歴を全部消したため、書くのをやめてファイルを消した
    case cancelled
}

/// 取り込みの動画の時刻の刻み (1 秒をいくつに分けるか)。書く時と「この時点の動画を見る」で飛ぶ時の両方で使う。
/// 600: 画面を受け取った時刻 (秒の小数) を 1/600 秒まで残せば、飛ぶ位置のずれが 1 枚の画面の間隔 (2 秒以上) より十分小さいため
nonisolated let captureVideoTimescale: CMTimeScale = 600

/// 動画の 1 秒あたりの平均の大きさ (ビット)。250_000: 長い取り込みでも端末の容量を使いすぎないよう、1 時間あたりの上限を 113MB ほどに抑える値。
/// 画面は多くても 2 秒に 1 枚で、画面が変わらない間は届かないため、実際の大きさはこれより小さい見込み
/// (見本の録画で測った大きさは captureVideoRecorderWritesPlayableMovie のテストが CI のログに出す)
private nonisolated let captureVideoAverageBitRate = 250_000

/// 取り込み 1 回の動画の大きさの上限 (バイト)。200MB: 平均の大きさ (captureVideoAverageBitRate) で 3 時間半ほど続けた取り込みに当たる。
/// これより長い取り込みでも、1 本の動画が端末の容量を使い続けないため。上限に達した後も取り込みと読み取りは続け、動画だけを止める
nonisolated let captureVideoMaxFileSize = 200 * 1024 * 1024

/// 動画の長い辺の画素の数の上限。1280: 動画を見返す時に、チャットの文字を読める大きさとして置いた
/// (iPhone 17 の画面の長い辺 2622 画素の半分ほど)。読み取った時点の画面の画像は縮めずに残すため、細かい文字はそちらで見る
nonisolated let captureVideoMaxLongEdge = 1280

/// 動画を書けなかった writer の、失敗の説明 (CaptureVideoRecorderStopReason.failed の値) を返す。エラーがあればその種類と説明を返す
private nonisolated func captureVideoWriterFailureDescription(writer: AVAssetWriter) -> String {
    // 状態の値: AVAssetWriter は失敗した時でも error を持たないことがあり (error は「the status is failed」の時に持つと文書にあるだけ)、
    // その時も失敗した段 (status) を診断で見分けるため
    writer.error.map { screenCaptureFailureDescription(error: $0) } ?? "AVAssetWriter status \(writer.status.rawValue)"
}

/// 画像の縦横 (imageWidth・imageHeight) から、動画の縦横を返す。長い辺を captureVideoMaxLongEdge までに縮め (小さい時は縮めない)、
/// 符号化できるよう縦横を 2 の倍数にそろえる
nonisolated func captureVideoSize(imageWidth: Int, imageHeight: Int) -> (width: Int, height: Int) {
    let scale = min(1, Double(captureVideoMaxLongEdge) / Double(max(imageWidth, imageHeight, 1)))
    return (
        width: max(2, Int((Double(imageWidth) * scale) / 2) * 2),
        height: max(2, Int((Double(imageHeight) * scale) / 2) * 2)
    )
}

/// image を、縦横 width・height の画素の入れ物に縮めて描いて返す。作れない時は nil。
/// 返す入れ物はほかのどこからも参照されていないため、writer の受け口へそのまま渡せる (sending)
private nonisolated func makePixelBuffer(image: CGImage, width: Int, height: Int) -> sending CVPixelBuffer? {
    var pixelBuffer: CVPixelBuffer?
    guard
        CVPixelBufferCreate(
            nil,
            width,
            height,
            // BGRA: CGContext に描ける並び (下の bitmapInfo) で、H.264 の符号化も受け取れる並びのため
            kCVPixelFormatType_32BGRA,
            [kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary,
            &pixelBuffer
        ) == kCVReturnSuccess,
        let pixelBuffer
    else {
        return nil
    }
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
    guard
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
    else {
        return nil
    }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return pixelBuffer
}
