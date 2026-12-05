// 試すケース (render.py の CASES) のうち、conversations.js の会話のままでは作れない画面の会話と文言。
// 会話も名前も作ったもので、実在の人・実在の会話ではない。
// rich: 発言のほかに、チャットアプリが発言の間に出す要素 (参加の知らせ・未読の区切り・引用・リンクの見出し・編集済みの印・絵文字だけの発言) を並べた会話。
//       止まった 1 枚の画面に全体が入る長さにしてある
// burst: conversations.js の会話の後ろに、続けて届く新しい発言を足したもの (英語だけ)
// long: 1 つの発言が何行にも折り返す会話。止まった画面の上端と下端で発言が切れるようにするため (英語だけ)

/** rich の、全員の発言が左に並ぶ画面の会話。言語の名前 (render.py の LANGUAGES) ごと。speakers は conversations.js の同じ言語の会話と同じ */
const richGroupItems = {
  english: [
    { date: true },
    { system: "Sam Rivera joined #lake-trip." },
    { speaker: 0, time: "18:01", text: "@Sam welcome! We're planning the lake trip." },
    { speaker: 2, time: "18:03", text: "Thanks! Is there a packing list somewhere?", quote: { speaker: 0, text: "We're planning the lake trip." } },
    { speaker: 1, time: "18:04", text: "Here it is: https://lake-trip.example/list", link: { title: "Lake trip packing list", domain: "lake-trip.example" } },
    { unread: true },
    { speaker: 0, time: "18:06", text: "I moved the meeting point to the north gate.", edited: true },
    { speaker: 2, time: "18:07", text: "Got it. I will also bring a cooler, two folding chairs, a lantern, and enough firewood for both nights." },
    { speaker: 1, time: "18:08", text: "🏕️🎉" },
  ],
  japanese: [
    { date: true },
    { system: "小野 蒼さんが #湖キャンプ に参加しました。" },
    { speaker: 0, time: "18:01", text: "@小野 ようこそ！湖のキャンプの計画を立てています。" },
    { speaker: 2, time: "18:03", text: "ありがとう！持ち物のリストはありますか？", quote: { speaker: 0, text: "湖のキャンプの計画を立てています。" } },
    { speaker: 1, time: "18:04", text: "こちらです: https://lake-trip.example/list", link: { title: "湖のキャンプの持ち物リスト", domain: "lake-trip.example" } },
    { unread: true },
    { speaker: 0, time: "18:06", text: "集合場所を北口に変えました。", edited: true },
    { speaker: 2, time: "18:07", text: "了解です。クーラーボックスと折りたたみの椅子を2つ、ランタン、それから2泊分の薪も持っていきます。" },
    { speaker: 1, time: "18:08", text: "🏕️🎉" },
  ],
  spanish: [
    { date: true },
    { system: "Clara Vidal se unió a #viaje-al-lago." },
    { speaker: 0, time: "18:01", text: "@Clara ¡bienvenida! Estamos planeando el viaje al lago." },
    { speaker: 2, time: "18:03", text: "¡Gracias! ¿Hay una lista de cosas que llevar?", quote: { speaker: 0, text: "Estamos planeando el viaje al lago." } },
    { speaker: 1, time: "18:04", text: "Aquí está: https://lake-trip.example/list", link: { title: "Lista para el viaje al lago", domain: "lake-trip.example" } },
    { unread: true },
    { speaker: 0, time: "18:06", text: "Cambié el punto de encuentro a la puerta norte.", edited: true },
    { speaker: 2, time: "18:07", text: "Entendido. También llevaré una nevera, dos sillas plegables, una linterna y leña para las dos noches." },
    { speaker: 1, time: "18:08", text: "🏕️🎉" },
  ],
  french: [
    { date: true },
    { system: "Inès Garnier a rejoint #sortie-au-lac." },
    { speaker: 0, time: "18:01", text: "@Inès bienvenue ! On prépare la sortie au lac." },
    { speaker: 2, time: "18:03", text: "Merci ! Il y a une liste des affaires à prendre ?", quote: { speaker: 0, text: "On prépare la sortie au lac." } },
    { speaker: 1, time: "18:04", text: "La voici : https://lake-trip.example/list", link: { title: "Liste pour la sortie au lac", domain: "lake-trip.example" } },
    { unread: true },
    { speaker: 0, time: "18:06", text: "J'ai déplacé le point de rendez-vous à l'entrée nord.", edited: true },
    { speaker: 2, time: "18:07", text: "Compris. J'apporte aussi une glacière, deux chaises pliantes, une lanterne et du bois pour les deux nuits." },
    { speaker: 1, time: "18:08", text: "🏕️🎉" },
  ],
};

