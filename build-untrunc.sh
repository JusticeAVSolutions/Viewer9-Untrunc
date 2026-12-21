#!/bin/bash
# Builds untrunc.exe for JAVS Viewer 9's Media Repair: untrunc at a pinned commit, statically linked against a trimmed
# FFmpeg built from the official, signature-checked source. One exe, no DLLs beside it. See README.md.
#
# Run it from an MSYS2 UCRT64 shell (https://www.msys2.org), with the toolchain installed once:
#   pacman -S --needed make git mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-nasm mingw-w64-ucrt-x86_64-pkgconf
#   bash build-untrunc.sh <out dir> [work dir]
# The out dir receives untrunc.exe, SHA256SUMS.txt and BUILD-INFO.txt (the toolchain it was built with). The work dir
# (default: a new temp folder) holds the sources and the build. The build is reproducible: the same pins built with the
# package versions in a release's BUILD-INFO.txt give the same bytes. The compiler, linker and C runtime are part of the
# exe, so a different toolchain gives a different SHA-256 from the same source.
set -euo pipefail

UNTRUNC_REPO=https://github.com/anthwlock/untrunc.git
UNTRUNC_COMMIT=80844ce6412488331c51c1a831cb6ca0ee073dde   # 2026-12-02 "fix: update FFCodec struct for FFmpeg 9.1"
FF_VER=9.1
FF_SHA256=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433            # ffmpeg-9.1.tar.xz
FF_KEY=FCF986EA15E6E293A5644F10B4322F04D67658D8                                          # FFmpeg release signing key
TOOLCHAIN_PKGS="mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-binutils mingw-w64-ucrt-x86_64-crt
mingw-w64-ucrt-x86_64-headers mingw-w64-ucrt-x86_64-winpthreads mingw-w64-ucrt-x86_64-nasm make"

[ "${MSYSTEM:-}" = "UCRT64" ] || { echo "Run this from an MSYS2 UCRT64 shell (MSYSTEM=UCRT64)." >&2; exit 1; }
[ $# -ge 1 ] || { echo "usage: bash build-untrunc.sh <out dir> [work dir]" >&2; exit 1; }
SCRIPT_SHA=$(sha256sum < "$0" | cut -d' ' -f1)
mkdir -p "$1"; OUT=$(cd "$1" && pwd)
WORK=${2:-$(mktemp -d)}
mkdir -p "$WORK" && cd "$WORK"
# A Unix-style path from here on: MSYS2's gpg cannot use a Windows one (D:\a\_temp) as GNUPGHOME.
WORK=$(pwd)
echo "work dir: $WORK"
TOOLCHAIN=$(pacman -Q $TOOLCHAIN_PKGS)
echo "toolchain:"; echo "$TOOLCHAIN" | sed 's/^/  /'

# 1) untrunc, at the pinned commit
[ -d untrunc ] || git clone -q "$UNTRUNC_REPO" untrunc
git -C untrunc fetch -q origin "$UNTRUNC_COMMIT" 2>/dev/null || true
git -C untrunc checkout -q --detach "$UNTRUNC_COMMIT"
git -C untrunc clean -qfdx

# 2) FFmpeg source: the release tarball, its signature from ffmpeg.org, checked against the pinned key and SHA-256
FF=ffmpeg-$FF_VER
for f in $FF.tar.xz $FF.tar.xz.asc; do [ -f "$f" ] || curl -4 -fsSL --retry 2 -o "$f" "https://ffmpeg.org/releases/$f"; done
[ -f ffmpeg-devel.asc ] || curl -4 -fsSL --retry 2 -o ffmpeg-devel.asc https://ffmpeg.org/ffmpeg-devel.asc
echo "$FF_SHA256  $FF.tar.xz" | sha256sum -c --quiet
export GNUPGHOME="$WORK/gnupg"; mkdir -p "$GNUPGHOME"
# gpg starts an agent that outlives the script and holds its output open, so a caller waiting on it never returns.
trap 'gpgconf --kill gpg-agent 2>/dev/null || true' EXIT
gpg -q --import ffmpeg-devel.asc || { echo "could not import the FFmpeg keys from ffmpeg-devel.asc" >&2; exit 1; }
# Status output captured whole, then searched: a grep -q in a pipe can stop gpg mid-write, which pipefail would report
# as a bad signature.
SIG=$(gpg --status-fd 1 --verify $FF.tar.xz.asc $FF.tar.xz 2>/dev/null || true)
case "$SIG" in *"VALIDSIG $FF_KEY"*) ;; *) echo "$FF.tar.xz is not signed by the FFmpeg release key $FF_KEY" >&2; exit 1 ;; esac
echo "FFmpeg $FF_VER source: SHA-256 and signature OK"
rm -rf "untrunc/$FF" && tar xf $FF.tar.xz -C untrunc

# 3) FFmpeg libraries: untrunc's own configure flags for this version (FF_CONFIG_FLAGS in its Makefile), plus
#    --disable-network and --disable-iconv: untrunc only reads a local file. No --enable-gpl, so FFmpeg is LGPL.
( cd "untrunc/$FF" && env -u LDFLAGS ./configure --disable-doc \
    --disable-everything --enable-decoders --enable-parser=hevc --disable-vdpau --enable-demuxers --enable-protocol=file \
    --disable-avdevice --disable-swresample --disable-swscale --disable-avfilter \
    --disable-xlib --disable-vaapi --disable-zlib --disable-bzlib --disable-lzma \
    --disable-audiotoolbox --disable-videotoolbox --disable-libdrm --disable-network --disable-iconv > ../ffconfigure.log \
  && make -j"$(nproc)" > ../ffmake.log ) || { echo "FFmpeg build failed; see $WORK/untrunc/ff*.log" >&2; exit 1; }

# 4) untrunc, linked statically (no libstdc++, winpthread or FFmpeg DLLs). LDFLAGS is given whole, replacing the
#    Makefile's: its FFmpeg libraries, then bcrypt (libavutil's random seed); its -ldl dropped, as Windows has none.
#    --no-insert-timestamp keeps the build reproducible.
make -C untrunc FF_VER=$FF_VER IS_RELEASE=1 NJOBS="$(nproc)" untrunc \
  LDFLAGS="-static -L$FF/libavformat -lavformat -L$FF/libavcodec -lavcodec -L$FF/libavutil -lavutil -lbcrypt -lpthread -s -Wl,--no-insert-timestamp" \
  > untrunc-make.log || { echo "untrunc build failed; see $WORK/untrunc-make.log" >&2; exit 1; }

cp untrunc/untrunc.exe "$OUT/untrunc.exe"
VERSION=$("$OUT/untrunc.exe" -V 2>&1 | head -1)
( cd "$OUT" && sha256sum untrunc.exe > SHA256SUMS.txt )
{
  echo "$VERSION"
  echo "untrunc  $UNTRUNC_REPO at $UNTRUNC_COMMIT"
  echo "FFmpeg   https://ffmpeg.org/releases/$FF.tar.xz (SHA-256 $FF_SHA256, signed by $FF_KEY)"
  echo "script   build-untrunc.sh SHA-256 $SCRIPT_SHA"
  echo
  echo "Toolchain (MSYS2 UCRT64, pacman -Q):"
  echo "$TOOLCHAIN"
} > "$OUT/BUILD-INFO.txt"
echo "$VERSION"
cat "$OUT/SHA256SUMS.txt"
