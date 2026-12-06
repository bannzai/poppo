#!/usr/bin/env python3
"""チャットの画面の録画の見本 (試すケース。CASES) を作り、正解の記録とあわせて PoppoTests/CaptureVideoSamples/ に書き出す。

このディレクトリの HTML (作った会話を、チャットアプリの画面に似せて描いたもの) を headless の Chrome で絵にし、
発言の並ぶ範囲の絵を、時刻ごとに位置を変えて切り出して上のバーと入力欄の絵に重ね、知らせ (入力中・新しい発言・通知のバナー) を
決まった時刻だけ重ねて、ffmpeg で mp4 にする。動き (motion_plan) はケースの種類ごとに決まる。止まった 1 枚の画面のケースは 1 枚だけの mp4 にする
(取り込みの controller に動画と同じ経路で流すため)。

正解の記録 (capture-video-samples.json の要素) は、HTML の発言と発言でない文と文字の行の位置から作る:
- messages: 録画のどこかで一部でも映る発言。画面の上から下の順 (会話の順)
- nonMessageTexts: 録画のどこかで全体が映る、発言でない文 (日付や未読の区切り・既読・リアクション・返信の数・引用・リンクの見出し・知らせの行)
- checkpoints: 映像 1 枚ごとの、全体が映っている発言と一部だけが映っている発言 (messages の添字)。
  controller が読む時刻の見当 (0 秒から READING_INTERVAL 秒ごとと最後の映像) には、その映像の文字の行の正解 (idealLines。文字の読み取りが
  正しく読めた時に返す行) も書く
記録の knownIssues と knownIssuesWithIdealLines (今の作りで正解と合わない所) は人が書くため、作り直しても前の値を残す。

同じ HTML からは同じ名前の mp4 と記録を上書きするため、何度実行してもよい (冪等)。
使い方: python3 documents/design/chat-scroll-video-samples/render.py [ケースの名前の一部 ...] (省くと全部)
前提: macOS の Google Chrome (CHROME で実行ファイルを差し替えられる) と ffmpeg
"""

import json
import math
import os
import re
import subprocess
import sys
import unicodedata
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
PAGES = {
    "thread-dark": "Discord に似せた、全員の発言が左に並ぶ暗い画面 (見出しの名前と時刻・本文・リアクション・日付の区切り)",
    "thread-light": "Slack に似せた、全員の発言が左に並ぶ明るい画面 (見出しの名前と時刻・本文・リアクション・返信の数・日付の区切り)",
    "bubble-green": "LINE に似せた、吹き出しが左右に並ぶ画面 (吹き出しの横の時刻・利用者の吹き出しの既読・日付の区切り)",
    "bubble-group": "LINE のグループのトークに似せた、吹き出しが左右に並び相手の吹き出しの上に名前が出る画面",
    "chat-list": "チャットアプリのトークの一覧に似せた画面 (相手の名前・最後の発言の一部・時刻)",
    "home": "iPhone のホーム画面に似せた画面 (アプリの名前・天気のウィジェット)",
}
# 会話の言語 (conversations.js のキー) と、記録に書く言語の名前
LANGUAGES = {"english": "英語", "japanese": "日本語", "spanish": "スペイン語", "french": "フランス語"}
# 発言の並ぶ範囲を持たず、1 枚の画面をそのまま描くページ
WHOLE_SCREEN_PAGES = {"chat-list", "home"}

