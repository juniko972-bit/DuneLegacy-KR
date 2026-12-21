#!/usr/bin/env bash
set -euxo pipefail
ROOT="$PWD"
SRC="$ROOT/source"
KR="$ROOT/kr"
PREFIX="$ROOT/wasm-deps"
mkdir -p "$PREFIX/include" "$PREFIX/lib"
cd "$SRC"
for p in Mentat-UTF8 Localized-UI Display-Cutscene Timing-Region ADL-Timing Intro-Logo Intro-Sync KR-Cheat KR-Final-Polish KR-Palace-Cheat KR-Render-Stability KR-Group-Labels KR-Exclusive-Groups KR-Handheld-Menu; do
  sed 's/\r$//' "$KR/$p-source.patch" > "/tmp/$p.patch"
  git apply --check "/tmp/$p.patch"
  git apply "/tmp/$p.patch"
done
mkdir -p "$ROOT/dependencies"; cd "$ROOT/dependencies"
git clone --depth 1 --branch 8.1.1 https://github.com/fmtlib/fmt.git fmt
git clone --depth 1 --branch v4.0.0 https://github.com/microsoft/GSL.git gsl
git clone https://github.com/lvandeve/lodepng.git lodepng
REF=$(sed -nE 's/^[[:space:]]*REF[[:space:]]+([0-9a-f]{40}).*/\1/p' "$SRC/external/vcpkg/vcpkg/ports/lodepng/portfile.cmake" | head -1)
git -C lodepng checkout "$REF"
git clone --depth 1 --branch 0.1.3 https://github.com/chirlu/soxr.git soxr
emcmake cmake -S soxr -B soxr/build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" -DBUILD_SHARED_LIBS=OFF -DWITH_OPENMP=OFF -DWITH_SIMD=OFF -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=OFF
cmake --build soxr/build -j 4
cmake --install soxr/build
cd "$SRC"
export WASM_ROOT="$ROOT"
python3 "$KR/wasm/port.py"
PORTS='-sUSE_SDL=2 -sUSE_SDL_MIXER=2 -sUSE_SDL_TTF=2 -sSDL2_MIXER_FORMATS=["ogg"]'
emcmake cmake -S . -B "$ROOT/build-wasm" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_FLAGS="$PORTS" -DCMAKE_CXX_FLAGS="$PORTS -fexceptions" -DCMAKE_EXE_LINKER_FLAGS="$PORTS -fexceptions --profiling-funcs -sEMULATE_FUNCTION_POINTER_CASTS=1 -sASYNCIFY=1 -sASYNCIFY_STACK_SIZE=131072 -sSTACK_SIZE=2097152 -sALLOW_MEMORY_GROWTH=1 -sINITIAL_MEMORY=134217728 -sMAXIMUM_MEMORY=536870912 -sFORCE_FILESYSTEM=1 -sEXPORTED_RUNTIME_METHODS=FS,callMain -sINVOKE_RUN=0 -sEXIT_RUNTIME=0 -sASSERTIONS=2 -sMODULARIZE=1 -sEXPORT_NAME=createDuneModule -sENVIRONMENT=web -sGL_ENABLE_GET_PROC_ADDRESS=1"
cmake --build "$ROOT/build-wasm" --target dunelegacy -j 4
mkdir -p "$ROOT/wasm-output"
cp "$ROOT/build-wasm/src/dunelegacy.js" "$ROOT/build-wasm/src/dunelegacy.wasm" "$ROOT/wasm-output/"
cp "$KR/wasm/index.html" "$ROOT/wasm-output/"
cp "$KR/wasm/launcher.js" "$ROOT/wasm-output/"
# Only free engine code goes into this build artifact; users supply data locally.
cp "$SRC/COPYING" "$ROOT/wasm-output/COPYING.txt" 2>/dev/null || true
file "$ROOT/wasm-output/dunelegacy.wasm"
python3 - <<'PY'
from pathlib import Path
p=Path('../wasm-output/dunelegacy.wasm')
assert p.read_bytes()[:8] == b'\0asm\x01\0\0\0'
print('PASS: WASM binary header')
PY
