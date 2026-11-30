import CoreGraphics
import Foundation
import Testing

@testable import Poppo

/// 文字の読み取りの偽物が返す、相手の発言 1 つと利用者の発言 1 つが写った画面の行
private let recognizedChatLines = [
    RecognizedTextLine(text: "Are you free today?", boundingBox: CGRect(x: 0.08, y: 0.3, width: 0.5, height: 0.02)),
    RecognizedTextLine(text: "Yes, after lunch", boundingBox: CGRect(x: 0.55, y: 0.4, width: 0.37, height: 0.02)),
]

/// 画像 1 枚から、発言ごとの原文と訳文を画面の上から下の順に返し、返信案には返信の文と、その文を訳した意味を入れること
@Test func readChatReturnsTranslatedMessagesAndReplySuggestions() async throws {
    let reading = try await readChat(
        lines: recognizedChatLines,
        translateTexts: { texts in texts.map { "訳: " + $0 } },
        replyModel: .onDevice,
        canGenerateReplies: { _ in true },
        generateReplyTexts: { _, _ in ["Sounds good", "Maybe tomorrow"] }
    )

    #expect(reading.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
    #expect(reading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
    #expect(reading.replySuggestions.map(\.text) == ["Sounds good", "Maybe tomorrow"])
    #expect(reading.replySuggestions.map(\.meaning) == ["訳: Sounds good", "訳: Maybe tomorrow"])
}

/// 返信の文の生成には、読み取った発言をすべて、利用者自身の発言かどうかの区別を付けて渡すこと
@Test func readChatPassesEveryMessageWithItsSpeakerToReplyGeneration() async throws {
    var receivedMessages: [ExtractedMessage] = []
    _ = try await readChat(
        lines: recognizedChatLines,
        translateTexts: { $0 },
        replyModel: .onDevice,
        canGenerateReplies: { _ in true },
        generateReplyTexts: { messages, _ in
            receivedMessages = messages
            return []
        }
    )

    #expect(receivedMessages.map(\.text) == ["Are you free today?", "Yes, after lunch"])
    #expect(receivedMessages.map(\.isFromUser) == [false, true])
}

/// 選ばれているモデルが使えない時は、ほかのモデルが使えても、どのモデルでも返信の文の生成を呼ばず、返信案を空にして翻訳だけを返すこと
/// (使えるモデルへ黙って切り替えると、どのモデルが作った返信案かが分からなくなるため)。選べるモデルのそれぞれで確かめる
@Test(arguments: ReplyModel.allCases) func readChatReturnsOnlyTranslationWhenSelectedModelIsUnavailable(replyModel: ReplyModel) async throws {
    var replyGenerationCallCount = 0
    let reading = try await readChat(
        lines: recognizedChatLines,
        translateTexts: { texts in texts.map { "訳: " + $0 } },
        replyModel: replyModel,
        canGenerateReplies: { $0 != replyModel },
        generateReplyTexts: { _, _ in
            replyGenerationCallCount += 1
            return ["Sounds good"]
        }
    )

    #expect(replyGenerationCallCount == 0)
    #expect(reading.replySuggestions.isEmpty)
    #expect(reading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
}

/// 使えるかの判定と返信の文の生成の両方に、選ばれているモデルを渡し、そのモデルが作った文を返信案にすること。
/// 選べるモデルのそれぞれで確かめる
@Test(arguments: ReplyModel.allCases) func readChatUsesSelectedModelForAvailabilityAndReplyGeneration(replyModel: ReplyModel) async throws {
    var availabilityCheckedModels: [ReplyModel] = []
    var replyGeneratedModels: [ReplyModel] = []
    let reading = try await readChat(
        lines: recognizedChatLines,
        translateTexts: { $0 },
        replyModel: replyModel,
        canGenerateReplies: {
            availabilityCheckedModels.append($0)
            return true
        },
        generateReplyTexts: { _, generatingReplyModel in
            replyGeneratedModels.append(generatingReplyModel)
            return ["reply by \(generatingReplyModel.rawValue)"]
        }
    )

    #expect(availabilityCheckedModels == [replyModel])
    #expect(replyGeneratedModels == [replyModel])
    #expect(reading.replySuggestions.map(\.text) == ["reply by \(replyModel.rawValue)"])
}