# 393 × 852pt を 3 倍で描く: iPhone 17 の画面 (1179 × 2556px) に合わせるため (../chat-screen-samples/render.sh と同じ)
SCALE = 3
SCREEN_WIDTH = 393
SCREEN_HEIGHT = 852
# 上のバー (ステータスバー 54pt とナビゲーションバー 44pt) の高さ。../chat-screen-samples/common.css の .status・.nav の height
TOP_BARS_HEIGHT = 54 + 44
INPUT_HEIGHT = 85  # ../chat-screen-samples/common.css の .input の height
# キーボードを出した時の入力欄とキーボードの高さ。scroll-sample.css の .input.with-keyboard と .keyboard の height
KEYBOARD_INPUT_HEIGHT = 52
KEYBOARD_HEIGHT = 336
# 動画の幅: H.264 の yuv420p は幅が偶数でないと書き出せないため、3 倍の 1179px から右端の 1px を落とす
VIDEO_WIDTH = SCREEN_WIDTH * SCALE - 1
# 5 fps: 取り込みの controller は 2 秒に 1 枚しか読まず、スクロールの途中の絵も 1 秒に 5 枚あれば足りるため。
# 映像の数を少なくして、テストで動画を読む時間とファイルの大きさを抑える (simtunnel record --mp4 の録画も約 5 fps)
FPS = 5
# controller は前に絵を読んでから 2 秒経った後に届いた映像を読むため、読む時刻の見当は 2 秒ごと (文字の行の正解を書く時刻)
READING_INTERVAL = 2
# 一番下から会話の先頭までスクロールする量の下限 (CSS の px)。発言の並ぶ範囲 (669px) の 3 分の 1 より多く動かし、
# 止まった位置の前後で映る発言が入れ替わるようにするため
MIN_SCROLL_DISTANCE = 250
# 文字を大きくするケースの倍率。iOS の文字の大きさの設定で、既定の大きさ (17pt) より 2 段大きい「xxLarge」(23pt) に近い倍率
LARGE_TEXT_SCALE = 1.35
# 途中で止まるケース (midway) で、2 つ目の止まる位置を 1 つ目からずらす量 (CSS の px)。発言の並ぶ範囲の半分ほど動かすため
MIDWAY_SCROLL_DISTANCE = 320

# 重ねる知らせが覆う画面の範囲 (上端と下端。CSS の px)。scroll-sample.css の .overlay-typing・.overlay-pill-row・.overlay-banner の位置
OVERLAY_COVERS = {
    "typing": (SCREEN_HEIGHT - INPUT_HEIGHT - 26, SCREEN_HEIGHT - INPUT_HEIGHT),
    "pill": (SCREEN_HEIGHT - 97 - 34, SCREEN_HEIGHT - 97),
    "banner": (8, 96),
}


def chrome(arguments: list[str]) -> str:
    """headless の Chrome を arguments で実行し、標準出力を返す。失敗した時は例外を投げる"""
    return subprocess.run(
        [CHROME, "--headless", "--hide-scrollbars", *arguments], check=True, capture_output=True, text=True
    ).stdout


def page_url(case: dict, mode: str, **parameters: str) -> str:
    """ケース (case) の画面の HTML を、描き方 (scroll-sample.js の mode) と値を付けて開く URL を返す"""
    return f"file://{SOURCE_DIR / (case['page'] + '.html')}#" + "&".join(f"{key}={value}" for key, value in {
        "lang": case["language"],
        "mode": mode,
        "conversation": case["conversation"],
        **({"keyboard": "1"} if case["keyboard"] else {}),
        **({"draft": case["draft"]} if case["draft"] else {}),
        **({"scale": str(case["scale"])} if case["scale"] != 1 else {}),
        **parameters,
    }.items())


def dumped_json(dom: str, script_id: str) -> object:
    """Chrome が --dump-dom で出した HTML (dom) から、id の <script type="application/json"> の値を読んで返す"""
    return json.loads(re.search(rf'<script type="application/json" id="{script_id}">(.*?)</script>', dom, re.S).group(1))


def dump_dom(url: str) -> str:
    """url の画面を 393 × 852 で描き、描いた後の HTML を返す"""
    return chrome(["--dump-dom", f"--window-size={SCREEN_WIDTH},{SCREEN_HEIGHT}", url])


def screenshot(url: str, height: int, file: Path, transparent: bool = False) -> None:
    """url の画面を、幅 SCREEN_WIDTH・高さ height (CSS の px) で SCALE 倍に描き、PNG を file に書く。transparent の時は背景を透明にする"""
    chrome(
        [
            f"--window-size={SCREEN_WIDTH},{height}",
            f"--force-device-scale-factor={SCALE}",
            *(["--default-background-color=00000000"] if transparent else []),
            f"--screenshot={file}",
            url,
        ]
    )


def viewport_height(case: dict) -> float:
    """ケースの、発言の並ぶ範囲 (上のバーと入力欄 (とキーボード) の間) の高さ"""
    bottom = KEYBOARD_INPUT_HEIGHT + KEYBOARD_HEIGHT if case["keyboard"] else INPUT_HEIGHT
    return SCREEN_HEIGHT - TOP_BARS_HEIGHT - bottom


def smoothstep(progress: float) -> float:
    """0 から 1 の進み (progress) を、始めと終わりをゆっくりにした進みにして返す"""
    clipped = min(max(progress, 0), 1)
    return clipped * clipped * (3 - 2 * clipped)


