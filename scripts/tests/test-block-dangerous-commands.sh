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
rm &>>log -rf x
rm >|log -rf x
rm $(cat list) -rf
rm ${x} -rf
rm --recurs x
(find . -delete)
echo `find . -delete`
(git push -f)
(git branch -D)
git branch -Dr origin/x
git branch -d -f x
git branch -df x
git branch --force --delete x
git reset --har
git clean --forc
git clean -f -e -n
git clean -fen
git clean -f -- -n
git clean -f # -n
git clean -n --no-dry-run -f
git clean -f --exclude -n
git clean -f x-n
rm>/dev/null -rf x
sudo</dev/null ls
git clean -fd > -n
git clean -fd >| -n
git clean -fd >& -n
git clean -fd . \>| echo -n
git reset --h
git push -4f
git push -f4
RM -rf x
/bin/Rm -rf x
Git reset --hard
SUDO ls
RM;RM -rf x
git push --mirror origin
git push origin --mi
git -c clean.requireForce=false clean -dx
git config Clean.RequireForce false; git clean -dx
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=clean.requireForce GIT_CONFIG_VALUE_0=false git clean -dx
printf '[clean]\n\trequireForce = false\n' >> .git/config; git clean -dx
git -c clean.requireForce=false clean -dx "x -n" .
git -c clean.requireForce=false clean -dn
git -c remote.origin.mirror=true push
git config Remote.origin.Mirror true; git push origin
git clean -fdx "x -n" .
git clean -fdn
git clean -f -d -n x
git clean -fd --dry-run
BLOCKED
expect 2 $'ls\nrm -rf x'
expect 2 $'rm \\\n  -rf x'
expect 2 $'r\\\nm -rf x'
expect 2 $'# x\\\nrm -rf y'
expect 2 $'echo a\\\\\nrm -rf y'
expect 2 $'git reset --ha\\\nrd'

while IFS= read -r command; do expect 0 "$command"; done <<'ALLOWED'
ls -r
rm x
rm -f x
rm x; ls -r
git push origin main
git push --force-with-lease
git reset --soft HEAD~1
git reset --help
git push -4 origin main 2>&1
git branch -d x
git branch -d fix-f
git branch -f x HEAD
git push origin fix-f
git clean -n
git clean -dn
git clean -d --dry-run x
git remote -v
git commit -m 'Clean up --format'
find . -name x
ALLOWED

status=0
echo 'not json' | "$hook" >/dev/null 2>&1 || status=$?
[[ $status == 2 ]] || { echo "FAIL: unreadable input is not blocked"; failures=$((failures + 1)); }

# Registered in managed-settings.json: mise bootstrap replaces arrays when it merges
# claude/settings.json, so a PreToolUse there would drop the hook Orca installs.
settings=$(dirname "$hook")/../managed-settings.json
jq -e 'any(.hooks.PreToolUse[]?; .matcher == "Bash" and
  any(.hooks[]; .type == "command" and .command == "\"/Library/Application Support/ClaudeCode/scripts/block-dangerous-commands.sh\""))' \
  "$settings" >/dev/null || { echo "FAIL: managed-settings.json does not register the hook"; failures=$((failures + 1)); }
jq -e '.hooks | has("PreToolUse") | not' "$(dirname "$hook")/../settings.json" >/dev/null ||
  { echo "FAIL: claude/settings.json has PreToolUse, which drops Orca's hook"; failures=$((failures + 1)); }

# Codex runs the same copy. features.hooks is set here so that ~/.codex/config.toml cannot turn hooks off.
python3 -I - "$(dirname "$hook")/../../codex/requirements.toml" <<'PY' ||
import sys, tomllib
r = tomllib.load(open(sys.argv[1], "rb"))
command = '"/Library/Application Support/ClaudeCode/scripts/block-dangerous-commands.sh"'
assert r.get("features", {}).get("hooks") is True, "features.hooks is not set"
assert any(g.get("matcher") == "^Bash$" and {"type": "command", "command": command} in g["hooks"]
           for g in r.get("hooks", {}).get("PreToolUse", [])), "the hook is not registered"
PY
  { echo "FAIL: codex/requirements.toml does not register the hook"; failures=$((failures + 1)); }

# The hook runs from a copy owned by root, which Claude Code and Codex cannot edit.
make -s -C "$(dirname "$hook")/../.." -n install-etc |
  grep -xF 'sudo install -m 755 -o root -g wheel claude/scripts/block-dangerous-commands.sh "/Library/Application Support/ClaudeCode/scripts/block-dangerous-commands.sh"' >/dev/null ||
  { echo "FAIL: make install-etc does not install the hook as root"; failures=$((failures + 1)); }

((failures == 0)) || { echo "$failures check(s) failed"; exit 1; }
echo "All checks passed"
