#!/usr/bin/env bash
# Build HEMOCORE for WebAssembly (`wasm32-unknown-unknown`) using Blood's `ui.web` host.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
game_root="$(cd "$here/../.." && pwd)"
blood_repo="${BLOOD_REPO:-$(cd "$game_root/../../blood-repo" && pwd)}"
out="${1:-$game_root/dist/web}"
stage="$game_root/.build/web-stage"
blood="${BLOOD:-$HOME/.blood/bin/blood}"

mkdir -p "$stage/pkg/hemocore_web" "$out"

libs=(std pkg/verify pkg/abi pkg/ui)
for lib in "${libs[@]}"; do
    rsync -ac --delete "$blood_repo/$lib/" "$stage/$lib/"
done

printf 'Workspace { members: ["std", "pkg/verify", "pkg/abi", "pkg/ui", "pkg/ui/tokens", "pkg/ui/authority", "pkg/ui/doc", "pkg/ui/handoff", "pkg/ui/render_plan", "pkg/ui/web", "pkg/hemocore_web"] }\n' > "$stage/workspace.blood"

cp "$here/package.blood" "$here/frame.blood" "$stage/pkg/hemocore_web/"
cp "$game_root/src/model.blood" "$game_root/src/sim.blood" "$game_root/src/render.blood" "$stage/pkg/hemocore_web/"

if [[ "${SKIP_WASM_COMPILE:-0}" != "1" || ! -f "$stage/surface.wasm" ]]; then
(
    cd "$stage"
    export BLOOD_STD_STORE=0
    "$blood" --db db load .
    "$blood" --db db build hemocore_web --cdylib --opt=2 --target wasm32-unknown-unknown -o surface.wasm
)
fi

cp "$blood_repo/pkg/ui/web/js/"{abi.js,trap.js,host.js,window.js,render.js,editor.js} "$stage/surface.wasm" "$out/"
cp "$stage/pkg/ui/linux/shaders.wgsl.inc" "$out/ui.wgsl"
cp "$here/index.html" "$here/manifest.webmanifest" "$here/icon.svg" "$out/"

# Inject HEMOCORE SFX + localStorage binary snapshot hooks into the staged dist/web/window.js.
python3 - "$out/window.js" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
src = p.read_text()

open_anchor = "  if (!handle) throw Error('Failed to open window')"
open_patch = open_anchor + """
  let snapPtr = 0
  if (typeof e.load_surface_snapshot === 'function' && typeof window !== 'undefined' && window.__hemocoreLoadSave) {
    const saved = window.__hemocoreLoadSave()
    if (saved && saved.length >= 32) {
      const sp = guard(() => alloc(saved.length))
      new Uint8Array(e.memory.buffer, sp, saved.length).set(saved)
      guard(() => e.load_surface_snapshot(handle, sp, saved.length))
      e.blood_free(sp, saved.length)
    }
  }
  const flushSave = () => {
    if (dead || typeof e.save_surface_snapshot !== 'function' || typeof window === 'undefined' || !window.__hemocoreStoreSave) return
    if (!snapPtr) snapPtr = alloc(64)
    const n = e.save_surface_snapshot(handle, snapPtr, 64) >>> 0
    if (n >= 32 && n <= 64) {
      window.__hemocoreStoreSave(new Uint8Array(e.memory.buffer, snapPtr, n).slice())
    }
  }
  if (typeof window !== 'undefined') window.addEventListener('pagehide', flushSave)"""

step_anchor = "        const ok = e.step_surface(\n          handle, nowNs, kind, mods, a, b, headerPtr, HEADER_WORDS,\n        )"
step_patch = step_anchor + """
        if (ok && typeof e.take_surface_sfx === 'function' && typeof window !== 'undefined') {
          const sfx = e.take_surface_sfx(handle) >>> 0
          if (sfx) {
            if (window.__hemocoreSfx) window.__hemocoreSfx(sfx)
            if (sfx & (16 | 512)) flushSave()
          }
        }"""

assert open_anchor in src, "open_anchor not found in window.js"
assert step_anchor in src, "step_anchor not found in window.js"
src = src.replace(open_anchor, open_patch, 1).replace(step_anchor, step_patch, 1)
p.write_text(src)
print("Patched dist/web/window.js with HEMOCORE SFX + snapshot hooks.")
PY

ls -lh "$out/surface.wasm"
echo "Built HEMOCORE WebAssembly bundle -> $out"
