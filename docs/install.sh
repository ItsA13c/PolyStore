#!/bin/sh
# PolyStore for a-Shell and a-Shell mini (based on BariStore, MIT):
#   curl -fsSL https://raw.githubusercontent.com/ItsA13c/PolyStore/main/docs/install.sh | sh
# Installs PolyStore in Documents/.baristore/app so all existing BariStore apps,
# Apple ID sessions, certificates, pairing files, sources and IPAs keep working
# with no re-signing. Installs both `polystore` and `baristore` commands in
# Documents/bin.
#
# a-Shell's `sh` without -c is dash, so a piped script runs as it is. No `exit`
# in a-Shell (it could close a-Shell's window), no `cd` (the terminal would
# stay in the folder it went to), no `python3 -c` (ios_system joins and splits
# a command's arguments again).

if [ "$TERM_PROGRAM" != "a-Shell" ]; then
  echo "PolyStore runs in a-Shell or a-Shell mini (free on the App Store)."
  echo "Open one of them and run this line there:"
  echo "  curl -fsSL https://raw.githubusercontent.com/ItsA13c/PolyStore/main/docs/install.sh | sh"
  exit 0
fi

DOCS="$HOME/Documents"
TARBALL="${POLYSTORE_TARBALL:-https://codeload.github.com/ItsA13c/PolyStore/tar.gz/refs/heads/main}"
APP="$DOCS/.baristore/app"
WORK="$DOCS/.baristore/install"

ok=1
rm -rf "$WORK"
if ! mkdir -p "$WORK" "$DOCS/bin" 2>/dev/null; then
  echo "Cannot write in $DOCS."
  ok=0
fi
if [ "$ok" = 1 ]; then
  echo "Downloading PolyStore..."
  curl -fsSL -o "$WORK/polystore.tar.gz" "$TARBALL" || { echo "The download failed: check the connection and run the line again."; ok=0; }
fi
if [ "$ok" = 1 ]; then
  tar -xzf "$WORK/polystore.tar.gz" -C "$WORK" || { echo "The download is damaged: run the line again."; ok=0; }
fi
SRC=""
if [ "$ok" = 1 ]; then
  for d in "$WORK"/*/baristore; do
    [ -f "$d/__init__.py" ] && [ -f "$d/command.py" ] && SRC="$d"
  done
  [ -n "$SRC" ] || { echo "The download holds no PolyStore package."; ok=0; }
fi
if [ "$ok" = 1 ]; then
  python3 "$SRC/validate.py" || { echo "The download is incomplete."; ok=0; }
fi
CMD="$DOCS/bin/baristore"
PCMD="$DOCS/bin/polystore"
if [ "$ok" = 1 ]; then
  if [ ! -d "$APP" ] && [ -d "$APP.old" ]; then mv "$APP.old" "$APP" || ok=0; fi
fi
if [ "$ok" = 1 ]; then
  cp "$SRC/command.py" "$WORK/command" && chmod 755 "$WORK/command" && rm -rf "$APP.old" || ok=0
  if [ "$ok" = 1 ] && [ -d "$APP" ]; then mv "$APP" "$APP.old" || ok=0; fi
fi
if [ "$ok" = 1 ]; then
  if mkdir -p "$APP" && mv "$SRC" "$APP/baristore" && cp "$WORK/command" "$CMD.new" &&
     chmod 755 "$CMD.new" && python3 "$CMD.new" --version && mv "$CMD.new" "$CMD" &&
     mv "$WORK/command" "$PCMD.new" && chmod 755 "$PCMD.new" && mv "$PCMD.new" "$PCMD"; then
    rm -rf "$APP.old"
  else
    ok=0
    rm -f "$CMD.new" "$PCMD.new"
    echo "Could not put PolyStore in place."
    rm -rf "$APP"
    if [ -d "$APP.old" ]; then mv "$APP.old" "$APP"; fi
  fi
fi
rm -rf "$WORK"
if [ "$ok" = 1 ]; then
  printf '\n\033[1;36m✓ PolyStore is installed.\033[0m\n\n'
  printf '\033[1mType \033[7m polystore \033[27m (or \033[7m baristore \033[27m)\033[0m\n'
  printf '\033[1mand press Return to open the store.\033[0m\n\n'
fi
