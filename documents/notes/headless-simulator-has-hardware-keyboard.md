---
scope: cross-repository
recorded: 2026-12-31
holds_on:
  xcode: 27
recheck_after: 2027-01-30
resolved_when: "Simulator.app を開かずに起動した simulator で、`GSEventIsHardwareKeyboardAttached` が 0 を返すようになった時"
---
# Simulator.app を開かずに起動した simulator には、外付けのキーボードがつながっている

`xcrun simctl boot` で起動した iOS 27.0 の simulator (iPhone SE (第 3 世代) と iPhone 18 Pro Max) で、下のプログラムの `GSEventIsHardwareKeyboardAttached` が 1 を返した。この時、Mac の `defaults read com.apple.iphonesimulator ConnectHardwareKeyboard` は 0 で、Simulator.app は動いていなかった。

端末を起動した時からつながった状態で `UIInputViewController.dismissKeyboard()` を呼ぶと、入力欄の編集が終わらないままキーボードだけが隠れ、`com.apple.keyboard.preferences` の `AutomaticMinimizationEnabled` が true になる。次に入力欄を 1 回タップしてもキーボードは出ず、もう一度タップすると出る。下のプログラムで外すと、入力欄の編集が終わって閉じ、次の 1 回のタップで出る。外した後に `1` を渡してつなぎ直した状態では、閉じた後の 1 回目で出た (理由は未確認)。

| 状態 (どちらも端末を起動し直した直後) | 閉じて、アプリを起動し直して、入力欄を 1 回選んだ結果 |
| --- | --- |
| つないだまま・`AutomaticMinimizationEnabled` を false にしておく | 出ない |
| 外す・`AutomaticMinimizationEnabled` を消しておく | 出る |

表の 2 行は `AutomaticMinimizationEnabled` もそろっていない。端末を起動し直さずに外して false にした時も、2 台とも出た。

**なぜ:** https://github.com/bannzai/poppo/issues/288 で、`ConnectHardwareKeyboard` が 0 なのでつないでいないと読み、閉じるボタンの不具合として起票した。

**どう使う:** キーボードの出方・閉じ方を確かめる前に、下のプログラムで外す。端末を起動し直すと、つながった状態に戻る。つないだ状態を確かめたい時は、つなぎ直さずに端末を起動し直す。

```c
// hwkb.c: 引数 0 で外す。引数なしで今の状態だけを出す
#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(int argc, char **argv) {
  void *handle = dlopen("/System/Library/PrivateFrameworks/GraphicsServices.framework/GraphicsServices", RTLD_NOW);
  void (*set)(bool, unsigned char) = dlsym(handle, "GSEventSetHardwareKeyboardAttached");
  bool (*get)(void) = dlsym(handle, "GSEventIsHardwareKeyboardAttached");
  if (argc > 1) { set(atoi(argv[1]), 0); sleep(1); }
  printf("attached=%d\n", get());
}
```

```sh
xcrun clang -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios27.0-simulator hwkb.c -o hwkb
xcrun simctl spawn <UDID> "$PWD/hwkb" 0
```
