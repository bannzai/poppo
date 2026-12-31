import Foundation
import SwiftUI
import Testing
import UIKit
import notify

@testable import Poppo

/// テストが頼みを書く時に送る知らせの名前。本物の名前 (keyboardReplyGuidanceRequestDarwinNotificationName) と別にする
/// (Darwin notification は simulator の全体で共有され、本物の名前で送ると、並行して動く、知らせの受け取りのテストに届く)
private let testNotificationName = "com.bannzai.poppo.tests.keyboard-reply-guidance-request"

/// テストごとの、空の一時ディレクトリの場所を返す (ディレクトリは作らない)
private func temporaryDirectoryURL() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
}

/// 英字の並びは QWERTY の 3 行と、並びを替えるキーと空白の行で、大文字にする状態では英字が大文字になること。
/// 切り替えるキーは、システムが求めている時だけ、いちばん下の行に入ること
@Test func keyboardEnglishKeyRowsAreQwertyWithShiftAndSwitchKey() {
    let rows = keyboardEnglishKeyRows(isShowingSymbols: false, isShifted: false, needsInputModeSwitchKey: false)
    #expect(rows[0] == ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"].map { KeyboardTextKey.character($0) })
    #expect(rows[1] == ["a", "s", "d", "f", "g", "h", "j", "k", "l"].map { KeyboardTextKey.character($0) })
    #expect(rows[2] == [.shift] + ["z", "x", "c", "v", "b", "n", "m"].map { KeyboardTextKey.character($0) } + [.delete])
    #expect(rows[3] == [.symbols, .kana, .space])
    #expect(rows.count == 4)

    let shiftedRows = keyboardEnglishKeyRows(isShowingSymbols: false, isShifted: true, needsInputModeSwitchKey: true)
    #expect(shiftedRows[0].first == .character("Q"))
    #expect(shiftedRows[2] == [.shift] + ["Z", "X", "C", "V", "B", "N", "M"].map { KeyboardTextKey.character($0) } + [.delete])
    #expect(shiftedRows[3] == [.symbols, .kana, .switchKeyboard, .space])
}

/// 数字と記号の並びは、数字の行と記号の行で、英字の並びへ戻すキーを持ち、大文字にする状態で変わらないこと
@Test func keyboardEnglishKeyRowsShowDigitsAndSymbols() {
    let rows = keyboardEnglishKeyRows(isShowingSymbols: true, isShifted: false, needsInputModeSwitchKey: false)
    #expect(rows[0] == ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].map { KeyboardTextKey.character($0) })
    #expect(rows[2].last == .delete)
    #expect(rows[3] == [.letters, .kana, .space])
    #expect(rows == keyboardEnglishKeyRows(isShowingSymbols: true, isShifted: true, needsInputModeSwitchKey: false))
    #expect(!rows.joined().contains(.shift))
}

/// キーを押した後の状態: 文字と空白は末尾に足し、消すキーは末尾の 1 文字を消し (空の時は空のまま)、英字を 1 つ足すと大文字にする状態が外れ、
/// 並びを替えるキーは並びだけを替え、切り替えるキーは何も変えないこと
@Test func keyboardTextInputAfterKeyAppendsDeletesAndSwitchesRows() {
    let input = KeyboardTextInput(text: "Hi", isShifted: false, layout: .letters)
    #expect(keyboardTextInputAfterKey(input: input, key: .character("!")).text == "Hi!")
    #expect(keyboardTextInputAfterKey(input: input, key: .space).text == "Hi ")
    #expect(keyboardTextInputAfterKey(input: input, key: .delete).text == "H")
    #expect(keyboardTextInputAfterKey(input: KeyboardTextInput(text: "", isShifted: false, layout: .letters), key: .delete).text == "")
    #expect(keyboardTextInputAfterKey(input: input, key: .shift) == KeyboardTextInput(text: "Hi", isShifted: true, layout: .letters))
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "", isShifted: true, layout: .letters), key: .character("K"))
            == KeyboardTextInput(text: "K", isShifted: false, layout: .letters))
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "", isShifted: true, layout: .letters), key: .space)
            == KeyboardTextInput(text: " ", isShifted: true, layout: .letters))
    #expect(keyboardTextInputAfterKey(input: input, key: .symbols) == KeyboardTextInput(text: "Hi", isShifted: false, layout: .symbols))
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "Hi", isShifted: false, layout: .symbols), key: .letters) == input)
    #expect(keyboardTextInputAfterKey(input: input, key: .switchKeyboard) == input)
}

/// 絵文字のように複数の符号でできた 1 文字も、消すキーで 1 文字として消えること
@Test func keyboardTextInputAfterKeyDeletesWholeCharacter() {
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "a👨‍👩‍👧", isShifted: false, layout: .letters), key: .delete).text == "a")
}

/// 日本語の並びは、左の 3 列に行のキーと濁点などに替えるキー、右の列に削除・空白・英字へ戻すキーがあり、
/// 次のキーボードへ切り替えるキーは、システムが求めている時だけ右の列の下に入ること
@Test func keyboardKanaKeyColumnsHaveRowKeysAndEditingKeys() {
    let columns = keyboardKanaKeyColumns(needsInputModeSwitchKey: false)
    #expect(
        columns == [
            [.kanaRow("あ"), .kanaRow("た"), .kanaRow("ま"), .kanaVariant],
            [.kanaRow("か"), .kanaRow("な"), .kanaRow("や"), .kanaRow("わ")],
            [.kanaRow("さ"), .kanaRow("は"), .kanaRow("ら"), .kanaRow("、")],
            [.delete, .space, .letters],
        ])
    #expect(keyboardKanaKeyColumns(needsInputModeSwitchKey: true) == Array(columns.dropLast()) + [[.delete, .space, .letters, .switchKeyboard]])
}

