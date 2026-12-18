#!/bin/sh
# Install the hmob gateway for the current user.
#
#   curl -fsSL https://hmob.app/install.sh | sh
#   curl -fsSL https://hmob.app/install.sh | sh -s -- --version v1.0.0
#   sh install.sh --file hmob-v1.0.0-linux-x86_64.tar.gz   (a tarball you already have)
#
# Installs one static binary to ~/.local/bin/hmob. Needs no root, no python3 and
# no openssl. Every download is checked against the release's SHA256SUMS; an
# unverifiable download is refused.
#
# Supported: Linux x86_64 / aarch64 (static musl binaries), macOS on Apple silicon.
# Windows has no install script: see the Windows tab at https://hmob.app/start/.
#
# Environment:
#   HMOB_BINDIR     install directory (default ~/.local/bin)
#   HMOB_BASE_URL   download site (default https://hmob.app)

set -eu

BASE="${HMOB_BASE_URL:-https://hmob.app}"
BASE="${BASE%/}"
BINDIR="${HMOB_BINDIR:-$HOME/.local/bin}"
VERSION=""
FILE=""

say() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --version) [ $# -ge 2 ] || die "--version needs a tag"; VERSION="$2"; shift 2 ;;
    --version=*) VERSION="${1#--version=}"; shift ;;
    --file) [ $# -ge 2 ] || die "--file needs a path"; FILE="$2"; shift 2 ;;
    --file=*) FILE="${1#--file=}"; shift ;;
    --help|-h)
      say "usage: install.sh [--version vX.Y.Z] [--file hmob-<tag>-<platform>.tar.gz]"
      say "installs hmob to \$HMOB_BINDIR (default ~/.local/bin)"
      exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

valid_version() {
  case "$1" in
    v[0-9]*) ;;
    *) return 1 ;;
  esac
  case "$1" in
    *[!0-9A-Za-z.-]*) return 1 ;;
  esac
}

[ -z "$VERSION" ] || valid_version "$VERSION" || die "a version looks like v1.0.0, not $VERSION"

# The release asset name for this machine: hmob-<tag>-<os>-<arch>.tar.gz
platform() {
  os="$(uname -s)"
  arch="$(uname -m)"
  case "$os" in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    # Git Bash and MSYS2 (MINGW64_NT-..., MINGW32_NT-..., MSYS_NT-...), Cygwin
    # (CYGWIN_NT-...) and busybox-w32 (Windows_NT)
    *_NT*) die "this script is for macOS and Linux; on Windows, follow the Windows tab at $BASE/start/ (download the zip, then run hmob in PowerShell)" ;;
    *) die "no prebuilt binary for $os" ;;
  esac
  case "$arch" in
    x86_64|amd64) arch=x86_64 ;;
    aarch64|arm64) arch=$([ "$os" = darwin ] && echo arm64 || echo aarch64) ;;
    *) die "no prebuilt binary for $arch" ;;
  esac
  [ "$os-$arch" != darwin-x86_64 ] || die "Intel Macs are not supported"
  printf '%s-%s' "$os" "$arch"
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  else die "need sha256sum or shasum to verify the download"
  fi
}

# Only https downloads, and no redirects to anything else. A file:// site is
# accepted when it was set explicitly (used to test this script offline).
case "$BASE" in
  https://*) PROTO='=https' ;;
  file://*) PROTO='=file' ;;
  *) die "HMOB_BASE_URL must be an https:// URL" ;;
esac

fetch() { # url dest
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --proto "$PROTO" --proto-redir '=https' --retry 2 -o "$2" "$1"
  elif command -v wget >/dev/null 2>&1 && [ "$PROTO" = '=https' ]; then
    wget -q --https-only -O "$2" "$1"
  else
    die "need curl (or wget) to download"
  fi
}

PLATFORM="$(platform)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/hmob-install.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

