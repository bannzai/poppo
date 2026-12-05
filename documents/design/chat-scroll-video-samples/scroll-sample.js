// 録画の見本の画面を、URL の # の後ろの値で描く。render.py が headless の Chrome で開く。
// 値:
//   lang: 言語の名前 (render.py の LANGUAGES)
//   conversation: 会話の種類 (case-conversations.js の conversationOfVariant の variant。省くと base)
//   mode: 描き方
//     bars: 上のバー (ステータスバー・チャットの名前) と、下の入力欄 (keyboard=1 の時は入力欄とキーボード) だけを描き、発言の並ぶ範囲は背景だけにする (393 × 852)
//     content: 発言の並ぶ範囲の中身だけを、足される発言まで含めて縦に全部描く (幅 393、高さは中身なり)
//     measure: content と同じに描き、発言と発言でない文の位置を JSON にして <script id="layout"> に書く (render.py が --dump-dom で読む)
//     overlay: 発言の並ぶ範囲の上に重ねる知らせ (overlay の値) だけを、透明な背景に描く (393 × 852)
//   keyboard: 1 の時、入力欄の下にキーボードを描く (bars)
//   draft: 入力欄に書きかけの文を出す時の、文の種類 (case-conversations.js の caseLabels の drafts のキー。bars)
//   scale: 発言の並ぶ範囲の文字と部品の大きさの倍率 (iOS の文字を大きくする設定に似せる。content・measure)
//   overlay: typing (入力中の知らせ)・pill (新しい発言が届いた知らせ)・banner (通知のバナー)
//   dump: 1 の時、画面の文字の行の位置を JSON にして <script id="lines"> に書く (どの mode でも。render.py が文字の読み取りの正解の行に使う)

/** URL の # の後ろの値 */
const sampleParameters = new URLSearchParams(location.hash.slice(1));

/** 要素を作って返す。className と text は省ける */
function element(tagName, className, text) {
  const created = document.createElement(tagName);
  if (className) created.className = className;
  if (text !== undefined) created.textContent = text;
  return created;
}

/** 改行 (\n) を <br> にして、文を要素の中身に入れる */
function appendTextWithLineBreaks(parent, text) {
  text.split("\n").forEach((line, index) => {
    if (index > 0) parent.append(document.createElement("br"));
    parent.append(line);
  });
}

/** JSON にした値 (value) を、id の <script type="application/json"> にして body の最後に足す */
function appendJSONScript(id, value) {
  const output = element("script");
  output.type = "application/json";
  output.id = id;
  output.textContent = JSON.stringify(value);
  document.body.append(output);
}

/** 入力欄とキーボード (iPhone の英字のキーボードに似せたもの) を描いて body に足す。draftText は入力欄の文 (無い時は placeholder を薄く出す) */
function appendInputBar({ placeholder, draftText, showsKeyboard }) {
  const input = element("div", showsKeyboard ? "input with-keyboard" : "input");
  input.append(element("div", draftText ? "field draft" : "field", draftText ?? placeholder));
  document.body.append(input);
  if (!showsKeyboard) return;
  const keyboard = element("div", "keyboard");
  const suggestions = element("div", "suggestions");
  ["\"I\"", "The", "I'm"].forEach((word) => suggestions.append(element("span", "", word)));
  keyboard.append(suggestions);
  [["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"], ["A", "S", "D", "F", "G", "H", "J", "K", "L"], ["⇧", "Z", "X", "C", "V", "B", "N", "M", "⌫"], ["123", "space", "return"]].forEach((keys) => {
    const row = element("div", "keys");
    keys.forEach((key) => row.append(element("span", key.length > 1 ? "key wide" : "key", key)));
    keyboard.append(row);
  });
  document.body.append(keyboard);
}

/** 重ねる知らせ (kind: typing・pill・banner) を、透明な背景の画面に描く。typingName は入力中の人の名前、labels は caseLabels の 1 言語 */
function renderOverlay({ kind, typingName, labels }) {
  if (kind === "typing") {
    document.body.append(element("div", "overlay-typing", labels.typing(typingName)));
  } else if (kind === "pill") {
    const pill = element("div", "overlay-pill-row");
    pill.append(element("span", "overlay-pill", labels.newMessagePill));
    document.body.append(pill);
  } else if (kind === "banner") {
    const banner = element("div", "overlay-banner");
    banner.append(element("div", "banner-app", `${bannerNotification.app} · ${bannerNotification.when}`), element("div", "banner-title", bannerNotification.title), element("div", "banner-body", bannerNotification.body));
    document.body.append(banner);
  }
}

