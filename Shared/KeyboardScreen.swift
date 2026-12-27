import Foundation
import UIKit

/// 本体アプリが取り込み中に残した、前に残した画面から大きく変わった画面。キーボードに小さい画像を並べ、翻訳する画面を利用者が選ぶために使う。
/// 小さい画像はキーボードと共有する場所に、文字が読める元の大きさの画面は本体アプリの中に、どちらも number の名前のファイルで置く
nonisolated struct KeyboardScreen: Codable, Equatable, Identifiable, Sendable {
    /// 画面の番号 (keyboardScreenNumber(capturedAt:previousNumber:))。後に残した画面ほど大きく、取り込みをまたいでも重ならない
    let number: UInt32
    /// 画面を残した時刻 (その画面の映像を受け取った時刻)
    let capturedAt: Date

    /// 一覧の中で画面を見分ける値 (Identifiable)
    var id: UInt32 { number }
}

/// 残す画面に付ける番号を返す。capturedAt は画面を残した時刻、previousNumber は本体アプリが前に付けた番号 (まだ付けていない時は nil)。
/// 番号は時刻 (2001 年からの秒) から作る: 本体アプリを起動し直した後も、前の取り込みの画面の番号と重ならないため
/// (キーボードが 1 秒前の一覧で選んだ番号が、別の画面を指さないようにする)。同じ秒に 2 枚残した時と時計が戻った時は、前の番号の次にする
nonisolated func keyboardScreenNumber(capturedAt: Date, previousNumber: UInt32?) -> UInt32 {
    max(UInt32(clamping: Int(capturedAt.timeIntervalSinceReferenceDate)), previousNumber.map { $0 &+ 1 } ?? 0)
}

/// キーボードに並べる画面を残す数の上限。
/// 8: キーボードの並びに 1 度に見える画像は 5〜6 枚 (高さ 56pt の画像。1 枚の幅は、押せる面の最小の 44pt から 50pt 前後) で、
/// 1 回の送りで全部に届く数。「翻訳」で読む画面の数の上限にもなり、文字の読み取りを 8 回までに抑える
nonisolated let keyboardScreenCountLimit = 8

/// キーボードに並べる画面を残す秒数の上限。過ぎた画面はキーボードに並べず、本体アプリが次に画面を残す時に消す。
/// 600 秒 (10 分): 会話をさかのぼって読んでから返信を書くまでの間は選べるようにし、ほかのアプリで前に見ていた画面を長く残さないための見積もり (実測はしていない)
nonisolated let keyboardScreenLifetime: TimeInterval = 600

/// キーボードを開いた時に、始めから選ばれている画面の数 (新しい方から)。
/// 2: チャットの画面で入力欄をタップしてキーボードを出すと、キーボードが出る前の画面と、出た後の画面 (発言が上へずれる) の 2 枚が残るため。
/// 3 枚以上にすると、チャットを開く前に見ていた画面 (ほかのアプリやトークの一覧でない画面) の文字が、選び直さなくても発言として混ざる
nonisolated let keyboardScreenInitiallySelectedCount = 2

/// キーボードと共有する場所の、残した画面の小さい画像と一覧を置くディレクトリ。App Group を使えない時は nil
func keyboardScreensDirectoryURL() -> URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
        .appendingPathComponent("keyboard-screens", isDirectory: true)
}

/// directoryURL (残した画面を置くディレクトリ) の、残した画面の一覧 ([KeyboardScreen]。古い順) のファイル
nonisolated func keyboardScreensListFileURL(directoryURL: URL) -> URL {
    directoryURL.appendingPathComponent("screens.json")
}

/// directoryURL (残した画面を置くディレクトリ) の、番号 number の画面の画像 (JPEG) のファイル
nonisolated func keyboardScreenImageFileURL(directoryURL: URL, number: UInt32) -> URL {
    directoryURL.appendingPathComponent("\(number).jpg")
}

/// directoryURL (キーボードと共有する場所の、残した画面を置くディレクトリ) の、番号 number の画面の、拡大して見る画像 (JPEG) のファイル
nonisolated func keyboardScreenLargeImageFileURL(directoryURL: URL, number: UInt32) -> URL {
    directoryURL.appendingPathComponent("\(number)-large.jpg")
}

/// directoryURL から、残した画面の一覧を古い順で読み込む。ファイルが無い・壊れている時は空を返す
nonisolated func loadKeyboardScreens(directoryURL: URL) -> [KeyboardScreen] {
    (try? Data(contentsOf: keyboardScreensListFileURL(directoryURL: directoryURL)))
        .flatMap { try? JSONDecoder().decode([KeyboardScreen].self, from: $0) } ?? []
}

