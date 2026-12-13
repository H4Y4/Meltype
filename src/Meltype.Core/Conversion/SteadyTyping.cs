// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

using System.Text;
using Meltype.Detection;
using Meltype.Libraries.Chars;

namespace Meltype.Conversion;

/// <summary>
/// fork: 打っている間の表示を落ち着かせる設定 (英字と日本語が 1 キーごとに入れ替わって読みにくい、という報告から)。
/// <list type="bullet">
/// <item>「打ちかけの子音で英字に切り替えない」(<see cref="Config.Settings.SteadyLanguageWhileTyping"/>): <see cref="Segments"/></item>
/// <item>「ライブ変換は語を打ち進めてから」(<see cref="Config.Settings.LiveConversionWaitsForWord"/>): <see cref="Live"/></item>
/// </list>
/// どちらも既定は OFF (本家と同じ動き)。
/// </summary>
internal static class SteadyTyping
{
    /// <summary>
    /// 日本語の区間をライブ変換する answer (しないなら null)。設定「ライブ変換は語を打ち進めてから」なら、打っている途中の語 (最後の区間で、
    /// 英語の区間のすぐ後ろでもない) は、かなが 4 文字になるまでライブ変換しない (<see cref="LiveConversion.LongEnoughWhileTyping"/>)。
    /// </summary>
    public static Func<string, string, IReadOnlyList<TypingClause.Japanese>>? Live(TextEnv env, IReadOnlyList<CompositionSegment> segments, int index, string kana,
        Func<string, string, IReadOnlyList<TypingClause.Japanese>>? answer)
    {
        if (answer is null || !env.Settings.LiveConversionWaitsForWord) return answer;
        var isLast = index == segments.Count - 1;
        var afterEnglish = index > 0 && segments[index - 1].IsEnglish;
        return !isLast || afterEnglish || LiveConversion.LongEnoughWhileTyping(kana) ? answer : null;
    }

    /// <summary>
    /// 設定「打ちかけの子音で英字に切り替えない」なら、入力途中の子音 (k・g・r・tt …) が付いただけで、日本語に見せていた末尾を英字に変えない。
    /// 打ちかけの音 (子音と、その前の促音) を足す前の入力 (今日は・かわ) の区間分けで末尾が日本語なら、その区切りのまま打ちかけの音を末尾の日本語に付けて見せる
    /// (今日hag でなく 今日はg、可war でなく かわr、化watt でなく かわっt)。
    /// 子音を足して 1 音になった (かなに読めた) ときや、ローマ字として読めない英字が来たとき (googl) は、今までどおりの区間分けになる。
    /// 英字の区間が入力の頭から (github) か、英単語を打っている (apiが + bug・は + hub) なら、今までどおり英字にする (<see cref="IsEnglishWordTail"/>)。
    /// フロントは確定するときの文字 (final) を見せるので、Enter で確定する文字も同じにする (見せた文字と確定する文字を食い違わせない)。
    /// Space の変換の区切り (<see cref="TextComposer.ConversionSegments"/>) は変えない。
    /// </summary>
    public static IReadOnlyList<CompositionSegment> Segments(TypedText text, IReadOnlyList<CompositionSegment> segments)
    {
        if (!MaySteady(text, segments) || TypingTail(text) is not { } tail) return segments;
        var typed = text.State;
        var before = TypedText.Of(typed with { Keys = typed.Keys.RemoveRange(typed.Keys.Count - tail.Length, tail.Length), Settled = null }, text.Env);
        var steady = before.Segments();
        if (steady.Count == 0 || steady[^1].IsEnglish || steady[^1].IsProtected || !steady[^1].Kana.Any(KanaChars.IsKana)) return segments;
        // 末尾の日本語の区間を、今の入力の単位で作り直す (子音を足す前に入力途中だった n が ん になっていることがある)
        var start = 0;
        for (var i = 0; i < steady.Count - 1; i++) start += steady[i].Raw.Length;
        // 最後の英語の区間が、子音を足す前から英字だった所まで含む (思います。+ seeyouagai|n) なら、英語を打ち進めている
        if (text.Raw.Length - segments[^1].Raw.Length < start) return segments;
        return KanaFrom(text, start) is { } kana
            ? [.. steady.Take(steady.Count - 1), new CompositionSegment(false, kana, text.Raw[start..])]
            : segments;
    }