/**
 * 画面の文字の行を、本物の文字の読み取りが返す行に近い形で返す。文字を直接持つ要素 (その祖先に同じ要素が無いもの) ごとに、
 * 見た目の 1 行を 1 つの行にする (見出しの名前と時刻のように、1 つの要素の中で同じ高さに並ぶ文字は 1 つの行になる)。
 * 返す値: [{ text, left, top, right, bottom }] (ページの左上からの CSS の px)。空白だけの行は返さない
 */
function textLines() {
  const blocks = [];
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_ELEMENT);
  for (let node = walker.nextNode(); node; node = walker.nextNode()) {
    if (node.tagName === "SCRIPT" || blocks.some((block) => block.contains(node))) continue;
    if ([...node.childNodes].some((child) => child.nodeType === Node.TEXT_NODE && child.textContent.trim() !== "")) blocks.push(node);
  }
  return blocks.flatMap((block) => {
    const lines = [];
    const textWalker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT);
    for (let textNode = textWalker.nextNode(); textNode; textNode = textWalker.nextNode()) {
      let offset = 0;
      for (const character of Array.from(textNode.textContent)) {
        const range = document.createRange();
        range.setStart(textNode, offset);
        range.setEnd(textNode, offset + character.length);
        offset += character.length;
        const rect = range.getClientRects()[0];
        if (!rect) continue;
        const center = (rect.top + rect.bottom) / 2;
        const line = lines[lines.length - 1];
        if (line && center >= line.top && center <= line.bottom) {
          line.text += character;
          line.left = Math.min(line.left, rect.left);
          line.right = Math.max(line.right, rect.right);
          line.top = Math.min(line.top, rect.top);
          line.bottom = Math.max(line.bottom, rect.bottom);
        } else {
          lines.push({ text: character, left: rect.left, top: rect.top, right: rect.right, bottom: rect.bottom });
        }
      }
    }
    return lines.map((line) => ({ ...line, text: line.text.trim() })).filter((line) => line.text !== "" && line.right > line.left);
  });
}

/**
 * 見本の画面を描く。
 * screen: { title: 上のバーのチャットの名前, placeholder: 入力欄の文字, items: 会話の要素, renderItem: 会話の要素を描く関数,
 *           typingName: 入力中の知らせに出す名前, caseLabels: case-conversations.js の caseLabels の 1 言語 }。
 * renderItem(item, index, messages) は、発言の並ぶ範囲 (messages) に要素を足し、
 * { message: { speakerName, text, isFromUser } | undefined, textElement: 発言の文の要素, rowElement: 要素の行, isNew, nonMessages: [{ text, element }] } を返す
 */
function renderScrollSample(screen) {
  const mode = sampleParameters.get("mode");
  document.documentElement.classList.add(`${mode}-mode`);
  if (mode === "overlay") {
    renderOverlay({ kind: sampleParameters.get("overlay"), typingName: screen.typingName, labels: screen.caseLabels });
  } else if (mode === "bars") {
    const status = element("div", "status");
    status.append(element("span", "", "9:41"), element("span", "", "5G"));
    const nav = element("div", "nav");
    // 題名を別の要素にする: 戻るボタンの印と題名を、文字の行の正解で別の行にするため (本物の文字の読み取りも別の行に読む見込み)
    nav.append(element("span", "back", "‹"), element("span", "", screen.title));
    document.body.append(status, nav, element("div", "messages"));
    const draftKey = sampleParameters.get("draft");
    appendInputBar({
      placeholder: screen.placeholder,
      draftText: draftKey ? screen.caseLabels.drafts[draftKey] : undefined,
      showsKeyboard: sampleParameters.get("keyboard") === "1",
    });
  } else {
    renderMessages(screen, mode);
  }
  if (sampleParameters.get("dump") === "1") appendJSONScript("lines", textLines());
}