/** rich の、吹き出しが左右に並ぶ画面の会話。言語の名前ごと。partner は conversations.js の同じ言語の会話と同じ */
const richDirectItems = {
  english: [
    { date: true },
    { fromUser: false, time: "09:02", text: "Did you see the new bakery's website?" },
    { fromUser: false, time: "09:02", text: "https://bakery.example/menu", link: { title: "Morning Oven – Menu", domain: "bakery.example" } },
    { fromUser: true, time: "09:05", text: "Yes! The cinnamon rolls look amazing.", quote: { text: "Did you see the new bakery's website?" } },
    { system: "Nora unsent a message." },
    { unread: true },
    { fromUser: false, time: "09:07", text: "They open at seven on weekdays and at eight on weekends, but the line gets long after nine, so let's go early." },
    { fromUser: false, time: "09:08", text: "🥐☕️" },
  ],
  japanese: [
    { date: true },
    { fromUser: false, time: "09:02", text: "新しいパン屋さんのサイト見た？" },
    { fromUser: false, time: "09:02", text: "https://bakery.example/menu", link: { title: "モーニングオーブン メニュー", domain: "bakery.example" } },
    { fromUser: true, time: "09:05", text: "見た！シナモンロールがおいしそう。", quote: { text: "新しいパン屋さんのサイト見た？" } },
    { system: "ひなたがメッセージの送信を取り消しました" },
    { unread: true },
    { fromUser: false, time: "09:07", text: "平日は7時、週末は8時に開くけど、9時を過ぎると行列が長くなるから早めに行こう。" },
    { fromUser: false, time: "09:08", text: "🥐☕️" },
  ],
  spanish: [
    { date: true },
    { fromUser: false, time: "09:02", text: "¿Viste la web de la panadería nueva?" },
    { fromUser: false, time: "09:02", text: "https://bakery.example/menu", link: { title: "Horno de la Mañana – Carta", domain: "bakery.example" } },
    { fromUser: true, time: "09:05", text: "¡Sí! Los rollos de canela tienen una pinta increíble.", quote: { text: "¿Viste la web de la panadería nueva?" } },
    { system: "Diego anuló el envío de un mensaje." },
    { unread: true },
    { fromUser: false, time: "09:07", text: "Abren a las siete entre semana y a las ocho los fines de semana, pero después de las nueve hay mucha cola, así que vamos pronto." },
    { fromUser: false, time: "09:08", text: "🥐☕️" },
  ],
  french: [
    { date: true },
    { fromUser: false, time: "09:02", text: "Tu as vu le site de la nouvelle boulangerie ?" },
    { fromUser: false, time: "09:02", text: "https://bakery.example/menu", link: { title: "Four du Matin – Carte", domain: "bakery.example" } },
    { fromUser: true, time: "09:05", text: "Oui ! Les roulés à la cannelle ont l'air délicieux.", quote: { text: "Tu as vu le site de la nouvelle boulangerie ?" } },
    { system: "Élise a annulé l'envoi d'un message." },
    { unread: true },
    { fromUser: false, time: "09:07", text: "Ils ouvrent à sept heures en semaine et à huit heures le week-end, mais il y a la queue après neuf heures, donc allons-y tôt." },
    { fromUser: false, time: "09:08", text: "🥐☕️" },
  ],
};

