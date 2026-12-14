// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Meltype Contributors

using Meltype.Conversion;
using Meltype.Input;

namespace Meltype.Composition;

/// <summary>入力中の Ctrl + キーの割り当て (組み込み・ATOK 風・macOS 風・設定「Control キーの割り当て」)。</summary>
internal static class ControlShortcuts
{
    /// <summary>
    /// 変換ボックスに入力中の Ctrl + キー。割り当てのあるキーは読み替えたキーを返す (Ctrl+U/I/O/P はかな・英字の切り替え、Ctrl+H は BackSpace)。
    /// その場で処理した (文節の長さを変えた・確定した・確定してアプリに通した) なら null。
    /// </summary>
    internal static int? Translate(CompositionState state, CompositionScene.WithInput withInput, CompositionEnv env, KeyPress key)
    {
        var vk = key.Vk;
        var converting = withInput as CompositionScene.Converting;
        var mac = env.Settings.ControlKeys == Config.ControlKeyLayout.Mac ? MacControlShortcut(vk) ?? MacControlSymbol(key) : null;
        // 矢印・ページ送りに読み替えるのは、その操作を使い切るときだけ (fork)。英字だけを打っている途中の ↑↓←→ と、変換していないときのページ送りは
        // 使い道が無く、読み替えると ↓ だけがアプリに届く。割り当てなしと同じく、確定して Ctrl とキーをアプリへ送る
        if (mac is { } target && !MacShortcutUsable(target, converting, withInput, env))
        {
            CompositionCommit.Commit(state, withInput, env);
            KeyStrokes.PassKey(state, env);
            return null;
        }
        // 設定「Control キーの割り当て」が ATOK 風: Ctrl + K / L で文節の長さを変える。変換中だけ (Shift + ← → と同じ。issue #599)
        if (converting is not null && env.Settings.ControlKeys == Config.ControlKeyLayout.Atok && vk is 'K' or 'L')
        {
            CompositionLifecycle.Update(state, converting, ClauseResize.Resize(converting.Input, converting.Conversion, env, vk == 'L' ? +1 : -1));
            return null;
        }
        // 設定「Control キーの割り当て」: 組み込みの割り当てより先に見る (issue #63・#209)
        if (BoundControlKey(env, vk) is { } bound)
        {
            vk = bound switch
            {
                ControlKeyTarget.Key keyTarget => keyTarget.Vk,
                ControlKeyTarget.HalfWidth => HalfWidthKey(withInput, env),
                _ => throw new System.Diagnostics.UnreachableException(),
            };
        }
        // 設定「Control キーの割り当て」が macOS 風: 組み込みの Ctrl+U/I/O/P/H より先に見る (issue #643)
        else if (mac is { } macKey)
        {
            if (macKey is ResizeExtend or ResizeShrink)
            {
                if (converting is not null) CompositionLifecycle.Update(state, converting, ClauseResize.Resize(converting.Input, converting.Conversion, env, macKey == ResizeExtend ? +1 : -1));
                return null;
            }
            vk = macKey;
        }
        else if (ControlShortcut(vk) is { } function)
        {
            // Ctrl+U/I/O/P: F6/F7/F10/F9 と同じ (ATOK と同じ割り当て。続けて押すと大文字・小文字も切り替わる)。Ctrl+H は BackSpace。
            vk = function;
        }
        else if (vk == VirtualKeys.Return)
        {
            // 変換中の Ctrl+Enter (送信のショートカット) は確定だけを行う。キーはアプリへ渡さない。
            // 渡すと、アプリが確定を反映する前に送信してしまい、確定した文字が欠けた内容が送られる
            // (X のリプライで「田所工事」と「田所工事だよ」が二重に投稿された)。日本語 IME の通例どおり、
            // 変換中の Enter は確定、送信は次の Enter にする。
            CompositionCommit.Commit(state, withInput, env);
            return null;
        }
        else
        {
            // ほかのショートカット (Ctrl+C・Ctrl+Z …) は、確定してから Ctrl と一緒にアプリへ送る。
            CompositionCommit.Commit(state, withInput, env);
            KeyStrokes.PassKey(state, env);
            return null;
        }
        return vk;
    }

    private const int ResizeExtend = 0x7FFF0001, ResizeShrink = 0x7FFF0002;

    /// <summary>
    /// 設定「Control キーの割り当て」が macOS 風のときの割り当て。J K L = ひらがな / カタカナ / 全角英字、H D = 1 文字消す、
    /// N P = 次 / 前の候補、B F A E = カーソル移動、O I = 文節を伸ばす / 縮める。
    /// fork: W = 文節を伸ばす、V R = 候補の次 / 前のページ、M = 確定 (Emacs の Ctrl+M。割り当てが無いと、確定してから Ctrl+M をアプリに送るので、
    /// Ctrl+M を Enter にしているアプリやキー割り当てのソフトでは改行まで入っていた)。
    /// </summary>
    private static int? MacControlShortcut(int vk) => vk switch
    {
        'J' => VirtualKeys.F6,
        'K' => VirtualKeys.F7,
        'L' => VirtualKeys.F9,
        'H' => VirtualKeys.Back,
        'D' => 0x2E,
        'N' => VirtualKeys.Down,
        'P' => VirtualKeys.Up,
        'B' => VirtualKeys.Left,
        'F' => VirtualKeys.Right,
        'A' => 0x24,
        'E' => 0x23,
        'O' => ResizeExtend,
        'I' => ResizeShrink,
        'W' => ResizeExtend,
        'V' => VirtualKeys.PageDown,
        'R' => VirtualKeys.PageUp,
        'M' => VirtualKeys.Return,
        _ => null,
    };