/** 発言の並ぶ範囲の中身を描く (mode: content・measure)。measure の時は、発言と発言でない文の位置を <script id="layout"> に書く */
function renderMessages(screen, mode) {
  const messages = element("div", "messages");
  // scale を省いた時は倍率 1 (文字の大きさの設定が既定の画面)
  const scale = Number(sampleParameters.get("scale") ?? "1");
  if (scale !== 1) {
    messages.style.zoom = String(scale);
    messages.style.width = `${393 / scale}px`;
  }
  document.body.append(messages);
  const rendered = screen.items.map((item, index) => screen.renderItem(item, index, messages));
  if (mode !== "measure") return;

  const messagesTop = messages.getBoundingClientRect().top;
  /** 要素の、発言の並ぶ範囲の上端からの上端と下端 (CSS の px) */
  const box = (target) => {
    const rect = target.getBoundingClientRect();
    return { top: rect.top - messagesTop, bottom: rect.bottom - messagesTop };
  };
  appendJSONScript("layout", {
    contentHeight: messages.getBoundingClientRect().height,
    newRowTops: rendered.filter((entry) => entry.isNew).map((entry) => box(entry.rowElement).top),
    entries: rendered.flatMap((entry) => [
      ...(entry.message ? [{ kind: "message", ...entry.message, isNew: !!entry.isNew, ...box(entry.textElement) }] : []),
      ...entry.nonMessages.map((nonMessage) => ({ kind: "nonMessage", text: nonMessage.text, ...box(nonMessage.element) })),
    ]),
  });
}

/** 文 (text) に文字も数字も無く、絵文字や記号だけか */
function isSymbolsOnly(text) {
  return !/[\p{L}\p{N}]/u.test(text);
}

/** 日付や未読の区切りを描く。区切りの文字は発言でない文 */
function renderDateDivider(messages, text, className) {
  const divider = element("div", className);
  const label = element("span", "", text);
  divider.append(label);
  messages.append(divider);
  return { rowElement: divider, nonMessages: [{ text, element: label }] };
}

/** 参加・送信の取り消しなどの知らせ (system) を、発言の間に描く。知らせの文は発言でない文 */
function renderSystemNotice(messages, text) {
  const notice = element("div", "system", text);
  messages.append(notice);
  return { rowElement: notice, nonMessages: [{ text, element: notice }] };
}

/** リンクの見出し (link: { title, domain }) を parent に足し、見出しと場所の文を発言でない文として返す */
function appendLinkPreview(parent, link) {
  const card = element("div", "link-card");
  const title = element("div", "link-title", link.title);
  const domain = element("div", "link-domain", link.domain);
  card.append(title, domain);
  parent.append(card);
  return [
    { text: link.title, element: title },
    { text: link.domain, element: domain },
  ];
}

/**
 * 全員の発言が左に並ぶ画面 (thread-dark・thread-light) の 1 つの要素を描く。
 * 直前の発言と同じ人の続けての発言は、名前と時刻の見出しを付けない (実際のチャットアプリが続けての発言をまとめるのに似せるため)。
 * conversation は groupConversations の 1 要素、time は見出しの時刻の書き方、dateText は日付の区切りの文字、
 * replies は返信の数の書き方 (返信の数を出さない画面では undefined)、colors は発言した人ごとの名前とアイコンの色、
 * labels は caseLabels の 1 言語 (未読の区切り・編集済みの印)
 */
