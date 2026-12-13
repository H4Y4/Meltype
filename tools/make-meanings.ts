// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors
//
// ウィクショナリー日本語版 (CC BY-SA 4.0) から、よく使う語の日本語の意味の表 dictionaries/tables/meanings.txt を作る。
// 変換中に候補で止まったとき、その候補の意味を出すのに使う (箸 → 食物を挟む二本一組の棒 …)。
//   node tools/make-meanings.ts kaikki.org-dictionary-日本語.jsonl dictionaries/tables/translations.txt JMdict_e.xml > dictionaries/tables/meanings.txt
// jsonl は kaikki.org (wiktextract) がウィクショナリー日本語版から取り出したもの:
//   https://kaikki.org/jawiktionary/日本語/index.html
// JMdict_e.gz は https://www.edrdg.org/jmdict/j_jmdict.html (http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz) から (展開して渡す)。
// 対象の語は、translations.txt (JMdict のよく使う語) にある書き方と、JMdict のほかの語 (fork: 広げる語、下の extraWords)。
// 形式: 書き方 [TAB] 読み (その意味がその読みのときだけ。無ければ空) [TAB] 意味
import fs from "node:fs";
import readline from "node:readline";

const [jsonl, translations, jmdict] = process.argv.slice(2) as [
  string,
  string,
  string,
];
if (!jmdict) {
  console.error(
    "使い方: node tools/make-meanings.ts kaikki.org-dictionary-日本語.jsonl dictionaries/tables/translations.txt JMdict_e.xml",
  );
  process.exit(2);
}
const toHiragana = (s: string): string =>
  s.replace(/[ァ-ヶ]/g, (c) => String.fromCharCode(c.charCodeAt(0) - 0x60));

const wanted = new Set<string>();
for (const line of fs.readFileSync(translations, "utf8").split("\n")) {
  if (!line || line.startsWith("#")) continue;
  wanted.add(line.split("\t")[0]!);
}

// fork: 広げる語: JMdict の、よく使う印の無い語も (整形・成形 は news2 なので translations.txt に無く、変換の上の方に出ても意味が出なかった)。
// 漢字を含む 2 文字以上の書き方と、漢字の書き方の無い語のカタカナだけの 2 文字以上の読み。1 文字の語 (持 など) は入れない
// (持って が 持つ ではなく 持 で引かれる)。かなだけの候補には意味を出さないので、ひらがなの語も入れない。
const extraWords = new Set<string>();
const xml = fs.readFileSync(jmdict, "utf8");
for (const [, entry] of xml.matchAll(/<entry>([\s\S]*?)<\/entry>/g)) {
  const kanji = [...entry!.matchAll(/<keb>(.*?)<\/keb>/g)].map((m) => m[1]!);
  for (const word of kanji)
    if (/\p{Script=Han}/u.test(word) && [...word].length >= 2)
      extraWords.add(word);
  if (kanji.length > 0) continue;
  for (const [, word] of entry!.matchAll(/<reb>(.*?)<\/reb>/g))
    if (/^[ァ-ヶー・]+$/.test(word!) && [...word!].length >= 2)
      extraWords.add(word!);
}
for (const word of wanted) extraWords.delete(word);

// fork: 最初の文は 200 文字まで (それより長い文だけ切る)。60 文字で切ると、橋 の「…又はそのような状態にある…」のように
// 途中で切れた意味が多かった。短く出す所 (候補の一覧の中の注釈) は、本体 (MeaningDictionary) が 60 文字にする
const MaxSenses = 3,
  MaxLength = 200;

interface Sense {
  reading: string;
  gloss: string;
}

// 意味の文を短くする: 最初の文 (。まで) だけ、長ければ切る。(サ変) などの文法の印は外す。
function clean(gloss: string): Sense {
  let g = gloss.replace(/\s+/g, " ").trim();
  let reading = "";
  const marked = g.match(/^[（(]([ぁ-んァ-ヶー・]+)[）)]\s*/);
  if (marked) {
    reading = toHiragana(marked[1]!.replace(/・/g, ""));
    g = g.slice(marked[0].length);
  }
  g = g.replace(/^([（(][^）)]{1,12}[）)]\s*)+/, "");
  // ウィキの箇条書きの印が残っていることがある (#文楽人形の首…)。辞書の検査は # からをコメントとして読むので外す
  g = g.replace(/^#+\s*/, "");
  const end = g.indexOf("。");
  if (end >= 0) g = g.slice(0, end + 1);
  if ([...g].length > MaxLength)
    g = [...g].slice(0, MaxLength - 1).join("") + "…";
  return { reading, gloss: g.replace(/\t/g, " ") };
}

/** kaikki.org の jsonl の 1 行のうち、使う項目 */
interface Entry {
  lang_code: string;
  word: string;
  senses?: { glosses?: string[] }[];
}