/** burst で、conversations.js の英語の会話の最後の新しい発言の後に続けて届く発言 (isNew)。画面の形の会話の種類ごと */
const burstExtraItems = {
  group: [
    { speaker: 1, time: "18:18", text: "Perfect, I'll print a copy too.", isNew: true },
    { speaker: 2, time: "18:19", text: "See you all on Saturday!", isNew: true },
  ],
  direct: [
    { fromUser: false, time: "09:18", text: "Also, the forecast says it'll be windy.", isNew: true },
    { fromUser: false, time: "09:19", text: "Maybe bring a light jacket too.", isNew: true },
  ],
};

/** long の会話 (英語だけ)。止まった位置の画面の上端と下端で、何行にも折り返した発言が切れるようにする */
const longItems = {
  group: [
    { date: true },
    { speaker: 0, time: "17:40", text: "Quick summary of the plan so far. We leave on Saturday at eight from the north gate, drive about two hours, and stop once at the service area near the river for coffee and snacks. Jonas drives the first half and Sam drives the second half." },
    { speaker: 1, time: "17:44", text: "For food, I booked the grocery pickup for Friday evening. It includes bread, eggs, vegetables for the curry, rice, fruit, and drinks. If you want anything else, add it to the shared list before Thursday night so I can update the order in time." },
    { speaker: 2, time: "17:47", text: "I checked the campsite rules. Fires are allowed only in the fire pits, quiet hours start at ten, and we must keep the car on the gravel area. Dogs are fine on a leash, so I will bring Mocha if that is okay with everyone." },
    { speaker: 0, time: "17:52", text: "Mocha is always welcome! One more thing: the weather might change on Sunday, so please pack a rain jacket, a warm layer for the evening, and spare socks. The lake water is still cold, so swimming is optional." },
    { speaker: 1, time: "17:55", text: "Sounds great. I can also lend sleeping bags to anyone who needs one. I have two extra bags rated for cold nights, and a spare sleeping mat that is a little thin but still comfortable enough." },
    { speaker: 2, time: "17:58", text: "Thanks, I will take one sleeping bag. Let's do a final check on Friday at nine in the evening to confirm the time, the shopping, and who brings what, so nobody forgets the tent poles again like last year." },
    { speaker: 0, time: "18:02", text: "Agreed. I also found a short hiking trail that starts right behind the campsite. It takes about ninety minutes to walk around the lake, and there is a viewpoint halfway where we could have lunch if the weather is clear." },
    { speaker: 1, time: "18:05", text: "That trail sounds perfect for Sunday morning. We could pack sandwiches, fruit, and a thermos of tea, then come back to the campsite before noon to take down the tents and clean up before checking out at two." },
    { speaker: 2, time: "18:09", text: "I will bring my small camping stove so we can make hot drinks at the viewpoint. It is light enough to carry, and I still have two gas canisters left from the last trip, which should be more than enough." },
    { speaker: 0, time: "18:12", text: "Great teamwork, everyone. I will write all of this in the shared document tonight, including the packing list, the driving plan, and the hiking route, and send the link here so we can check it together." },
  ],
  direct: [
    { date: true },
    { fromUser: false, time: "08:40", text: "Good morning! I wanted to tell you about the bakery before we go. It opened last week near the station, and my brother went there on Sunday. He said the croissants were crispy and the coffee was strong, but the line was long." },
    { fromUser: true, time: "08:45", text: "That sounds lovely. I am free after two today, but I have to be home by five because my sister is visiting. Could we meet at the ticket gate and walk there together? It is only about ten minutes on foot." },
    { fromUser: false, time: "08:50", text: "Sure, the ticket gate works for me. I will bring the book you lent me last month, and I also want to show you the photos from my trip to the mountains. The autumn leaves were already turning red there." },
    { fromUser: true, time: "08:55", text: "Great, I would love to see the photos. If it rains, we can sit inside instead of on the terrace. I heard they have a quiet corner upstairs with big windows and a few tables near the bookshelf." },
    { fromUser: false, time: "09:00", text: "Perfect. Let's decide when we get there. Also, they sell bread until it runs out, so if you want the rye loaf for your parents, we should buy it first before we order drinks and sit down." },
    { fromUser: true, time: "09:05", text: "Good idea. See you at half past two at the ticket gate. I will message you when I leave home, and if the train is late I will let you know right away so you do not have to wait in the cold." },
    { fromUser: false, time: "09:10", text: "Thank you! By the way, my sister recommended the apple tart there. She said it is not too sweet and goes well with black coffee, so maybe we can share one if we are not too full from lunch." },
    { fromUser: true, time: "09:12", text: "I would love to try it. I am having a light lunch today anyway, because I have a dinner with my coworkers in the evening, so a small dessert in the afternoon sounds just right for me." },
    { fromUser: false, time: "09:15", text: "Perfect plan. If we have time after the bakery, there is a small bookstore two streets away that just reopened. They have a nice section of travel books, and I want to look for a guide for my next trip." },
    { fromUser: true, time: "09:18", text: "Count me in for the bookstore too. I have been looking for a cookbook with simple bread recipes, so maybe I can find one there. Then I can try baking at home after tasting the real thing today." },
  ],
};

