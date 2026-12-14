#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Meltype Contributors
#
# フォーク用: Meltype の設定・辞書・定型文を、GitHub の private リポジトリを通して別の PC (Mac・Windows) に持っていく。
# 設定 (config.json) はどの OS も同じ本体 (Core) が同じ形で読み書きするので、Mac と Windows の間でもそのまま運べる。
#   bash mac/settings-sync.sh push   この PC のものをリポジトリに上げる (リポジトリが無ければ private で作る)
#   bash mac/settings-sync.sh pull   この PC のものを、リポジトリの内容で置き換える (前のファイルは控えを残す)
# Windows では Git for Windows の Git Bash で実行する。
# リポジトリは環境変数 MELTYPE_SETTINGS_REPO (git の URL かパス)。無ければ GitHub の <gh のログイン名>/meltype-settings。
#
# Meltype 本体に通信の機能は足さず、送るのは git と gh だけにする (上流の方針: 打った内容を外へ送らない)。
# 学習データ (conversions.json・languages.json・phrases.txt など) は打った内容の履歴なので運ばない。
# state.json・keycount.json は PC ごとの状態なので運ばない。
set -euo pipefail

# 運ぶもの (データフォルダーからの相対パス)。dictionaries/ は、足した辞書・ローマ字の表・macOS の「ユーザ辞書」の .plist
# (.plist は Windows の Meltype も読む: src/Meltype.Core/Ime/MeltypeRuntime.cs)
FILES=(config.json userdict.txt snippets.json)
DIRECTORY=dictionaries
# pull しても、この PC の値を残す設定。ログはその PC で起きた不具合を調べるためのものなので、ほかの PC に合わせない
LOCAL_SETTINGS=(FileLog LogTypedText)
case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) windows=1 ;;
    *) windows="" ;;
esac
# Meltype と同じく、MELTYPE_DATA_DIR があればそこを使う (src/Meltype.Core/Config/AppPaths.cs。Windows の通常版は %LOCALAPPDATA%\Meltype)
if [[ -n "$windows" ]]; then
    DATA="$(cygpath -u "${MELTYPE_DATA_DIR:-$LOCALAPPDATA\\Meltype}")"
    APP="$(cygpath -u "$LOCALAPPDATA")/Programs/Meltype/Meltype.exe"
else
    DATA="${MELTYPE_DATA_DIR:-$HOME/Library/Application Support/Meltype}"
    APP="$HOME/Library/Input Methods/Meltype.app/Contents/MacOS/Meltype"
fi

