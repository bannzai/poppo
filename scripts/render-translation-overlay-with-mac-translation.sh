#!/bin/bash
# 画面の画像に、本物の翻訳の訳文を重ねた画像を作る (訳文を重ねた画像の見た目と、言語が混ざった画面の訳され方を、実機なしで確かめる)。
# iOS の simulator では Translation が訳さないため、3 段に分ける:
#   1. simulator: 画像の文字を読み、本体アプリと同じ処理で言語の組に分け、訳す文を <画像>.texts.json に書く
#   2. Mac: その文を Apple の翻訳で訳し、<画像>.translations.json に書く (scripts/translate-texts-on-mac.swift を、コンパイルしてから流す)
#   3. simulator: 訳文を、本体アプリと同じ処理で画像に重ね、<画像>.overlay.png に書く
# 使い方: scripts/render-translation-overlay-with-mac-translation.sh <画面の画像の絶対パス> <simulator の UDID>
# 前提: 仮想マシンでない Mac。訳す言語の組が、Mac の上で「入っている」と返ること (入っていない組・対応していない組は、2 段目が理由を出して飛ばす。
# 英語と日本語のデータをシステム設定 > 一般 > 言語と地域 > 翻訳言語 で入れた Mac で動かした。入れる前の Mac で動くかは確かめていない)。
# 画像に実際のチャットが映っている時は、画像と出力をリポジトリ・issue・PR に入れない (置き場所は ./tmp の下)。
# 同じ画像で何度実行しても、出力の 3 つのファイルを書き直すだけ (冪等)
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <画面の画像の絶対パス> <simulator の UDID>" >&2
  exit 2
fi
image=$1
udid=$2
repository=$(cd "$(dirname "$0")/.." && pwd)
log_directory="$repository/tmp"
# 訳す先の言語。ja: owner の端末の言語 (この経路は、owner が実機で見る訳文を確かめるためのもの)。simulator の処理と Mac の翻訳の両方に、この値を渡す
target_language=ja
mkdir -p "$log_directory"

# 画像を本体アプリと同じ処理に通すテストを simulator で流す。引数 1 はログのファイル名に入れる段の名前 (texts・overlay)。
# 環境変数 (TEST_RUNNER_POPPO_OVERLAY_…) は呼び出し側が付ける。テストが失敗した時は、ログの場所を出して exit 1
run_overlay_test() {
  xcodebuild -project "$repository/Poppo.xcodeproj" -scheme Poppo -configuration Debug -derivedDataPath "$repository/tmp/DerivedData" \
    -destination "platform=iOS Simulator,id=$udid" '-only-testing:PoppoTests/screenTranslationOverlayImageWithTranslationsFromFile()' test \
    > "$log_directory/translation-overlay-$1.log" 2>&1 || {
    echo "xcodebuild test が失敗した。ログ: $log_directory/translation-overlay-$1.log" >&2
    exit 1
  }
}

TEST_RUNNER_POPPO_OVERLAY_IMAGE_FILE="$image" TEST_RUNNER_POPPO_OVERLAY_TARGET_LANGUAGE="$target_language" run_overlay_test texts
# Mac の翻訳のスクリプトは、コンパイルしてから流す。`swift <スクリプト>` でそのまま流すと、Translation が、コンパイルした実行ファイル
# (本体アプリと同じく SDK でコンパイルしたもの) と違う返り方をした (2027-01-01 に macOS 27.0 で測った: そのまま流すと、対応している言語は 21 で、
# 入っている組は英語と日本語の間だけ。コンパイルした実行ファイルでは、対応している言語は 47 で、どの組も「入っている」と返った)
swiftc "$repository/scripts/translate-texts-on-mac.swift" -o "$log_directory/translate-texts-on-mac"
"$log_directory/translate-texts-on-mac" "$image.texts.json" "$target_language" "$image.translations.json"
TEST_RUNNER_POPPO_OVERLAY_IMAGE_FILE="$image" TEST_RUNNER_POPPO_OVERLAY_TARGET_LANGUAGE="$target_language" \
  TEST_RUNNER_POPPO_OVERLAY_TRANSLATIONS_FILE="$image.translations.json" run_overlay_test overlay
echo "OVERLAY=$image.overlay.png"
