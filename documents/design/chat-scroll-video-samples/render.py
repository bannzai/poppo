#!/usr/bin/env python3
"""チャットの画面をスクロールする録画の見本を作り、正解の記録とあわせて PoppoTests/CaptureVideoSamples/ に書き出す。

このディレクトリの HTML (作った会話を、チャットアプリの画面に似せて描いたもの) を headless の Chrome で絵にし、
発言の並ぶ範囲の絵を、時刻ごとに位置を変えて切り出して上のバーと入力欄の絵に重ね、ffmpeg で mp4 にする。
録画の中の動き (TIMELINE): 一番下を映して止まる → 会話の先頭まで上へスクロールして止まる → 下へ戻る → 新しい発言が下に足されて止まる。

正解の記録 (capture-video-samples.json の要素) は、HTML の発言と発言でない文の位置から作る:
- messages: 画面が止まっている間 (STILL_OFFSETS のどれか) に、全体が発言の並ぶ範囲に映る発言
- partlyShownMessages: 録画のどこかで映るが、止まっている間に全体が映らない発言
- nonMessageTexts: 画面が止まっている間に全体が映る、発言でない文 (日付の区切り・既読・リアクション・返信の数)
記録の knownIssues (今の作りで正解と合わない所) は人が書くため、作り直しても前の値を残す。

同じ HTML からは同じ名前の mp4 と記録を上書きするため、何度実行してもよい (冪等)。
使い方: python3 documents/design/chat-scroll-video-samples/render.py
前提: macOS の Google Chrome (CHROME で実行ファイルを差し替えられる) と ffmpeg
"""

import json
import os
import re
import subprocess
from pathlib import Path

# macOS の Google Chrome の既定のインストール先
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
SOURCE_DIR = Path(__file__).resolve().parent
REPOSITORY_DIR = SOURCE_DIR.parents[2]
OUTPUT_DIR = REPOSITORY_DIR / "PoppoTests" / "CaptureVideoSamples"
RECORD_FILE = OUTPUT_DIR / "capture-video-samples.json"
# 途中の絵の置き場。リポジトリの tmp/ は git の対象外
WORK_DIR = REPOSITORY_DIR / "tmp" / "chat-scroll-video-samples"

# 画面の形 (HTML のファイル名) と、記録に書く見た目の説明
STYLES = {
    "thread-dark": "Discord に似せた、全員の発言が左に並ぶ暗い画面 (見出しの名前と時刻・本文・リアクション・日付の区切り)",
    "thread-light": "Slack に似せた、全員の発言が左に並ぶ明るい画面 (見出しの名前と時刻・本文・リアクション・返信の数・日付の区切り)",
    "bubble-green": "LINE に似せた、吹き出しが左右に並ぶ画面 (吹き出しの横の時刻・利用者の吹き出しの既読・日付の区切り)",
}
# 会話の言語 (conversations.js のキー) と、記録に書く言語の名前
LANGUAGES = {"english": "英語", "japanese": "日本語", "spanish": "スペイン語", "french": "フランス語"}

# 393 × 852pt を 3 倍で描く: iPhone 17 の画面 (1179 × 2556px) に合わせるため (../chat-screen-samples/render.sh と同じ)
SCALE = 3
SCREEN_WIDTH = 393
SCREEN_HEIGHT = 852
# 上のバー (ステータスバー 54pt とナビゲーションバー 44pt) と入力欄 (85pt) の高さ。../chat-screen-samples/common.css の .status・.nav・.input の height
TOP_BARS_HEIGHT = 54 + 44
INPUT_HEIGHT = 85  # ../chat-screen-samples/common.css の .input の height
VIEWPORT_HEIGHT = SCREEN_HEIGHT - TOP_BARS_HEIGHT - INPUT_HEIGHT
# 動画の幅: H.264 の yuv420p は幅が偶数でないと書き出せないため、3 倍の 1179px から右端の 1px を落とす
VIDEO_WIDTH = SCREEN_WIDTH * SCALE - 1
# 5 fps: 取り込みの controller は 2 秒に 1 枚しか読まず、スクロールの途中の絵も 1 秒に 5 枚あれば足りるため。
# 映像の数を少なくして、テストで動画を読む時間とファイルの大きさを抑える (simtunnel record --mp4 の録画も約 5 fps)
FPS = 5
# 一番下から会話の先頭までスクロールする量の下限 (CSS の px)。発言の並ぶ範囲 (669px) の 3 分の 1 より多く動かし、
# 止まった位置の前後で映る発言が入れ替わるようにするため
MIN_SCROLL_DISTANCE = 250

