#!/usr/bin/env python3
"""CI のテストのログから、試すケースごとの結果 (PoppoTests/ChatReadingCaseTests.swift が出す `[reading-case]` の行) を読み、
markdown の表にして標準出力に書く。

表の 1 行が 1 つのケースで、本物の Vision の経路 (vision) と文字の行の正解の経路 (ideal) の 5 つの数を並べる。
数は「正解の発言が渡らなかった / 発言でない文が渡った / 端で切れた・覆われた発言が渡った / 分かれて渡った / つながって渡った」。
外れの原因の見当 (原因の列): ideal でも 0 でない数があれば「抜き出しの決まり」、vision の数が ideal の同じ数より大きければ「文字の読み取り」
(両方当たる時は両方)、どちらも 0 なら「合う」。vision はすべての読み取りを、ideal は読む時刻の見当の映像だけを比べるため、
vision の数が ideal より大きい時でも文字の読み取りの外れとは限らない (スクロールの途中の映像を余分に読んだ分も入る)。「文字の読み取り」は見当で、ケースのログの原文で確かめる

使い方: python3 documents/design/chat-scroll-video-samples/report.py <CI のログのファイル> [もう 1 回分のログのファイル]
2 つ目のログを渡すと、vision の数が 2 回の実行で違ったケースに「回によって変わる」と書く (同じ commit で 2 回流した時の比べ)
"""

import re
import sys
from pathlib import Path

# 5 つの数の、[reading-case] の行の名前。表の列の順
COUNT_NAMES = ["missing", "nonMessage", "cut", "split", "merged"]


def reading_case_results(log_file: Path) -> dict[tuple[str, str], list[int]]:
    """ログ (log_file) の [reading-case] の行を読み、(経路, ファイル名) ごとの 5 つの数を返す。同じケースが何度も出た時は最後の行を使う"""
    results = {}
    for line in log_file.read_text(errors="replace").splitlines():
        match = re.search(r"\[reading-case\] path=(\w+) file=(\S+) (.*)", line)
        if match:
            results[(match.group(1), match.group(2))] = [int(dict(re.findall(r"(\w+)=(\S+)", match.group(3)))[name]) for name in COUNT_NAMES]
    return results


def cause(vision: list[int] | None, ideal: list[int] | None) -> str:
    """vision と ideal の 5 つの数から、外れの原因の見当を返す。どちらかが無い時は「結果が無い」。
    ideal のどれかの数が 0 でなければ「抜き出しの決まり」、vision のどれかの数が ideal の同じ数より大きければ「文字の読み取り」を、両方の時は両方を返す"""
    if vision is None or ideal is None:
        return "結果が無い"
    return "・".join((["抜き出しの決まり"] if any(ideal) else []) + (["文字の読み取り"] if any(v > i for v, i in zip(vision, ideal)) else [])) or "合う"


def main() -> None:
    """引数のログを読み、ケースごとの結果の表を標準出力に書く"""
    results = reading_case_results(Path(sys.argv[1]))
    second_results = reading_case_results(Path(sys.argv[2])) if len(sys.argv) > 2 else None
    print("| ケース | vision | ideal | 原因の見当 |" + (" 2 回目の vision |" if second_results is not None else ""))
    print("| --- | --- | --- | --- |" + (" --- |" if second_results is not None else ""))
    for file in sorted({file for _, file in results}, key=lambda file: (not file.startswith("capture-video-scroll"), file)):
        vision, ideal = results.get(("vision", file)), results.get(("ideal", file))
        row = f"| {file.removeprefix('capture-video-').removesuffix('.mp4')} | {' / '.join(map(str, vision or []))} | {' / '.join(map(str, ideal or []))} | {cause(vision, ideal)} |"
        if second_results is not None:
            second = second_results.get(("vision", file))
            row += f" {' / '.join(map(str, second or []))}{' (回によって変わる)' if second != vision else ''} |"
        print(row)


if __name__ == "__main__":
    main()
