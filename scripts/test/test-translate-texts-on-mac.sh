#!/usr/bin/env bash
# scripts/translate-texts-on-mac.swift のテスト。スクリプトを 1 度コンパイルし、引数の検査・読めない入力・空の組の終わり方を確かめる。
# Usage: bash scripts/test/test-translate-texts-on-mac.sh
# macOS でだけ動く (Apple の Translation を import するため)。
# 環境変数 POPPO_TEST_TRANSLATION=1 を付けた時だけ、Translation を実際に呼ぶ組 (対応していない言語の組を飛ばすこと・訳せた組だけを書くこと) も確かめる。
# 付けるのは、英語と日本語の翻訳のデータを入れた Mac (システム設定 > 一般 > 言語と地域 > 翻訳言語) で流す時。
# 検査の runner は翻訳のデータを持たず、Translation の呼び出しが返るかも確かめていないため、runner では付けない。
# 一時ディレクトリだけに書き、何度実行しても同じ結果になる
set -uo pipefail

if [ "$(uname)" != "Darwin" ]; then
  echo "FAIL: macOS でだけ動く (Apple の Translation を import するため)" >&2
  exit 1
fi

work="$(mktemp -d)"
pass=0
fail=0

if ! swiftc "$(cd "$(dirname "$0")/.." && pwd)/translate-texts-on-mac.swift" -o "$work/translate-texts" 2> "$work/compile.log"; then
  echo "FAIL: スクリプトをコンパイルできない"
  cat "$work/compile.log"
  exit 1
fi

# コンパイルしたスクリプトを、残りの引数で流し、exit code と、訳文の JSON (引数 3) の中身を確かめる。
# 引数 1 は説明、引数 2 は期待する exit code、引数 3 は期待する訳文の JSON の中身 (ABSENT は、ファイルが書かれていないこと。ANY は、中身を見ない)
expect() {
  local description="$1" expected_code="$2" expected_output="$3"
  shift 3
  : > "$work/stderr"
  "$work/translate-texts" "$@" > "$work/stdout" 2> "$work/stderr"
  local code=$?
  local output=ABSENT
  if [ "$#" -ge 3 ] && [ -f "$3" ]; then
    output="$(cat "$3")"
  fi
  if [ "$code" -eq "$expected_code" ] && { [ "$expected_output" = "ANY" ] || [ "$output" = "$expected_output" ]; }; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: ${description} (exit=${code} 訳文の JSON='${output}' / 期待は exit=${expected_code} 訳文の JSON='${expected_output}')"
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

echo '[]' > "$work/empty.json"
echo '{"source": "en"' > "$work/broken.json"

expect "引数が足りない時は exit 2" 2 ABSENT "$work/empty.json" ja
expect_true "引数が足りない時は、使い方を出す" grep -q "^usage: " "$work/stderr"
expect "引数が多い時は exit 2" 2 ABSENT "$work/empty.json" ja "$work/out-extra.json" extra
expect "訳す文の組のファイルが無い時は、訳文を書かずに exit 2" 2 ABSENT "$work/missing.json" ja "$work/out-missing.json"
expect "訳す文の組の JSON が壊れている時は、訳文を書かずに exit 2" 2 ABSENT "$work/broken.json" ja "$work/out-broken.json"
expect "組が空の時は、空の訳文を書いて exit 1" 1 '{}' "$work/empty.json" ja "$work/out-empty.json"
expect "訳文の JSON を書けない出力先の時は exit 2" 2 ABSENT "$work/empty.json" ja "$work/no-such-directory/out.json"

if [ "${POPPO_TEST_TRANSLATION:-}" = "1" ]; then
  # la (ラテン語): Translation が対応していない言語 (2027-01-01 に macOS 27.0 で、コンパイルした実行ファイルから、言語の組の状態が「対応していない」と返った)
  echo '[{"source": "la", "texts": ["Gallia est omnis divisa in partes tres."]}]' > "$work/unsupported.json"
  expect "Translation が対応していない言語の組だけの時は、空の訳文を書いて exit 1" 1 '{}' "$work/unsupported.json" ja "$work/out-unsupported.json"
  expect_true "飛ばした組と理由を、標準エラーに出す" grep -q "^SKIP la -> ja (1 文): " "$work/stderr"

  echo '[{"source": "la", "texts": ["Gallia est omnis divisa in partes tres."]}, {"source": "en", "texts": ["Please bring the printed tickets with you."]}]' > "$work/mixed.json"
  expect "訳せない組を飛ばして、訳せた組があれば exit 0" 0 ANY "$work/mixed.json" ja "$work/out-mixed.json"
  expect_true "訳せた組の原文だけが、訳文の JSON のキーになる" python3 -I -c '
import json, sys
translations = json.load(open(sys.argv[1]))
text = "Please bring the printed tickets with you."
sys.exit(0 if list(translations) == [text] and translations[text] not in ("", text) else 1)
' "$work/out-mixed.json"
else
  echo "NOTE: Translation を実際に呼ぶ組は流していない (POPPO_TEST_TRANSLATION=1 を付けた時だけ流す)"
fi

echo "PASS=$pass FAIL=$fail"
[ "$fail" -eq 0 ]
