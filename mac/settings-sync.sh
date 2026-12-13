#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Meltype Contributors
#
# フォーク用: Meltype の設定・辞書・定型文を、GitHub の private リポジトリを通して別の Mac に持っていく。
#   bash mac/settings-sync.sh push   この Mac のものをリポジトリに上げる (リポジトリが無ければ private で作る)
#   bash mac/settings-sync.sh pull   この Mac のものを、リポジトリの内容で置き換える (前のファイルは控えを残す)
# リポジトリは環境変数 MELTYPE_SETTINGS_REPO (git の URL かパス)。無ければ GitHub の <gh のログイン名>/meltype-settings。
#
# Meltype 本体に通信の機能は足さず、送るのは git と gh だけにする (上流の方針: 打った内容を外へ送らない)。
# 学習データ (conversions.json・languages.json・phrases.txt など) は打った内容の履歴なので運ばない。
# state.json・keycount.json は Mac ごとの状態なので運ばない。
set -euo pipefail

# 運ぶもの (データフォルダーからの相対パス)。dictionaries/ は、足した辞書・ローマ字の表・macOS の「ユーザ辞書」の .plist
FILES=(config.json userdict.txt snippets.json)
DIRECTORY=dictionaries
# Meltype と同じく、MELTYPE_DATA_DIR があればそこを使う (src/Meltype.Core/Config/AppPaths.cs)
DATA="${MELTYPE_DATA_DIR:-$HOME/Library/Application Support/Meltype}"
APP="$HOME/Library/Input Methods/Meltype.app/Contents/MacOS/Meltype"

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
    command -v gh >/dev/null || { echo "gh (GitHub CLI) が要ります: brew install gh のあと gh auth login" >&2; exit 1; }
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
clone() {
    git_gh clone -q --no-checkout "$repo" "$work/repo"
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

has_any() {
    local base="$1" file
    for file in "${FILES[@]}"; do [[ -f "$base/$file" ]] && return 0; done
    [[ -d "$base/$DIRECTORY" ]]
}

if [[ "$command" == push ]]; then
    # 何も無いのに上げると、リポジトリのものを全部消してしまう (別の Mac で取り違えたときなど)
    has_any "$DATA" || { echo "上げる設定がありません: $DATA" >&2; exit 1; }
    if [[ -n "$github" ]] && ! gh repo view "$github" >/dev/null 2>&1; then
        gh repo create "$github" --private --description "Meltype の設定 (H4Y4/Meltype の mac/settings-sync.sh)" >/dev/null
        echo "private リポジトリを作りました: $github"
    fi
    clone
    # この Mac に無いものはリポジトリからも消す (pull した Mac が、この Mac と同じになるように)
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
    # どの Mac の・どの版の Meltype の設定かを、コミットに残す (取り違えたときに戻せるように)
    version="$("$APP" --version 2>/dev/null || echo "Meltype (版は不明)")"
    git -C "$work/repo" commit -q -m "$(scutil --get ComputerName 2>/dev/null || hostname -s) の設定 ($version)"
    git_gh -C "$work/repo" push -q origin HEAD:main
    echo "上げました: $repo"
    exit 0
fi

if [[ -n "$github" ]] && ! gh repo view "$github" >/dev/null 2>&1; then
    echo "リポジトリがありません: $github (持ってくる元の Mac で、先に push してください)" >&2
    exit 1
fi
clone
has_any "$work/repo" || { echo "リポジトリに設定がありません: $repo (持ってくる元の Mac で、先に push してください)" >&2; exit 1; }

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
# リポジトリに無いものは消す (元の Mac と同じにする)
for file in "${FILES[@]}"; do
    if [[ -f "$work/repo/$file" ]]; then copy_file "$work/repo/$file" "$DATA/$file"
    else rm -f "$DATA/$file"; fi
done
rm -rf "${DATA:?}/$DIRECTORY"
[[ -d "$work/repo/$DIRECTORY" ]] && cp -Rp "$work/repo/$DIRECTORY" "$DATA/$DIRECTORY"

echo "この Mac の設定・辞書・定型文を、リポジトリの内容にしました: $repo"
[[ -n "$backup" ]] && echo "前のファイルの控え: $backup"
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
