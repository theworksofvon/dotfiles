#!/usr/bin/env bash
# format-on-write formats every edit in the user's own repos, and elsewhere
# only when the repo already configures the formatter.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/agents/hooks/format-on-write"
pass=0; fail=0

command -v ruff >/dev/null || { echo "SKIP: ruff is not installed"; exit 0; }

# Resolved, because macOS mktemp paths sit behind the /var symlink and the
# hook compares resolved paths.
SCRATCH=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$SCRATCH"' EXIT

UNFORMATTED='x=[1,2]'
FORMATTED='x = [1, 2]'

# check <want: formatted|unchanged> <label> <path to a .py file under SCRATCH>
check() {
  local want=$1 label=$2 file=$3 got expected
  mkdir -p "$(dirname "$file")"
  echo "$UNFORMATTED" >"$file"
  jq -nc --arg f "$file" '{tool_input:{file_path:$f}}' | HOME="$SCRATCH/home" "$HOOK" >/dev/null 2>&1
  got=$(cat "$file")
  if [ "$want" = formatted ]; then expected=$FORMATTED; else expected=$UNFORMATTED; fi
  if [ "$got" = "$expected" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $label: got '$got'"; fi
}

mkdir -p "$SCRATCH/home"

check formatted "personal repo, no config"   "$SCRATCH/home/src/theworksofvon/app/a.py"
check formatted "ek-labs repo, no config"    "$SCRATCH/home/src/ek-labs/app/a.py"
mkdir -p "$SCRATCH/home/src/costmine/plain/.git"
check unchanged "other repo, no config"      "$SCRATCH/home/src/costmine/plain/a.py"

mkdir -p "$SCRATCH/home/src/costmine/ruffed/.git"
touch "$SCRATCH/home/src/costmine/ruffed/ruff.toml"
check formatted "other repo with ruff.toml"  "$SCRATCH/home/src/costmine/ruffed/pkg/a.py"

mkdir -p "$SCRATCH/home/src/costmine/pyproj/.git"
printf '[project]\nname = "x"\n' >"$SCRATCH/home/src/costmine/pyproj/pyproject.toml"
check unchanged "pyproject without ruff"     "$SCRATCH/home/src/costmine/pyproj/a.py"
printf '[tool.ruff]\nline-length = 88\n' >>"$SCRATCH/home/src/costmine/pyproj/pyproject.toml"
check formatted "pyproject with [tool.ruff]" "$SCRATCH/home/src/costmine/pyproj/a.py"

# A config above the repo root belongs to another project.
mkdir -p "$SCRATCH/home/src/costmine/outer/inner/.git"
touch "$SCRATCH/home/src/costmine/outer/ruff.toml"
check unchanged "config above the repo root" "$SCRATCH/home/src/costmine/outer/inner/a.py"

# A path through a symlink into a personal repo counts as personal.
ln -s "$SCRATCH/home/src/theworksofvon/app" "$SCRATCH/home/link"
check formatted "symlink into personal repo" "$SCRATCH/home/link/b.py"

echo "format-on-write: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