def motion_plan(case: dict, layout: dict) -> dict:
    """ケースの動き。返す値: {keyframes: [(秒, 位置)], overlays: [(知らせ, 始まりの秒, 終わりの秒)], end: 長さの秒, description: 記録に書く説明}。
    位置は、発言の並ぶ範囲の中身の上端から、画面に映す範囲の上端までの距離 (CSS の px)。
    続く 2 つの keyframe の位置が違う時は、その間を smoothstep でスクロールする"""
    viewport = viewport_height(case)
    height = layout["contentHeight"]
    new_tops = layout["newRowTops"]
    bottom = (new_tops[0] if new_tops else height) - viewport
    motion = case["motion"]
    if motion == "scroll":
        if bottom < MIN_SCROLL_DISTANCE:
            raise ValueError(f"{case['name']}: 会話が短く、上へ {MIN_SCROLL_DISTANCE}px スクロールできない (一番下の位置 {bottom}px)")
        return {
            "keyframes": [(0, bottom), (3.5, bottom), (4.5, 0), (7.5, 0), (8.5, bottom), (9.5, bottom), (9.8, height - viewport)],
            "overlays": [],
            "end": 12.3,
            "description": "0〜3.5 秒は一番下を映して止まり、3.5〜4.5 秒で会話の先頭まで上へスクロールして止まり、7.5〜8.5 秒で一番下へ戻り、"
            "9.5 秒に新しい発言が下に足されて、終わりまで止まる",
        }
    if motion == "still":
        return {
            "keyframes": [(0, max(bottom, 0))],
            "overlays": [(overlay, 0, 1) for overlay in case["overlays"]],
            "end": 1 / FPS,
            "description": "1 枚の止まった画面 (会話の一番下)",
        }
    if motion == "keyboard-scroll":
        return {
            "keyframes": [(0, bottom), (1.5, bottom), (2.5, 0)],
            "overlays": [],
            "end": 4.3,
            "description": "キーボードを出した画面で、0〜1.5 秒は一番下を映して止まり、1.5〜2.5 秒で会話の先頭まで上へスクロールして、終わりまで止まる",
        }
    if motion == "burst":
        positions = [top - viewport for top in new_tops] + [height - viewport]
        return {
            "keyframes": [
                (0, positions[0]), (1.0, positions[0]), (1.2, positions[1]), (1.4, positions[1]),
                (1.6, positions[2]), (2.6, positions[2]), (2.8, positions[3]),
            ],
            "overlays": [("typing", 0.4, 1.0), ("typing", 2.0, 2.6)],
            "end": 4.3,
            "description": "一番下を映し、0.4〜1.0 秒と 2.0〜2.6 秒に入力中の知らせが出て、1.0 秒・1.4 秒・2.6 秒に新しい発言が 1 つずつ下に足され、終わりまで止まる",
        }
    if motion == "pill":
        return {
            "keyframes": [(0, 0), (3.2, 0), (3.6, height - viewport)],
            "overlays": [("pill", 0.8, 3.2)],
            "end": 4.3,
            "description": "会話の先頭まで上へ戻っている間に、0.8 秒に新しい発言が (画面の外の下に) 届いて新しい発言の知らせが出て、"
            "3.2〜3.6 秒で新しい発言まで下へスクロールし、終わりまで止まる",
        }
    if motion == "midway":
        message = [entry for entry in layout["entries"] if entry["kind"] == "message"][1]
        first = message["top"] + 0.4 * (message["bottom"] - message["top"])
        second = min(first + MIDWAY_SCROLL_DISTANCE, height - viewport)
        return {
            "keyframes": [(0, first), (1.5, first), (2.5, second)],
            "overlays": [],
            "end": 4.3,
            "description": "何行にも折り返す発言が画面の上端と下端で切れる位置で 0〜1.5 秒止まり、1.5〜2.5 秒で下へスクロールして、"
            "また発言が切れる位置で終わりまで止まる",
        }
    raise ValueError(f"知らない動き: {motion}")


def offset_at(plan: dict, seconds: float) -> float:
    """動き (plan) の、seconds 秒の位置。ffmpeg に渡す式 (offset_expression) と同じ計算で、動画の画素の位置にそろえて切り捨てる"""
    keyframes = plan["keyframes"]
    position = keyframes[0][1]
    for (start, start_position), (end, end_position) in zip(keyframes, keyframes[1:]):
        if end_position != start_position:
            position += (end_position - start_position) * smoothstep((seconds - start) / (end - start))
    return math.floor(SCALE * position) / SCALE