/// 返信の文の生成が失敗した時は、翻訳を失わず、返信案を空にして返すこと
@Test func readChatReturnsOnlyTranslationWhenReplyGenerationFails() async throws {
    let reading = try await readChat(
        lines: recognizedChatLines,
        translateTexts: { texts in texts.map { "訳: " + $0 } },
        replyModel: .onDevice,
        canGenerateReplies: { _ in true },
        generateReplyTexts: { _, _ in throw CocoaError(.featureUnsupported) }
    )

    #expect(reading.replySuggestions.isEmpty)
    #expect(reading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
}

/// 返信の文の意味の翻訳が失敗した時は、発言の翻訳を失わず、返信案を空にして返すこと
@Test func readChatReturnsOnlyTranslationWhenReplyMeaningTranslationFails() async throws {
    var translationCallCount = 0
    let reading = try await readChat(
        lines: recognizedChatLines,
        translateTexts: { texts in
            translationCallCount += 1
            guard translationCallCount == 1 else {
                throw CocoaError(.featureUnsupported)
            }
            return texts.map { "訳: " + $0 }
        },
        replyModel: .onDevice,
        canGenerateReplies: { _ in true },
        generateReplyTexts: { _, _ in ["Sounds good"] }
    )

    #expect(reading.replySuggestions.isEmpty)
    #expect(reading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
}

/// 返信の文の意味の訳文が返信の文より少なく返った時は、意味のずれた返信案を出さず、返信案を空にして返すこと
@Test func readChatReturnsNoReplySuggestionsWhenReplyMeaningsAreIncomplete() async throws {
    var translationCallCount = 0
    let reading = try await readChat(
        lines: recognizedChatLines,
        translateTexts: { texts in
            translationCallCount += 1
            return translationCallCount == 1 ? texts.map { "訳: " + $0 } : ["訳: Sounds good"]
        },
        replyModel: .onDevice,
        canGenerateReplies: { _ in true },
        generateReplyTexts: { _, _ in ["Sounds good", "Maybe tomorrow"] }
    )

    #expect(reading.replySuggestions.isEmpty)
    #expect(reading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
}

/// 画像から文字を 1 行も読み取れなかった時は、発言が無いことを表すエラーを投げること
@Test func readChatThrowsNoMessagesWhenNoTextIsRecognized() async throws {
    await #expect(throws: ChatReadingError.noMessages) {
        _ = try await readChat(
            lines: [],
            translateTexts: { $0 },
            replyModel: .onDevice,
            canGenerateReplies: { _ in true },
            generateReplyTexts: { _, _ in [] }
        )
    }
}

/// 訳文が発言の数より少なく返った時は、発言の一部だけを出さず、訳文が足りないことを表すエラーを投げること
@Test func readChatThrowsIncompleteTranslationWhenTranslationsAreMissing() async throws {
    await #expect(throws: ChatReadingError.incompleteTranslation) {
        _ = try await readChat(
            lines: recognizedChatLines,
            translateTexts: { _ in ["訳: Are you free today?"] },
            replyModel: .onDevice,
            canGenerateReplies: { _ in true },
            generateReplyTexts: { _, _ in [] }
        )
    }
}

