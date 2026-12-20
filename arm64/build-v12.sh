#!/usr/bin/env bash
set -euxo pipefail
cd /work
printf '%s\n' 'deb http://archive.debian.org/debian buster main' 'deb http://archive.debian.org/debian-security buster/updates main' > /etc/apt/sources.list
rm -f /etc/apt/sources.list.d/*
apt-get -o Acquire::Check-Valid-Until=false update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends build-essential git ca-certificates curl python3 file ninja-build pkg-config libx11-dev libxext-dev libxrandr-dev libxcursor-dev libxi-dev libxinerama-dev libxss-dev libxxf86vm-dev libegl1-mesa-dev libgles2-mesa-dev libgbm-dev libdrm-dev libasound2-dev libudev-dev libfreetype6-dev libsoxr-dev libpng-dev libogg-dev libvorbis-dev
curl -fL --retry 3 https://github.com/Kitware/CMake/releases/download/v3.27.9/cmake-3.27.9-linux-aarch64.tar.gz | tar xz -C /opt
export PATH=/opt/cmake-3.27.9-linux-aarch64/bin:$PATH
export PREFIX=/opt/kr-deps
export CMAKE_PREFIX_PATH=$PREFIX
export PKG_CONFIG_PATH=$PREFIX/lib/pkgconfig:$PREFIX/lib/aarch64-linux-gnu/pkgconfig
export LD_LIBRARY_PATH=$PREFIX/lib:$PREFIX/lib/aarch64-linux-gnu
mkdir -p /tmp/deps "$PREFIX"
cd /tmp/deps
build_dep() {
  local repo="$1" tag="$2" dir="$3"; shift 3
  git clone --depth 1 --branch "$tag" "$repo" "$dir"
  cmake -S "$dir" -B "$dir/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCMAKE_INSTALL_LIBDIR=lib "$@"
  cmake --build "$dir/build" -j 4
  cmake --install "$dir/build"
}
build_dep https://github.com/libsdl-org/SDL.git release-2.26.5 SDL -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TEST=OFF -DSDL_KMSDRM=ON -DSDL_X11=ON -DSDL_WAYLAND=OFF
build_dep https://github.com/libsdl-org/SDL_mixer.git release-2.6.3 mixer -DSDL2MIXER_VENDORED=OFF -DSDL2MIXER_OPUS=OFF -DSDL2MIXER_FLAC=OFF -DSDL2MIXER_MOD=OFF -DSDL2MIXER_MP3=OFF -DSDL2MIXER_MIDI=OFF -DSDL2MIXER_VORBIS=STB
build_dep https://github.com/libsdl-org/SDL_ttf.git release-2.20.2 ttf -DSDL2TTF_VENDORED=OFF -DSDL2TTF_HARFBUZZ=OFF
build_dep https://github.com/fmtlib/fmt.git 8.1.1 fmt -DFMT_TEST=OFF
build_dep https://github.com/microsoft/GSL.git v4.0.0 gsl -DGSL_TEST=OFF
git clone https://github.com/lvandeve/lodepng.git lodepng
REF=$(sed -nE 's/^[[:space:]]*REF[[:space:]]+([0-9a-f]{40}).*/\1/p' /work/source/external/vcpkg/vcpkg/ports/lodepng/portfile.cmake | head -1)
test -n "$REF"
git -C lodepng checkout "$REF"
g++ -std=c++17 -O2 -c lodepng/lodepng.cpp -o lodepng.o
ar rcs "$PREFIX/lib/liblodepng.a" lodepng.o
mkdir -p "$PREFIX/include" "$PREFIX/lib/cmake/lodepng"
cp lodepng/lodepng.h "$PREFIX/include/"
cat > "$PREFIX/lib/cmake/lodepng/lodepngConfig.cmake" <<'CMAKE'
add_library(lodepng STATIC IMPORTED)
set_target_properties(lodepng PROPERTIES IMPORTED_LOCATION "/opt/kr-deps/lib/liblodepng.a" INTERFACE_INCLUDE_DIRECTORIES "/opt/kr-deps/include")
CMAKE
cd /work/source
git config --global --add safe.directory /work/source
for p in Mentat-UTF8 Localized-UI Display-Cutscene Timing-Region ADL-Timing Intro-Logo Intro-Sync KR-Cheat KR-Final-Polish KR-Palace-Cheat KR-Render-Stability KR-Group-Labels KR-Exclusive-Groups KR-Handheld-Menu; do
  sed 's/\r$//' "/work/kr/$p-source.patch" > "/tmp/$p.patch"
  git apply --check "/tmp/$p.patch"
  git apply "/tmp/$p.patch"