# 録画の中の動き (秒)。controller は前に絵を読んでから 2 秒経った後に届いた映像を読むため、0・2・4・6・8・10・12 秒の映像を読む。
# 止まっている間を 2.5 秒以上にして、どの止まった位置も少なくとも 1 回読まれるようにする。
# スクロールを 4 秒・8 秒をはさむ 1 秒にして、画面の端で発言が切れた映像も読まれるようにする (1 秒より長くしないのは、
# スクロールの映像は前の映像との差が大きく、動画のファイルが大きくなるため)
TIMELINE = {
    "scroll_up": (3.5, 4.5),
    "scroll_down": (7.5, 8.5),
    # 新しい発言が足されて、発言の並びが上へずれる
    "new_message": (9.5, 9.8),
    "end": 12.3,
}


def chrome(arguments: list[str]) -> str:
    """headless の Chrome を arguments で実行し、標準出力を返す。失敗した時は例外を投げる"""
    return subprocess.run(
        [CHROME, "--headless", "--hide-scrollbars", *arguments], check=True, capture_output=True, text=True
    ).stdout


def page_url(style: str, language: str, mode: str) -> str:
    """見本の画面の HTML を、言語と描き方 (scroll-sample.js の mode) を付けて開く URL を返す"""
    return f"file://{SOURCE_DIR / f'{style}.html'}#lang={language}&mode={mode}"


def measure_layout(style: str, language: str) -> dict:
    """見本の画面を描き、発言と発言でない文の位置 (scroll-sample.js の measure が書く JSON) を返す"""
    return json.loads(
        re.search(
            r'<script type="application/json" id="layout">(.*?)</script>',
            chrome(["--dump-dom", f"--window-size={SCREEN_WIDTH},{SCREEN_HEIGHT}", page_url(style, language, "measure")]),
            re.S,
        ).group(1)
    )


def screenshot(style: str, language: str, mode: str, height: int, file: Path) -> None:
    """見本の画面を、幅 SCREEN_WIDTH・高さ height (CSS の px) で SCALE 倍に描き、PNG を file に書く"""
    chrome(
        [
            f"--window-size={SCREEN_WIDTH},{height}",
            f"--force-device-scale-factor={SCALE}",
            f"--screenshot={file}",
            page_url(style, language, mode),
        ]
    )


def still_offsets(layout: dict) -> dict[str, float]:
    """画面が止まっている 3 つの位置の、発言の並ぶ範囲の中身の上端から、画面に映す範囲の上端までの距離 (CSS の px)。
    bottom: 新しい発言が足される前の一番下、scrolled_up: 会話の先頭までスクロールした位置、after_new_message: 新しい発言が足された後の一番下。
    会話が短く、一番下から先頭まで MIN_SCROLL_DISTANCE より動かせない時は例外を投げる"""
    bottom = layout["newMessageTop"] - VIEWPORT_HEIGHT
    if bottom < MIN_SCROLL_DISTANCE:
        raise ValueError(f"会話が短く、上へ {MIN_SCROLL_DISTANCE}px スクロールできない (一番下の位置 {bottom}px)")
    return {
        "bottom": bottom,
        "scrolled_up": 0,
        "after_new_message": layout["contentHeight"] - VIEWPORT_HEIGHT,
    }


def scroll_offset_expression(offsets: dict[str, float]) -> str:
    """動画の時刻 t ごとの、発言の並ぶ範囲の絵から切り出す上端 (px) を表す ffmpeg の式を返す。
    スクロールは始めと終わりをゆっくりにする (smoothstep)"""

    def progress(start: float, end: float) -> str:
        """start 秒から end 秒までのスクロールの進み (0 から 1) を表す ffmpeg の式を返す"""
        return f"(clip((t-{start})/{end - start},0,1)*clip((t-{start})/{end - start},0,1)*(3-2*clip((t-{start})/{end - start},0,1)))"

    bottom, scrolled_up, after = offsets["bottom"], offsets["scrolled_up"], offsets["after_new_message"]
    return (
        f"trunc({SCALE}*({bottom}"
        f"+({scrolled_up - bottom})*{progress(*TIMELINE['scroll_up'])}"
        f"+({bottom - scrolled_up})*{progress(*TIMELINE['scroll_down'])}"
        f"+({after - bottom})*{progress(*TIMELINE['new_message'])}))"
    )


def render_video(bars: Path, content: Path, offsets: dict[str, float], video: Path) -> None:
    """上のバーと入力欄の絵 (bars) に、発言の並ぶ範囲の絵 (content) を時刻ごとに位置を変えて切り出して重ね、mp4 を video に書く"""
    end = TIMELINE["end"]
    subprocess.run(
        [
            "ffmpeg", "-y", "-loglevel", "error",
            "-loop", "1", "-framerate", str(FPS), "-t", str(end), "-i", str(bars),
            "-loop", "1", "-framerate", str(FPS), "-t", str(end), "-i", str(content),
            "-filter_complex",
            f"[1:v]crop=w={SCREEN_WIDTH * SCALE}:h={VIEWPORT_HEIGHT * SCALE}:x=0:y='{scroll_offset_expression(offsets)}'[messages];"
            f"[0:v][messages]overlay=0:{TOP_BARS_HEIGHT * SCALE},crop={VIDEO_WIDTH}:{SCREEN_HEIGHT * SCALE}:0:0,format=yuv420p",
            "-r", str(FPS), "-c:v", "libx264", "-preset", "veryslow",
            # 28: 文字の輪郭が読み取りに足りる画質のまま、1 本を今の見本 (約 180 KB) と同じくらいに抑えるため。書き出した大きさは README に書く
            "-crf", "28",
            # merange=512: スクロールの映像は 1 枚ごとに 100px 以上ずれ、既定の探す範囲 (16px) では前の映像から予測できずに大きくなるため。
            # scenecut=0 と keyint=1000: 新しい発言が足された映像でキーフレームを入れ直さず、ファイルを大きくしないため (動画は 1 本 62 枚)。
            # どれも thread-dark の japanese で、crf 28 のまま 787 KB から 210 KB になった実測による
            "-x264-params", "scenecut=0:keyint=1000:me=umh:merange=512",
            "-movflags", "+faststart", str(video),
        ],
        check=True,
    )