/// 訳す言語が端末に入っていない失敗は、言語の組を保ったまま呼び出し元へ伝えること (画面が言語のダウンロードを促すために使う)
@Test func readChatRethrowsLanguageNotInstalled() async throws {
    await #expect(
        throws: ChatReadingError.languageNotInstalled(
            source: Locale.Language(identifier: "en"),
            target: Locale.Language(identifier: "ja")
        )
    ) {
        _ = try await readChat(
            lines: recognizedChatLines,
            translateTexts: { _ in
                throw ChatReadingError.languageNotInstalled(
                    source: Locale.Language(identifier: "en"),
                    target: Locale.Language(identifier: "ja")
                )
            },
            replyModel: .onDevice,
            canGenerateReplies: { _ in true },
            generateReplyTexts: { _, _ in [] }
        )
    }
}

/// 訳す言語が端末に入っていない時は、画面の状態が、その言語の組でダウンロードを促す状態になること
@Test func phaseAsksForLanguageDownloadWhenLanguageIsNotInstalled() async {
    guard
        case .needsLanguageDownload(let source, let target) = await chatReadingPhase(read: {
            throw ChatReadingError.languageNotInstalled(
                source: Locale.Language(identifier: "en"),
                target: Locale.Language(identifier: "ja")
            )
        })
    else {
        Issue.record("言語のダウンロードを促す状態になっていない")
        return
    }

    #expect(source == Locale.Language(identifier: "en"))
    #expect(target == Locale.Language(identifier: "ja"))
}

/// 読み取りが終わった時は、画面の状態が、読み取った翻訳と返信案を出す状態になること
@Test func phaseIsLoadedWithMessagesAndReplySuggestions() async {
    guard
        case .loaded(let messages, let replySuggestions) = await chatReadingPhase(read: {
            (
                messages: [TranslatedMessage(originalText: "Hello", translatedText: "こんにちは")],
                replySuggestions: [ReplySuggestion(text: "Hi there", meaning: "やあ")]
            )
        })
    else {
        Issue.record("翻訳と返信案を出す状態になっていない")
        return
    }

    #expect(messages.map(\.originalText) == ["Hello"])
    #expect(messages.map(\.translatedText) == ["こんにちは"])
    #expect(replySuggestions.map(\.text) == ["Hi there"])
    #expect(replySuggestions.map(\.meaning) == ["やあ"])
}

/// テストで画面の状態を比べるために、状態を名前に直す (ChatReadingPhase は中身を持つ状態があり、== で比べられないため)
private func phaseName(phase: ChatReadingPhase) -> String {
    switch phase {
    case .reading:
        "reading"
    case .loaded:
        "loaded"
    case .needsLanguageDownload:
        "needsLanguageDownload"
    case .noMessages:
        "noMessages"
    case .untranslatableLanguage:
        "untranslatableLanguage"
    case .failed:
        "failed"
    }
}

/// 読み取りの途中で取りやめられなかった時は、読み取りの結果の状態を返すこと (読み取りに失敗した時も、失敗の状態を返すこと)
@Test func chatReadingPhaseUnlessCancelledReturnsPhaseWhenNotCancelled() async throws {
    #expect(
        try phaseName(
            phase: #require(
                await chatReadingPhaseUnlessCancelled(read: {
                    (messages: [TranslatedMessage(originalText: "Hi", translatedText: "やあ")], replySuggestions: [])
                })
            )
        ) == "loaded"
    )
    #expect(
        try phaseName(phase: #require(await chatReadingPhaseUnlessCancelled(read: { throw ChatReadingError.noMessages })))
            == "noMessages"
    )
}

/// 読み取りの途中でタスクが取りやめられた時は、読み取りが結果を返しても、その結果を返さない (nil) こと
/// (言語か関係を選び直した後の読み取りの結果を、前の読み取りの結果で上書きしないため)
@Test func chatReadingPhaseUnlessCancelledReturnsNilWhenCancelledDuringReading() async {
    let (readStarted, readStartedContinuation) = AsyncStream<Void>.makeStream()
    let (cancelled, cancelledContinuation) = AsyncStream<Void>.makeStream()
    let readingTask = Task { @MainActor in
        await chatReadingPhaseUnlessCancelled(read: {
            readStartedContinuation.yield()
            // 取りやめられるまで待ってから結果を返す (Task.sleep は取りやめで throw するため使わず、取りやめても結果を返す読み取りにする)
            for await _ in cancelled {
                break
            }
            return (messages: [TranslatedMessage(originalText: "Hi", translatedText: "やあ")], replySuggestions: [])
        })
    }
    for await _ in readStarted {
        break
    }
    readingTask.cancel()
    cancelledContinuation.yield()

    #expect(await readingTask.value == nil)
}