/// 行のキーのタップ・左・上・右・下で入る文字が、五十音の表のとおりであること。や行・わ行・句読点の無い向きと、行のキーに無い文字では何も入らないこと
@Test(
    arguments: [
        ("あ", ["あ", "い", "う", "え", "お"]), ("か", ["か", "き", "く", "け", "こ"]), ("さ", ["さ", "し", "す", "せ", "そ"]),
        ("た", ["た", "ち", "つ", "て", "と"]), ("な", ["な", "に", "ぬ", "ね", "の"]), ("は", ["は", "ひ", "ふ", "へ", "ほ"]),
        ("ま", ["ま", "み", "む", "め", "も"]), ("や", ["や", nil, "ゆ", nil, "よ"]), ("ら", ["ら", "り", "る", "れ", "ろ"]),
        ("わ", ["わ", "を", "ん", "ー", nil]), ("、", ["、", "。", "？", "！", nil]), ("い", [nil, nil, nil, nil, nil]), ("", [nil, nil, nil, nil, nil]),
    ] as [(String, [String?])])
func keyboardKanaCharacterFollowsKanaTable(rowCharacter: String, characters: [String?]) {
    #expect(
        [KeyboardFlickDirection.center, .left, .up, .right, .down].map { keyboardKanaCharacter(rowCharacter: rowCharacter, direction: $0) } == characters)
}

/// 句読点と記号のキーの面には、なぞって入る文字がすべて並び、ほかの行のキーの面には行の 1 文字目だけが出ること
@Test func keyboardKanaRowKeyLabelListsPunctuation() {
    #expect(keyboardKanaRowKeyLabel(rowCharacter: "、") == "、。？！")
    #expect(keyboardKanaRowKeyLabel(rowCharacter: "あ") == "あ")
    #expect(keyboardKanaRowKeyLabel(rowCharacter: "わ") == "わ")
}

/// 指を離した位置から、その向きの文字が決まること。短いずれは 1 文字目で、文字の無い向き (や行の左右・わ行の下) では何も入らないこと
@Test func keyboardKanaCharacterFollowsFingerTranslation() {
    #expect(keyboardKanaCharacter(rowCharacter: "な", translation: CGSize(width: 5, height: -5)) == "な")
    #expect(keyboardKanaCharacter(rowCharacter: "な", translation: CGSize(width: -35, height: 4)) == "に")
    #expect(keyboardKanaCharacter(rowCharacter: "な", translation: CGSize(width: 4, height: -35)) == "ぬ")
    #expect(keyboardKanaCharacter(rowCharacter: "な", translation: CGSize(width: 35, height: 4)) == "ね")
    #expect(keyboardKanaCharacter(rowCharacter: "な", translation: CGSize(width: 4, height: 35)) == "の")
    #expect(keyboardKanaCharacter(rowCharacter: "や", translation: CGSize(width: -35, height: 0)) == nil)
    #expect(keyboardKanaCharacter(rowCharacter: "や", translation: CGSize(width: 35, height: 0)) == nil)
    #expect(keyboardKanaCharacter(rowCharacter: "わ", translation: CGSize(width: 0, height: 35)) == nil)
}

/// なぞった向きは、左右と上下のうち長い方の向きで、15pt より短いずれはタップ、同じ長さの時は上下であること
@Test func keyboardFlickDirectionUsesLongerAxisBeyondThreshold() {
    #expect(keyboardFlickDirection(translation: .zero) == .center)
    #expect(keyboardFlickDirection(translation: CGSize(width: 14.9, height: -14.9)) == .center)
    #expect(keyboardFlickDirection(translation: CGSize(width: -15, height: 0)) == .left)
    #expect(keyboardFlickDirection(translation: CGSize(width: 15, height: 0)) == .right)
    #expect(keyboardFlickDirection(translation: CGSize(width: 0, height: -15)) == .up)
    #expect(keyboardFlickDirection(translation: CGSize(width: 0, height: 15)) == .down)
    #expect(keyboardFlickDirection(translation: CGSize(width: -40, height: 30)) == .left)
    #expect(keyboardFlickDirection(translation: CGSize(width: 30, height: -40)) == .up)
    #expect(keyboardFlickDirection(translation: CGSize(width: 20, height: 20)) == .down)
}

/// 「゛゜小」のキーを続けて押すと、濁点・半濁点・小さい文字のある仮名がこの順に替わり、最後に元の仮名へ戻ること
@Test(arguments: [
    "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ",
    "ただ", "ちぢ", "つっづ", "てで", "とど", "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ", "やゃ", "ゆゅ", "よょ", "わゎ",
])
func keyboardTextInputAfterKanaVariantKeyCyclesLastCharacter(variants: String) {
    var input = KeyboardTextInput(text: "あ" + String(variants.prefix(1)), isShifted: false, layout: .kana)
    for variant in variants.dropFirst() + variants.prefix(1) {
        input = keyboardTextInputAfterKey(input: input, key: .kanaVariant)
        #expect(input == KeyboardTextInput(text: "あ" + String(variant), isShifted: false, layout: .kana))
    }
}

/// 「゛゜小」のキーは、濁点・半濁点・小さい文字の無い文字の後と、文が空の時は、何も変えないこと
@Test(arguments: [
    "", "な", "に", "ぬ", "ね", "の", "ま", "み", "む", "め", "も", "ら", "り", "る", "れ", "ろ", "を", "ん", "ー", "、", "。", "？", "！", " ", "a", "か ", "漢",
])
func keyboardTextInputAfterKanaVariantKeyKeepsOtherCharacters(text: String) {
    let input = KeyboardTextInput(text: text, isShifted: false, layout: .kana)
    #expect(keyboardTextInputAfterKey(input: input, key: .kanaVariant) == input)
}

