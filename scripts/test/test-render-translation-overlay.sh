#!/usr/bin/env bash
# scripts/render-translation-overlay-with-mac-translation.sh のテスト。偽物の xcodebuild と swiftc を PATH の先頭に置き、
# 引数の検査・3 段の順と渡す値・途中の段が失敗した時に先へ進まないことを確かめる (本物の simulator と翻訳は使わない)。
# Usage: bash scripts/test/test-render-translation-overlay.sh
# 一時ディレクトリだけに書き、何度実行しても同じ結果になる (スクリプトがログを置く <リポジトリ>/tmp は作られる)
set -uo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/render-translation-overlay-with-mac-translation.sh"
work="$(mktemp -d)"
pass=0
fail=0

# 偽物のコマンドを置く。どれも、呼ばれた順と、受け取った引数・環境変数を FAKE_CALLS のファイルに 1 行ずつ足す。
# xcodebuild は FAKE_XCODEBUILD_FAIL_ON の段 (texts・overlay。訳文のファイルの環境変数の有無で見分ける) で失敗する。
# swiftc は FAKE_SWIFTC_EXIT の値で終わり、成功する時は、-o の場所に、偽物の翻訳の実行ファイル (FAKE_TRANSLATE_EXIT の値で終わる) を置く
mkdir -p "$work/bin"
cat > "$work/bin/xcodebuild" <<'FAKE'
#!/usr/bin/env bash
stage=texts
[ -n "${TEST_RUNNER_POPPO_OVERLAY_TRANSLATIONS_FILE:-}" ] && stage=overlay
echo "xcodebuild $stage image=${TEST_RUNNER_POPPO_OVERLAY_IMAGE_FILE:-} target=${TEST_RUNNER_POPPO_OVERLAY_TARGET_LANGUAGE:-} translations=${TEST_RUNNER_POPPO_OVERLAY_TRANSLATIONS_FILE:-} args=$*" >> "$FAKE_CALLS"
[ "${FAKE_XCODEBUILD_FAIL_ON:-}" = "$stage" ] && exit 65
exit 0
FAKE
cat > "$work/bin/swiftc" <<'FAKE'
#!/usr/bin/env bash
echo "swiftc $*" >> "$FAKE_CALLS"
[ "${FAKE_SWIFTC_EXIT:-0}" -ne 0 ] && exit "$FAKE_SWIFTC_EXIT"
while [ "$#" -gt 0 ]; do
  if [ "$1" = "-o" ]; then
    printf '%s\n' '#!/usr/bin/env bash' 'echo "translate $*" >> "$FAKE_CALLS"' 'exit "${FAKE_TRANSLATE_EXIT:-0}"' > "$2"
    chmod +x "$2"
  fi
  shift
done
exit 0
FAKE
chmod +x "$work/bin/xcodebuild" "$work/bin/swiftc"

# スクリプトを、偽物のコマンドで流す。引数 1 は説明、引数 2 は期待する exit code、引数 3 は期待する呼び出しの段の並び (空白区切り)、残りはスクリプトの引数
expect() {
  local description="$1" expected_code="$2" expected_stages="$3"
  shift 3
  : > "$work/calls"
  PATH="$work/bin:$PATH" FAKE_CALLS="$work/calls" bash "$script" "$@" > "$work/stdout" 2> "$work/stderr"
  local code=$?
  local stages
  stages="$(awk '{print ($1 == "xcodebuild") ? $2 : $1}' "$work/calls" | tr '\n' ' ' | sed 's/ $//')"
  if [ "$code" -eq "$expected_code" ] && [ "$stages" = "$expected_stages" ]; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: ${description} (exit=${code} 段='${stages}' / 期待は exit=${expected_code} 段='${expected_stages}')"
    fail=$((fail + 1))
  fi
}

# 条件 (引数 2 以降のコマンド) が成り立つことを確かめる。引数 1 は説明
expect_true() {
  local description="$1"
  shift
  if "$@"; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description"
    fail=$((fail + 1))
  fi
}

expect "引数が足りない時は、何も呼ばずに exit 2" 2 "" "$work/screen.png"
expect "引数が多い時は、何も呼ばずに exit 2" 2 "" "$work/screen.png" UDID extra

expect "文の書き出し・翻訳のスクリプトのコンパイル・Mac の翻訳・重ねた画像の順に呼ぶ" 0 "texts swiftc translate overlay" "$work/screen.png" UDID-1
expect_true "1 段目に、画像と訳す先の言語を渡し、訳文のファイルは渡さない" grep -q "^xcodebuild texts image=$work/screen.png target=ja translations= " "$work/calls"
expect_true "simulator の UDID と、流すテストを xcodebuild に渡す" grep -q "id=UDID-1 -only-testing:PoppoTests/screenTranslationOverlayImageWithTranslationsFromFile() test" "$work/calls"
expect_true "翻訳のスクリプトを、そのまま流さずにコンパイルする" grep -q "^swiftc .*/scripts/translate-texts-on-mac.swift -o " "$work/calls"
expect_true "コンパイルした翻訳に、書き出した文・1 段目と同じ訳す先の言語・訳文の出力先を渡す" grep -q "^translate $work/screen.png.texts.json ja $work/screen.png.translations.json$" "$work/calls"
expect_true "最後の段に、同じ画像・同じ訳す先の言語・翻訳が書いた訳文のファイルを渡す" grep -q "^xcodebuild overlay image=$work/screen.png target=ja translations=$work/screen.png.translations.json " "$work/calls"
expect_true "終わったら、重ねた画像の場所を出す" grep -q "^OVERLAY=$work/screen.png.overlay.png$" "$work/stdout"

FAKE_XCODEBUILD_FAIL_ON=texts expect "文の書き出しが失敗した時は、翻訳へ進まずに exit 1" 1 "texts" "$work/screen.png" UDID-1
expect_true "失敗した時は、ログの場所を出す" grep -q "translation-overlay-texts.log" "$work/stderr"
FAKE_SWIFTC_EXIT=1 expect "翻訳のスクリプトをコンパイルできない時は、翻訳へ進まない" 1 "texts swiftc" "$work/screen.png" UDID-1
FAKE_TRANSLATE_EXIT=1 expect "翻訳が 1 つも訳せなかった時は、重ねた画像へ進まない" 1 "texts swiftc translate" "$work/screen.png" UDID-1
FAKE_XCODEBUILD_FAIL_ON=overlay expect "重ねた画像の段が失敗した時は exit 1" 1 "texts swiftc translate overlay" "$work/screen.png" UDID-1

echo "PASS=$pass FAIL=$fail"
[ "$fail" -eq 0 ]