/// screens (古い順) から、now の時点で残す秒数の上限 (keyboardScreenLifetime) を過ぎた画面を、古い方から続く分だけ外して返す。
/// 上限を過ぎていない画面より新しい側にある画面は、上限を過ぎていても外さない (端末の時計が戻されて、受け取った時刻が並びの順と逆になった時)。
/// 返す画面を必ず並びの末尾の続きにするのは、キーボードが選んだ画面を新しい方から数えた位置で本体アプリへ渡し
/// (keyboardScreenSelectionState(screens:selectedNumbers:))、本体アプリは外す前の並びで数えるため。途中の画面を外すと、位置が別の画面を指す
nonisolated func keyboardScreensWithinLifetime(screens: [KeyboardScreen], now: Date) -> [KeyboardScreen] {
    Array(screens.drop { now.timeIntervalSince($0.capturedAt) > keyboardScreenLifetime })
}

/// キーボードに並んでいる画面 (screens。古い順) のうち、翻訳する画面として選ばれているものの番号を返す。
/// selectionChanges は、利用者がタップで選び直した画面の番号と、選んだか (true) 外したか (false)。
/// 選び直していない画面は、新しい方から keyboardScreenInitiallySelectedCount 枚が選ばれている
nonisolated func selectedKeyboardScreenNumbers(screens: [KeyboardScreen], selectionChanges: [UInt32: Bool]) -> Set<UInt32> {
    Set(
        screens.enumerated()
            .filter { index, screen in selectionChanges[screen.number] ?? (index >= screens.count - keyboardScreenInitiallySelectedCount) }
            .map(\.element.number)
    )
}

/// 利用者がタップで選び直した画面 (番号と、選んだか外したか) を、キーボード拡張の UserDefaults に置く文字にして返す。
/// 「+番号」(選んだ) か「-番号」(外した) を「,」でつなぐ。screens に無い番号 (もう並んでいない画面) は書かない
nonisolated func keyboardScreenSelectionChangesText(selectionChanges: [UInt32: Bool], screens: [KeyboardScreen]) -> String {
    screens.compactMap { screen in selectionChanges[screen.number].map { "\($0 ? "+" : "-")\(screen.number)" } }.joined(separator: ",")
}

/// keyboardScreenSelectionChangesText の文字から、利用者がタップで選び直した画面 (番号と、選んだか外したか) を返す。読めない部分は捨てる
nonisolated func keyboardScreenSelectionChanges(text: String) -> [UInt32: Bool] {
    text.split(separator: ",").reduce(into: [UInt32: Bool]()) { selectionChanges, part in
        if let number = UInt32(part.dropFirst()), part.hasPrefix("+") || part.hasPrefix("-") {
            selectionChanges[number] = part.hasPrefix("+")
        }
    }
}

/// 並んでいる画面 (tappedScreenNumber) を押した後に、キーボード拡張の UserDefaults に置く文字 (keyboardScreenSelectionChangesText) を返す。
/// selectionChangesText は押す前に置いてあった文字、screens は並んでいる画面 (古い順)。選ばれていた画面は外し、外れていた画面は選ぶ
nonisolated func keyboardScreenSelectionChangesTextByTap(tappedScreenNumber: UInt32, selectionChangesText: String, screens: [KeyboardScreen]) -> String {
    let selectionChanges = keyboardScreenSelectionChanges(text: selectionChangesText)
    return keyboardScreenSelectionChangesText(
        selectionChanges: selectionChanges.merging([
            tappedScreenNumber: !selectedKeyboardScreenNumbers(screens: screens, selectionChanges: selectionChanges).contains(tappedScreenNumber)
        ]) { $1 },
        screens: screens
    )
}

/// キーボードで選ばれている画面を、翻訳の頼みと一緒に本体アプリへ渡す Darwin notification の名前。
/// この名前では知らせを送らず、状態の値 (64 ビット) だけを使う: キーボードが「翻訳」の頼みを知らせる前に、
/// keyboardScreenSelectionState(screens:selectedNumbers:) の値を載せ、本体アプリが頼みを受け取った時に読む。
/// フルアクセスを許可されていないキーボードは共有の場所に書けないため、選んだ画面をファイルでは渡せない
let keyboardSelectedScreensDarwinNotificationName = "com.bannzai.poppo.keyboard-selected-screens"