/// 日本語の並びへ替えるキーと英字へ戻すキーは並びだけを替え、日本語の並びのまま、読みが空の時の空白と削除が、確定した文の末尾に効くこと
@Test func keyboardTextInputAfterKeySwitchesToKanaAndTypes() {
    let kanaInput = KeyboardTextInput(text: "か", isShifted: false, layout: .kana)
    #expect(keyboardTextInputAfterKey(input: KeyboardTextInput(text: "か", isShifted: false, layout: .letters), key: .kana) == kanaInput)
    #expect(keyboardTextInputAfterKey(input: KeyboardTextInput(text: "か", isShifted: false, layout: .symbols), key: .kana) == kanaInput)
    #expect(keyboardTextInputAfterKey(input: kanaInput, key: .letters) == KeyboardTextInput(text: "か", isShifted: false, layout: .letters))
    #expect(keyboardTextInputAfterKey(input: kanaInput, key: .space) == KeyboardTextInput(text: "か ", isShifted: false, layout: .kana))
    #expect(keyboardTextInputAfterKey(input: kanaInput, key: .delete) == KeyboardTextInput(text: "", isShifted: false, layout: .kana))
}

/// 日本語の並びの行のキーとなぞった文字は、確定した文を変えずに読みの末尾に足し、削除と「゛゜小」は読みの末尾にだけ効くこと。
/// 読みが無くなった後の削除は、確定した文の末尾を消すこと
@Test func keyboardTextInputEditsReadingBeforeConfirmedText() {
    var input = KeyboardTextInput(text: "か", isShifted: false, layout: .kana)
    input = keyboardTextInputAfterKey(input: input, key: .kanaRow("は"))
    #expect(input == KeyboardTextInput(text: "か", reading: "は", isShifted: false, layout: .kana))
    input = keyboardTextInputAfterKey(input: input, key: .character("き"))
    #expect(input == KeyboardTextInput(text: "か", reading: "はき", isShifted: false, layout: .kana))
    input = keyboardTextInputAfterKey(input: input, key: .kanaVariant)
    #expect(input == KeyboardTextInput(text: "か", reading: "はぎ", isShifted: false, layout: .kana))
    input = keyboardTextInputAfterKey(input: input, key: .delete)
    #expect(input == KeyboardTextInput(text: "か", reading: "は", isShifted: false, layout: .kana))
    input = keyboardTextInputAfterKey(input: input, key: .delete)
    #expect(input == KeyboardTextInput(text: "か", isShifted: false, layout: .kana))
    #expect(keyboardTextInputAfterKey(input: input, key: .delete) == KeyboardTextInput(text: "", isShifted: false, layout: .kana))
}

/// 読みがある時、空白のキーは空白を足さずに読みをひらがなのまま確定し、英語の並びへ替えるキーは確定してから並びを替えること。次のキーボードへ切り替えるキーは読みを残すこと
@Test func keyboardTextInputConfirmsReadingAsKana() {
    let input = KeyboardTextInput(text: "短く", reading: "かく", isShifted: false, layout: .kana)
    #expect(keyboardTextInputAfterKey(input: input, key: .space) == KeyboardTextInput(text: "短くかく", isShifted: false, layout: .kana))
    #expect(keyboardTextInputAfterKey(input: input, key: .letters) == KeyboardTextInput(text: "短くかく", isShifted: false, layout: .letters))
    #expect(keyboardTextInputAfterKey(input: input, key: .symbols) == KeyboardTextInput(text: "短くかく", isShifted: false, layout: .symbols))
    #expect(keyboardTextInputAfterKey(input: input, key: .switchKeyboard) == input)
}

/// 句読点と記号は、読みが空の時は確定した文に、読みがある時は読みに足すこと。「ー」は記号ではなく読みとして足すこと
@Test(arguments: ["、", "。", "？", "！"])
func keyboardTextInputAppendsPunctuationToReadingOnlyWhileComposing(punctuation: String) {
    let input = KeyboardTextInput(text: "か", isShifted: false, layout: .kana)
    #expect(
        keyboardTextInputAfterKey(input: input, key: .character(punctuation))
            == KeyboardTextInput(text: "か" + punctuation, isShifted: false, layout: .kana))
    #expect(
        keyboardTextInputAfterKey(input: KeyboardTextInput(text: "か", reading: "な", isShifted: false, layout: .kana), key: .character(punctuation))
            == KeyboardTextInput(text: "か", reading: "な" + punctuation, isShifted: false, layout: .kana))
    #expect(
        keyboardTextInputAfterKey(input: input, key: .character("ー")) == KeyboardTextInput(text: "か", reading: "ー", isShifted: false, layout: .kana))
}

/// 候補を選ぶと、読みがその候補に替わって確定し、読みの前の部分だけの候補では残りの読みが残ること。前の読みから作った候補では何も変わらないこと
@Test func keyboardTextInputAfterCandidateReplacesReading() {
    let input = KeyboardTextInput(text: "必ず", reading: "けいごでみじかく", isShifted: false, layout: .kana)
    #expect(
        keyboardTextInputAfterCandidate(
            input: input, candidate: KeyboardKanaCandidate(text: "敬語で短く", reading: "けいごでみじかく", remainingReading: ""))
            == KeyboardTextInput(text: "必ず敬語で短く", isShifted: false, layout: .kana))
    #expect(
        keyboardTextInputAfterCandidate(
            input: input, candidate: KeyboardKanaCandidate(text: "敬語で", reading: "けいごでみじかく", remainingReading: "みじかく"))
            == KeyboardTextInput(text: "必ず敬語で", reading: "みじかく", isShifted: false, layout: .kana))
    #expect(
        keyboardTextInputAfterCandidate(input: input, candidate: KeyboardKanaCandidate(text: "敬語", reading: "けいご", remainingReading: "")) == input)
}

