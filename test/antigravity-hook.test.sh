#!/usr/bin/env bash
# Antigravity's hook adapter translates payloads to the shared guard and formatter.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/agents/antigravity/hook"
pass=0; fail=0

check_pre() {
  local want=$1 label=$2 payload=$3 out got decision
  out=$(echo "$payload" | "$HOOK" pre 2>&1); got=$?
  decision=$(printf '%s' "$out" | jq -r '.decision // empty' 2>/dev/null)
  if [ "$got" = 0 ] && [ "$decision" = "$want" ]; then
    pass=$((pass+1))
  else
    fail=$((fail+1))
    echo "FAIL $label: exit=$got decision='$decision' wanted='$want' out='$out'"
  fi
}

check_post() {
  local label=$1 payload=$2 out got
  out=$(echo "$payload" | "$HOOK" post 2>&1); got=$?
  if [ "$got" = 0 ] && [ "$out" = "{}" ]; then
    pass=$((pass+1))
  else
    fail=$((fail+1))
    echo "FAIL $label: exit=$got out='$out'"
  fi
}

ORG="Glacier""RIG"

check_pre "deny"  "push to main is denied"            '{"toolCall":{"name":"run_command","args":{"CommandLine":"git push origin main"}}}'
check_pre "deny"  "fork bomb is denied"               '{"toolCall":{"name":"run_command","args":{"CommandLine":":(){ :|:& };:"}}}'
check_pre "deny"  "org admin write is denied"         '{"toolCall":{"name":"run_command","args":{"CommandLine":"gh repo create '"$ORG"'/x"}}}'
check_pre "deny"  "github mcp merge is denied"        '{"toolCall":{"name":"mcp__github__merge_pull_request","args":{"owner":"'"$ORG"'","repo":"x","pullNumber":1}}}'
check_pre "deny"  "auth0 delete is denied"            '{"toolCall":{"name":"run_command","args":{"CommandLine":"auth0 apis delete abc"}}}'
check_pre "deny"  "edit_file on rules.json denied"    '{"toolCall":{"name":"edit_file","args":{"Path":"'"$ROOT"'/agents/hooks/rules.json"}}}'
check_pre "deny"  "replace_file_content rules.json"   '{"toolCall":{"name":"replace_file_content","args":{"TargetFile":"'"$ROOT"'/agents/hooks/rules.json"}}}'
check_pre "deny"  "relative path to rules.json"       '{"cwd":"'"$ROOT"'","toolCall":{"name":"write_to_file","args":{"TargetFile":"agents/hooks/rules.json"}}}'
check_pre "allow" "ordinary run_command allowed"      '{"toolCall":{"name":"run_command","args":{"CommandLine":"git status"}}}'
check_pre "allow" "ordinary edit_file allowed"        '{"toolCall":{"name":"edit_file","args":{"Path":"'"$ROOT"'/Brewfile"}}}'
check_pre "allow" "garbage payload allowed"           'not json'

check_post "post returns empty object"                '{"toolCall":{"name":"edit_file","args":{"Path":"/nonexistent/file.py"}}}'
check_post "post on errored tool returns empty obj"   '{"error":"exit status 1","toolCall":{"name":"write_file","args":{"Path":"/nonexistent/file.py"}}}'
check_post "post garbage returns empty object"        'not json'

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
