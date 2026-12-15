#!/usr/bin/env bash
# Bootstrap a machine from zero: install prerequisites, then symlink configs.
#
# Idempotent — every step checks before acting, so re-running is a no-op that
# just reports what's already in place. Safe to run on a fresh machine or an
# existing one.
#
#   ./setup.sh              install prerequisites, then link configs
#   ./setup.sh --no-install only link configs (skip package installation)
#   ./setup.sh --dry-run    print what would happen, change nothing
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRY_RUN=false
DO_INSTALL=true

for arg in "$@"; do
  case "$arg" in
    --dry-run)    DRY_RUN=true ;;
    --no-install) DO_INSTALL=false ;;
    -h|--help)    sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

# ── output helpers ────────────────────────────────
bold=$(tput bold 2>/dev/null || true); dim=$(tput dim 2>/dev/null || true)
reset=$(tput sgr0 2>/dev/null || true)
step() { echo "${bold}==>${reset} $*"; }
ok()   { echo "  ${dim}·${reset} $*"; }
act()  { echo "  ${bold}+${reset} $*"; }
warn() { echo "  ${bold}!${reset} $*" >&2; }

have() { command -v "$1" >/dev/null 2>&1; }
run() {
  if $DRY_RUN; then echo "  ${dim}would run:${reset} $*"; else "$@"; fi
}

# ── platform detection ────────────────────────────
OS="$(uname -s)"
ARCH="$(uname -m)"
case "$OS" in
  Darwin) IS_MAC=true ;;
  Linux)  IS_MAC=false ;;
  *) echo "Unsupported OS: $OS" >&2; exit 1 ;;
esac

if $IS_MAC; then
  [ "$ARCH" = "arm64" ] && BREW_PREFIX=/opt/homebrew || BREW_PREFIX=/usr/local
else
  BREW_PREFIX=/home/linuxbrew/.linuxbrew
fi

step "Platform: $OS/$ARCH (brew prefix: $BREW_PREFIX)"

# The repo can live anywhere: install.sh links ~/.dotfiles to it, and configs
# reference that stable path rather than a hardcoded location.
step "Repo: $DOTFILES"

# ── prerequisites ─────────────────────────────────
if $DO_INSTALL; then
  step "Homebrew"
  if have brew; then
    ok "already installed ($(brew --version | head -1))"
  else
    act "installing Homebrew"
    run /bin/bash -c \
      "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
  # Make brew available to the rest of this script even on a fresh install.
  [ -x "$BREW_PREFIX/bin/brew" ] && eval "$("$BREW_PREFIX/bin/brew" shellenv)"

  # Packages live in ./Brewfile, not in this script — adding one is a one-line
  # edit there. `brew bundle` is itself idempotent: it skips what's installed.
  step "Packages (Brewfile)"
  if have brew; then
    # An app dragged to /Applications isn't known to Homebrew, so `brew bundle`
    # would try to install over it and fail. Hand ownership to brew instead.
    if $IS_MAC; then
      while read -r cask; do
        [ -n "$cask" ] || continue
        brew list --cask "$cask" >/dev/null 2>&1 && continue
        for app in /Applications/*.app; do
          name=$(basename "$app" .app)
          if [ "$(echo "$name" | tr '[:upper:]' '[:lower:]')" = "$cask" ]; then
            act "adopting existing $name.app into Homebrew"
            run brew install --cask --adopt "$cask"
            break
          fi
        done
      done < <(grep '^cask "' "$DOTFILES/Brewfile" | sed 's/^cask "\([^"]*\)".*/\1/')
    fi

    if $DRY_RUN; then
      brew bundle check --file="$DOTFILES/Brewfile" --verbose 2>&1 | sed 's/^/  /' || true
    else
      brew bundle --file="$DOTFILES/Brewfile" --no-upgrade
    fi
  else
    warn "brew unavailable — skipping packages"
  fi

  step "oh-my-zsh"
  if [ -d "$HOME/.oh-my-zsh" ]; then
    ok "already installed"
  else
    act "installing oh-my-zsh"
    run sh -c \
      "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" \
      "" --unattended
  fi
else
  step "Skipping prerequisite installation (--no-install)"
fi

# ── link configs ──────────────────────────────────
step "Linking configs"
if $DRY_RUN; then
  "$DOTFILES/install.sh" --dry-run
