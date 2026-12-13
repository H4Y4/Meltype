// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

using Meltype.Libraries.Chars;
using Meltype.Libraries.Lexicon;

namespace Meltype.Dictionary;

/// <summary>
/// 候補の日本語の意味 (dictionaries/tables/meanings.txt。ウィクショナリー日本語版から作った表、CC BY-SA 4.0)。
/// 変換中に候補で止まったとき、その意味を出す (箸 → 食物を…二本一組で用いられる棒)。
/// </summary>
[System.Diagnostics.CodeAnalysis.SuppressMessage("Naming", "CA1711:Identifiers should not have incorrect suffix", Justification = "日本語入力の辞書を表す既存の公開名。コレクション型を表すものではない。")]
internal sealed class MeaningDictionary
{
    // 書き方 [TAB] 読みの印 [TAB] 意味
    private readonly Libraries.Lexicon.PackedLines _lines;
    // 活用する語の語幹 (持つ → 持、美しい → 美し) で、その語の見出しの最初の行の番号 + 1 を引く。
    private readonly Libraries.Lexicon.HashIndex<int> _stems;

    /// <summary>一度に出す意味の数。</summary>
    private const int MaxSenses = 2;

    private MeaningDictionary(Libraries.Lexicon.PackedLines lines)
    {
        _lines = lines;
        var words = new List<int>();
        for (var k = 0; k < lines.LineCount; k += lines.GroupAt(k).Count)
        {
            // 動詞 (う段で終わる)・い形容詞 (い で終わる) は語幹でも引けるようにする。語幹に漢字が入るものだけ。
            var word = lines.Key(k);
            if (word.Length >= 2 && "うくぐすつぬぶむるい".Contains(word[^1]) && HasKanji(word[..^1])) words.Add(k);
        }
        // 本文で先に書いてある語から入れ、同じ語幹の語は後から入れない
        words.Sort((a, b) => lines.Position(a).CompareTo(lines.Position(b)));
        _stems = new(words.Count);
        foreach (var k in words)
        {
            if (FindStem(Stem(k)).Count == 0) _stems.Add(Libraries.Lexicon.HashIndex.Of(Stem(k)), k + 1);
        }
    }

    private static bool HasKanji(ReadOnlySpan<char> text)
    {
        foreach (var c in text) if (KanaChars.IsKanji(c)) return true;
        return false;
    }

    private ReadOnlySpan<char> Stem(int line) => _lines.Key(line)[..^1];

    public int Count => _lines.Count;

    public static MeaningDictionary Load() => Parse(Libraries.Lexicon.DictionarySource.ReadEmbedded("meanings.txt"));

    public static MeaningDictionary Parse(string text) => new(Libraries.Lexicon.PackedLines.FromText(text));

    /// <summary>語幹が stem の語の行の範囲。無ければ数が 0。</summary>
    private (int First, int Count) FindStem(ReadOnlySpan<char> stem)
    {
        foreach (var k in _stems.Candidates(Libraries.Lexicon.HashIndex.Of(stem)))
        {
            if (Stem(k - 1).SequenceEqual(stem)) return _lines.GroupAt(k - 1);
        }
        return default;
    }

    /// <summary>
    /// 候補 (text) の意味。reading はその文節の読み (橋 を はし と読んだのか きょう と読んだのかで意味を選ぶ)。
    /// 候補の先頭から一番長く一致する語を引き、残りはひらがな (助詞・送り仮名) だけのときに返す。無ければ null。
    /// </summary>
    public string? Lookup(string text, string? reading) => LookupEntry(text, reading)?.Meaning;

    /// <summary>
    /// fork: <see cref="Lookup"/> と同じに引き、見出し語 (橋を → 橋、持って → 持つ)・その読み (分かれば)・切らない意味も返す。
    /// 読みは文節の読みから後ろのかな (助詞・送り仮名) を外して作る (はしを → はし、もって → もつ)。かなだけの見出し・読めないときは null。
    /// </summary>
    public MeaningEntry? LookupEntry(string text, string? reading)
    {
        var minLength = text.Length;
        while (minLength > 0 && !KanaChars.IsKanjiOrKatakana(text[minLength - 1])) minLength--;
        if (minLength == 0) return null;
        for (var length = Math.Min(_lines.MaxKeyLength, text.Length); length >= minLength; length--)
        {
            var head = text.AsSpan(0, length);
            var (first, count) = _lines.Find(head);
            if (count == 0)
            {
                // 辞書の語の形でなければ、活用する語の語幹として引く (持って の 持 → 持つ)
                (first, count) = FindStem(head);
            }
            if (count == 0) continue;
            Span<int> senses = stackalloc int[MaxSenses];
            var chosen = senses[..Choose(first, count, reading, senses)];
            var word = _lines.Key(first).ToString();
            return new MeaningEntry(word, HeadwordReading(text, length, word, reading), Format(chosen, ShortLength), Format(chosen, int.MaxValue));
        }
        return null;
    }