    /// <summary>
    /// fork: macOS 風の記号キー。Ctrl+; ・Ctrl+: ・Ctrl+' はローマ字 (半角英字) にする (F10)。配列で仮想キーが違う (; は US が 0xBA・JIS が 0xBB) ので、
    /// キーが入力する文字で選ぶ。: は Shift を押さずに打つキー (JIS 配列) だけで、US 配列の Ctrl+Shift+; ・Ctrl+Shift+' は割り当てない
    /// (英数への切り替えのキーとして Mac の IME が使う)。
    /// </summary>
    private static int? MacControlSymbol(KeyPress key) =>
        VirtualKeys.IsLetter(key.Vk) || key.Shift ? null : key.Ch is ';' or ':' or '\'' ? VirtualKeys.F10 : null;

    /// <summary>fork: macOS 風の割り当てを、今の入力で使い切れるか。矢印は変換中か かなの入力中だけ、ページ送りは変換中だけ。</summary>
    private static bool MacShortcutUsable(int target, CompositionScene.Converting? converting, CompositionScene.WithInput withInput, CompositionEnv env) => target switch
    {
        VirtualKeys.PageUp or VirtualKeys.PageDown => converting is not null,
        VirtualKeys.Up or VirtualKeys.Down or VirtualKeys.Left or VirtualKeys.Right =>
            converting is not null || !TypedText.Of(withInput.Input.Text, env).IsAlphanumeric(),
        _ => true,
    };

    private static int HalfWidthKey(CompositionScene.WithInput scene, CompositionEnv env)
    {
        var shown = scene is CompositionScene.Converting { Conversion.SelectedClause: var selected }
            ? selected.Text : LiveConversion.CurrentDisplay(scene.Input.Text, env, final: false);
        // 半角カタカナにある記号 (。「」、・) もかなとして見る。見ないと、句読点を含むかな (そうですね。) が半角英数 (soudesune.) になる
        return shown.Length > 0 && shown.All(c => Libraries.Chars.KanaChars.IsHiraganaOrLongMark(c) ||
            Libraries.Chars.KanaChars.IsKatakana(c) || c is '。' or '「' or '」' or '、' or '・' or >= '｡' and <= 'ﾟ') ? VirtualKeys.F8 : VirtualKeys.F10;
    }

    /// <summary>設定「Control キーの割り当て」(T=F6;Y=F7 …) で、Control + vk に割り当てた働き。無ければ null。</summary>
    private static ControlKeyTarget? BoundControlKey(CompositionEnv env, int vk)
    {
        var text = env.Settings.ControlKeyBindings;
        if (string.IsNullOrWhiteSpace(text)) return null;
        return ControlKeyBindingParser.Parse(text).TryGetValue(vk, out var key) ? key : null;
    }

    /// <summary>
    /// 入力中に Ctrl と一緒に押すと、変換ボックスで使うキー (設定「Control キーの割り当て」による。HandleKey の Ctrl の処理と同じ順に見る)。
    /// 入力していなければ空。ほかの Ctrl のキーは、確定してアプリへ送る。
    /// </summary>
    internal static IReadOnlyList<int> ComposingControlKeys(CompositionState state, CompositionEnv env)
    {
        if (state.Scene is not CompositionScene.WithInput) return [];
        // Ctrl+Enter は本体で確定し、チャットの送信キーをアプリに渡さない (#1618)。
        var keys = new HashSet<int> { VirtualKeys.Return };
        if (CompositionLifecycle.IsConverting(state) && env.Settings.ControlKeys == Config.ControlKeyLayout.Atok) keys.UnionWith(['K', 'L']);
        if (!string.IsNullOrWhiteSpace(env.Settings.ControlKeyBindings)) keys.UnionWith(ControlKeyBindingParser.Parse(env.Settings.ControlKeyBindings).Keys);
        for (var vk = 'A'; vk <= 'Z'; vk++)
        {
            if ((env.Settings.ControlKeys == Config.ControlKeyLayout.Mac ? MacControlShortcut(vk) : null) is not null || ControlShortcut(vk) is not null) keys.Add(vk);
        }
        // fork: macOS 風の記号キー (MacControlSymbol の ; : ')。Meltype IME はこの一覧に無い Ctrl のキーを、確定してアプリへ送るので、
        // 載せないと Ctrl+; が本体に届かない。どのキーが ; : ' かは配列で違う (US は ; が 0xBA・' が 0xDE、JIS は ; が 0xBB・: が 0xBA) ので、3 つとも載せる。
        // 割り当ての無い記号 (US の =・JIS の ^) は、Translate が確定してアプリへ送るので、載せないときと同じになる
        if (env.Settings.ControlKeys == Config.ControlKeyLayout.Mac) keys.UnionWith([VirtualKeys.Oem1, VirtualKeys.OemPlus, VirtualKeys.Oem7]);
        return [.. keys.Order()];
    }

    /// <summary>入力中の Ctrl+英字で、ほかのキーと同じ働きをするもの (U ひらがな / I カタカナ / O 半角英数 / P 全角英数 / H BackSpace)。</summary>
    private static int? ControlShortcut(int vk) => vk switch
    {
        'U' => VirtualKeys.F6,
        'I' => VirtualKeys.F7,
        'O' => VirtualKeys.F10,
        'P' => VirtualKeys.F9,
        // Ctrl+H は BackSpace (Microsoft IME と同じ。ホームポジションのまま消せる: issue #150)
        'H' => VirtualKeys.Back,
        _ => null,
    };
}