/// 画像から発言を読み取れなかった時は、画面の状態が、チャットの文字が見つからなかったことを出す状態になること
@Test func phaseIsNoMessagesWhenNoChatTextIsFound() async {
    #expect(phaseName(phase: await chatReadingPhase(read: { throw ChatReadingError.noMessages })) == "noMessages")
}

/// 原文の言語を翻訳できない時は、画面の状態が、翻訳できない言語であることを出す状態になること
@Test func phaseIsUntranslatableLanguageWhenLanguageCannotBeTranslated() async {
    #expect(
        phaseName(phase: await chatReadingPhase(read: { throw ChatReadingError.untranslatableLanguage }))
            == "untranslatableLanguage"
    )
}

/// 画像を読み出せない・訳文が足りない・それ以外の失敗では、画面の状態が、もう一度読み取ることを選べる失敗の状態になること
@Test func phaseIsFailedForOtherErrors() async {
    #expect(phaseName(phase: await chatReadingPhase(read: { throw ChatReadingError.imageUnavailable })) == "failed")
    #expect(phaseName(phase: await chatReadingPhase(read: { throw ChatReadingError.incompleteTranslation })) == "failed")
    #expect(phaseName(phase: await chatReadingPhase(read: { throw CocoaError(.featureUnsupported) })) == "failed")
}

/// 翻訳をモデルで作る時は、読み取った発言をすべて、利用者自身の発言かどうかの区別を付けて、選ばれているモデルと一緒に 1 回だけ渡し、
/// 返った訳文を発言の順に原文と組にし、返った返信案 (文と意味) をそのまま返すこと
@Test func readChatWithReplyModelReturnsModelTranslationsAndReplySuggestions() async throws {
    var receivedCalls: [(messages: [ExtractedMessage], replyModel: ReplyModel)] = []
    let reading = try await readChatWithReplyModel(
        lines: recognizedChatLines,
        replyModel: .gemini,
        canGenerateReplies: { _ in true },
        generateTranslationsAndReplies: { messages, replyModel in
            receivedCalls.append((messages, replyModel))
            return (["今日空いてる?", "うん、お昼の後なら"], [ReplySuggestion(text: "Great", meaning: "いいね")])
        }
    )

    #expect(receivedCalls.count == 1)
    #expect(receivedCalls.first?.messages.map(\.text) == ["Are you free today?", "Yes, after lunch"])
    #expect(receivedCalls.first?.messages.map(\.isFromUser) == [false, true])
    #expect(receivedCalls.first?.replyModel == .gemini)
    #expect(reading.messages.map(\.originalText) == ["Are you free today?", "Yes, after lunch"])
    #expect(reading.messages.map(\.translatedText) == ["今日空いてる?", "うん、お昼の後なら"])
    #expect(reading.replySuggestions.map(\.text) == ["Great"])
    #expect(reading.replySuggestions.map(\.meaning) == ["いいね"])
}

/// 翻訳をモデルで作る時に、訳文の数が発言の数より少なくても多くても、一部だけを返さずに incompleteTranslation を投げること
@Test(arguments: [["今日空いてる?"], ["今日空いてる?", "うん", "余分な訳"]])
func readChatWithReplyModelThrowsIncompleteTranslationWhenTranslationCountDiffers(translatedTexts: [String]) async {
    await #expect(throws: ChatReadingError.incompleteTranslation) {
        _ = try await readChatWithReplyModel(
            lines: recognizedChatLines,
            replyModel: .onDevice,
            canGenerateReplies: { _ in true },
            generateTranslationsAndReplies: { _, _ in (translatedTexts, [ReplySuggestion(text: "Great", meaning: "いいね")]) }
        )
    }
}