    /// <summary>
    /// 読みが合う印付きの意味、印なしの意味の順に、senses が埋まるまで行を選ぶ。どちらも無ければ本文の順に選ぶ。選んだ数を返す。
    /// </summary>
    private int Choose(int first, int count, string? reading, Span<int> senses)
    {
        var n = 0;
        if (reading is not null)
        {
            for (var k = first; k < first + count && n < senses.Length; k++)
            {
                var mark = _lines.Field(k, 1);
                if (!mark.IsEmpty && reading.AsSpan().StartsWith(mark, StringComparison.Ordinal)) senses[n++] = k;
            }
        }
        for (var k = first; k < first + count && n < senses.Length; k++)
        {
            if (_lines.Field(k, 1).IsEmpty) senses[n++] = k;
        }
        if (n == 0)
        {
            for (var k = first; k < first + count && n < senses.Length; k++) senses[n++] = k;
        }
        return n;
    }

    /// <summary>
    /// fork: 見出し語 word の読み。text の先頭 matched 文字で引いた (残りはひらがな)。文節の読み reading から残りのかなを外し、
    /// 語幹で引いたとき (持って の 持 → 持つ) は見出しの語幹より後ろ (つ) を足す。かなだけの見出し・合わないときは null。
    /// </summary>
    internal static string? HeadwordReading(string text, int matched, string word, string? reading)
    {
        if (reading is null || !HasKanji(word)) return null;
        var rest = text[matched..];
        if (!rest.All(KanaChars.IsHiragana) || !reading.EndsWith(rest, StringComparison.Ordinal)) return null;
        var head = reading[..^rest.Length];
        var tail = word.Length > matched && word.StartsWith(text[..matched], StringComparison.Ordinal) ? word[matched..] : "";
        if (head.Length == 0 || !head.All(KanaChars.IsHiraganaOrLongMark) || !tail.All(KanaChars.IsHiragana)) return null;
        return head + tail;
    }

    /// <summary>fork: 短く出すとき (候補の一覧の中の注釈・Lookup) の、1 つの意味の長さの上限。超えたら … で切る (表は 200 文字まで持つ)。</summary>
    internal const int ShortLength = 60;

    /// <summary>意味を並べる (2 つ以上なら ① ② を付ける)。1 つの意味が maxLength を超えたら … で切る。</summary>
    private string Format(ReadOnlySpan<int> senses, int maxLength)
    {
        if (senses.Length == 1) return Shorten(_lines.Field(senses[0], 2).ToString(), maxLength);
        var text = new System.Text.StringBuilder();
        for (var i = 0; i < senses.Length; i++)
        {
            if (i > 0) text.Append('\n');
            text.Append((char)('①' + i)).Append(' ').Append(Shorten(_lines.Field(senses[i], 2).ToString(), maxLength));
        }
        return text.ToString();
    }

    /// <summary>text が maxLength 文字を超えたら、maxLength - 1 文字 + … にする (サロゲートペアの途中では切らない)。</summary>
    internal static string Shorten(string text, int maxLength)
    {
        if (text.Length <= maxLength) return text;
        var cut = maxLength - 1;
        if (char.IsHighSurrogate(text[cut - 1])) cut--;
        return text[..cut] + "…";
    }
}

/// <summary>fork: 候補の意味。見出し語 (橋)・その読み (はし。分からなければ null)・短い意味・切らない意味。</summary>
/// <param name="Meaning">短い意味 (1 つの意味を <see cref="MeaningDictionary.ShortLength"/> 文字まで)。</param>
/// <param name="Full">切らない意味 (Mac 版の辞書のパネルに出す)。</param>
internal sealed record MeaningEntry(string Word, string? Reading, string Meaning, string Full);
