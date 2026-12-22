# untrunc for JAVS Viewer 9

Builds the `untrunc.exe` that JAVS Viewer 9's Media Repair uses to rebuild the index of a recording that was cut off
before it was finished. Viewer 9 downloads the exe from this repository's releases and checks it against the SHA-256
pinned in its own `tools/untrunc/untrunc.props`, so the binary is never committed to Viewer 9's history.

## What is built

| | |
|---|---|
| untrunc | [anthwlock/untrunc](https://github.com/anthwlock/untrunc) at a pinned commit (GPL-2.0) |
| FFmpeg | the official release tarball from ffmpeg.org, checked against its SHA-256 and the FFmpeg release signing key, configured with only the decoders, demuxers and file protocol untrunc needs and no GPL parts, so it is LGPL-2.1-or-later |
| Result | one `untrunc.exe`, FFmpeg linked in statically, needing only DLLs every Windows 10 and 11 has |

The pins are at the top of [`build-untrunc.sh`](build-untrunc.sh). The two license files here ship with every
release; Viewer 9 ships its own copies beside the exe.

## Releases

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs the script on a clean Windows runner with MSYS2.
Running it by hand builds and keeps the result as a workflow artifact. Pushing a tag builds and publishes a release
under that tag with these files:

- `untrunc.exe`
- `untrunc-LICENSE.txt`: untrunc's license, GPL-2.0
- `untrunc-FFmpeg-LICENSE.txt`: FFmpeg's license, LGPL-2.1-or-later, with JAVS's written offer for the source
- `SHA256SUMS.txt`
- `BUILD-INFO.txt`: the untrunc commit, FFmpeg tarball, script hash and toolchain package versions it was built with

A release is never replaced: a new build gets a new tag, and Viewer 9 moves to it by changing the URL and SHA-256 in
`tools/untrunc/untrunc.props`.

## Building it yourself

The build is reproducible: the same script built with the package versions in a release's `BUILD-INFO.txt` gives the
same bytes. A different toolchain gives a different SHA-256 from the same source, because the compiler and C runtime
are part of the exe.

1. Install [MSYS2](https://www.msys2.org), then in its **UCRT64** shell:
   `pacman -S --needed make git mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-nasm mingw-w64-ucrt-x86_64-pkgconf`
2. `bash build-untrunc.sh out`

## Moving to a newer untrunc or FFmpeg

Change the pins at the top of `build-untrunc.sh` (`UNTRUNC_COMMIT`, `FF_VER`, `FF_SHA256`) and the versions in
`untrunc-FFmpeg-LICENSE.txt`, run the workflow by hand to check it builds, then push a new tag. Test the released
`untrunc.exe` itself, not the earlier artifact: each run installs the current MSYS2 toolchain, so the tag's build can
differ from it. Viewer 9's `tools/untrunc/README.md` says how to test it with Media Repair and pin it.

untrunc's README warns that FFmpeg releases after 9.1 can change an internal structure it relies on
(`src/ff_internal.h`), so move FFmpeg past 9.1 only with an untrunc commit that supports it.

## Keeping up to date

Dependabot cannot read the pins in `build-untrunc.sh`, so two things watch them instead:

- [`.github/workflows/check-updates.yml`](.github/workflows/check-updates.yml) runs every Monday and opens an issue
  here for each of these: a newer FFmpeg point release in the pinned series; a newer FFmpeg series, raised
  separately so it never hides a point release; a newer gyan.dev build for Viewer 9's own `ffmpeg.exe`; and each new
  untrunc commit after the pinned one. Each is raised once and never again, even once closed. It changes nothing:
  moving to a new build is still the steps above.
- [`.github/dependabot.yml`](.github/dependabot.yml) opens at most one PR a month to move the GitHub Actions the
  workflows use.

GitHub turns off a public repository's scheduled workflows after 60 days with no activity, such as a commit. Turn it
back on from the workflow's page under Actions. Merging a Dependabot PR counts as activity.

## License

JAVS's build script and workflows in this repository are licensed under the GNU General Public License, version 2: see
[`LICENSE`](LICENSE). untrunc and FFmpeg keep their own licenses, which ship with every release as described above.