/// 文の欄には、確定した文・読み・縦の線がこの順に出て、読みにだけ下線が付くこと
@Test func keyboardTextInputAttributedTextUnderlinesOnlyReading() {
    let attributedText = keyboardTextInputAttributedText(input: KeyboardTextInput(text: "敬語で", reading: "みじかく", isShifted: false, layout: .kana))
    #expect(String(attributedText.characters) == "敬語でみじかく|")
    #expect(attributedText.runs.filter { $0.underlineStyle != nil }.map { String(attributedText[$0.range].characters) } == ["みじかく"])
}

/// 辞書の場所は、キーボード拡張では自分の中、本体アプリでは中に入っているキーボード拡張の中であること
@Test func keyboardKanaDictionaryURLPointsIntoKeyboardExtension() {
    let dictionaryPath = "AzooKeyKanaKanjiConverter_KanaKanjiConverterModuleWithDefaultDictionary.bundle/Dictionary"
    #expect(
        keyboardKanaDictionaryURL(bundleURL: URL(filePath: "/Poppo.app/PlugIns/PoppoKeyboard.appex")).path()
            == "/Poppo.app/PlugIns/PoppoKeyboard.appex/\(dictionaryPath)/")
    #expect(keyboardKanaDictionaryURL(bundleURL: URL(filePath: "/Poppo.app")).path() == "/Poppo.app/PlugIns/PoppoKeyboard.appex/\(dictionaryPath)/")
}

/// 変換器が、読みの全体を変換した漢字かな交じりの文と、読みの前の部分だけを変換した候補 (残りの読みつき) を返すこと。読みが空の時は候補が無いこと
@Test func keyboardKanaConverterReturnsKanjiCandidates() async {
    let kanaConverter = KeyboardKanaConverter()
    let candidates = await kanaConverter.candidates(reading: "けいごでみじかく")
    #expect(candidates.contains(KeyboardKanaCandidate(text: "敬語で短く", reading: "けいごでみじかく", remainingReading: "")))
    #expect(candidates.contains(KeyboardKanaCandidate(text: "敬語", reading: "けいごでみじかく", remainingReading: "でみじかく")))
    #expect(await kanaConverter.candidates(reading: "").isEmpty)
    // 前の読みの変換が、次の読みの候補に残らない
    let nextCandidates = await kanaConverter.candidates(reading: "みじかく")
    #expect(nextCandidates.contains(KeyboardKanaCandidate(text: "短く", reading: "みじかく", remainingReading: "")))
    #expect(!nextCandidates.contains { $0.text.contains("敬語") }, "\(nextCandidates)")
}

/// 続けて打たれて取り消された Task では、変換せずに空の候補を返すこと
@Test func keyboardKanaConverterReturnsNoCandidatesInCancelledTask() async {
    #expect(
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await KeyboardKanaConverter().candidates(reading: "けいご")
        }.value.isEmpty)
}

/// ライセンスの表記に、変換器・辞書・変換器が同梱する tokenizer のデータの名前と、それぞれのライセンスの文かリンクが入っていること
@Test func thirdPartyLicensesTextContainsConverterAndDictionary() throws {
    let licensesText = try #require(thirdPartyLicensesText())
    for expectedText in [
        "AzooKeyKanaKanjiConverter", "Copyright (c) 2023 Miwa / Ensan", "azooKey_dictionary_storage", "Copyright 2024 Miwa / ensan", "Apache License",
        "azooKey_emoji_dictionary_storage", "UNICODE LICENSE V3",
        "ku-nlp/gpt2-small-japanese-char", "https://creativecommons.org/licenses/by-sa/4.0/",
    ] {
        #expect(licensesText.contains(expectedText), "\(expectedText)")
    }
}

/// 書く画面を出した時の並びは、端末の言語の先頭が日本語の時だけ日本語で、ほかの言語の時と並びが空の時は英字であること
@Test func initialKeyboardTextLayoutFollowsFirstPreferredLanguage() {
    #expect(initialKeyboardTextLayout(preferredLanguages: ["ja-JP", "en-US"]) == .kana)
    #expect(initialKeyboardTextLayout(preferredLanguages: ["ja"]) == .kana)
    #expect(initialKeyboardTextLayout(preferredLanguages: ["en-JP", "ja-JP"]) == .letters)
    #expect(initialKeyboardTextLayout(preferredLanguages: ["ko-KR"]) == .letters)
    #expect(initialKeyboardTextLayout(preferredLanguages: []) == .letters)
}

/// 並びを替えるキーと切り替えるキーだけが決まった幅を持ち、ほかのキーは行の幅を分け合うこと
@Test func keyboardTextKeyFixedWidthIsOnlyForRowSwitchingKeys() {
    #expect(keyboardTextKeyFixedWidth(key: .symbols) == 56)
    #expect(keyboardTextKeyFixedWidth(key: .letters) == 56)
    #expect(keyboardTextKeyFixedWidth(key: .kana) == 56)
    #expect(keyboardTextKeyFixedWidth(key: .switchKeyboard) == 56)
    #expect(keyboardTextKeyFixedWidth(key: .character("a")) == nil)
    #expect(keyboardTextKeyFixedWidth(key: .space) == nil)
    #expect(keyboardTextKeyFixedWidth(key: .shift) == nil)
    #expect(keyboardTextKeyFixedWidth(key: .delete) == nil)
}

