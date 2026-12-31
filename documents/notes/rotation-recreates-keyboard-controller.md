---
scope: cross-repository
recorded: 2027-01-01
holds_on:
  xcode: 27
recheck_after: 2027-01-31
resolved_when: "向きを変えても、キーボード拡張の `viewDidLoad` が呼び直されなくなった時"
---
# iPhone の向きを変えると、キーボード拡張の controller が作り直される

iOS 27.0 の simulator (iPhone SE (第 3 世代)) の Safari で、`UIInputViewController` の寿命をログに出して測った。どの操作でも process は同じままだった。

| 操作 | 新しい controller の `viewDidLoad` | 前の controller の `deinit` |
| --- | --- | --- |
| 向きを変える (2 回) | 前の `viewWillDisappear` の約 0.5 秒後 | 新しい `viewDidLoad` の 0.56 秒後と 1.0 秒後 |
| キーボードを閉じて、出し直す (1 回) | 出し直した時 (前の `deinit` の約 1.9 秒後) | `viewWillDisappear` の約 1.6 秒後 |
| ホームへ戻る (1 回) | 呼ばれない | `viewWillDisappear` の約 1.3 秒後 |

向きを変えた時に `viewWillTransition(to:with:)` は呼ばれず、`textDocumentProxy.documentIdentifier` は同じ入力欄でも別の値になった。`viewDidLoad` の時点の `documentIdentifier` は nil で、Swift から素直に読むと落ちる。

**なぜ:** https://github.com/bannzai/poppo/issues/300 で、向きを変えると SwiftUI の `@State` に持った書きかけの文が消えた。

**どう使う:** 向きを変えても残したい値は、controller と画面の外に持つ。前の controller が残っているかで、向きを変えた時と、閉じて出し直した時を見分けられる (`KeyboardReplyGuidanceEditing.takingOverPrevious(owner:)`)。閉じてから 1〜2 秒以内に出し直した時は見分けられない。画面に渡した状態の object は、controller が解放された後も残ることがあったため、見分けるのには controller 自身の解放を使う。Poppo へ切り替えて最初に出した controller は、閉じた後も `deinit` のログが出なかった (2 回中 2 回。理由は調べていない)。Safari 以外のアプリと実機では測っていない。