def is_inside(entry: dict, offset: float) -> bool:
    """発言か発言でない文 (entry) の全体が、offset の位置で発言の並ぶ範囲に映るか"""
    return entry["top"] >= offset and entry["bottom"] <= offset + VIEWPORT_HEIGHT


def overlaps(entry: dict, top: float, bottom: float) -> bool:
    """発言か発言でない文 (entry) の一部でも、発言の並ぶ範囲の中身の top から bottom の間に入るか"""
    return entry["bottom"] > top and entry["top"] < bottom


def sample_record(style: str, language: str, layout: dict, offsets: dict[str, float], video_file_name: str) -> dict:
    """録画の見本の正解の記録 (capture-video-samples.json の 1 要素。knownIssues を除く) を返す"""
    still = list(offsets.values())
    shown_top, shown_bottom = offsets["scrolled_up"], offsets["after_new_message"] + VIEWPORT_HEIGHT

    def message(entry: dict) -> dict:
        """HTML の発言の位置 (entry) から、記録に書く発言 (発言者の名前・文・利用者自身の発言か) を返す"""
        return {"speakerName": entry["speakerName"], "text": entry["text"], "isFromUser": entry["isFromUser"]}

    messages = [entry for entry in layout["entries"] if entry["kind"] == "message"]
    fully_shown = [entry for entry in messages if any(is_inside(entry, offset) for offset in still)]
    return {
        "videoFileName": video_file_name,
        "recording": (
            f"{STYLES[style]} に、{LANGUAGES[language]}の作った会話を描き、documents/design/chat-scroll-video-samples/render.py で動画にしたもの "
            f"({VIDEO_WIDTH}x{SCREEN_HEIGHT * SCALE}、{FPS} fps、{TIMELINE['end']} 秒)。"
            f"0〜{TIMELINE['scroll_up'][0]} 秒は一番下を映して止まり、{TIMELINE['scroll_up'][0]}〜{TIMELINE['scroll_up'][1]} 秒で "
            f"会話の先頭まで上へスクロールして止まり、{TIMELINE['scroll_down'][0]}〜{TIMELINE['scroll_down'][1]} 秒で一番下へ戻り、"
            f"{TIMELINE['new_message'][0]} 秒に新しい発言が下に足されて、終わりまで止まる"
        ),
        "messages": [message(entry) for entry in fully_shown],
        "partlyShownMessages": [
            message(entry)
            for entry in messages
            if entry not in fully_shown and overlaps(entry, shown_top, shown_bottom)
        ],
        # 同じ文 (既読など) は 1 つにする
        "nonMessageTexts": list(
            dict.fromkeys(
                entry["text"]
                for entry in layout["entries"]
                if entry["kind"] == "nonMessage" and any(is_inside(entry, offset) for offset in still)
            )
        ),
    }


def main() -> None:
    """すべての画面の形と言語の見本を作り、記録を書き出す"""
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    records = json.loads(RECORD_FILE.read_text())
    for style in STYLES:
        for language in LANGUAGES:
            video_file_name = f"capture-video-scroll-{style}-{language}.mp4"
            layout = measure_layout(style, language)
            offsets = still_offsets(layout)
            bars = WORK_DIR / f"{style}-{language}-bars.png"
            content = WORK_DIR / f"{style}-{language}-content.png"
            screenshot(style, language, "bars", SCREEN_HEIGHT, bars)
            screenshot(style, language, "content", int(layout["contentHeight"] + 0.999), content)
            render_video(bars, content, offsets, OUTPUT_DIR / video_file_name)
            record = sample_record(style, language, layout, offsets, video_file_name)
            previous = next((existing for existing in records if existing["videoFileName"] == video_file_name), None)
            if previous and "knownIssues" in previous:
                record["knownIssues"] = previous["knownIssues"]
            if previous:
                records[records.index(previous)] = record
            else:
                records.append(record)
            print(f"{video_file_name}: {(OUTPUT_DIR / video_file_name).stat().st_size} bytes, offsets={offsets}")
    RECORD_FILE.write_text(json.dumps(records, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