/// キーボードが書いた返信の指示の頼みを保存して読み出せ、空の文は指示を外す頼み (nil) になること。同じチャットに書き直した頼みは、前の頼みを置き換えず、
/// 保存を押した時刻の古い順に並ぶこと。ディレクトリがまだ無い時は頼みが無いこと
@Test func saveReplyGuidanceWritesEachRequestInOrder() throws {
    let directoryURL = temporaryDirectoryURL()
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL).isEmpty)
    let chatID = UUID()
    let clearedChatID = UUID()

    #expect(
        saveReplyGuidance(chatID: chatID, replyGuidance: "Be formal", requestedAt: Date(timeIntervalSinceReferenceDate: 1002), directoryURL: directoryURL, notificationName: testNotificationName))
    #expect(
        saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: directoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: clearedChatID, replyGuidance: "", requestedAt: Date(timeIntervalSinceReferenceDate: 1001), directoryURL: directoryURL, notificationName: testNotificationName))
    #expect(
        loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL) == [
            KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000)),
            KeyboardReplyGuidanceRequest(chatID: clearedChatID, replyGuidance: nil, requestedAt: Date(timeIntervalSinceReferenceDate: 1001)),
            KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: "Be formal", requestedAt: Date(timeIntervalSinceReferenceDate: 1002)),
        ])
}

/// 場所が無い時と、場所に書けない時 (ディレクトリを作る所がファイル) は、保存できないと答えること
@Test func saveReplyGuidanceFailsWithoutWritableDirectory() throws {
    #expect(!saveReplyGuidance(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: nil, notificationName: testNotificationName))
    let fileURL = temporaryDirectoryURL().appendingPathExtension("txt")
    try Data().write(to: fileURL)
    #expect(
        !saveReplyGuidance(
            chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000),
            directoryURL: fileURL.appendingPathComponent("requests", isDirectory: true), notificationName: testNotificationName))
}

/// 頼みを書けた時は、渡した名前の知らせを送り、書けなかった時は送らないこと
@Test func saveReplyGuidancePostsNotificationOnlyWhenRequestIsSaved() throws {
    // このテストだけの名前: ほかのテストが送る知らせを数えないため
    let notificationName = "com.bannzai.poppo.tests.keyboard-reply-guidance-request.\(UUID().uuidString)"
    var notifyToken: Int32 = 0
    #expect(notify_register_check(notificationName, &notifyToken) == UInt32(NOTIFY_STATUS_OK))
    defer { notify_cancel(notifyToken) }
    var isPosted: Int32 = 0
    // 登録した直後の 1 回目は、送られていなくても 1 を返すため、読み捨てる (notify_check の仕様)
    notify_check(notifyToken, &isPosted)

    #expect(!saveReplyGuidance(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(), directoryURL: nil, notificationName: notificationName))
    notify_check(notifyToken, &isPosted)
    #expect(isPosted == 0)

    #expect(
        saveReplyGuidance(
            chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(), directoryURL: temporaryDirectoryURL(), notificationName: notificationName))
    notify_check(notifyToken, &isPosted)
    #expect(isPosted != 0)
}

/// 指示を書き直す欄に出す今の指示は、履歴に保存してある指示で、書いていない時・チャットが無い時・場所が無い時は nil であること
@Test func currentReplyGuidanceReadsSavedGuidance() throws {
    let directoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)
    #expect(currentReplyGuidance(chatID: chatID, directoryURL: directoryURL) == nil)
    try changeChatReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: directoryURL)
    #expect(currentReplyGuidance(chatID: chatID, directoryURL: directoryURL) == "Keep it short")
    #expect(currentReplyGuidance(chatID: UUID(), directoryURL: directoryURL) == nil)
    #expect(currentReplyGuidance(chatID: chatID, directoryURL: nil) == nil)
}

/// 読めない中身のファイルが混ざっていても、読める頼みは読めること
@Test func loadKeyboardReplyGuidanceRequestsSkipsUnreadableFiles() throws {
    let directoryURL = temporaryDirectoryURL()
    let chatID = UUID()
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: directoryURL, notificationName: testNotificationName))
    try Data("broken".utf8).write(to: directoryURL.appendingPathComponent("broken.json"))
    #expect(
        loadKeyboardReplyGuidanceRequests(directoryURL: directoryURL)
            == [KeyboardReplyGuidanceRequest(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000))])
}

/// 頼みのあるチャットだけ、指示が、いちばん新しい頼みの指示 (外す頼みは nil) になり、頼みの無いチャットと、名前・アイコンは変わらないこと
@Test func keyboardChatsApplyingReplyGuidanceRequestsOverridesOnlyRequestedChats() {
    let requestedChat = KeyboardChat(id: UUID(), title: "Mika", icon: .emoji(character: "🌿"), replyGuidance: "Old")
    let clearedChat = KeyboardChat(id: UUID(), title: "Jonas", icon: nil, replyGuidance: "Old")
    let untouchedChat = KeyboardChat(id: UUID(), title: "Harbor Books", icon: nil, replyGuidance: "Stays")
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(
        keyboardChatsApplyingReplyGuidanceRequests(
            chats: [requestedChat, clearedChat, untouchedChat],
            requests: [
                KeyboardReplyGuidanceRequest(chatID: requestedChat.id, replyGuidance: "Older", requestedAt: Date(timeIntervalSinceReferenceDate: 999)),
                KeyboardReplyGuidanceRequest(chatID: requestedChat.id, replyGuidance: "New", requestedAt: requestedAt),
                KeyboardReplyGuidanceRequest(chatID: clearedChat.id, replyGuidance: nil, requestedAt: requestedAt),
                KeyboardReplyGuidanceRequest(chatID: UUID(), replyGuidance: "No chat", requestedAt: requestedAt),
            ]
        ) == [
            KeyboardChat(id: requestedChat.id, title: "Mika", icon: .emoji(character: "🌿"), replyGuidance: "New"),
            KeyboardChat(id: clearedChat.id, title: "Jonas", icon: nil, replyGuidance: nil),
            untouchedChat,
        ])
}