const senses = new Map<string, Sense[]>(); // 書き方 → [{ reading, gloss }]
const redirects = new Map<string, string>(); // 漢字の書き方 → かなの書き方 (うつくしい の漢字表記。)
const input = readline.createInterface({ input: fs.createReadStream(jsonl) });
for await (const line of input) {
  const entry = JSON.parse(line) as Entry;
  if (entry.lang_code !== "ja") continue;
  const word = entry.word;
  for (const sense of entry.senses ?? []) {
    for (const raw of sense.glosses ?? []) {
      if (!raw) continue;
      const redirect = raw.match(/^([ぁ-んァ-ヶー]+)の(?:漢字)?表記。?$/);
      if (redirect) {
        if (wanted.has(word)) redirects.set(word, toHiragana(redirect[1]!));
        continue;
      }
      if (/の(?:旧字体|異体字|古い表記|誤記|略)。?$/.test(raw)) continue;
      const { reading, gloss } = clean(raw);
      if (gloss.length < 2) continue;
      const list = senses.get(word) ?? [];
      if (list.length < MaxSenses * 2 && !list.some((s) => s.gloss === gloss))
        list.push({ reading, gloss });
      senses.set(word, list);
    }
  }
}

const out = [
  "# Meltype 候補の意味 (書き方 [TAB] 読み [TAB] 意味)。読みはその意味がその読みのときだけ (橋: はし / きょう)。",
  "# ウィクショナリー日本語版 (Wiktionary の執筆者) の記事から、kaikki.org (wiktextract) が取り出したデータを元に tools/make-meanings.ts で作成。",
  "# ウィクショナリーは Creative Commons Attribution-ShareAlike 4.0 (CC BY-SA 4.0) で公開されている: https://ja.wiktionary.org/",
  "# 対象の語は JMdict (Electronic Dictionary Research and Development Group、CC BY-SA 4.0) の語: https://www.edrdg.org/edrdg/licence.html",
];
const targets = new Map<string, number>();
for (const kana of redirects.values())
  targets.set(kana, (targets.get(kana) ?? 0) + 1);
const lists = new Map<string, Sense[]>(); // 書き方 → 意味
for (const word of wanted) {
  let list = senses.get(word);
  // かなの記事に送るだけの書き方 (会う → あう の漢字表記)。同じかなに送る書き方が複数 (会う・合う・遭う) あると、
  // かなの記事の意味がどの漢字のものか分からないので出さない (英訳の候補の意味が出る)。
  if (!list && redirects.has(word) && targets.get(redirects.get(word)!) === 1)
    list = senses.get(redirects.get(word)!);
  if (list) lists.set(word, list);
}
const common = lists.size;

// fork: 広げる語は、ウィクショナリーに自分の意味がある語だけ (かなの記事に送るだけの書き方は、送る先が同じ語の数を数え直すことになり、
// よく使う語の意味が出なくなることがあるので使わない)。
// 本体 (MeaningDictionary) は活用した形を語幹で引き (持って → 持つ)、長く一致する語を先に使い、同じ語幹の語が複数あれば
// 表で先に書いてある語を使うので、よく使う語の引き方を変える語は入れない:
//   - よく使う語と語幹が同じ活用する語 (生す が 生む より前に来て、生んで が 生す になる)
//   - よく使う語の語幹 + かな 1 文字の語・語幹 (計らう・使わす・白ける・眠け があると、計られる・使わない・白ければ・眠ければ が
//     計る・使い・白い・眠い ではなく、そちらで引かれる)
//   - 表の活用する語の語幹そのものの語 (手伝 があると、手伝って が 手伝う ではなく 手伝 で引かれる)
const stemOf = (word: string): string | null =>
  [...word].length >= 2 &&
  "うくぐすつぬぶむるい".includes(word.at(-1)!) &&
  /\p{Script=Han}/u.test(word.slice(0, -1))
    ? word.slice(0, -1)
    : null;
const isStem = (stem: string | null): stem is string => stem !== null;
const commonStems = new Set([...lists.keys()].map(stemOf).filter(isStem));
const takesCommonForms = (word: string): boolean => {
  const base = stemOf(word) ?? word;
  return (
    commonStems.has(base) ||
    (/[ぁ-ん]$/.test(base) && commonStems.has(base.slice(0, -1)))
  );
};
// ほかの記事を指すだけの文 (「コンピュータ」を参照。・つぶやくを参照。・意義は「妓女」を参照。) は意味にならないので、
// 広げる語では使わない (自己自身を参照すること。のような意味は使う)
const reference = /^[^。]{0,40}参照(?:のこと|せよ|されたし)?。?$/;
const extra = [...extraWords].flatMap((word): [string, Sense[]][] => {
  const list = (senses.get(word) ?? []).filter((s) => !reference.test(s.gloss));
  return list.length > 0 && !takesCommonForms(word) ? [[word, list]] : [];
});
const stems = new Set(
  [...lists.keys(), ...extra.map(([word]) => word)].map(stemOf).filter(isStem),
);
for (const [word, list] of extra) if (!stems.has(word)) lists.set(word, list);

for (const word of [...lists.keys()].sort()) {
  for (const { reading, gloss } of lists.get(word)!.slice(0, MaxSenses * 2))
    out.push(`${word}\t${reading}\t${gloss}`);
}
process.stdout.write(out.join("\n") + "\n");
console.error(
  `${lists.size} 語 (よく使う語 ${common}、広げた語 ${lists.size - common})`,
);