    /// <summary>
    /// <see cref="Segments"/> を当てられるか: 設定が ON で、自動の表示の打った英字 (カーソルは末尾) で、入力途中の子音があり、
    /// 末尾に続く英語の区間の前が日本語 (かなを含む) で、英単語を打っているのではない。
    /// Enter で確定するときは入力全体を確定に進めて読むので、それだけは受け付ける (見せた文字と確定する文字を同じにする)。
    /// </summary>
    private static bool MaySteady(TypedText text, IReadOnlyList<CompositionSegment> segments)
    {
        if (!text.Env.Settings.SteadyLanguageWhileTyping || text.Mode != DisplayMode.Auto || text.KanaInput || text.Pending.Length == 0) return false;
        var typed = text.State;
        var settledWhole = typed.Settled is null || typed.Settled is { Previous: null, Mode: DisplayMode.Auto } settled && settled.Count == typed.Keys.Count;
        if (typed.Caret is not null || !settledWhole) return false;
        // 末尾に続く英語の区間 (meltypeの + set + t) の前が日本語であること。英単語かは最後の区間で見る (助詞のすぐ後ろでなければ、助詞の決まりは使わない)
        var first = segments.Count;
        while (first > 0 && segments[first - 1] is { IsEnglish: true, IsProtected: false }) first--;
        if (first == segments.Count || first == 0 || segments[first - 1] is not { IsEnglish: false, IsProtected: false } japanese || !japanese.Kana.Any(KanaChars.IsKana)) return false;
        return !IsEnglishWordTail(text.Env, segments[^1].Raw, first == segments.Count - 1 ? japanese.Kana : "");
    }

    /// <summary>
    /// 日本語のすぐ後ろの英字の区間を、英単語を打っているとみなすか (<see cref="Segments"/> で英字のままにする)。
    /// 固有名詞・技術用語・英字に直して覚えた語 (github・api) はいつも。辞書・よく使う英単語の一覧にある語 (hub・bug・shortcut) は、
    /// 前の日本語が助詞で終わるときだけ (きょうは + hub・apiが + bug)。語の途中で割れた打ちかけ (ひょう + jig・か + war) は、英単語でも日本語のまま見せる。
    /// </summary>
    private static bool IsEnglishWordTail(TextEnv env, string raw, string japaneseBefore)
    {
        var lower = raw.ToLowerInvariant();
        var words = env.Detector.Words;
        var learning = env.LearnedLanguages;
        if (learning.Get(lower) is { } learned) return learned;
        if (words.ProperNouns.Contains(lower) || WordJudge.IsTechnicalEnglishWord(lower)) return true;
        return japaneseBefore.Length > 0 && ParticleEnds.Contains(japaneseBefore[^1]) &&
            (words.IsListedEnglishWord(learning, lower) || words.IsKnownEnglishWord(learning, lower) || WordJudge.IsCommonEnglishWord(lower));
    }

    /// <summary>英単語の前に来る助詞の最後のかな (<see cref="IsEnglishWordTail"/>)。</summary>
    private static readonly HashSet<char> ParticleEnds = ['は', 'が', 'を', 'に', 'で', 'と', 'の', 'も', 'へ', 'や'];

    /// <summary>打ちかけの音 (入力途中の子音と、その前の促音: kawatt の tt) の打った英字。打ったキーの末尾と合わなければ null。</summary>
    private static string? TypingTail(TypedText text)
    {
        var tail = text.Pending;
        for (var i = text.Units.Count - 1; i >= 0 && text.Units[i] is { Kana: "っ", Raw: [var consonant] } && char.IsAsciiLetter(consonant); i--) tail = consonant + tail;
        var keys = text.State.Keys;
        if (keys.Count <= tail.Length) return null;
        for (var i = 0; i < tail.Length; i++)
        {
            if (keys[keys.Count - tail.Length + i] is not TypedKey.Letter { Char: var c } || c != tail[i]) return null;
        }
        return tail;
    }

    /// <summary>打った英字の start から後ろの単位のかな。start が単位の途中なら null。</summary>
    private static string? KanaFrom(TypedText text, int start)
    {
        var position = 0;
        var kana = new StringBuilder();
        foreach (var unit in text.Units)
        {
            if (position >= start) kana.Append(unit.Kana);
            else if (position + unit.Raw.Length > start) return null;
            position += unit.Raw.Length;
        }
        return position < start ? null : kana.ToString();
    }
}