usage() {
    echo "使い方: bash mac/settings-sync.sh push | pull" >&2
    exit 2
}
[[ $# -eq 1 && ( "$1" == push || "$1" == pull ) ]] || usage
command="$1"

# リポジトリを決める。GitHub の既定のリポジトリなら、名前 (owner/name) を github に入れる
github=""
if [[ -n "${MELTYPE_SETTINGS_REPO:-}" ]]; then
    repo="$MELTYPE_SETTINGS_REPO"
else
    command -v gh >/dev/null || { echo "gh (GitHub CLI) が要ります: brew install gh (Windows は winget install GitHub.cli) のあと gh auth login" >&2; exit 1; }
    github="$(gh api user --jq .login)/meltype-settings"
    repo="https://github.com/$github.git"
fi

# 認証は gh に任せる (キーチェーンに古いトークンがあっても使わないように、ほかの credential.helper は外す)。
# 認証の要らないパスのリポジトリでは呼ばれない
git_gh() { git -c credential.helper= -c 'credential.helper=!gh auth git-credential' "$@"; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# 使うのは main だけ。リポジトリの既定のブランチが main でなくても (git init --bare の既定は master)、main を取り出す。
# main が無ければ (空のリポジトリ)、空の main から始める
# 改行は変えずに運ぶ (Windows の Git の既定 core.autocrlf=true では、取り出すときに CRLF になる)
clone() {
    git_gh clone -q --no-checkout -c core.autocrlf=false "$repo" "$work/repo"
    if git -C "$work/repo" rev-parse -q --verify refs/remotes/origin/main >/dev/null; then
        git -C "$work/repo" checkout -q -B main refs/remotes/origin/main
    else
        git -C "$work/repo" symbolic-ref HEAD refs/heads/main
    fi
}

# 置き換えている途中のファイルを Meltype が読まないように、隣に書いてから入れ替える
copy_file() {
    cp -p "$1" "$2.sync-tmp"
    mv -f "$2.sync-tmp" "$2"
}

# old (前の config.json) の LOCAL_SETTINGS の値を、new (リポジトリから持ってきた config.json) に書き戻す。
# config.json は Meltype が 1 行に 1 つの項目で書き、一番上の項目は 2 文字下げなので、その行だけを書き換える
# (プロファイルの中の同じ名前の項目は下げ幅が違うので触らない)。new に無い項目は足さない (Meltype の既定のまま)
keep_local_settings() {
    local old="$1" new="$2" key value
    for key in "${LOCAL_SETTINGS[@]}"; do
        value="$(awk -v key="$key" '$0 ~ "^  \"" key "\": (true|false)" { value = ($0 ~ /: true/) ? "true" : "false"; print value; exit }' "$old")"
        [[ -n "$value" ]] || continue
        awk -v key="$key" -v value="$value" '$0 ~ "^  \"" key "\": (true|false)" { sub(/(true|false)/, value) } { print }' "$new" >"$new.local"
        mv -f "$new.local" "$new"
    done
}

# この PC の名前 (コミットに残す)。Windows の hostname は -s を知らないので付けない
machine_name() {
    if [[ -n "$windows" ]]; then hostname
    else scutil --get ComputerName 2>/dev/null || hostname -s; fi
}

has_any() {
    local base="$1" file
    for file in "${FILES[@]}"; do [[ -f "$base/$file" ]] && return 0; done
    [[ -d "$base/$DIRECTORY" ]]
}

if [[ "$command" == push ]]; then
    # 何も無いのに上げると、リポジトリのものを全部消してしまう (別の PC で取り違えたときなど)
    has_any "$DATA" || { echo "上げる設定がありません: $DATA" >&2; exit 1; }
    if [[ -n "$github" ]] && ! gh repo view "$github" >/dev/null 2>&1; then
        gh repo create "$github" --private --description "Meltype の設定 (H4Y4/Meltype の mac/settings-sync.sh)" >/dev/null
        echo "private リポジトリを作りました: $github"
    fi
    clone
    # この PC に無いものはリポジトリからも消す (pull した PC が、この PC と同じになるように)
    for file in "${FILES[@]}"; do
        rm -f "$work/repo/$file"
        [[ -f "$DATA/$file" ]] && cp -p "$DATA/$file" "$work/repo/$file"
    done
    rm -rf "${work:?}/repo/$DIRECTORY"
    [[ -d "$DATA/$DIRECTORY" ]] && cp -Rp "$DATA/$DIRECTORY" "$work/repo/$DIRECTORY"
    git -C "$work/repo" add -A
    if git -C "$work/repo" diff --cached --quiet; then
        echo "リポジトリと同じなので、上げるものはありません: $repo"
        exit 0
    fi
    # どの PC の・どの版の Meltype の設定かを、コミットに残す (取り違えたときに戻せるように)
    version="$("$APP" --version 2>/dev/null || echo "Meltype (版は不明)")"
    git -C "$work/repo" commit -q -m "$(machine_name) の設定 ($version)"
    git_gh -C "$work/repo" push -q origin HEAD:main
    echo "上げました: $repo"
    exit 0
fi

if [[ -n "$github" ]] && ! gh repo view "$github" >/dev/null 2>&1; then
    echo "リポジトリがありません: $github (持ってくる元の PC で、先に push してください)" >&2
    exit 1
fi
clone
has_any "$work/repo" || { echo "リポジトリに設定がありません: $repo (持ってくる元の PC で、先に push してください)" >&2; exit 1; }

mkdir -p "$DATA"
backup=""
if has_any "$DATA"; then
    # 同じ秒に 2 回 pull しても前の控えを上書きしないように、名前の後ろを毎回変える
    mkdir -p "$DATA/before-sync"
    backup="$(mktemp -d "$DATA/before-sync/$(date +%Y%m%d-%H%M%S)-XXXXXX")"
    for file in "${FILES[@]}"; do
        [[ -f "$DATA/$file" ]] && cp -p "$DATA/$file" "$backup/$file"
    done
    [[ -d "$DATA/$DIRECTORY" ]] && cp -Rp "$DATA/$DIRECTORY" "$backup/$DIRECTORY"
fi
# リポジトリに無いものは消す (元の PC と同じにする)。config.json は、この PC の値を残す設定 (LOCAL_SETTINGS) を書き戻してから入れ替える
for file in "${FILES[@]}"; do
    if [[ -f "$work/repo/$file" ]]; then
        cp -p "$work/repo/$file" "$work/$file"
        [[ "$file" == config.json && -n "$backup" && -f "$backup/config.json" ]] && keep_local_settings "$backup/config.json" "$work/$file"
        copy_file "$work/$file" "$DATA/$file"
    else
        rm -f "$DATA/$file"
    fi
done
rm -rf "${DATA:?}/$DIRECTORY"
[[ -d "$work/repo/$DIRECTORY" ]] && cp -Rp "$work/repo/$DIRECTORY" "$DATA/$DIRECTORY"

echo "この PC の設定・辞書・定型文を、リポジトリの内容にしました: $repo"
[[ -n "$backup" ]] && echo "前のファイルの控え: $backup"
# Windows の Meltype には、読み直しを知らせる仕組みが無い。設定 (config.json) は本体が更新時刻を見て読み直す (SettingsFile.CheckInterval)
if [[ -n "$windows" ]]; then
    echo "設定は数秒で読み直されます。ユーザー辞書・定型文・dictionaries の辞書は、Meltype を起動し直すと使われます (タスクトレイのアイコンから終了し、スタートメニューの Meltype で起動)。"
    exit 0
fi
# 動いている Meltype に、入力の本体を作り直して設定とユーザー辞書を読み直すように知らせる
# (入力メニューの「設定を読み込む…」と同じ通知。mac/Sources/MeltypeIME/InputController.swift)
if ! osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("MeltypeSettingsChanged", null, null, true)' >/dev/null; then
    echo "動いている Meltype に知らせられませんでした。設定は 1 秒ほどで読み直されます。ユーザー辞書は、新しく開いた入力欄から使われます。" >&2
fi
# dictionaries/ の .plist (macOS の「ユーザ辞書」) は入力欄を作るたびに読むので、今の通知で使われる。
# ほかの辞書・ローマ字の表は Meltype を起動したときにだけ読む (src/Meltype.Core/Composition/MeltypeSession.cs) ので、
# それが変わったときだけ起動し直すよう案内する
mkdir "$work/none"
old="$work/none"
new="$work/none"
[[ -n "$backup" && -d "$backup/$DIRECTORY" ]] && old="$backup/$DIRECTORY"
[[ -d "$DATA/$DIRECTORY" ]] && new="$DATA/$DIRECTORY"
if ! diff -rq -x '*.plist' "$old" "$new" >/dev/null; then
    echo "dictionaries の辞書は、Meltype を起動し直すと使われます (入力メニューで ABC を選んでから pkill -x Meltype。次にキーを打つと macOS が起動し直します)。"
fi