/// 本体アプリが頼みを扱うと、チャットに指示が保存され (前後の空白は除く。外す頼みは外す)、扱った頼みのファイルが消え、キーボードが読む一覧に指示が入ること。
/// 同じチャットの頼みが 2 つある時は、新しい頼みの指示が残ること。履歴に無いチャットの頼みは、保存せずに消すこと。もう一度呼んでも結果が変わらないこと
@Test func applyKeyboardReplyGuidanceRequestsSavesGuidanceAndRemovesRequests() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    let clearedChatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    _ = try addChat(
        id: clearedChatID, title: "Jonas", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    try changeChatReplyGuidance(chatID: clearedChatID, replyGuidance: "Old", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: readingHistoryDirectoryURL)
    let requestedAt = Date(timeIntervalSinceReferenceDate: 1000)
    #expect(
        saveReplyGuidance(chatID: chatID, replyGuidance: "Older", requestedAt: Date(timeIntervalSinceReferenceDate: 999), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "  Keep it short ", requestedAt: requestedAt, directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: clearedChatID, replyGuidance: "", requestedAt: requestedAt, directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    #expect(saveReplyGuidance(chatID: UUID(), replyGuidance: "No chat", requestedAt: requestedAt, directoryURL: requestsDirectoryURL, notificationName: testNotificationName))

    for _ in 1...2 {
        try applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
        #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first { $0.id == chatID }?.replyGuidance == "Keep it short")
        #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first { $0.id == clearedChatID }?.replyGuidance == nil)
        #expect(loadChats(directoryURL: readingHistoryDirectoryURL).count == 2)
        #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
        #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first { $0.id == chatID }?.replyGuidance == "Keep it short")
    }
}

/// 頼みが無い時と、3 つの場所のどれかが無い時は、何もしない (キーボードが読む一覧も書かず、頼みも消さない) こと
@Test func applyKeyboardReplyGuidanceRequestsDoesNothingWithoutRequestsOrLocations() throws {
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: temporaryDirectoryURL(), readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(!FileManager.default.fileExists(atPath: keyboardChatsFileURL.path))

    let requestsDirectoryURL = temporaryDirectoryURL()
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    try applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: nil, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    try applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: nil, keyboardChatsFileURL: keyboardChatsFileURL)
    try applyKeyboardReplyGuidanceRequests(requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: nil)
    #expect(!FileManager.default.fileExists(atPath: keyboardChatsFileURL.path))
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidance == nil)
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).count == 1)
}

/// キーボードが読む一覧を書き直せなかった時 (書く所がファイルの下) は、エラーを投げ、頼みが残ること。書けるようになってからもう一度呼ぶと、
/// 一覧に指示が入り、頼みが消えること (頼みを先に消すと、一覧が古い指示のまま直らない)
@Test func applyKeyboardReplyGuidanceRequestsKeepsRequestsWhenKeyboardChatsCannotBeSaved() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    let blockingFileURL = temporaryDirectoryURL().appendingPathExtension("txt")
    try Data().write(to: blockingFileURL)

    #expect(throws: (any Error).self) {
        try applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            keyboardChatsFileURL: blockingFileURL.appendingPathComponent("keyboard-chats.json"))
    }
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).count == 1)

    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first?.replyGuidance == "Keep it short")
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
}

/// 一覧を書き直せずに頼みが残った後、本体アプリで指示を書き直した時は、残った頼みをもう一度扱っても、書き直した指示が残ること (古い頼みで戻さない)。
/// 残った頼みは消えること
@Test func applyKeyboardReplyGuidanceRequestsDoesNotRevertGuidanceEditedAfterRequest() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    #expect(saveReplyGuidance(chatID: chatID, replyGuidance: "From keyboard", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL, notificationName: testNotificationName))
    let blockingFileURL = temporaryDirectoryURL().appendingPathExtension("txt")
    try Data().write(to: blockingFileURL)
    #expect(throws: (any Error).self) {
        try applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL,
            keyboardChatsFileURL: blockingFileURL.appendingPathComponent("keyboard-chats.json"))
    }
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidance == "From keyboard")
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidanceChangedAt == Date(timeIntervalSinceReferenceDate: 1000))

    try changeChatReplyGuidance(
        chatID: chatID, replyGuidance: "Edited in app", changedAt: Date(timeIntervalSinceReferenceDate: 1010), directoryURL: readingHistoryDirectoryURL)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    try applyKeyboardReplyGuidanceRequests(
        requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadChats(directoryURL: readingHistoryDirectoryURL).first?.replyGuidance == "Edited in app")
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first?.replyGuidance == "Edited in app")
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
}

