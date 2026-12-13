// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

using static Meltype.DevTools.TypingHarness;

namespace Meltype.Tests;

/// <summary>
/// fork: 打っている間の表示を落ち着かせる設定。「打ちかけの子音で英字に切り替えない」(SteadyLanguageWhileTyping) と
/// 「ライブ変換は語を打ち進めてから」(LiveConversionWaitsForWord)。どちらも既定は本家どおり OFF。
/// </summary>
public static class ForkTypingStabilityTests
{
    private static Keyboard Steady(bool live = false)
    {
        var k = new Keyboard(live: live);
        k.Settings.SteadyLanguageWhileTyping = true;
        return k;
    }

    [Fact]
    public static void Fork_SteadyLanguage_TrailingConsonantKeepsTheJapaneseTail()
    {
        foreach (var (typed, expected) in new[]
        {
            ("hyoujig", "ひょうじg"),   // 表jig でなく
            ("kawar", "かわr"),         // かwar でなく
            ("kawatt", "かわっt"),      // 促音の後ろの子音も打ちかけ
            ("kyouhag", "きょうはg"),
            ("sinkinoissuewotukur", "しんきのissueをつくr"),
            ("meltypenosett", "meltypeのせっt"),  // 英語の区間が 2 つ続く (set + t) 形も
        })
        {
            var k = Steady();
            k.Type(typed);
            Assert.Equal(expected, k.Showing, typed);
            k.Type("\n");
            Assert.Equal(expected, k.Host.Document, $"{typed} を Enter で確定すると、見せた文字のまま");
        }
    }

    [Fact]
    public static void Fork_SteadyLanguage_EnglishWordsStayEnglish()
    {
        // 入力の頭からの英字・日本語の後ろの英単語は、設定が ON でも今までどおり英字
        foreach (var typed in new[] { "github", "ext", "amazon", "apigabug", "kyouhahub", "githubnipush", "ctrlkeitounoshortcut", "omoimasu.seeyouagain" })
        {
            var upstream = new Keyboard();
            upstream.Type(typed + "\n");
            var k = Steady();
            k.Type(typed + "\n");
            Assert.Equal(upstream.Host.Document, k.Host.Document, typed);
        }
    }

    [Fact]
    public static void Fork_SteadyLanguage_OffByDefault()
    {
        var k = new Keyboard();
        k.Type("kawar");
        Assert.True(k.Showing != "かわr", $"既定は本家どおり ({k.Showing})");
    }

    [Fact]
    public static void Fork_LiveConversionWaitsForWord_KeepsShortReadingsInKana()
    {
        var k = new Keyboard(live: true);
        k.Settings.LiveConversionWaitsForWord = true;
        k.Type("kan");
        Assert.Equal("かん", k.Showing, "4 文字より短い打ちかけの語はかなのまま (本家は 感)");
        k = new Keyboard(live: true);
        k.Settings.LiveConversionWaitsForWord = true;
        k.Type("kyou");
        Assert.Equal("きょう", k.Showing, "きょう は 3 文字なのでかなのまま");
        k.Type("ha");
        Assert.Equal("今日は", k.Showing, "4 文字になったら漢字");
        k = new Keyboard(live: true);
        k.Settings.LiveConversionWaitsForWord = true;
        k.Type("nihongo");
        Assert.Equal("日本語", k.Showing, "4 文字の語");
        k = new Keyboard(live: true);
        k.Settings.LiveConversionWaitsForWord = true;
        k.Type("kan ");
        Assert.Equal("感", k.Host.View?.Text, "Space の変換は今までどおり");
    }

    [Fact]
    public static void Fork_LiveConversionWaitsForWord_TrailingNDoesNotCount()
    {
        // kyoun の n は確定する形の ん で来るが数えない (今日ん と見せてから、次の音で きょうの に戻さない)
        var k = new Keyboard(live: true);
        k.Settings.LiveConversionWaitsForWord = true;
        k.Type("kyoun");
        Assert.Equal("きょうん", k.Showing);
    }
}
