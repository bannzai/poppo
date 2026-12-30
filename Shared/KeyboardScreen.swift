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
/// 8: キーボードで 1 枚ずつ横に送って、端まで 7 回の送りで届く数 (実機での使い勝手は確かめていない。前は、小さい画像の並びに 1 回の送りで全部が見える数として決めた)
nonisolated let keyboardScreenCountLimit = 8

/// キーボードに並べる画面を残す秒数の上限。過ぎた画面はキーボードに並べず、本体アプリが次に画面を残す時に消す。
/// 600 秒 (10 分): 会話をさかのぼって読んでから返信を書くまでの間はキーボードで見られるようにし、ほかのアプリで前に見ていた画面を長く残さないための見積もり (実測はしていない)
nonisolated let keyboardScreenLifetime: TimeInterval = 600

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

/// directoryURL (キーボードと共有する場所の、残した画面を置くディレクトリ) の、番号 number の画面の、大きく出す画像 (JPEG) のファイル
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

/// キーボードを出した時に、始めに見せる画面の番号を返す。screens は残した画面 (古い順)、loadScreenCropRange は画面の番号からその訳す範囲を読む処理。
/// 新しい方から見て、Poppo のキーボードが映っていない最初の画面 (訳す範囲の visibleBottomEdge が 1。範囲を読めない画面も映っていないものとする) を返す。
/// キーボードを出した後に残した画面は、キーボードより上の狭い部分しか映っていないため、出す前の画面を先に見せる。
/// どの画面にもキーボードが映っている時は、いちばん新しい画面。画面が無い時は nil
nonisolated func keyboardScreenNumberShownFirst(screens: [KeyboardScreen], loadScreenCropRange: (UInt32) -> KeyboardScreenCropRange?) -> UInt32? {
    // ?? 1: 範囲を読めない画面は、キーボードが映っていないものとして扱う
    screens.last { (loadScreenCropRange($0.number)?.visibleBottomEdge ?? 1) >= 1 }?.number ?? screens.last?.number
}

/// 「返信を書く」の頼みに添える、返信を書く画面を表す値 (keyboardScreenSelectionState) を返す。screens は残した画面 (古い順)、
/// screenNumber は返信を書く画面の番号。その 1 枚だけを選んだ値にする。番号が nil の時 (画面が 1 枚も出ていない時の頼み) は、
/// どの画面も選んでいない値にする (本体アプリは、最後に受け取った映像を読む)
nonisolated func keyboardReplyScreenSelectionState(screens: [KeyboardScreen], screenNumber: UInt32?) -> UInt64 {
    keyboardScreenSelectionState(screens: screenNumber == nil ? [] : screens, selectedNumbers: Set([screenNumber].compactMap { $0 }))
}

/// キーボードが今見せる画面の番号を返す。shownScreenNumber は今見ている画面の番号 (まだ決めていない時は nil)、screens は残した画面 (古い順)。
/// 見ている画面が screens に残っていればその番号。残っていない時 (まだ決めていない・残す数や秒数の上限で一覧から外れた・取り込みを始め直して前の回の画面が消えた) は、
/// 始めに見せる画面 (keyboardScreenNumberShownFirst)
nonisolated func keyboardScreenNumberToShow(
    shownScreenNumber: UInt32?,
    screens: [KeyboardScreen],
    loadScreenCropRange: (UInt32) -> KeyboardScreenCropRange?
) -> UInt32? {
    screens.contains { $0.number == shownScreenNumber }
        ? shownScreenNumber : keyboardScreenNumberShownFirst(screens: screens, loadScreenCropRange: loadScreenCropRange)
}

/// キーボードの上の段に出す、見ている画面の位置の文 (「2 / 5」の形。新しい方から何枚目か / 全部で何枚か) を返す。
/// screens は残した画面 (古い順)、shownScreenNumber は今見ている画面の番号。見ている画面が screens に無い時 (画面が無い時を含む) は nil
nonisolated func keyboardScreenPositionText(screens: [KeyboardScreen], shownScreenNumber: UInt32?) -> String? {
    screens.reversed().firstIndex { $0.number == shownScreenNumber }.map { "\($0 + 1) / \(screens.count)" }
}

/// 番号 screenNumber の画面 (nil は、画面が 1 枚も無い時の「返信を書く」) に、頼みの状態 (ボタンの中) と結果 (画像とボタンの間) を出すかを返す。
/// isRequested は、このキーボードで「返信を書く」を押したか、requestedScreenNumber は最後に押した画面の番号 (画面が 1 枚も無い時に押した時は nil)、
/// screens は残した画面 (古い順)、shownScreenNumber は今見ている画面の番号。
/// 押した画面が残っている時は、その画面にだけ出す。押した画面がもう無い時 (残す数・秒数の上限で消えた・画面が無い時に押した後で画面が残った) は、
/// 今見ている画面に出す (待っていること・作れなかった理由が、どこにも出なくならないため)。画面が 1 枚も無い時は、番号が nil の所に出す
nonisolated func showsKeyboardReplyResult(
    screenNumber: UInt32?,
    isRequested: Bool,
    requestedScreenNumber: UInt32?,
    screens: [KeyboardScreen],
    shownScreenNumber: UInt32?
) -> Bool {
    isRequested
        && screenNumber
            == (screens.contains { $0.number == requestedScreenNumber } ? requestedScreenNumber : screens.isEmpty ? nil : shownScreenNumber)
}

/// キーボードで選ばれている画面を、翻訳の頼みと一緒に本体アプリへ渡す Darwin notification の名前。
/// この名前では知らせを送らず、状態の値 (64 ビット) だけを使う: キーボードが「返信を書く」の頼みを知らせる前に、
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
