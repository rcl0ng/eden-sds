#!/usr/bin/env bash
set -euo pipefail
cd sds-host-kit
cat source/part-* > Source.zip
printf '%s  %s\n' "$(cat source.sha256)" Source.zip | sha256sum -c -
unzip -oq Source.zip -d build-src
cd build-src/source
# Linux's header-case aliases recurse on Windows' case-insensitive filesystem.
find shims -type f ! -name defs.h -delete
curl -fL --retry 3 https://github.com/LizardByte/build-deps/releases/download/v2026.910.121303/Windows-AMD64-ffmpeg.tar.gz -o ffmpeg.tar.gz
printf '%s  %s\n' ee79a7a295e8fbd24305a3f4ec94a06f550e0b52f49cb1c4535f649e2dd8b234 ffmpeg.tar.gz | sha256sum -c -
tar xzf ffmpeg.tar.gz
mkdir -p ucrt64/include
# MinHook headers use this casing in Sunshine; the package provides MinHook.h.
cp /ucrt64/include/MinHook.h ucrt64/include/ 2>/dev/null || cp /ucrt64/include/minhook/MinHook.h ucrt64/include/
cat > env <<'ENV'
export V=/ucrt64
export CC=gcc CXX=g++
ENV
# Use the already-audited source list and compiler defines, failing on any error.
python - <<'PY'
from pathlib import Path
# Current WinPthreads provides these SDK time entry points itself.
p=Path('multi/src/compat.c')
s=p.read_text();s=s[:s.index('int clock_gettime64(')];p.write_text(s)
p=Path('compile')
s=p.read_text()
s=s.replace('|| { echo "$F"; grep \'error:\' $o.log|head -2; }','|| { cat $o.log; exit 1; }')
p.write_text(s)
PY
mkdir -p cmake-build-link dist
cp ../../../sds-native-kit/host-patches/sds_routes.h multi/src/
cp ../../../sds-native-kit/host-patches/sds_audio.cpp multi/src/
cp ../../../sds-session-fix/patches/{sds.h,sds.cpp,sds_seats.h,stream.cpp,nvhttp.cpp,input.h,input.cpp} multi/src/
cp ../../../sds-session-fix/patches/windows_input.cpp multi/src/platform/windows/input.cpp
cp ../../../sds-arcade6/host/sds_geometry.h multi/src/
cp ../../../sds-arcade6/host/{sds.cpp,input.h,input.cpp,entry_handler.cpp,sds_crash.h,sds_release_gate.h,confighttp.cpp} multi/src/
cp ../../../sds-arcade6/host/windows_input.cpp multi/src/platform/windows/input.cpp
for name in sds.cpp stream.cpp nvhttp.cpp input.cpp entry_handler.cpp confighttp.cpp platform_windows_input.cpp; do
 rm -f "cmake-build-link/multi_src_$name.o" "cmake-build-link/multi_src_$name.o.done"
done

# The cached placement and audio objects include the changed route contract.
rm -f cmake-build-link/multi_src_sds.cpp.o* cmake-build-link/multi_src_sds_audio.cpp.o*
cp ../../../sds-native-kit/host-patches/routes.cpp ../../tests/routes.cpp
build_one(){
  local f="$1";local o="cmake-build-link/${f//\//_}.o"
  if [[ -s "$o" && -f "$o.done" ]];then return;fi
  echo "Compiling $f"
  if ! FLAGS='' bash compile "$f";then return 255;fi
  touch "$o.done"
}
export -f build_one
xargs -P2 -I{} bash -c 'build_one "$1"' _ '{}' < sources.txt
# Keep optional MSVC/MinGW ABI duplicates confined to the existing compatibility bridge.
g++ -static -s -Wl,-Map,dist/SDS-Arcade6.map -o dist/SunshineDualScreen.exe cmake-build-link/*.o \
 -Wl,--allow-multiple-definition,--gc-sections,--start-group \
 -L/ucrt64/lib -Lffmpeg/lib \
 -lavcodec -lavutil -lswscale -lcbs -lx264 -lx265 -lSvtAv1Enc -lhdr10plus -lvpl \
 -lboost_log_setup-mt -lboost_log-mt -lboost_filesystem-mt -lboost_thread-mt \
 -lboost_chrono-mt -lboost_atomic-mt -lboost_program_options-mt -lboost_process-mt \
 -lopus -lMinHook -lminiupnpc $(pkg-config --static --libs libcurl openssl) \
 -lwldap32 -lavrt -ld3d11 -ld3dcompiler -ldwmapi -ldxgi -liphlpapi -lksuser \
 -lntdll -lsetupapi -lshlwapi -lsynchronization -luserenv -lws2_32 -lwsock32 \
 -lwtsapi32 -lversion -lole32 -loleaut32 -lwinmm -luuid -lmfplat -lmfuuid \
 -lstrmiids -lcrypt32 -lcryptui -lbcrypt -lsecur32 -lgdi32 -lshcore -ldbghelp \
 -lcfgmgr32 -ldxguid -ldnsapi -ladvapi32 -lwininet -lwinhttp -lpowrprof \
 -lruntimeobject -lmmdevapi -lwlanapi -lssp -lwinpthread -lkernel32 -luser32 \
 -lshell32 -ladvapi32 -lole32 -Wl,--end-group
# Route contract: all original consoles, new Gear seats, and nested TP cores.
cp multi/src/sds_routes.h ../../tests/sds_routes.h
g++ -std=c++20 -DWIN32_LEAN_AND_MEAN -DNOMINMAX ../../tests/routes.cpp -o routes.exe
./routes.exe
cp dist/SunshineDualScreen.exe ../../payload/
objdump -p dist/SunshineDualScreen.exe > ../../payload/pe-imports.txt

g++ -std=c++20 -I../../../sds-session-fix/patches ../../../sds-session-fix/tests/seats.cpp -o seat-tests.exe
./seat-tests.exe



cp dist/SDS-Arcade6.map ../../payload/
