#!/usr/bin/env bash
set -euxo pipefail

export CABAL_DIR="$SRC_DIR/.cabal"

# some ghc osx-arm64 builds shipped unlit linked to a stale ghc-9.2.8 libiconv_compat path;
# no-op on ghc builds without the stale path (the awk match guards the rewrite)
if [[ "$(uname)" == "Darwin" ]]; then
  for u in "$BUILD_PREFIX"/lib/ghc-*/lib/bin/unlit "$BUILD_PREFIX"/lib/ghc-*/bin/unlit-ghc-*; do
    [[ -f "$u" ]] || continue
    old=$(otool -L "$u" | awk '/ghc-9\.2\.8\/lib\/libiconv_compat\.dylib/{print $1}')
    if [[ -n "$old" ]]; then
      install_name_tool -change "$old" "@rpath/ghc-9.10.3/lib/libiconv_compat.dylib" "$u"
      codesign -f -s - "$u" || true
    fi
  done
fi

if [[ "${target_platform:-}" == win-* ]]; then
  # rattler-build sets USERPROFILE to the work dir; getAppUserDataDirectory fails unless these exist
  mkdir -p "$USERPROFILE/AppData/Roaming" "$USERPROFILE/AppData/Local"
  export APPDATA="$USERPROFILE/AppData/Roaming"
  export LOCALAPPDATA="$USERPROFILE/AppData/Local"
fi

cabal update hackage.haskell.org,2026-12-18T00:00:00Z

cd "$SRC_DIR"

extra_ghc_opts=()
inst_dir="$PREFIX/bin"
inc_dir="$PREFIX/include"
lib_dir="$PREFIX/lib"
if [[ "${target_platform:-}" == win-* ]]; then
  inst_dir="$LIBRARY_BIN"
  inc_dir="$LIBRARY_INC"
  lib_dir="$LIBRARY_LIB"
  # ghc's windres wrapper mangles the manifest path; deps and build-tools (alex, happy) need the flag too
  printf 'package *\n  ghc-options: -fno-embed-manifest\n' >> cabal.project.local
  # autoconf eval under msys eats backslashes in native paths
  for v in CC CXX CPP LD AR NM RANLIB; do
    if [[ -n "${!v:-}" && "${!v}" != *" "* ]]; then
      export "$v=$(cygpath -m "${!v}")"
    fi
  done
  # cabal hands ghc's backslash gcc path to configure, whose msys eval eats the backslashes
  win_gcc="$(cygpath -m "$(command -v x86_64-w64-mingw32-gcc)")"
  extra_ghc_opts+=(--with-gcc="$win_gcc")
else
  extra_ghc_opts+=(--ghc-options="-optl-Wl,-rpath,$PREFIX/lib")
fi

# splitmix >= 0.1.2 needs getentropy, missing from the glibc 2.17 sysroot (same as cabal-feedstock)
# pandoc-crossref 0.3.26 pins pandoc ==3.12.*; allow-newer lets it use the 3.13 library
cabal_args=(
  --installdir="$inst_dir"
  --install-method=copy
  --overwrite-policy=always
  --enable-executable-stripping
  --disable-tests
  --disable-benchmarks
  --constraint="splitmix <0.1.2"
  --constraint="pandoc ==${pandoc_version}"
  --constraint="pandoc +embed_data_files"
  --allow-newer="pandoc-crossref:pandoc"
  --extra-include-dirs="$inc_dir"
  --extra-lib-dirs="$lib_dir"
  "${extra_ghc_opts[@]}"
)
if ! cabal install . --jobs="${CPU_COUNT:-2}" "${cabal_args[@]}"; then
  if [[ "${target_platform:-}" != win-* ]]; then
    exit 1
  fi
  echo "DIAG: parallel cabal install failed; retrying serially with -v2"
  cabal install . --jobs=1 -v2 "${cabal_args[@]}"
fi

bash "$RECIPE_DIR/collect_licenses.sh"
