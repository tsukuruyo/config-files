#!/bin/bash
# PreToolUse hook that blocks dangerous commands passed to the Bash tool.
# Quotes and backslashes are removed before matching, so simple disguises such as
# 'r''m' -rf, "su""do" or r\m are caught too.
# Exits 2 with a message on stderr on a match, and 0 otherwise.
#
# Known limits (not detected):
# - indirect execution through another language, such as bash -c "..." or python -c "..."
# - commands built by shell expansion, such as $IFS or $() (e.g. rm${IFS}-rf)
# - renaming through an alias or PATH
# - chmod in symbolic mode (a+w etc.); only the numeric mode 777 is covered
# - options after a quoted ; & or |, which is taken as the end of the command
# - git settings that change what a later command does, apart from the two checked below
# Text inside quotes, as in echo "rm -rf", is blocked by mistake (accepted).
input=$(cat)
if ! command=$(echo "$input" | jq -r '.tool_input.command // ""' 2>/dev/null); then
    echo "BLOCKED: hook 入力 JSON のパースに失敗しました。" >&2
    exit 2
fi

# macOS finds commands whatever their case, so RM is rm; options stay as written. What
# follows the name is not matched: consuming that character would hide the next name, as
# in RM;RM.
lower=''
for name in rm find xargs git sudo chmod dd mkfs shutdown reboot halt poweroff; do
    lower+="s/(^|[^[:alnum:]_-])$name/\\1$name/gI;"
done

# One command per line, since grep matches line by line: turn r''m, "r"m and r\m into rm,
# drop the & and | of redirects and put spaces around them, then split at ; & and |.
# A backslash-newline joins two lines, but not in a comment or after another backslash,
# so check the command both joined and apart.
joined=${command//$'\\\n'/}
apart=${command//$'\\\n'/ }
normalized=$(printf '%s\n%s' "$joined" "$apart" | tr -d "'\"\\\\" |
    sed -E 's/[0-9]*>&[0-9-]+//g; s/&>/>/g; s/>[&|]/>/g; s/[<>]+/ & /g; '"$lower" | tr ';&|' '\n')

# With clean.requireForce off, git clean deletes without -f, and remote.<name>.mirror makes
# git push act like --mirror. git ignores the case of these keys.
if echo "$normalized" | grep -qiE 'requireforce|remote\.[^[:space:]]+\.mirror'; then
    echo "BLOCKED [git の設定]: clean.requireForce と remote.<name>.mirror は、-f や --mirror と同じ結果になるため禁止です。必要なら人間に依頼してください。" >&2
    exit 2
fi

names=(
    "rm 再帰削除"
    "find -delete"
    "xargs rm 再帰削除"
    "git force push"
    "git reset --hard"
    "git clean 強制削除"
    "git branch -D"
    "sudo"
    "chmod 777"
    "dd 書き込み"
    "mkfs"
    "システム停止/再起動"
)

patterns=(
    '(^|[^[:alnum:]_])rm[[:space:]](.*[[:space:]])?(-[a-zA-Z]*[rR][a-zA-Z]*|--r)'
    '(^|[^[:alnum:]_])find[[:space:]].*-delete($|[^[:alnum:]_-])'
    '(^|[^[:alnum:]_])xargs[[:space:]].*rm[[:space:]]+(-[a-zA-Z]*[rR][a-zA-Z]*|--r)'
    '(^|[^[:alnum:]_])git[[:space:]](.*[[:space:]])?push[[:space:]](.*[[:space:]])?(--force([^-]|$)|--m|-[a-zA-Z0-9]*f[a-zA-Z0-9]*($|[^[:alnum:]_-])|[+][^[:space:]])'
    '(^|[^[:alnum:]_])git[[:space:]](.*[[:space:]])?reset[[:space:]](.*[[:space:]])?--h(a|($|[^[:alnum:]_-]))'
    '(^|[^[:alnum:]_])git[[:space:]](.*[[:space:]])?clean[[:space:]](.*[[:space:]])?(-[a-zA-Z]*f|--f)'
    '(^|[^[:alnum:]_])git[[:space:]](.*[[:space:]])?branch[[:space:]](.*[[:space:]])?(-[a-zA-Z]*D[a-zA-Z]*($|[^[:alnum:]_-])|-[a-zA-Z]*(d[a-zA-Z]*f|f[a-zA-Z]*d)|(-[a-zA-Z]*d[a-zA-Z]*|--d[a-z]*)[[:space:]](.*[[:space:]])?(-[a-zA-Z]*f[a-zA-Z]*|--forc[a-z]*)($|[^[:alnum:]_-])|(-[a-zA-Z]*f[a-zA-Z]*|--forc[a-z]*)[[:space:]](.*[[:space:]])?(-[a-zA-Z]*d[a-zA-Z]*|--d[a-z]*)($|[^[:alnum:]_-]))'
    '(^|[^[:alnum:]_])sudo([[:space:]]|$)'
    '(^|[^[:alnum:]_])chmod[[:space:]].*777'
    '(^|[^[:alnum:]_])dd[[:space:]].*of='
    '(^|[^[:alnum:]_])mkfs(\.|[[:space:]])'
    '(^|[^[:alnum:]_])(shutdown|reboot|halt|poweroff)([[:space:]]|$)'
)

messages=(
    "rm の再帰削除 (-r/-R/-rf/--recursive) は禁止です。削除対象を明示するか、対話的に確認してください。"
    "find -delete は禁止です。一括削除を伴うため、削除対象を確認した上で個別に rm してください。"
    "xargs 経由の rm 再帰削除 (-r/-R/-rf/--recursive) は禁止です。削除対象を明示するか、対話的に確認してください。"
    "git push --force / -f / --mirror / +<ref> は禁止です。必要なら --force-with-lease を使ってください。"
    "git reset --hard は禁止です。コミット履歴の破壊を伴うため事前に人間に確認してください。"
    "git clean -f / --force は、-n と一緒でも禁止です。-f を付けずに -n で対象を確かめ、削除は人間に依頼してください。"
    "git branch -D (強制削除) は禁止です。-d を使うか人間に確認してください。"
    "sudo は禁止です。権限昇格が必要な操作は人間に依頼してください。"
    "chmod 777 系は禁止です。最小権限の原則に従って必要な権限のみ付与してください。"
    "dd の書き込み (of=) は禁止です。ディスク破壊のリスクがあります。"
    "mkfs は禁止です。ファイルシステム初期化はディスク破壊のリスクがあります。"
    "shutdown / reboot / halt / poweroff は禁止です。再起動が必要なら人間に依頼してください。"
)

# A missing entry would pair a rule with the wrong message.
if [ "${#names[@]}" -ne "${#patterns[@]}" ] || [ "${#patterns[@]}" -ne "${#messages[@]}" ]; then
    echo "BLOCKED: block-dangerous-commands.sh の rule 配列の要素数が不整合です。" >&2
    exit 2
fi

for i in "${!patterns[@]}"; do
    if echo "$normalized" | grep -qE "${patterns[$i]}"; then
        echo "BLOCKED [${names[$i]}]: ${messages[$i]}" >&2
        exit 2
    fi
done

exit 0