def offset_expression(plan: dict) -> str:
    """動画の時刻 t ごとの、発言の並ぶ範囲の絵から切り出す上端 (px) を表す ffmpeg の式を返す"""
    keyframes = plan["keyframes"]
    terms = [f"{keyframes[0][1]}"]
    for (start, start_position), (end, end_position) in zip(keyframes, keyframes[1:]):
        if end_position != start_position:
            progress = f"clip((t-{start})/{end - start},0,1)"
            terms.append(f"({end_position - start_position})*({progress}*{progress}*(3-2*{progress}))")
    return f"trunc({SCALE}*({'+'.join(terms)}))"


def encode(inputs: list[Path], filter_complex: str, end: float, video: Path) -> None:
    """絵 (inputs。どれも end 秒の間映し続ける) を filter_complex で組み合わせ、mp4 を video に書く"""
    subprocess.run(
        [
            "ffmpeg", "-y", "-loglevel", "error",
            *[argument for image in inputs for argument in ("-loop", "1", "-framerate", str(FPS), "-t", str(end), "-i", str(image))],
            "-filter_complex", filter_complex,
            "-r", str(FPS), "-c:v", "libx264", "-preset", "veryslow",
            # 28: 文字の輪郭が読み取りに足りる画質のまま、1 本を約 180 KB の見本と同じくらいに抑えるため
            "-crf", "28",
            # merange=512: スクロールの映像は 1 枚ごとに 100px 以上ずれ、既定の探す範囲 (16px) では前の映像から予測できずに大きくなるため。
            # scenecut=0 と keyint=1000: 新しい発言が足された映像でキーフレームを入れ直さず、ファイルを大きくしないため (動画は 1 本 62 枚まで)。
            # どれも thread-dark の japanese で、crf 28 のまま 787 KB から 210 KB になった実測による
            "-x264-params", "scenecut=0:keyint=1000:me=umh:merange=512",
            "-movflags", "+faststart", str(video),
        ],
        check=True,
    )


def is_covered(top: float, bottom: float, plan: dict, seconds: float) -> bool:
    """画面の top から bottom (CSS の px) の範囲が、seconds 秒に出ている知らせに一部でも覆われているか"""
    return any(
        start <= seconds <= end and bottom > OVERLAY_COVERS[overlay][0] and top < OVERLAY_COVERS[overlay][1]
        for overlay, start, end in plan["overlays"]
    )


def visibility(entry: dict, offset: float, case: dict, plan: dict, seconds: float) -> str:
    """発言か発言でない文 (entry。発言の並ぶ範囲の中身での位置) の、offset の位置の seconds 秒の映り方。
    full: 全体が映り知らせにも覆われていない、part: 一部だけ映る (端で切れる・知らせに覆われる)、none: 映らない"""
    viewport = viewport_height(case)
    if entry["bottom"] <= offset or entry["top"] >= offset + viewport:
        return "none"
    top_on_screen = TOP_BARS_HEIGHT + entry["top"] - offset
    if entry["top"] >= offset and entry["bottom"] <= offset + viewport and not is_covered(top_on_screen, top_on_screen + entry["bottom"] - entry["top"], plan, seconds):
        return "full"
    return "part"


def without_symbols(text: str) -> str:
    """文 (text) から、絵文字と記号 (Unicode の分類が So・Sk の文字と、絵文字を組み立てる異体字セレクタ・ゼロ幅接合子) を除き、前後の空白を落として返す。
    文字の行の正解は、文字の読み取りが正しく読めた時に返す行で、文字の読み取り (Vision) は絵文字と記号を文字として読まないため"""
    return "".join(
        character for character in text
        if unicodedata.category(character) not in ("So", "Sk") and not ("\ufe00" <= character <= "\ufe0f") and character != "\u200d"
    ).strip()


def normalized_line(line: dict, top_on_screen: float) -> dict:
    """文字の行 (line。CSS の px) を、動画の映像の幅と高さをそれぞれ 1 とし左上を原点にした枠 (RecognizedTextLine の boundingBox と同じ形) にして返す"""
    left = line["left"] * SCALE / VIDEO_WIDTH
    right = min(line["right"] * SCALE / VIDEO_WIDTH, 1)
    return {
        "text": without_symbols(line["text"]),
        "x": round(left, 4),
        "y": round(top_on_screen / SCREEN_HEIGHT, 4),
        "width": round(right - left, 4),
        "height": round((line["bottom"] - line["top"]) / SCREEN_HEIGHT, 4),
    }


