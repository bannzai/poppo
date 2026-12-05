// 録画の見本の画面を、URL の # の後ろの値 (lang=<言語の名前>&mode=<描き方>) で描く。render.py が headless の Chrome で開く。
// mode の値:
//   bars: 上のバー (ステータスバー・チャットの名前) と下の入力欄だけを描き、発言の並ぶ範囲は背景だけにする (393 × 852)
//   content: 発言の並ぶ範囲の中身だけを、足される発言まで含めて縦に全部描く (幅 393、高さは中身なり)
//   measure: content と同じに描き、発言と発言でない文の位置を JSON にして <script id="layout"> に書く (render.py が --dump-dom で読む)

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

/**
 * 見本の画面を描く。
 * screen: { title: 上のバーのチャットの名前, placeholder: 入力欄の文字, items: 会話の要素, renderItem: 会話の要素を描く関数 }。
 * renderItem(item, index, messages) は、発言の並ぶ範囲 (messages) に要素を足し、
 * { message: { speakerName, text, isFromUser } | undefined, textElement: 発言の文の要素, rowElement: 要素の行, isNew, nonMessages: [{ text, element }] } を返す
 */
function renderScrollSample(screen) {
  const mode = new URLSearchParams(location.hash.slice(1)).get("mode");
  document.documentElement.classList.add(`${mode}-mode`);
  const messages = element("div", "messages");
  if (mode === "bars") {
    const status = element("div", "status");
    status.append(element("span", "", "9:41"), element("span", "", "5G"));
    const nav = element("div", "nav");
    nav.append(element("span", "back", "‹"), screen.title);
    const input = element("div", "input");
    input.append(element("div", "field", screen.placeholder));
    document.body.append(status, nav, messages, input);
    return;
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
  const output = element("script");
  output.type = "application/json";
  output.id = "layout";
  output.textContent = JSON.stringify({
    contentHeight: messages.getBoundingClientRect().height,
    newMessageTop: box(rendered.find((entry) => entry.isNew).rowElement).top,
    entries: rendered.flatMap((entry) => [
      ...(entry.message ? [{ kind: "message", ...entry.message, isNew: !!entry.isNew, ...box(entry.textElement) }] : []),
      ...entry.nonMessages.map((nonMessage) => ({ kind: "nonMessage", text: nonMessage.text, ...box(nonMessage.element) })),
    ]),
  });
  document.body.append(output);
}

/** 日付の区切りを描く。区切りの文字は発言でない文 */
function renderDateDivider(messages, text, className) {
  const divider = element("div", className);
  const label = element("span", "", text);
  divider.append(label);
  messages.append(divider);
  return { rowElement: divider, nonMessages: [{ text, element: label }] };
}

/**
 * 全員の発言が左に並ぶ画面 (thread-dark・thread-light) の 1 つの要素を描く。
 * 直前の発言と同じ人の続けての発言は、名前と時刻の見出しを付けない (実際のチャットアプリが続けての発言をまとめるのに似せるため)。
 * conversation は groupConversations の 1 要素、time は見出しの時刻の書き方、dateText は日付の区切りの文字、
 * replies は返信の数の書き方 (返信の数を出さない画面では undefined)、colors は発言した人ごとの名前とアイコンの色
 */
function renderThreadItem({ item, index, messages, conversation, time, dateText, replies, colors }) {
  if (item.date) return renderDateDivider(messages, dateText, "divider");
  const previous = conversation.items[index - 1];
  const continues = previous && !previous.date && previous.speaker === item.speaker;
  const speakerName = conversation.speakers[item.speaker];
  const row = element("div", continues ? "message continues" : "message");
  const avatar = element("div", "avatar");
  if (!continues) avatar.style.background = colors[item.speaker];
  const body = element("div", "body");
  const textElement = element("div", "text-box");
  if (!continues) {
    const head = element("div", "head", speakerName);
    head.style.color = colors[item.speaker];
    head.append(" ", element("span", "", time(item.time)));
    textElement.append(head);
  }
  const text = element("div", "text");
  appendTextWithLineBreaks(text, item.text);
  textElement.append(text);
  body.append(textElement);
  const nonMessages = [];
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
  return {
    // 見出しの行は発言の先頭に入れる (PoppoTests/ChatScreenSamples/README.md の記録の書き方と同じ)
    message: { speakerName, text: continues ? item.text : `${speakerName} ${time(item.time)}\n${item.text}`, isFromUser: false },
    textElement,
    rowElement: row,
    isNew: item.isNew,
    nonMessages,
  };
}

/** 吹き出しが左右に並ぶ画面 (bubble-green) の 1 つの要素を描く。利用者の吹き出しは右に寄せ、時刻の上に既読を付ける */
function renderBubbleItem({ item, messages, conversation, labels }) {
  if (item.date) return renderDateDivider(messages, labels.today, "date");
  const row = element("div", item.fromUser ? "row user" : "row");
  if (!item.fromUser) row.append(element("div", "avatar"));
  const bubble = element("div", "bubble");
  appendTextWithLineBreaks(bubble, item.text);
  const time = element("div", "time");
  const nonMessages = [];
  if (item.fromUser) {
    const read = element("div", "", labels.read);
    time.append(read);
    nonMessages.push({ text: labels.read, element: read });
  }
  time.append(labels.bubbleTime(item.time));
  row.append(bubble, time);
  messages.append(row);
  return {
    message: { speakerName: item.fromUser ? "Me" : conversation.partner, text: item.text, isFromUser: item.fromUser },
    textElement: bubble,
    rowElement: row,
    isNew: item.isNew,
    nonMessages,
  };
}