/// キーボードに並んでいる画面 (screens。古い順) と、選ばれている画面の番号 (selectedNumbers) を、Darwin notification の状態の値にして返す。
/// 上の 32 ビットは並んでいる一番新しい画面の番号、下の 32 ビットは新しい方から数えた位置ごとの印 (一番新しい画面が最も下のビットで、選ばれていれば 1)。
/// 画面が 1 枚も並んでいない時は 0 を返す (本体アプリは、最後に受け取った映像を読む)。
/// 位置で表すのは、番号が続きの数でない (時刻から作る) ため。本体アプリは、キーボードが見た一番新しい番号までの画面を新しい方から数えるので、
/// キーボードが一覧を読んだ後に、新しい画面が足されても古い画面が消されても、同じ画面を指す
nonisolated func keyboardScreenSelectionState(screens: [KeyboardScreen], selectedNumbers: Set<UInt32>) -> UInt64 {
    guard let newestScreen = screens.last else {
        return 0
    }
    // prefix(32): 印に使えるのは下の 32 ビットで、残す数の上限 (keyboardScreenCountLimit) はそれより小さい
    return screens.reversed().prefix(32).enumerated().reduce(UInt64(newestScreen.number) << 32) { state, positionAndScreen in
        selectedNumbers.contains(positionAndScreen.element.number) ? state | (1 << UInt64(positionAndScreen.offset)) : state
    }
}

/// 状態の値 (selectionState。keyboardScreenSelectionState(screens:selectedNumbers:)) から、本体アプリが残している画面 (screens。古い順) のうち、
/// キーボードで選ばれていた画面を古い順で返す。キーボードが見た一番新しい番号より後に残した画面は数えない。
/// selectionState が 0 (キーボードに画面が並んでいなかった) の時は nil を返す
nonisolated func selectedKeyboardScreens(selectionState: UInt64, screens: [KeyboardScreen]) -> [KeyboardScreen]? {
    guard selectionState != 0 else {
        return nil
    }
    return Array(
        screens.filter { $0.number <= UInt32(selectionState >> 32) }
            .reversed()
            .prefix(32)
            .enumerated()
            .filter { selectionState & (1 << UInt64($0.offset)) != 0 }
            .map(\.element)
            .reversed()
    )
}

/// 選び直した画面 (keyboardScreenSelectionChangesText) を、キーボード拡張の UserDefaults に置く時の key
let keyboardScreenSelectionChangesUserDefaultsKey = "keyboardScreenSelectionChanges"

/// キーボードが並べる画面の小さい画像を、番号ごとに持つ控え。キーボードは 1 秒ごとに一覧を読み直すため、同じ画像を読み直さないために持つ。
/// class にしてあるのは、画面を描く途中で控えを書き換えても、描き直しを起こさないため (@State の値を描く途中で変えると描き直しが続く)
@MainActor final class KeyboardScreenThumbnailCache {
    /// 番号ごとの小さい画像。並んでいる画面のものだけを持つ
    private var thumbnails: [UInt32: UIImage] = [:]
    /// 番号ごとの、小さい画像を読み込んだ時の、訳す範囲のファイルが最後に書き換えられた時刻 (ファイルが無い・時刻が分からない時は入れない)。
    /// 利用者が範囲を動かして本体アプリが小さい画像を作り直した時に、読み直すために持つ
    private var cropRangeWrittenAts: [UInt32: Date] = [:]

    /// screens (並んでいる画面) の小さい画像を、番号ごとに返す。まだ持っていない画像は directoryURL から読み込む。
    /// 読み込めなかった画面 (ファイルが無い・壊れている) は返さず、次に呼ばれた時に読み直す。訳す範囲のファイルが書き換えられた画面も読み直す。並んでいない画面の画像は捨てる
    func thumbnails(screens: [KeyboardScreen], directoryURL: URL) -> [UInt32: UIImage] {
        let writtenAts = screens.reduce(into: [UInt32: Date]()) { writtenAts, screen in
            writtenAts[screen.number] =
                try? keyboardScreenCropRangeFileURL(directoryURL: directoryURL, number: screen.number)
                .resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
        thumbnails = screens.reduce(into: [UInt32: UIImage]()) { loadedThumbnails, screen in
            loadedThumbnails[screen.number] =
                (writtenAts[screen.number] == cropRangeWrittenAts[screen.number] ? thumbnails[screen.number] : nil)
                ?? UIImage(contentsOfFile: keyboardScreenImageFileURL(directoryURL: directoryURL, number: screen.number).path)
        }
        cropRangeWrittenAts = writtenAts
        return thumbnails
    }
}