def ideal_lines(case: dict, plan: dict, dumps: dict, offset: float, seconds: float) -> list[dict]:
    """seconds 秒の映像 (発言の並ぶ範囲の位置は offset) の、文字の行の正解。上のバーと入力欄の行・全体が映る発言の並ぶ範囲の行・出ている知らせの行を、画面の上から下の順に返す。
    知らせに覆われた行と、絵文字と記号を除くと空になる行は返さない。dumps は描いた画面ごとの文字の行 (bars・content・知らせの名前 → scroll-sample.js の textLines の値)"""
    viewport = viewport_height(case)
    return [normalized for normalized in (normalized_line(line, top) for top, line in sorted([
        (line["top"], line) for line in dumps["bars"] if not is_covered(line["top"], line["bottom"], plan, seconds)
    ] + [
        (TOP_BARS_HEIGHT + line["top"] - offset, line)
        for line in dumps.get("content", [])
        if line["top"] >= offset and line["bottom"] <= offset + viewport
        and not is_covered(TOP_BARS_HEIGHT + line["top"] - offset, TOP_BARS_HEIGHT + line["bottom"] - offset, plan, seconds)
    ] + [
        (line["top"], line) for overlay, start, end in plan["overlays"] if start <= seconds <= end for line in dumps[overlay]
    ], key=lambda pair: (round(pair[0]), pair[1]["left"]))) if normalized["text"] != ""]


def render_case(case: dict) -> dict:
    """ケースの録画を作って OUTPUT_DIR に書き、正解の記録 (capture-video-samples.json の 1 要素。knownIssues を除く) を返す"""
    name = case["name"]
    video = OUTPUT_DIR / f"capture-video-{name}.mp4"
    bars = WORK_DIR / f"{name}-bars.png"
    if case["page"] in WHOLE_SCREEN_PAGES:
        layout = {"contentHeight": 0, "newRowTops": [], "entries": []}
        plan = {"keyframes": [(0, 0)], "overlays": [], "end": 1 / FPS, "description": "1 枚の止まった画面"}
        screenshot(page_url(case, "screen"), SCREEN_HEIGHT, bars)
        dumps = {"bars": dumped_json(dump_dom(page_url(case, "screen", dump="1")), "lines")}
        encode([bars], f"[0:v]crop={VIDEO_WIDTH}:{SCREEN_HEIGHT * SCALE}:0:0,format=yuv420p", plan["end"], video)
    else:
        dom = dump_dom(page_url(case, "measure", dump="1"))
        layout = dumped_json(dom, "layout")
        plan = motion_plan(case, layout)
        dumps = {
            "bars": dumped_json(dump_dom(page_url(case, "bars", dump="1")), "lines"),
            "content": dumped_json(dom, "lines"),
        }
        content = WORK_DIR / f"{name}-content.png"
        screenshot(page_url(case, "bars"), SCREEN_HEIGHT, bars)
        # 中身が発言の並ぶ範囲より短い時は、範囲の高さまで背景で埋める (切り出す範囲が絵の外に出ないようにするため)
        screenshot(page_url(case, "content"), math.ceil(max(layout["contentHeight"], viewport_height(case))), content)
        overlay_kinds = list(dict.fromkeys(overlay for overlay, _, _ in plan["overlays"]))
        overlay_images = []
        for overlay in overlay_kinds:
            image = WORK_DIR / f"{name}-overlay-{overlay}.png"
            screenshot(page_url(case, "overlay", overlay=overlay), SCREEN_HEIGHT, image, transparent=True)
            overlay_images.append(image)
            dumps[overlay] = dumped_json(dump_dom(page_url(case, "overlay", overlay=overlay, dump="1")), "lines")
        steps = [
            f"[1:v]crop=w={SCREEN_WIDTH * SCALE}:h={int(viewport_height(case) * SCALE)}:x=0:y='{offset_expression(plan)}'[messages]",
            f"[0:v][messages]overlay=0:{TOP_BARS_HEIGHT * SCALE}[layer0]",
        ]
        for index, (overlay, start, end) in enumerate(plan["overlays"]):
            steps.append(
                f"[layer{index}][{2 + overlay_kinds.index(overlay)}:v]overlay=0:0:enable='between(t,{start},{end})'[layer{index + 1}]"
            )
        steps.append(f"[layer{len(plan['overlays'])}]crop={VIDEO_WIDTH}:{SCREEN_HEIGHT * SCALE}:0:0,format=yuv420p")
        encode([bars, content, *overlay_images], ";".join(steps), plan["end"], video)
    return case_record(case, layout, plan, dumps, video.name)


