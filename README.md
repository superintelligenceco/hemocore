# HEMOCORE

**One-thumb neon orbital bullet-heaven survivor written 100% in [Blood](https://github.com/anomalyco/blood) — shipping to iOS (Metal), Android (Vulkan 1.1), and Web (WebAssembly / PWA) from a single pure-Blood codebase.**

> **Play right now on mobile or desktop:** [https://superintelligenceco.github.io/hemocore/](https://superintelligenceco.github.io/hemocore/)

---

## Architecture

One pure-Blood game core (`caps: []`, zero heap allocations in the 60fps simulation tick enforced by `@budget(max_heap_allocs: 0)`) renders through Blood's `ui.View<Msg>` using strictly cross-platform `QuadInst` + `TextRun` primitives for pixel-identical rendering across:

| Target | Blood Surface | Native GPU Backend | Output Artifact |
| :--- | :--- | :--- | :--- |
| **iOS (App Store)** | `ui.ios.Surface<Msg>` | Metal (`BloodViewController.m` + `mac/metal_mac.m`) | `libhemocore.a` (`ios-arm64` + `ios-sim-arm64`) + `BloodApp.h` |
| **Android (Google Play)** | `ui.android.Surface<Msg>` | Vulkan 1.1 (`ANativeActivity` C23 host, zero Java) | `libhemocore_android.so` (`arm64-v8a`) |
| **Web / Mobile PWA** | `ui.web.Surface<Msg>` | WebGPU / Canvas 2D + Procedural Web Audio | `surface.wasm` (731 KB, zero Wasm imports) |

---

## Gameplay Features

- **One-thumb 1:1 relative drag steering** anywhere in the arena (plus WASD / Arrow keys on desktop).
- **Auto-aiming Plasma Cannon** with lock-on targeting, multi-shot spread, piercing bolts, and Overclock fire rate.
- **Overdrive Nova** — builds from kills & XP orbs; tap the bottom Nova bar (or Space / double-tap) to trigger a massive shockwave that vaporizes all enemy bullets, knocks back & damages enemies, and grants brief invulnerability.
- **5 Enemy Archetypes:** Swarmer, Sniper (aimed crimson projectiles), Splitter (bursts into 3 fast MiniSplits), Charger (telegraphed high-speed dash), and **Dreadnought Boss** every 5 waves with ring barrages & dedicated boss HP bar.
- **8 Stackable Roguelike Upgrades** (3-card draft on every level-up):
  1. `TWIN VOLLEY` — +1 plasma stream per shot
  2. `ORBIT BLADES` — rotating cyan plasma shields around your ship
  3. `OVERCLOCK` — +22% cannon fire rate
  4. `PIERCING BOLT` — bolts punch through additional enemies
  5. `MAGNET CORE` — massive XP & heal orb pull radius
  6. `NOVA SURGE` — faster Overdrive charge & larger blast radius
  7. `VAMPIRE CORE` — +1 Max HP & immediate hull repair
  8. `SHOCK MINES` — periodic proximity plasma mines
- **Zero-dependency binary persistence** — 32-byte `HEMO` v1 binary snapshot (`best_score`, `best_wave`, `total_kills`, `runs_played`, `muted`) wired to `localStorage` on Web, `NSDataWritingAtomic` on iOS, and `ANativeActivity` saved state on Android.
- **Zero-FFI sound-event bitmask** — Blood emits a 10-bit `sfx_mask` per frame (`SFX_SHOOT`..`SFX_GAME_OVER`) consumed by Web Audio (Web) / AVAudioEngine + Haptics (iOS) / AAudio (Android).

---

## Build & Package

### 1. Check, Lint & Test

```bash
blood check
blood lint
```

### 2. WebAssembly / Mobile PWA (Instant Playable Build)

```bash
BLOOD_REPO=/path/to/blood ./platforms/web/build-web.sh
python3 -m http.server 8080 --directory dist/web
```

### 3. iOS App Store (`ios-arm64` + `ios-sim-arm64` Staticlibs)

```bash
BLOOD_REPO=/path/to/blood ./platforms/ios/build-ios.sh
```

Then on macOS with Xcode & your Apple Developer account:
1. Build the XCFramework:
   ```bash
   xcodebuild -create-xcframework \
     -library dist/ios/device/libhemocore.a -headers dist/ios/host/ios \
     -library dist/ios/sim/libhemocore.a -headers dist/ios/host/ios \
     -output dist/ios/HemocoreCore.xcframework
   ```
2. Create an iOS App target (`com.superintelligenceco.hemocore`) in Xcode, add `dist/ios/HemocoreCore.xcframework`, `dist/ios/host/AppDelegate.swift`, `dist/ios/host/Info.plist`, `dist/ios/host/ios/BloodViewController.{h,m}`, and `dist/ios/host/mac/{metal_mac.m,shaders.metal,ui_abi.h,ui_types.h}`.
3. Link `Metal.framework`, `QuartzCore.framework`, `CoreText.framework`, `UIKit.framework` → **Product → Archive → Distribute App (App Store Connect)**.

### 4. Android Google Play (`arm64-v8a` Zero-Java Vulkan `NativeActivity`)

```bash
export BLOOD_REPO=/path/to/blood
export ANDROID_NDK=/path/to/android-ndk-r27c
./platforms/android/build-android.sh
```

Then package `dist/android/AndroidManifest.xml` + `dist/android/jniLibs/arm64-v8a/libhemocore_android.so` into a signed `.aab` via Gradle or `bundletool` and upload to **Google Play Console**.

---

## Project Layout

```text
hemocore/
├── package.blood              # Pure-Blood core package manifest (caps: [])
├── src/
│   ├── model.blood            # State, fixed-size entity pools, RNG, 32B snapshot codec
│   ├── sim.blood              # @budget(max_heap_allocs: 0) 60fps simulation & input
│   ├── render.blood           # Pure ui.View<Msg> renderer (QuadInst + TextRun)
│   └── hemocore_tests.blood   # Snapshot, deterministic sim, Nova, & headless ui.Scene tests
└── platforms/
    ├── web/                   # ui.web.Surface wasm32 host, PWA manifest, Web Audio synth
    ├── ios/                   # ui.ios.Surface staticlib entry, AppDelegate.swift, Info.plist
    └── android/               # ui.android.Surface cdylib entry, AndroidManifest.xml, NDK host
```

Built by [SuperintelligenceCo](https://github.com/superintelligenceco).
