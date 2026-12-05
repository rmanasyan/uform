#!/bin/sh
# Puts the officially installed Elixir/OTP (~/.elixir-install) on PATH when mix is missing.
# Sourced by the other hook scripts.
if ! command -v mix >/dev/null 2>&1; then
  for d in "$HOME"/.elixir-install/installs/otp/*/bin "$HOME"/.elixir-install/installs/elixir/*/bin; do
    [ -d "$d" ] && PATH="$d:$PATH"
  done
  export PATH
fi