else
  "$DOTFILES/install.sh"
fi

# ── mise-managed tools ────────────────────────────
# Runs after linking, since mise reads the config we just symlinked.
step "mise tools (prettier, sqlfluff, cswap)"
if have mise; then
  run mise install
  $DRY_RUN || ok "installed per mise/config.toml"
else
  warn "mise not found — skipping. Re-run setup.sh after installing it."
fi

# ── guard hooks ───────────────────────────────────
# The pre-tool guards every agent runs are a Rust binary, from the dotguard
# submodule (theworksofvon/dotguard, shared with the Linux repo). Until it's
# built, the hook launcher blocks every agent tool call, so this runs even
# with --no-install when cargo is already present.
step "Guard hooks (dotguard)"
# submodule.recurse: `git pull` here also moves dotguard to the commit this
# repo records, so the source never lags the pointer.
if [ "$(git -C "$DOTFILES" config --get submodule.recurse)" != true ]; then
  act "setting submodule.recurse in this repo"
  run git -C "$DOTFILES" config submodule.recurse true
fi
if [ -f "$DOTFILES/dotguard/Cargo.toml" ]; then
  ok "dotguard submodule checked out"
else
  act "checking out the dotguard submodule"
  run git -C "$DOTFILES" submodule update --init dotguard
fi
cargo_bin="$(command -v cargo || echo "$HOME/.cargo/bin/cargo")"
if [ ! -x "$cargo_bin" ] && $DO_INSTALL; then
  act "installing Rust with rustup"
  if $DRY_RUN; then
    echo "  ${dim}would run:${reset} curl https://sh.rustup.rs | sh -s -- -y --no-modify-path"
  else
    # --no-modify-path: zshrc already puts ~/.cargo/bin on PATH.
    curl -fsSL https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile default
  fi
fi
if [ -x "$cargo_bin" ] || $DRY_RUN; then
  act "building agents/hooks/.bin/dotguard"
  run "$DOTFILES/dotguard/build.sh" "$DOTFILES/agents/hooks/.bin"
else
  warn "cargo not found — agent tool calls stay blocked until: just build"
fi

# ── optional agents ───────────────────────────────
# opencode is supported but not installed by default — install.sh configures it
# only if it's already present. To opt in:
#   curl -fsSL https://opencode.ai/install | bash && ./install.sh
step "opencode (optional)"
if have opencode || [ -x "$HOME/.opencode/bin/opencode" ]; then
  ok "installed — install.sh will configure it"
else
  ok "not installed; see the comment above to enable"
fi

# ── git identity ──────────────────────────────────
# Untracked, so a fresh clone has no name until one is set. Ask rather than
# leave placeholder values that would silently author commits as "Your Name".
step "Git identity"
if [ -n "$(git config --get user.email 2>/dev/null)" ] &&
   [ "$(git config --get user.email)" != "you@example.com" ]; then
  ok "$(git config --get user.name) <$(git config --get user.email)>"
elif $DRY_RUN; then
  ok "would prompt for name and email"
elif [ -t 0 ]; then
  read -r -p "  Your name:  " _name
  read -r -p "  Your email: " _email
  if [ -n "$_name" ] && [ -n "$_email" ]; then
    printf '# Personal identity — untracked.\n[user]\n\tname = %s\n\temail = %s\n' \
      "$_name" "$_email" > "$HOME/.gitconfig.local"
    act "wrote ~/.gitconfig.local"
  fi
  unset _name _email
else
  warn "set your name and email in ~/.gitconfig.local"
fi

step "ruff (Python formatting)"
if have ruff; then
  ok "already installed ($(ruff --version))"
elif have mise; then
  act "installing ruff via mise"
  run mise use -g "pipx:ruff@latest"
else
  warn "skipped — needs mise or 'brew install ruff'"
fi

# ── done ──────────────────────────────────────────
echo
if $DRY_RUN; then
  step "Dry run complete — nothing was changed."
else
  step "Setup complete."
  cat <<'EOF'

  Restart your terminal, then verify:
    starship prompt          # should show the Claude usage meter
    mise ls                  # prettier, sqlfluff, ruff, cswap
    prompt-style mission     # switch prompts

  Anything already present was left alone — re-run this script any time.
EOF
fi