def case_record(case: dict, layout: dict, plan: dict, dumps: dict, video_file_name: str) -> dict:
    """ケースの正解の記録 (capture-video-samples.json の 1 要素。knownIssues を除く) を返す"""
    frame_count = math.ceil(plan["end"] * FPS - 1e-9)
    frames = []
    for frame in range(frame_count):
        seconds = round(frame / FPS, 4)
        offset = offset_at(plan, seconds)
        frames.append((seconds, offset, [visibility(entry, offset, case, plan, seconds) for entry in layout["entries"]]))
    shown = [index for index, entry in enumerate(layout["entries"]) if any(states[index] != "none" for _, _, states in frames)]
    shown_messages = [index for index in shown if layout["entries"][index]["kind"] == "message"]
    reading_frames = {round(index * READING_INTERVAL * FPS) for index in range(frame_count)} | {frame_count - 1}
    checkpoints = []
    for frame, (seconds, offset, states) in enumerate(frames):
        checkpoint = {
            "seconds": seconds,
            "fullyShownMessageIndices": [shown_messages.index(index) for index in shown_messages if states[index] == "full"],
            "partlyShownMessageIndices": [shown_messages.index(index) for index in shown_messages if states[index] == "part"],
        }
        if frame in reading_frames:
            checkpoint["idealLines"] = ideal_lines(case, plan, dumps, offset, seconds)
        checkpoints.append(checkpoint)
    return {
        "videoFileName": video_file_name,
        "recording": (
            f"{PAGES[case['page']]} に、{LANGUAGES[case['language']]}の作った会話を描き"
            f"{'、キーボードを出し' if case['keyboard'] else ''}"
            f"{'、入力欄に書きかけの文を入れ' if case['draft'] else ''}"
            f"{'、文字を ' + str(case['scale']) + ' 倍にし' if case['scale'] != 1 else ''}"
            f"、documents/design/chat-scroll-video-samples/render.py で動画にしたもの ({VIDEO_WIDTH}x{SCREEN_HEIGHT * SCALE}、{FPS} fps、"
            f"{frame_count} 枚)。{plan['description']}"
        ),
        "messages": [
            {key: layout["entries"][index][key] for key in ("speakerName", "text", "isFromUser")} for index in shown_messages
        ],
        # 同じ文 (既読など) は 1 つにする。知らせ (入力中・新しい発言・通知のバナー) の文は、出ている映像があれば入れる (知らせは覆われないため、出ていれば全体が映る)
        "nonMessageTexts": list(
            dict.fromkeys(
                [
                    layout["entries"][index]["text"]
                    for index in shown
                    if layout["entries"][index]["kind"] == "nonMessage" and any(states[index] == "full" for _, _, states in frames)
                ]
                + [
                    line["text"]
                    for overlay in dict.fromkeys(overlay for overlay, start, end in plan["overlays"] if any(start <= seconds <= end for seconds, _, _ in frames))
                    for line in dumps[overlay]
                ]
            )
        ),
        "checkpoints": checkpoints,
    }


def make_case(page: str, language: str, motion: str, conversation: str = "base", keyboard: bool = False, draft: str | None = None,
              scale: float = 1, overlays: list[str] | None = None, name: str | None = None) -> dict:
    """試すケース 1 つ。name を省くと、動きと画面の形と言語からファイル名を作る"""
    return {
        "name": name or f"case-{motion}-{page}-{language}",
        "page": page,
        "language": language,
        "motion": motion,
        "conversation": conversation,
        "keyboard": keyboard,
        "draft": draft,
        "scale": scale,
        "overlays": overlays or [],
    }