/**
 * ケースに出す決まった文言。言語の名前ごと。
 * edited: 編集済みの印、unread: 未読の区切り、typing: 入力中の知らせ、newMessagePill: 上へ戻っている間に新しい発言が届いた知らせ、
 * quotePrefix: 引用の前に付ける印、drafts: 入力欄に書きかけの文
 */
const caseLabels = {
  english: {
    edited: "(edited)",
    unread: "New",
    typing: (name) => `${name} is typing…`,
    newMessagePill: "↓ 1 new message",
    drafts: { draft: "Sounds good, I'll bring the big tarp.", insertedReply: "Thanks, I'll bring an umbrella!" },
  },
  japanese: {
    edited: "(編集済み)",
    unread: "新着",
    typing: (name) => `${name}さんが入力中…`,
    newMessagePill: "↓ 新着メッセージ 1 件",
    drafts: { draft: "いいね、大きいタープを持っていくよ。", insertedReply: "ありがとう、傘を持っていくね！" },
  },
  spanish: {
    edited: "(editado)",
    unread: "Nuevo",
    typing: (name) => `${name} está escribiendo…`,
    newMessagePill: "↓ 1 mensaje nuevo",
    drafts: { draft: "Genial, llevo la lona grande.", insertedReply: "¡Gracias, llevaré paraguas!" },
  },
  french: {
    edited: "(modifié)",
    unread: "Nouveau",
    typing: (name) => `${name} est en train d'écrire…`,
    newMessagePill: "↓ 1 nouveau message",
    drafts: { draft: "Super, j'apporte la grande bâche.", insertedReply: "Merci, je prends un parapluie !" },
  },
};

/** 通知のバナー (英語だけ)。読んでいるチャットとは別のチャットの発言の知らせ */
const bannerNotification = { app: "Slack", when: "now", title: "Mika Torres", body: "Can you review the new mockups before lunch?" };

/**
 * 画面の形の会話 (conversations.js の groupConversations か directConversations の 1 要素) を、会話の種類 (variant) の会話にして返す。
 * variant: base (そのまま)・rich・burst・long。rich と long は items を差し替え、burst は items の後ろに続けて届く発言を足す
 */
function conversationOfVariant(conversation, kind, language, variant) {
  if (variant === "rich") return { ...conversation, items: (kind === "group" ? richGroupItems : richDirectItems)[language] };
  if (variant === "burst") return { ...conversation, items: [...conversation.items, ...burstExtraItems[kind]] };
  if (variant === "long") return { ...conversation, items: longItems[kind] };
  return conversation;
}
