# Verification for this repo. `just` lists recipes; `just check` runs them all.
# Nothing here changes the machine: install.sh and setup.sh do that.

set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list --unsorted

# build, lint, tests, then doctor — run before committing
check: build lint test doctor

# compile the guard hooks (the dotguard submodule) into agents/hooks/.bin/dotguard
build:
    [ -f dotguard/Cargo.toml ] || git submodule update --init dotguard
    ./dotguard/build.sh agents/hooks/.bin

# shellcheck every bash and sh script; clippy and rustfmt on dotguard
lint:
    shellcheck -S warning $(rg -l '^#!.*\b(ba)?sh\b' install.sh setup.sh doctor.sh bin agents/hooks agents/antigravity/hook test)
    cargo clippy --quiet --manifest-path dotguard/Cargo.toml --all-targets -- -D warnings
    cargo fmt --manifest-path dotguard/Cargo.toml --check

# dotguard's unit tests, the shell tests in test/, and the node tests in bin/
test: build
    #!/usr/bin/env bash
    set -uo pipefail
    fail=0
    cargo test --quiet --manifest-path dotguard/Cargo.toml >/dev/null 2>&1 && printf '  · dotguard unit tests\n' || { printf '  ! dotguard unit tests\n'; cargo test --quiet --manifest-path dotguard/Cargo.toml; fail=1; }
    for t in test/*.test.sh; do
      if out=$(bash "$t" 2>&1); then printf '  · %s\n' "$t"
      else printf '  ! %s\n%s\n' "$t" "$out"; fail=1; fi
    done
    node --test bin/*.test.mjs >/dev/null 2>&1 && printf '  · bin/*.test.mjs\n' || { printf '  ! bin/*.test.mjs\n'; node --test bin/*.test.mjs; fail=1; }
    exit $fail

# is this machine in the state the repo describes? read-only
doctor:
    ./doctor.sh