THREAD_AND_BUBBLE_PAGES = ["thread-dark", "thread-light", "bubble-green"]
# 試すケース。どの軸で何を確かめるかは PoppoTests/CaptureVideoSamples/README.md「試すケース」
CASES = (
    # スクロールして新しい発言が届く録画 (画面の形 3 つ × 言語 4 つ)
    [make_case(page, language, "scroll", name=f"scroll-{page}-{language}") for page in THREAD_AND_BUBBLE_PAGES for language in LANGUAGES]
    # 発言の間に出す要素 (参加の知らせ・未読の区切り・引用・リンクの見出し・編集済みの印・絵文字だけの発言・長い発言) を並べた止まった画面
    + [make_case(page, language, "still", conversation="rich", name=f"case-rich-{page}-{language}") for page in THREAD_AND_BUBBLE_PAGES for language in LANGUAGES]
    # 相手の吹き出しの上に名前が出るグループのトーク
    + [make_case("bubble-group", language, "still", name=f"case-group-bubble-group-{language}") for language in LANGUAGES]
    # 文字を大きくした画面
    + [make_case(page, "english", "still", scale=LARGE_TEXT_SCALE, name=f"case-large-text-{page}-english") for page in THREAD_AND_BUBBLE_PAGES]
    # 入力欄に書きかけの文がある画面と、返信案をタップして入力欄に入れた直後の画面
    + [make_case(page, "english", "still", draft="draft", name=f"case-draft-{page}-english") for page in THREAD_AND_BUBBLE_PAGES]
    + [make_case("bubble-green", "japanese", "still", draft="insertedReply", name="case-inserted-reply-bubble-green-japanese")]
    # 別のチャットの通知のバナーが上に出ている画面
    + [make_case("thread-light", "english", "still", overlays=["banner"], name="case-banner-thread-light-english")]
    # チャットでない画面 (翻訳に渡すものは無いのが正解)
    + [make_case("chat-list", "english", "still", name="case-chat-list-english"), make_case("home", "english", "still", name="case-home-english")]
    # キーボードを出して、発言の並ぶ範囲が狭くなった画面でスクロールする
    + [make_case(page, "english", "keyboard-scroll", keyboard=True) for page in THREAD_AND_BUBBLE_PAGES]
    + [make_case("bubble-green", "japanese", "keyboard-scroll", keyboard=True)]
    # 2 秒の間に新しい発言が続けて届き、入力中の知らせが出る
    + [make_case(page, "english", "burst", conversation="burst") for page in THREAD_AND_BUBBLE_PAGES]
    # 上へ戻っている間に新しい発言が届き、新しい発言の知らせが出る
    + [make_case(page, "english", "pill") for page in THREAD_AND_BUBBLE_PAGES]
    # 何行にも折り返す発言が、止まった画面の上端と下端で切れる
    + [make_case(page, "english", "midway", conversation="long") for page in THREAD_AND_BUBBLE_PAGES]
)


def main() -> None:
    """ケース (引数があれば、名前に引数のどれかを含むケースだけ) の録画と記録を作り、記録を書き出す。
    CASES に無くなったケースの記録と録画は、記録から消し、録画のファイルも消す (Simulator で撮った capture-video-sim- の録画は消さない)"""
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    filters = sys.argv[1:]
    records = json.loads(RECORD_FILE.read_text())
    case_file_names = {f"capture-video-{case['name']}.mp4" for case in CASES}
    for case in CASES:
        if filters and not any(text in case["name"] for text in filters):
            continue
        record = render_case(case)
        previous = next((existing for existing in records if existing["videoFileName"] == record["videoFileName"]), None)
        for key in ("knownIssues", "knownIssuesWithIdealLines"):
            if previous and key in previous:
                record[key] = previous[key]
        if previous:
            records[records.index(previous)] = record
        else:
            records.append(record)
        print(f"{record['videoFileName']}: {(OUTPUT_DIR / record['videoFileName']).stat().st_size} bytes, "
              f"messages={len(record['messages'])}, frames={len(record['checkpoints'])}")
    if not filters:
        # capture-video-sim- で始まる記録は Simulator で撮った録画 (CaptureVideoSamples/README.md「Simulator で描いた画面の録画」) で、このスクリプトでは作らないため残す
        for record in [
            record for record in records
            if "checkpoints" in record and record["videoFileName"] not in case_file_names and not record["videoFileName"].startswith("capture-video-sim-")
        ]:
            records.remove(record)
            (OUTPUT_DIR / record["videoFileName"]).unlink(missing_ok=True)
    RECORD_FILE.write_text(json.dumps(records, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
