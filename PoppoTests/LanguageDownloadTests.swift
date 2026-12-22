import Foundation
import Testing
import Translation
@testable import Poppo

/// 言語のダウンロードを初めて選んだ時は、渡した言語の組の設定を返すこと
@Test func nextLanguageDownloadConfigurationStartsWithGivenLanguages() {
    let next = nextLanguageDownloadConfiguration(
        current: nil,
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )

    #expect(next.source == Locale.Language(identifier: "en"))
    #expect(next.target == Locale.Language(identifier: "ja"))
}

/// 同じ言語の組でもう一度選んだ時は、言語の組はそのままで、ダウンロードを動かし直せるよう版 (version) の変わった設定を返すこと
@Test func nextLanguageDownloadConfigurationRestartsForSameLanguages() {
    let current = TranslationSession.Configuration(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    let next = nextLanguageDownloadConfiguration(
        current: current,
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )

    #expect(next.version != current.version)
    #expect(next.source == Locale.Language(identifier: "en"))
    #expect(next.target == Locale.Language(identifier: "ja"))
}

/// 違う言語の組で選び直した時は、前の言語の組を引き継がず、新しい言語の組の設定を返すこと
@Test func nextLanguageDownloadConfigurationSwitchesToNewLanguages() {
    let next = nextLanguageDownloadConfiguration(
        current: TranslationSession.Configuration(
            source: Locale.Language(identifier: "en"),
            target: Locale.Language(identifier: "ja")
        ),
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ko")
    )

    #expect(next.source == Locale.Language(identifier: "en"))
    #expect(next.target == Locale.Language(identifier: "ko"))
}

/// 本体アプリの下端の帯は、訳す言語が端末に入っていない時と取り込み中の、どちらか片方だけでも出し、どちらでもない時は出さないこと
@Test func screenCaptureBarsAreShownForMissingLanguagesOrWhileCapturing() {
    #expect(showsScreenCaptureBars(isMissingTranslationLanguages: true, status: .capturing))
    #expect(showsScreenCaptureBars(isMissingTranslationLanguages: true, status: .stopped))
    #expect(showsScreenCaptureBars(isMissingTranslationLanguages: false, status: .capturing))
    #expect(!showsScreenCaptureBars(isMissingTranslationLanguages: false, status: .stopped))
}

/// 取り込みの間の翻訳に足りない言語が無くなった時に、読み直すのはダウンロードを促している画面だけで、足りない言語が出来た時は読み直さないこと
@Test func screenshotReadingReadsAgainOnlyWhenWaitingForLanguageDownload() {
    let needsLanguageDownload = ChatReadingPhase.needsLanguageDownload(
        source: Locale.Language(identifier: "en"),
        target: Locale.Language(identifier: "ja")
    )
    #expect(shouldReadAgain(isMissingTranslationLanguagesResolved: true, phase: needsLanguageDownload))
    #expect(!shouldReadAgain(isMissingTranslationLanguagesResolved: false, phase: needsLanguageDownload))
    #expect(!shouldReadAgain(isMissingTranslationLanguagesResolved: true, phase: .failed))
    #expect(!shouldReadAgain(isMissingTranslationLanguagesResolved: true, phase: .loaded(messages: [], replySuggestions: [])))
}

/// 言語のダウンロードを頼んだ後は、言語が端末に入っている時だけ終わったとし、頼みが戻ってもまだ入っていない時 (ダウンロードの途中など) は終わったとしないこと
@Test(arguments: [
    (LanguageAvailability.Status.installed, true),
    (LanguageAvailability.Status.supported, false),
])
func languageIsDownloadedOnlyWhenInstalledAfterPreparing(status: LanguageAvailability.Status, isDownloaded: Bool) async {
    #expect(await isLanguageDownloaded(prepareTranslation: {}, availabilityStatus: { status }) == isDownloaded)
}

/// 言語のダウンロードの頼みがエラーになった時 (利用者が取りやめた時など) は、終わったとしないこと
@Test func languageIsNotDownloadedWhenPreparingFails() async {
    #expect(
        await isLanguageDownloaded(
            prepareTranslation: { throw CancellationError() },
            availabilityStatus: { .installed }
        ) == false
    )
}
