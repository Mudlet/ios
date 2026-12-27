# Licences

Help and about lists everything the app bundles with its licence, and opens each licence's full text. This page says
where the list comes from, how to change it, and what holds it to what the app ships. It is Mudlet/android's
`docs/licences.md` for iOS, whose data it shares where the two apps ship the same.

## What the list is made of

Everything is in [`App/Resources/Licences`](../App/Resources/Licences):

| File | What | Written by |
|---|---|---|
| `notices.json` | this app, Mudlet, Qt, the libraries `scripts/build-mudlet-deps.sh` builds, what Mudlet's own build adds (Lua and its C modules, Communi, QtKeychain, fonts, two of them in `App/Resources/Fonts` too, icons, a 3D model, Lua files), the spelling dictionary in `App/Resources/Dictionaries`, and MudletCore's packages | hand |
| `qt-third-party.json` | the code from others inside the Qt modules the engine links, from Qt's `qt_attribution.json` files, FFmpeg among it | `scripts/qt-attributions.py` |
| `texts/<id>.txt` | the text of each licence, named by its SPDX identifier, from Qt's `LICENSES/`, the SPDX list or Mudlet/android; or a component's own, named by its id | hand, `qt-attributions.py` |

A component's `licence` is an SPDX expression; the app shows the text of each identifier in it, and of each in `texts`
(the GPL v3 that the LGPL v3 builds on, for Qt). Many a "BSD" or "MIT" licence is worded in its own way, and it is that
wording the app has to carry: a component with `ownText` shows `texts/<its id>.txt`, its own licence file, in place of
the identifiers' texts.

libdatachannel, OpenSSL and the three libraries inside libdatachannel are listed though no release holds them
yet. `Packages/MudletRtc/Scripts/build.sh`, which pins them, fails while the list names another source of one.

What differs from Android: OpenSSL for playing through a PC alone (Qt uses Apple's Secure Transport), no libc++, zlib or
Material icons (the system's, or none), no Vulkan, `QProcess`, Qt SQL or spatial audio (Qt for iOS has none, or the engine links none), and
FFmpeg as Qt for iOS ships it. The spelling dictionary is iOS's alone.

## The versions inside Qt's prebuilt libraries

Qt's prebuilt libraries for iOS 6.12.0 hold older releases of some code than Qt's sources tagged v6.12.0: PCRE2 10.47
(10.48 in the sources), HarfBuzz 14.2.0 (14.5.0) and FFmpeg 7.1.3 (9.0.1). The list says what the libraries hold, as
`BINARY_VERSIONS` in `scripts/qt-attributions.py` gives it. Others whose version no string in the library tells
(FreeType, libjpeg, SLJIT) are as the sources say. The simulator's arm64 Qt is built from the sources, and is not what
players run.

## What keeps it true

`scripts/check-licences.py`:

- alone, in `App/Scripts/lint.sh`: every licence named has its text and every text is used, none a template left to fill
  in; every component has its copyright notice, and a source of the version listed; `LICENSE` is the text of
  the licence listed for this app's own code; the versions listed for Qt, each library `build-mudlet-deps.sh` builds and
  MudletCore's packages are the ones pinned, so a bump that forgets the list fails;
- `--mudlet-source`, in the Engine workflow: each Lua C module in Mudlet's `cmake/BundledLuaModules.cmake`, each font in
  `mudlet_fonts_common.qrc`, each 3D model, each file in `src/mudlet-lua/lua/3rdparty` and each `3rdparty/` library the
  engine holds has a component, as has any code in Mudlet's Lua files or embedded packages that gives a copyright; a folder new to
  `3rdparty/` fails until `MUDLET_3RDPARTY` says whether the engine holds it. The source given for each Lua C module and
  for QtKeychain is the commit Mudlet pins, so a pin that moves fails until its notice is read again. Icons say nothing
  of where they are from: Mudlet's own About dialog does (`src/dlgAboutDialog.cpp`);
- `--engine`, in the Engine workflow: Qt, PCRE2, libpng, HarfBuzz and FFmpeg are of the versions the built engine says.

When a check fails, add the component or correct the version, as the error says. After a Qt bump, write the Qt part anew
from that Qt's sources, then correct `BINARY_VERSIONS` until `--engine` passes:

```sh
for m in qtbase qtsvg qtmultimedia qt5compat qtspeech; do
    git clone --depth 1 --branch v6.12.0 --filter=blob:none --sparse https://github.com/qt/$m ../$m
    git -C ../$m sparse-checkout set --no-cone '/**/qt_attribution.json' '/LICENSES/' '/**/*COPYRIGHT*' \
        '/**/*LICEN[CS]E*' '/**/COPYING*' '/**/ijg-license.txt'
done
scripts/qt-attributions.py 6.12.0 ../qtbase ../qtsvg ../qtmultimedia ../qt5compat ../qtspeech
```
