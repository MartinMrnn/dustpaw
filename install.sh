#!/bin/bash
# Installs Dustpaw and Mole in your home folder, or updates them. No Homebrew, no administrator password.
set -euo pipefail

fail() { echo "$1" >&2; exit 1; }

# In a function, so that a script cut halfway by the network runs nothing.
main() {
  # Not `uname -m`: it says Intel in a Terminal opened with Rosetta.
  [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] || fail "Dustpaw needs a Mac with Apple silicon."
  [ "$(printf '14.5\n%s\n' "$(sw_vers -productVersion)" | sort -V | head -n 1)" = 14.5 ] || fail "Dustpaw needs macOS 14.5 or later."

  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT

  echo "Downloading Dustpaw..."
  curl -fsSL https://github.com/MartinMrnn/dustpaw/releases/latest/download/Dustpaw.zip -o "$tmp/Dustpaw.zip" ||
    fail "Dustpaw could not be downloaded, and nothing was changed. Try again later, or see https://github.com/MartinMrnn/dustpaw/releases"
  { ditto -x -k "$tmp/Dustpaw.zip" "$tmp" && codesign --verify --deep --strict "$tmp/Dustpaw.app"; } ||
    fail "The download is damaged, and nothing was changed. Try again."

  # The one from Homebrew, or from an administrator, is theirs to update.
  if [ ! -x /opt/homebrew/bin/mo ] && [ ! -x /usr/local/bin/mo ]; then
    echo "Installing Mole, with its own installer..."
    # Mole's installer stops when ~/.local is not there, and asks to edit PATH when it is not in it: Dustpaw does without.
    mkdir -p "$HOME/.local/bin"
    { curl -fsSL https://raw.githubusercontent.com/tw93/mole/main/install.sh -o "$tmp/mole.sh" &&
      PATH="$HOME/.local/bin:$PATH" bash "$tmp/mole.sh" --prefix "$HOME/.local/bin" </dev/null; } ||
      fail "Mole could not be installed. Dustpaw needs it, and was not installed either. Try again later."
  fi

  mkdir -p "$HOME/Applications"
  # The old one steps aside, and comes back if the new one cannot take its place.
  app="$HOME/Applications/Dustpaw.app"
  if [ -e "$app" ]; then mv "$app" "$tmp/old.app"; fi
  mv "$tmp/Dustpaw.app" "$app" || { rm -rf "$app"; if [ -e "$tmp/old.app" ]; then mv "$tmp/old.app" "$app"; fi; fail "Dustpaw could not be put in $HOME/Applications, and nothing was changed."; }
  echo "Dustpaw is in the Applications folder of your home folder. If it was open, quit it and open it again."
}

main "$@"