done
python3 - <<'PY'
from pathlib import Path
p=Path('CMakeLists.txt')
s=p.read_text().replace('include(cmake/vcpkg-configuration.cmake)', '').replace('set(CMAKE_INTERPROCEDURAL_OPTIMIZATION ON)', 'set(CMAKE_INTERPROCEDURAL_OPTIMIZATION OFF)').replace('add_subdirectory(tests)', '# tests omitted for portable build')
p.write_text(s)
p=Path('src/CMakeLists.txt')
s=p.read_text().replace('find_package(sdl2-mixer CONFIG REQUIRED)', 'find_package(PkgConfig REQUIRED)\npkg_check_modules(DUNE_MIXER REQUIRED IMPORTED_TARGET SDL2_mixer)').replace('find_package(sdl2-ttf CONFIG REQUIRED)', 'pkg_check_modules(DUNE_TTF REQUIRED IMPORTED_TARGET SDL2_ttf)').replace('SDL2::SDL2_mixer','PkgConfig::DUNE_MIXER').replace('SDL2::SDL2_ttf','PkgConfig::DUNE_TTF').replace('dune SDL2::SDL2main','dune stdc++fs')
p.write_text(s)
p=Path('include/globals.h')
s=p.read_text()
p.write_text('#include <vector>\n'+s)
p=Path('src/stdafx.h')
s=p.read_text()
p.write_text('#ifdef __cplusplus\n#include <algorithm>\n#include <array>\n#include <limits>\n#include <vector>\n#include <memory>\n#include <string>\n#include <cstring>\n#include <cstdint>\n#include <utility>\n#include <cmath>\n#include <functional>\n#include <unordered_map>\n#include <map>\n#include <set>\n#include <type_traits>\n#include <locale>\n#include <codecvt>\n#endif\n'+s)
p=Path('src/main.cpp')
s=p.read_text()
needle='renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_TARGETTEXTURE);'
assert needle in s
s=s.replace(needle,needle+'\n    if (!renderer) renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE | SDL_RENDERER_TARGETTEXTURE);')
p.write_text(s)
PY
cmake -S . -B /work/build-arm -G Ninja -DCMAKE_BUILD_TYPE=Release -DDUNELEGACY_DATADIR=. -DCMAKE_CXX_STANDARD_LIBRARIES=-lstdc++fs
cmake --build /work/build-arm --target dunelegacy -j 4
mkdir -p /work/arm-output/lib
cp /work/build-arm/src/dunelegacy /work/arm-output/
cd /work/arm-output
# Bundle SDL and its non-platform runtime dependencies. Never replace target glibc or GPU drivers.
for lib in libSDL2-2.0.so.0 libSDL2_mixer-2.0.so.0 libSDL2_ttf-2.0.so.0; do cp -L "$PREFIX/lib/$lib" lib/; done
for pat in 'libsoxr.so' 'libfreetype.so' 'libpng16.so' 'libbz2.so' 'libz.so' 'libstdc++.so' 'libgcc_s.so' 'libgomp.so' 'libvorbis.so' 'libvorbisfile.so' 'libogg.so' 'libX11.so' 'libxcb.so' 'libXau.so' 'libXdmcp.so' 'libbsd.so'; do
  for f in /usr/lib/aarch64-linux-gnu/"$pat".* /lib/aarch64-linux-gnu/"$pat".*; do
    if [ -f "$f" ] && [[ $(basename "$f") =~ \.so\.[0-9]+$ ]]; then cp -L "$f" lib/; fi
  done
done
file dunelegacy || true
readelf -h dunelegacy > ELF-header.txt
readelf -d dunelegacy > ELF-needed.txt
{ for f in dunelegacy lib/*; do echo "$f"; readelf -V "$f" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sort -Vu | tail -1 || true; done; } > GLIBC-versions.txt
LD_LIBRARY_PATH="$PWD/lib" ldd dunelegacy > ldd.txt
cat ldd.txt
! grep -q 'not found' ldd.txt

cd /work/arm-output
gcc -shared -fPIC -Wall -Wextra -O2 -I"$PREFIX/include" /work/kr/arm64/krpad-v12.c -o libkrpad.so -ldl
gcc -Wall -Wextra -I"$PREFIX/include" /work/kr/arm64/krpad-v12-test.c -o /tmp/krpad-v12-test -L"$PREFIX/lib" -lSDL2
SDL_VIDEODRIVER=dummy LD_PRELOAD=/work/arm-output/libkrpad.so /tmp/krpad-v12-test > krpad-v12-test.txt
readelf -h libkrpad.so > krpad-ELF-header.txt
readelf -V libkrpad.so > krpad-GLIBC-versions.txt