if [ -n "$FILE" ]; then
  [ -f "$FILE" ] || die "no such file: $FILE"
  case "$(basename "$FILE")" in
    *-"$PLATFORM".tar.gz) ;;
    *) die "$(basename "$FILE") is not built for $PLATFORM" ;;
  esac
  cp "$FILE" "$WORK/"
  [ -f "$(dirname "$FILE")/SHA256SUMS" ] && cp "$(dirname "$FILE")/SHA256SUMS" "$WORK/"
else
  if [ -z "$VERSION" ]; then
    fetch "$BASE/releases/latest.txt" "$WORK/latest.txt" || die "could not read the latest version from $BASE"
    VERSION="$(tr -d ' \r\n' < "$WORK/latest.txt")"
    valid_version "$VERSION" || die "unexpected latest version from $BASE: $VERSION"
  fi
  NAME="hmob-$VERSION-$PLATFORM.tar.gz"
  say "downloading hmob $VERSION for $PLATFORM"
  fetch "$BASE/releases/$VERSION/$NAME" "$WORK/$NAME" || die "download failed: $BASE/releases/$VERSION/$NAME"
  fetch "$BASE/releases/$VERSION/SHA256SUMS" "$WORK/SHA256SUMS" || die "release $VERSION has no SHA256SUMS; refusing an unverified binary"
fi

TARBALL="$(ls "$WORK"/hmob-*-"$PLATFORM".tar.gz 2>/dev/null | head -n 1)"
[ -n "$TARBALL" ] || die "no hmob-*-$PLATFORM.tar.gz to install"

if [ -f "$WORK/SHA256SUMS" ]; then
  want="$(grep " $(basename "$TARBALL")\$" "$WORK/SHA256SUMS" | cut -d' ' -f1)"
  [ -n "$want" ] || die "$(basename "$TARBALL") is not listed in SHA256SUMS"
  got="$(sha256_of "$TARBALL")"
  [ "$got" = "$want" ] || die "checksum mismatch for $(basename "$TARBALL"): expected $want, got $got"
  say "checksum verified"
elif [ -z "$FILE" ]; then
  die "no SHA256SUMS; refusing an unverified binary"
else
  say "warning: no SHA256SUMS next to $FILE; installing it unverified"
fi

tar -xzf "$TARBALL" -C "$WORK"
[ -f "$WORK/hmob" ] || die "the tarball does not contain an hmob binary"
"$WORK/hmob" --version >/dev/null 2>&1 || die "the binary does not run on this machine"

mkdir -p "$BINDIR"
# Install next to the target and rename, so a running service never sees a
# half-written file.
cp "$WORK/hmob" "$BINDIR/.hmob.new"
chmod 755 "$BINDIR/.hmob.new"
mv -f "$BINDIR/.hmob.new" "$BINDIR/hmob"

say ""
say "installed: $BINDIR/hmob ($("$BINDIR/hmob" --version))"
HMOB=hmob
case ":$PATH:" in
  *":$BINDIR:"*) ;;
  *) say "note: $BINDIR is not on your PATH; add it to your shell profile"
     HMOB="$BINDIR/hmob" ;;
esac
# Shown as ~/... when it is under the home folder (the shell expands it back).
case "$HMOB" in
  "${HOME:-/nonexistent}"/*) HMOB="~${HMOB#"$HOME"}" ;;
esac

# The gateway keeps its configuration in ${XDG_CONFIG_HOME:-~/.config}/herdr-mobile.
# Empty or missing: a first install.
CONFIG_DIR="${XDG_CONFIG_HOME:-${HOME:-}/.config}/herdr-mobile"
say ""
if [ -n "$(ls -A "$CONFIG_DIR" 2>/dev/null)" ]; then
  say "next: follow the guide for your setup"
  say "  $BASE/install/"
  say ""
  say "Upgrading? Run your 'hmob install-service ...' command again (same --bind)"
  say "so the boot service restarts on this binary."
else
  say "next: run  $HMOB add"
  say "  It connects this computer to the Hmob relay and prints a QR code:"
  say '  open Hmob on your phone and tap "Scan the QR code on your computer".'
  say "  Other ways to connect: $BASE/install/"
fi
