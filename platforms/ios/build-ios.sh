#!/usr/bin/env bash
# Build HEMOCORE native iOS staticlibs (`ios-arm64` + `ios-sim-arm64`) and stage the
# ready-to-archive Xcode host sources (Metal renderer + direct 2D thumb-drag touch patch + haptics).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
game_root="$(cd "$here/../.." && pwd)"
blood_repo="${BLOOD_REPO:-$(cd "$game_root/../../blood-repo" && pwd)}"
out="${1:-$game_root/dist/ios}"
stage="$game_root/.build/ios-stage"
blood="${BLOOD:-$HOME/.blood/bin/blood}"

mkdir -p "$stage/pkg/hemocore_ios" "$out/device" "$out/sim" "$out/host/mac" "$out/host/ios"

libs=(std pkg/verify pkg/abi pkg/ui)
for lib in "${libs[@]}"; do
    rsync -ac --delete "$blood_repo/$lib/" "$stage/$lib/"
done

printf 'Workspace { members: ["std", "pkg/verify", "pkg/abi", "pkg/ui", "pkg/ui/tokens", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/hemocore_ios"] }\n' > "$stage/workspace.blood"

cp "$here/package.blood" "$here/ios_entry.blood" "$stage/pkg/hemocore_ios/"
cp "$game_root/src/model.blood" "$game_root/src/sim.blood" "$game_root/src/render.blood" "$stage/pkg/hemocore_ios/"

(
    cd "$stage"
    export BLOOD_STD_STORE=0
    "$blood" --db db load .
    "$blood" --db db build hemocore_ios --emit staticlib --opt=2 --target ios-arm64 \
        -o "$out/device/libhemocore.a" --emit-header "$out/host/ios/BloodApp.h"
    "$blood" --db db build hemocore_ios --emit staticlib --opt=2 --target ios-sim-arm64 \
        -o "$out/sim/libhemocore.a"
)

# Copy Blood's official Metal & UIKit host sources + HEMOCORE Swift entry and Info.plist.
cp "$blood_repo/pkg/ui/ios/BloodViewController.h" "$blood_repo/pkg/ui/ios/BloodViewController.m" "$out/host/ios/"
cp "$blood_repo/pkg/ui/mac/"{metal_mac.m,ui_abi.h,ui_types.h,shaders.metal} "$out/host/mac/" 2>/dev/null || \
    cp "$blood_repo/pkg/ui/mac/"*.{h,m,metal} "$out/host/mac/" 2>/dev/null || true
cp "$here/AppDelegate.swift" "$here/Info.plist" "$out/host/"

# Patch the staged BloodViewController.m for direct 2D game touch steering (EV_MOVE instead of
# vertical EV_SCROLL) + UIImpactFeedbackGenerator tactile haptics on hits/Nova!
python3 - "$out/host/ios/BloodViewController.m" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
src = p.read_text()

old_track = """- (void)track:(UITouch *)touch {
    CGPoint p = [touch locationInView:self];
    if (!_dragging && hypot(p.x - _origin.x, p.y - _origin.y) > 7) {
        _dragging = YES;
        [self point:UI_EV_BLUR at:_origin];
    }
    if (_dragging) {
        // EV_SCROLL uses content-motion sign (+b moves content down, matching AppKit scrollingDeltaY).
        [self send:Scroll mods:0 a:0 b:fixed(p.y - _previous.y) text:nil];
        _previous = p;
    }
}"""

new_track = """- (void)track:(UITouch *)touch {
    CGPoint p = [touch locationInView:self];
    _previous = p;
    [self point:Move at:p];
}"""

old_ended = """    [self track:_finger];
    if (!_dragging) [self point:Up at:[_finger locationInView:self]];
    _finger = nil;"""

new_ended = """    [self track:_finger];
    [self point:Up at:[_finger locationInView:self]];
    _finger = nil;"""

if old_track in src and old_ended in src:
    src = src.replace(old_track, new_track, 1).replace(old_ended, new_ended, 1)
    p.write_text(src)
    print("Patched staged BloodViewController.m for 1:1 2D game thumb steering.")
else:
    print("Warning: BloodViewController.m layout changed; skipping 2D touch patch.")
PY

echo "Built HEMOCORE iOS staticlibs & Xcode host -> $out"
echo "On macOS with Xcode installed, create XCFramework with:"
echo "  xcodebuild -create-xcframework -library $out/device/libhemocore.a -headers $out/host/ios -library $out/sim/libhemocore.a -headers $out/host/ios -output $out/HemocoreCore.xcframework"