/// 頼みは、チャットの指示を最後に書き換えた時刻より後に保存を押した時と、1 度も書き換えていないチャット・履歴に無いチャットへの頼みの時に当てること。
/// 書き換えた時刻と同じ時刻の頼み (もう当てた頼み) と、それより前の頼みは当てないこと
@Test func isKeyboardReplyGuidanceRequestNewerComparesWithLastChange() {
    let request = KeyboardReplyGuidanceRequest(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000))
    let chat = { (changedAt: Date?) in
        Chat(id: request.chatID, title: "Mika", titleReadFromScreen: nil, sectionID: nil, replyGuidanceChangedAt: changedAt)
    }
    #expect(isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(Date(timeIntervalSinceReferenceDate: 999))))
    #expect(!isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(Date(timeIntervalSinceReferenceDate: 1000))))
    #expect(!isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(Date(timeIntervalSinceReferenceDate: 1001))))
    #expect(isKeyboardReplyGuidanceRequestNewer(request: request, chat: chat(nil)))
    #expect(isKeyboardReplyGuidanceRequestNewer(request: request, chat: nil))
}

/// 頼みのファイルは、利用者が書いた文のため、バックアップから外れていること
@Test func keyboardReplyGuidanceRequestFileIsExcludedFromBackup() throws {
    let directoryURL = temporaryDirectoryURL()
    let request = KeyboardReplyGuidanceRequest(chatID: UUID(), replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000))
    try saveKeyboardReplyGuidanceRequest(request: request, directoryURL: directoryURL)
    #expect(
        try keyboardReplyGuidanceRequestFileURL(directoryURL: directoryURL, request: request)
            .resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
}

/// キーの accessibilityIdentifier の末尾は、文字のキーは文字そのもの、日本語の行のキーは行の 1 文字目、ほかのキーは種類ごとの決まった語であること
@Test func keyboardTextKeyIdentifierSuffixNamesEachKey() {
    #expect(keyboardTextKeyIdentifierSuffix(key: .character("a")) == "a")
    #expect(keyboardTextKeyIdentifierSuffix(key: .character("!")) == "!")
    #expect(
        [KeyboardTextKey.shift, .delete, .space, .symbols, .letters, .kana, .kanaRow("か"), .kanaVariant, .switchKeyboard].map { keyboardTextKeyIdentifierSuffix(key: $0) }
            == ["shift", "delete", "space", "symbols", "letters", "kana", "か", "kana_variant", "switch_keyboard"])
}

/// 返信の指示の頼みを書いた知らせは、受け取りを 2 回始めても 1 回だけ届くこと
@MainActor @Test func keyboardReplyGuidanceRequestReceiverHandlesOneNotificationOnceAfterStartingTwice() async throws {
    let receiver = KeyboardReplyGuidanceRequestReceiver()
    var receivedCount = 0
    // 2 回: 2 回目の start が受け取りの登録を足さないことを確かめるため
    for _ in 0..<2 {
        receiver.start { receivedCount += 1 }
    }
    #expect(postDarwinNotification(notificationName: keyboardReplyGuidanceRequestDarwinNotificationName))
    // 知らせは main の queue に届くため、届くまで待つ (100 回 × 20 ミリ秒 = 2 秒まで: 手元の simulator では 0.1 秒以内に届く。届かない時にテストを止めないための上限)
    for _ in 0..<100 where receivedCount == 0 {
        try await Task.sleep(for: .milliseconds(20))
    }
    // 2 つ目が遅れて届かないことを見るために少し待つ (0.2 秒: 1 つ目が届くまでの時間より長い)
    try await Task.sleep(for: .milliseconds(200))
    #expect(receivedCount == 1)
}

/// 本体アプリが書くキーボードの一覧に、チャットの返信の指示が入り、指示のキーが無い古い一覧も読めること
@Test func keyboardChatsCarryReplyGuidance() throws {
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    try changeChatReplyGuidance(chatID: chatID, replyGuidance: "Keep it short", changedAt: Date(timeIntervalSinceReferenceDate: 500), directoryURL: readingHistoryDirectoryURL)
    try saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil, replyGuidance: "Keep it short")])

    try Data(#"[{"id":"\#(chatID.uuidString)","title":"Mika"}]"#.utf8).write(to: keyboardChatsFileURL)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil)])
}

/// 本体アプリの欄で保存した返信の指示は、前後の空白を除いてチャットに入り、書き換えた時刻が残り、キーボードが読む一覧にもすぐ入ること。
/// 空にして保存すると、チャットと一覧の両方で指示が外れること
@Test func saveReplyGuidanceEnteredInAppUpdatesChatAndKeyboardChats() throws {
    let directoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: directoryURL)

    try saveReplyGuidanceEnteredInApp(
        chatID: chatID, enteredReplyGuidance: " Keep it short\n", changedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: directoryURL,
        keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadChats(directoryURL: directoryURL).first?.replyGuidance == "Keep it short")
    #expect(loadChats(directoryURL: directoryURL).first?.replyGuidanceChangedAt == Date(timeIntervalSinceReferenceDate: 1000))
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL).first?.replyGuidance == "Keep it short")

    try saveReplyGuidanceEnteredInApp(
        chatID: chatID, enteredReplyGuidance: " ", changedAt: Date(timeIntervalSinceReferenceDate: 1001), directoryURL: directoryURL,
        keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(loadChats(directoryURL: directoryURL).first?.replyGuidance == nil)
    #expect(loadKeyboardChats(fileURL: keyboardChatsFileURL) == [KeyboardChat(id: chatID, title: "Mika", icon: nil)])
}