/// 翻訳をモデルで作る時に、選ばれているモデルが使えなければ、モデルを呼ばずに translationModelUnavailable を投げること
/// (Translation やほかのモデルへ黙って切り替えると、どの方法が作った翻訳かが分からなくなるため)。選べるモデルのそれぞれで確かめる
@Test(arguments: ReplyModel.allCases) func readChatWithReplyModelThrowsWhenSelectedModelIsUnavailable(replyModel: ReplyModel) async {
    var generationCallCount = 0
    await #expect(throws: ChatReadingError.translationModelUnavailable) {
        _ = try await readChatWithReplyModel(
            lines: recognizedChatLines,
            replyModel: replyModel,
            canGenerateReplies: { $0 != replyModel },
            generateTranslationsAndReplies: { _, _ in
                generationCallCount += 1
                return (["訳1", "訳2"], [])
            }
        )
    }
    #expect(generationCallCount == 0)
}

/// 翻訳をモデルで作る時に、発言を 1 つも読み取れなければ、モデルを呼ばずに noMessages を投げること
@Test func readChatWithReplyModelThrowsNoMessagesWhenNoTextIsRecognized() async {
    var generationCallCount = 0
    await #expect(throws: ChatReadingError.noMessages) {
        _ = try await readChatWithReplyModel(
            lines: [],
            replyModel: .onDevice,
            canGenerateReplies: { _ in true },
            generateTranslationsAndReplies: { _, _ in
                generationCallCount += 1
                return ([], [])
            }
        )
    }
    #expect(generationCallCount == 0)
}

/// 翻訳をモデルで作る時に、モデルの呼び出しが失敗すると、翻訳だけを返さずにそのエラーを投げること (1 回の呼び出しで翻訳と返信案を作るため)
@Test func readChatWithReplyModelRethrowsGenerationError() async {
    await #expect(throws: ChatCompletionsError.noContent) {
        _ = try await readChatWithReplyModel(
            lines: recognizedChatLines,
            replyModel: .openAI,
            canGenerateReplies: { _ in true },
            generateTranslationsAndReplies: { _, _ in throw ChatCompletionsError.noContent }
        )
    }
}

/// スクリーンショットから読む時に、翻訳を作る方法が Translation なら Translation と返信の文の生成だけを呼び、
/// 翻訳と返信案を 1 回で作る処理は呼ばないこと
@Test func readChatWithTranslationFrameworkMethodCallsOnlyTranslationAndReplyTexts() async throws {
    var calledOperations: [String] = []
    let reading = try await readChat(
        lines: recognizedChatLines,
        translationMethod: .translationFramework,
        replyModel: .onDevice,
        translateTexts: { texts in
            calledOperations.append("translateTexts")
            return texts.map { "訳: " + $0 }
        },
        canGenerateReplies: { _ in true },
        generateReplyTexts: { _, _ in
            calledOperations.append("generateReplyTexts")
            return ["Great"]
        },
        generateTranslationsAndReplies: { _, _ in
            calledOperations.append("generateTranslationsAndReplies")
            return ([], [])
        }
    )

    #expect(!calledOperations.contains("generateTranslationsAndReplies"))
    #expect(calledOperations.contains("translateTexts"))
    #expect(calledOperations.contains("generateReplyTexts"))
    #expect(reading.messages.map(\.translatedText) == ["訳: Are you free today?", "訳: Yes, after lunch"])
}

