#!/bin/zsh
# Copies the Homebrew Stockfish into Resources/Engines (it is not kept in git: 100 MB).
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="$(readlink -f "$(brew --prefix stockfish)/bin/stockfish")"
mkdir -p Resources/Engines
cp "$SRC" Resources/Engines/stockfish
cp "$(dirname "$SRC")/../Copying.txt" Resources/Engines/Stockfish-Copying.txt
chmod u+w,+x Resources/Engines/stockfish
echo "Copied $SRC"
