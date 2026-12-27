#!/usr/bin/env bash
# Feed commands to claude/scripts/block-dangerous-commands.sh and check which it blocks.
# Usage: scripts/tests/test-block-dangerous-commands.sh
set -euo pipefail

hook=$(cd "$(dirname "$0")/../.." && pwd -P)/claude/scripts/block-dangerous-commands.sh
failures=0

# expect <exit code> <command>
expect() {
  local status=0
  jq -n --arg c "$2" '{tool_input: {command: $c}}' | "$hook" >/dev/null 2>&1 || status=$?
  [[ $status == "$1" ]] || { echo "FAIL: exit $status, not $1: $2"; failures=$((failures + 1)); }
}

while IFS= read -r command; do expect 2 "$command"; done <<'BLOCKED'
rm -rf x
rm -f -r x
rm x -rf
rm --force --recursive x
r''m -rf x
ls && rm -rf x
find . -name '*.tmp' -delete
ls | xargs rm -r
git push --force
git push -f origin main
git push -uf origin main
git push origin +main
git -C . push --force
git reset --hard
git -C . reset --hard
git reset HEAD~1 --hard
git branch -D x
git -C "a b" branch -D x
git clean -fd
git -C . clean -fd
git clean -n; git clean -fd
sudo ls
chmod -R 777 x
dd if=a of=b
mkfs.ext4 x
shutdown -h now
BLOCKED
expect 2 $'ls\nrm -rf x'
expect 2 $'rm \\\n  -rf x'

while IFS= read -r command; do expect 0 "$command"; done <<'ALLOWED'
ls -r
rm x
rm -f x
rm x; ls -r
git push origin main
git push --force-with-lease
git reset --soft HEAD~1
git branch -d x
git clean -n
git clean -fdn
git clean -fd --dry-run
find . -name x
ALLOWED

status=0
echo 'not json' | "$hook" >/dev/null 2>&1 || status=$?
[[ $status == 2 ]] || { echo "FAIL: unreadable input is not blocked"; failures=$((failures + 1)); }

# Registered in managed-settings.json: mise bootstrap replaces arrays when it merges
# claude/settings.json, so a PreToolUse there would drop the hook Orca installs.
settings=$(dirname "$hook")/../managed-settings.json
jq -e 'any(.hooks.PreToolUse[]?; .matcher == "Bash" and
  any(.hooks[]; .type == "command" and .command == "~/.claude/scripts/block-dangerous-commands.sh"))' \
  "$settings" >/dev/null || { echo "FAIL: managed-settings.json does not register the hook"; failures=$((failures + 1)); }
jq -e '.hooks | has("PreToolUse") | not' "$(dirname "$hook")/../settings.json" >/dev/null ||
  { echo "FAIL: claude/settings.json has PreToolUse, which drops Orca's hook"; failures=$((failures + 1)); }

((failures == 0)) || { echo "$failures check(s) failed"; exit 1; }
echo "All checks passed"
