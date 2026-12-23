#!/usr/bin/env bash
# Build HEMOCORE native Android cdylib (`aarch64-linux-android`) + Blood's C23 Vulkan 1.1
# `ANativeActivity` host with direct 2D game thumb steering for zero-Java Google Play APKs/AABs.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
game_root="$(cd "$here/../.." && pwd)"
blood_repo="${BLOOD_REPO:-$(cd "$game_root/../../blood-repo" && pwd)}"
out="${1:-$game_root/dist/android}"
stage="$game_root/.build/android-stage"
blood="${BLOOD:-$HOME/.blood/bin/blood}"
abi="${ANDROID_ABI:-arm64-v8a}"
target="${BLOOD_ANDROID_TARGET:-aarch64-linux-android}"
api="${ANDROID_API:-28}"

mkdir -p "$stage/pkg/hemocore_android" "$out/jniLibs/$abi" "$out/host"

libs=(std pkg/verify pkg/abi pkg/ui)
for lib in "${libs[@]}"; do
    rsync -ac --delete "$blood_repo/$lib/" "$stage/$lib/"
done

printf 'Workspace { members: ["std", "pkg/verify", "pkg/abi", "pkg/ui", "pkg/ui/tokens", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/android", "pkg/hemocore_android"] }\n' > "$stage/workspace.blood"

cp "$here/package.blood" "$here/android_entry.blood" "$stage/pkg/hemocore_android/"
cp "$game_root/src/model.blood" "$game_root/src/sim.blood" "$game_root/src/render.blood" "$stage/pkg/hemocore_android/"
cp "$here/AndroidManifest.xml" "$out/AndroidManifest.xml"

# 1. Compile Blood game core + `ui.android.Surface` to an Android C-ABI cdylib (`libhemocore_blood.so`).
(
    cd "$stage"
    export BLOOD_STD_STORE=0
    "$blood" --db db load .
    "$blood" --db db build hemocore_android --emit cdylib --opt=2 --target "$target" \
        -o "$out/jniLibs/$abi/libhemocore_blood.so"
)

# 2. Stage Blood's C23 Vulkan 1.1 ANativeActivity host and patch direct 2D game touch tracking.
rsync -ac --delete "$blood_repo/pkg/ui/android/host/" "$out/host/c/"
cp "$blood_repo/pkg/ui/android/AndroidApp.h" "$out/host/"

python3 - "$out/host/c/native_activity.c" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
src = p.read_text()
# Route finger movement directly as EV_MOVE for 1:1 2D thumb steering instead of vertical EV_SCROLL.
anchor = "if (!host->dragging && hypotf(x_dp - host->origin_x_dp, y_dp - host->origin_y_dp) > 7.0f)"
if anchor in src:
    src = src.replace(anchor, "if (false /* HEMOCORE direct 2D touch steering */ && !host->dragging && hypotf(x_dp - host->origin_x_dp, y_dp - host->origin_y_dp) > 7.0f)", 1)
    p.write_text(src)
    print("Patched staged native_activity.c for 1:1 2D game thumb steering.")
else:
    print("Note: native_activity.c touch helper signature differed; keeping default host.")
PY

# 3. If ANDROID_NDK is installed, compile & link the final libhemocore_android.so for Google Play!
if [[ -n "${ANDROID_NDK:-}" ]]; then
    host_tag="$(ls "$ANDROID_NDK/toolchains/llvm/prebuilt" | head -n 1)"
    cc="$ANDROID_NDK/toolchains/llvm/prebuilt/$host_tag/bin/${target}${api}-clang"
    objs=()
    for src in native_activity vulkan_android vulkan_text_android text_android text_atlas_android bootstrap_android; do
        "$cc" -std=c23 -O2 -Wall -Wextra -fPIC -fvisibility=hidden -c \
            -I "$blood_repo/pkg/ui" -I "$out/host" \
            "$out/host/c/${src}.c" -o "$out/host/${src}.o"
        objs+=("$out/host/${src}.o")
    done
    "$cc" -shared "${objs[@]}" -L"$out/jniLibs/$abi" -lhemocore_blood \
        -landroid -llog -lm -ldl -Wl,-rpath,'$ORIGIN' \
        -o "$out/jniLibs/$abi/libhemocore_android.so"
    ls -lh "$out/jniLibs/$abi/libhemocore_blood.so" "$out/jniLibs/$abi/libhemocore_android.so"
    echo "Built Google Play native libraries -> $out/jniLibs/$abi/"
else
    echo "Built Blood Android cdylib -> $out/jniLibs/$abi/libhemocore_blood.so"
    echo "Set ANDROID_NDK=/path/to/ndk and re-run to link libhemocore_android.so for APK/AAB packaging."
fi