/// スクリーンショットから読む時に、翻訳を作る方法がモデルなら、選ばれているモデルで翻訳と返信案を 1 回で作る処理だけを呼び、
/// Translation と返信の文だけの生成は呼ばないこと
@Test func readChatWithReplyModelMethodCallsOnlyCombinedGeneration() async throws {
    var calledOperations: [String] = []
    var receivedReplyModels: [ReplyModel] = []
    let reading = try await readChat(
        lines: recognizedChatLines,
        translationMethod: .replyModel,
        replyModel: .claude,
        translateTexts: { texts in
            calledOperations.append("translateTexts")
            return texts
        },
        canGenerateReplies: { _ in true },
        generateReplyTexts: { _, _ in
            calledOperations.append("generateReplyTexts")
            return []
        },
        generateTranslationsAndReplies: { _, replyModel in
            calledOperations.append("generateTranslationsAndReplies")
            receivedReplyModels.append(replyModel)
            return (["今日空いてる?", "うん、お昼の後なら"], [ReplySuggestion(text: "Great", meaning: "いいね")])
        }
    )

    #expect(calledOperations == ["generateTranslationsAndReplies"])
    #expect(receivedReplyModels == [.claude])
    #expect(reading.messages.map(\.translatedText) == ["今日空いてる?", "うん、お昼の後なら"])
    #expect(reading.replySuggestions.map(\.meaning) == ["いいね"])
}

/// スクリーンショットから読む時に、翻訳を作る方法がモデルで 1 回の呼び出しが失敗したら、Translation へ切り替えずにそのエラーを投げること
@Test func readChatWithReplyModelMethodThrowsWithoutFallingBackToTranslation() async {
    var calledOperations: [String] = []
    await #expect(throws: ChatCompletionsError.noContent) {
        _ = try await readChat(
            lines: recognizedChatLines,
            translationMethod: .replyModel,
            replyModel: .openAI,
            translateTexts: { texts in
                calledOperations.append("translateTexts")
                return texts
            },
            canGenerateReplies: { _ in true },
            generateReplyTexts: { _, _ in
                calledOperations.append("generateReplyTexts")
                return []
            },
            generateTranslationsAndReplies: { _, _ in
                calledOperations.append("generateTranslationsAndReplies")
                throw ChatCompletionsError.noContent
            }
        )
    }
    #expect(calledOperations == ["generateTranslationsAndReplies"])
}

/// 翻訳をモデルで作る時に、訳文の数が合っていても空 (空白だけ) の訳文があれば、一部だけを返さずに incompleteTranslation を投げること
@Test(arguments: [["今日空いてる?", ""], ["  ", "うん、お昼の後なら"]])
func readChatWithReplyModelThrowsIncompleteTranslationWhenTranslationIsEmpty(translatedTexts: [String]) async {
    await #expect(throws: ChatReadingError.incompleteTranslation) {
        _ = try await readChatWithReplyModel(
            lines: recognizedChatLines,
            replyModel: .onDevice,
            canGenerateReplies: { _ in true },
            generateTranslationsAndReplies: { _, _ in (translatedTexts, [ReplySuggestion(text: "Great", meaning: "いいね")]) }
        )
    }
}

/// 翻訳をモデルで作る時に、文が空 (空白だけ) の返信案は除き、文のある返信案は残すこと
@Test func readChatWithReplyModelDropsReplySuggestionsWithEmptyText() async throws {
    #expect(
        try await readChatWithReplyModel(
            lines: recognizedChatLines,
            replyModel: .onDevice,
            canGenerateReplies: { _ in true },
            generateTranslationsAndReplies: { _, _ in
                (
                    ["今日空いてる?", "うん、お昼の後なら"],
                    [
                        ReplySuggestion(text: "Great", meaning: "いいね"),
                        ReplySuggestion(text: " ", meaning: "空"),
                        ReplySuggestion(text: "", meaning: "空"),
                    ]
                )
            }
        ).replySuggestions.map(\.text) == ["Great"]
    )
}
