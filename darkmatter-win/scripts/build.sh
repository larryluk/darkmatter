#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DOTNET="${DOTNET:-}"
if [ -z "$DOTNET" ]; then
  if [ -x "$HOME/.dotnet/dotnet" ]; then DOTNET="$HOME/.dotnet/dotnet"; else DOTNET="$(command -v dotnet)"; fi
fi
VERSION="1.2.2"
CONFIG="${CONFIG:-Release}"

echo "== build Core =="
"$DOTNET" build src/DarkMatter.Core/DarkMatter.Core.csproj -c "$CONFIG" --nologo
echo "== build App =="
"$DOTNET" build src/DarkMatter.App/DarkMatter.App.csproj -c "$CONFIG" --nologo
if [ -f tests/DarkMatter.Tests/DarkMatter.Tests.csproj ]; then
  echo "== build Tests =="
  "$DOTNET" build tests/DarkMatter.Tests/DarkMatter.Tests.csproj -c "$CONFIG" --nologo
fi

OUT="src/DarkMatter.App/bin/$CONFIG/net48"
if [ ! -f "$OUT/DarkMatter.exe" ]; then echo "missing $OUT/DarkMatter.exe"; exit 1; fi
mkdir -p dist/DarkMatter
cp -R "$OUT/." dist/DarkMatter/

# Optional: Windows 7 fixed WebView2 runtime 109 (if placed under assets/WebView2Runtime)
if [ -d assets/WebView2Runtime ]; then
  cp -R assets/WebView2Runtime dist/DarkMatter/WebView2Runtime
fi

ZIP="dist/DarkMatter-win-$VERSION.zip"
rm -f "$ZIP"
(cd dist && zip -qr "$(basename "$ZIP")" DarkMatter)
echo "== built dist/DarkMatter and $ZIP =="
ls -la dist/DarkMatter | head -40