function renderThreadItem({ item, index, messages, conversation, time, dateText, replies, colors, labels }) {
  if (item.date) return renderDateDivider(messages, dateText, "divider");
  if (item.unread) return renderDateDivider(messages, labels.unread, "divider unread");
  if (item.system) return renderSystemNotice(messages, item.system);
  const previous = conversation.items[index - 1];
  const continues = previous && previous.speaker === item.speaker && previous.text !== undefined;
  const speakerName = conversation.speakers[item.speaker];
  const row = element("div", continues ? "message continues" : "message");
  const avatar = element("div", "avatar");
  if (!continues) avatar.style.background = colors[item.speaker];
  const body = element("div", "body");
  const textElement = element("div", "text-box");
  const nonMessages = [];
  if (!continues) {
    const head = element("div", "head", speakerName);
    head.style.color = colors[item.speaker];
    head.append(" ", element("span", "", time(item.time)));
    textElement.append(head);
  }
  if (item.quote) {
    const quoteText = `${conversation.speakers[item.quote.speaker]}: ${item.quote.text}`;
    const quote = element("div", "quote", quoteText);
    textElement.append(quote);
    nonMessages.push({ text: quoteText, element: quote });
  }
  const text = element("div", "text");
  appendTextWithLineBreaks(text, item.text);
  if (item.edited) {
    const edited = element("span", "edited", labels.edited);
    text.append(" ", edited);
    nonMessages.push({ text: labels.edited, element: edited });
  }
  textElement.append(text);
  body.append(textElement);
  if (item.link) nonMessages.push(...appendLinkPreview(body, item.link));
  if (item.reaction) {
    const reactions = element("div", "reactions");
    const reaction = element("span", "", item.reaction);
    reactions.append(reaction);
    body.append(reactions);
    nonMessages.push({ text: item.reaction, element: reaction });
  }
  if (item.replies && replies) {
    const repliesElement = element("div", "replies", replies(item.replies));
    body.append(repliesElement);
    nonMessages.push({ text: replies(item.replies), element: repliesElement });
  }
  row.append(avatar, body);
  messages.append(row);
  if (isSymbolsOnly(item.text)) {
    // 絵文字だけの発言は、文字の読み取りが読めず訳すものも無いため、発言として数えない。見出しが渡った時は発言でない文として数える
    const head = textElement.querySelector(".head");
    if (head) nonMessages.push({ text: head.textContent, element: head });
    return { textElement, rowElement: row, isNew: item.isNew, nonMessages };
  }
  return {
    // 見出しの行は発言の先頭に入れる (PoppoTests/ChatScreenSamples/README.md の記録の書き方と同じ)
    message: { speakerName, text: continues ? item.text : `${speakerName} ${time(item.time)}\n${item.text}`, isFromUser: false },
    textElement,
    rowElement: row,
    isNew: item.isNew,
    nonMessages,
  };
}

/**
 * 吹き出しが左右に並ぶ画面 (bubble-green・bubble-group) の 1 つの要素を描く。利用者の吹き出しは右に寄せ、時刻の上に既読を付ける。
 * speakerName は相手の発言の名前 (記録に書く名前)、showsSpeakerName は相手の吹き出しの上に名前を出すか (グループの画面)、
 * labels は screenLabels の 1 言語、caseLabels は caseLabels の 1 言語
 */
function renderBubbleItem({ item, messages, speakerName, showsSpeakerName, labels, caseLabels }) {
  if (item.date) return renderDateDivider(messages, labels.today, "date");
  if (item.unread) return renderDateDivider(messages, caseLabels.unread, "date unread");
  if (item.system) return renderSystemNotice(messages, item.system);
  const row = element("div", item.fromUser ? "row user" : "row");
  const nonMessages = [];
  if (!item.fromUser) row.append(element("div", "avatar"));
  const column = element("div", "column");
  if (!item.fromUser && showsSpeakerName) column.append(element("div", "sender", speakerName));
  const bubble = element("div", "bubble");
  if (item.quote) {
    const quote = element("div", "quote", item.quote.text);
    bubble.append(quote);
    nonMessages.push({ text: item.quote.text, element: quote });
  }
  const text = element("div", "bubble-text");
  appendTextWithLineBreaks(text, item.text);
  bubble.append(text);
  if (item.link) nonMessages.push(...appendLinkPreview(bubble, item.link));
  column.append(bubble);
  const time = element("div", "time");
  if (item.fromUser) {
    const read = element("div", "", labels.read);
    time.append(read);
    nonMessages.push({ text: labels.read, element: read });
  }
  time.append(labels.bubbleTime(item.time));
  row.append(column, time);
  messages.append(row);
  // 絵文字だけの発言は、文字の読み取りが読めず訳すものも無いため、発言として数えない
  if (isSymbolsOnly(item.text)) return { textElement: bubble, rowElement: row, isNew: item.isNew, nonMessages };
  return {
    message: { speakerName: item.fromUser ? "Me" : speakerName, text: item.text, isFromUser: !!item.fromUser },
    textElement: bubble,
    rowElement: row,
    isNew: item.isNew,
    nonMessages,
  };
}