/// キーボードが一覧を読む時、頼みを先に読み、その後に一覧を読むこと: 頼みを読んだ後に、本体アプリが頼みをチャットに保存して一覧を書き直し、頼みを消しても、
/// 新しい指示が出ること (一覧を先に読むと、古い一覧と、消えた後の頼みを読んで、古い指示が出る)
@Test func loadKeyboardChatsApplyingReplyGuidanceRequestsReadsRequestsBeforeChats() throws {
    let requestsDirectoryURL = temporaryDirectoryURL()
    let readingHistoryDirectoryURL = temporaryDirectoryURL()
    try FileManager.default.createDirectory(at: readingHistoryDirectoryURL, withIntermediateDirectories: true)
    let keyboardChatsFileURL = temporaryDirectoryURL().appendingPathExtension("json")
    let chatID = UUID()
    _ = try addChat(id: chatID, title: "Mika", icon: nil, targetLanguageIdentifier: nil, chatPartnerRelationship: nil, directoryURL: readingHistoryDirectoryURL)
    try saveKeyboardChats(readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
    #expect(
        saveReplyGuidance(
            chatID: chatID, replyGuidance: "Keep it short", requestedAt: Date(timeIntervalSinceReferenceDate: 1000), directoryURL: requestsDirectoryURL,
            notificationName: testNotificationName))

    let chats = try loadKeyboardChatsApplyingReplyGuidanceRequests(requests: loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL)) {
        // 頼みを読んだ後・一覧を読む前に、本体アプリが頼みを扱い終える
        try? applyKeyboardReplyGuidanceRequests(
            requestsDirectoryURL: requestsDirectoryURL, readingHistoryDirectoryURL: readingHistoryDirectoryURL, keyboardChatsFileURL: keyboardChatsFileURL)
        return loadKeyboardChats(fileURL: keyboardChatsFileURL)
    }
    #expect(loadKeyboardReplyGuidanceRequests(directoryURL: requestsDirectoryURL).isEmpty)
    #expect(chats.map(\.replyGuidance) == ["Keep it short"])
    #expect(
        loadKeyboardChatsApplyingReplyGuidanceRequests(requestsDirectoryURL: requestsDirectoryURL, chatsFileURL: keyboardChatsFileURL).map(\.replyGuidance)
            == ["Keep it short"])
    #expect(loadKeyboardChatsApplyingReplyGuidanceRequests(requestsDirectoryURL: nil, chatsFileURL: nil).isEmpty)
}

/// 返信の指示を書く画面の見出しは、チャットの名前が長くても、「返信の指示」の文が切れずに読めること (名前の方が切れる)。
/// 「キャンセル」「保存」の文も折り返さずに読めること。文字の大きさを最大にしても、3 つの文が画面の幅に収まって読めること。
/// 画面を画像にして文字を読んで確かめる (名前と見出しを 1 行に並べると、見出しの方が「…」に切れていた)
@MainActor @Test(.timeLimit(.minutes(1)), arguments: [320, 393] as [CGFloat], [DynamicTypeSize.large, .accessibility5])
func keyboardReplyGuidanceEditorShowsWholeHeadingForLongChatTitle(width: CGFloat, dynamicTypeSize: DynamicTypeSize) async throws {
    let lines = try await withDisplayedView(
        rootView: KeyboardReplyGuidanceEditorView(
            draft: KeyboardReplyGuidanceDraft(chatID: UUID(), input: KeyboardTextInput(text: "", isShifted: false, layout: .kana)),
            chatTitle: "# a-very-long-channel-name-for-the-weekly-planning-and-review-meeting", needsInputModeSwitchKey: false,
            onSwitchKeyboard: {}, onSave: { _ in false }, onClose: {}
        )
        .environment(\.locale, Locale(identifier: "ja"))
        .environment(\.dynamicTypeSize, dynamicTypeSize),
        size: CGSize(width: width, height: keyboardPanelHeight),
        operation: { try await recognizedLines(view: $0) }
    )
    #expect(lines.contains { $0.text.contains("返信の指示") }, "\(lines.map(\.text))")
    // ボタンの文が折り返さない (名前が幅を取りすぎると「キャ」「ンセル」に分かれた)
    #expect(lines.contains { $0.text.contains("キャンセル") }, "\(lines.map(\.text))")
    #expect(lines.contains { $0.text.contains("保存") }, "\(lines.map(\.text))")
    // 名前は、文字が標準の大きさの時は、始めの部分が読める (読み取りが大文字と小文字・空白を取り違えることがあるため、小文字にして空白を除いて比べる)。
    // 文字を最大にした時は、名前に残る幅が無いことがあるため、見ない
    #expect(dynamicTypeSize != .large || lines.contains { $0.text.lowercased().replacing(" ", with: "").contains("a-very-long") }, "\(lines.map(\.text))")
}

/// 本体アプリの、返信の指示を書く画面は、チャットの名前が長くても、題「返信の指示」が切れずに読め、名前が副題に出ること (画面を画像にして文字を読む)
@MainActor @Test(.timeLimit(.minutes(1))) func replyGuidanceEditorShowsWholeTitleForLongChatTitle() async throws {
    let lines = try await withDisplayedView(
        rootView: ReplyGuidanceEditorView(
            chatTitle: "# a-very-long-channel-name-for-the-weekly-planning-and-review-meeting", enteredReplyGuidance: .constant(""), failedToSave: .constant(false),
            onSave: { false }, onClose: {}
        )
        .environment(\.locale, Locale(identifier: "ja")),
        // 393×852: iPhone 16 の画面の大きさ (pt)
        size: CGSize(width: 393, height: 852),
        operation: { try await recognizedLines(view: $0) }
    )
    #expect(lines.contains { $0.text.contains("返信の指示") && !$0.text.contains("a-very") }, "\(lines.map(\.text))")
    #expect(lines.contains { $0.text.lowercased().replacing(" ", with: "").contains("a-very-long") }, "\(lines.map(\.text))")
}
