# iPadOS 27 TXM JIT & QEMU 10.0.12 Architecture Notes

This document records the exact low-level mechanisms required to run hardware-accelerated Apple Metal graphics (`virtio-gpu-gl-pci`) and multi-core QEMU TCG JIT (`qemu-aarch64-softmmu`) on iPadOS 27 without a jailbreak or tethered Mac.

---

## 1. The `brk #0x69` TXM JIT Handshake (`0x3a9540`)

On Apple Silicon iPads running iPadOS 26/27 with Trusted Execution Monitor (TXM), JIT memory (`WX` / dual-mapped `RX` + `RW` pages) cannot be allocated by an unblessed process unless a debugger attaches and prepares the region via TXM.

Inside UTM v5.0.9's `Frameworks/qemu-aarch64-softmmu.framework/qemu-aarch64-softmmu`, `alloc_code_gen_buffer_splitwx_vmremap` (`../tcg/region.c`) executes the following sequence at `0x3a9520`–`0x3a9544`:

```asm
0x3a9520: bl   _sysctl            ; reads kinfo_proc.kp_proc.p_flag
0x3a952c: ldr  w8, [sp, #0x68]
0x3a9530: tbz  w8, #0xb, 0x3a9544 ; skips brk #0x69 unless bit 11 (P_TRACED = 0x800) is set
0x3a9534: ldr  x8, [sp, #0x38]    ; RX JIT buffer base address
0x3a9538: mov  x0, x8             ; arg0: buffer address
0x3a953c: mov  x1, x21            ; arg1: JIT buffer size
0x3a9540: brk  #0x69              ; TXM JIT blessing trap
0x3a9544: mov  x0, x23            ; RW mirror -> mprotect(..., PROT_READ | PROT_WRITE)
```

Key consequence:
- If the debugger detaches **before** you press Play on a VM, `P_TRACED` (`0x800`) is `0`, `tbz` skips `0x3a9540`, TXM never blesses `code_gen_buffer`, and the guest spins early in kernel initialization.
- StikDebug (or LLDB) must be attached when QEMU allocates its TCG code-gen buffer, catch `brk #0x69`, bless `[x0, x0 + x1)` via `prepare_memory_region`, advance `pc` by `4` bytes, and detach cleanly.

---

## 2. Why `CFBundleDisplayName` Must Stay `"UTM"`

StikDebug 3.2.2 routes apps to JIT debug scripts in `StikDebug/JSSupport/AutoScriptAssignments.swift` by matching the target app's display name (`CFBundleDisplayName` / `CFBundleName`), **not** its bundle identifier:

```swift
AutoScriptAssignment(
    appNames: ["UTM", "DolphiniOS", "Flycast", "ARMSX2 iOS"],
    resource: ScriptResource(resourceName: "legacy", fileName: "legacy.js")
)
```

- **`legacy.js`** explicitly intercepts `brk #0x69`, reads `x0`/`x1`, invokes `prepare_memory_region(x0Num, x1Num)`, updates `pc` (`P20=${pc+4}`), and detaches (`D`).
- **`universal.js`** (the fallback used when an app's display name is changed to something like `"Omarchy UTM"`) targets `brk #0xf00d` and rejects `0x69` by default—causing QEMU to hang or fail JIT allocation.

Always re-sign UTM with a custom `CFBundleIdentifier` (e.g., `com.example.omarchy-utm`) while leaving `CFBundleDisplayName` and `CFBundleName` set to `"UTM"`.

---

## 3. ExtensionKit Helper Re-Signing (`UTM.appexpt` + `iOSHelper.appex`)

UTM v5.0.9+ ships an ExtensionKit helper extension (`Extensions/iOSHelper.appex`) declared in `Extensions/UTM.appexpt`. When changing `CFBundleIdentifier` from `com.utmapp.UTM` to `${BUNDLE_PREFIX}.omarchy-utm`, all three locations must match:

1. `UTM.app/Info.plist`:
   - `CFBundleIdentifier` -> `${BUNDLE_PREFIX}.omarchy-utm`
   - `CFBundleURLTypes[0].CFBundleURLName` -> `${BUNDLE_PREFIX}.omarchy-utm`
   - `CFBundleDisplayName` = `"UTM"`, `CFBundleName` = `"UTM"`
2. `UTM.app/Extensions/UTM.appexpt`:
   - Root dictionary key -> `${BUNDLE_PREFIX}.omarchy-utm.qemu-helper`
3. `UTM.app/Extensions/iOSHelper.appex/Info.plist`:
   - `CFBundleIdentifier` -> `${BUNDLE_PREFIX}.omarchy-utm.iOSHelper`
   - `EXAppExtensionAttributes.EXExtensionPointIdentifier` -> `${BUNDLE_PREFIX}.omarchy-utm.qemu-helper`

Both `UTM.app` and `iOSHelper.appex` require separate provisioning profiles matching their exact bundle IDs, and `UTM.app` requires:
- `com.apple.developer.kernel.increased-memory-limit = true`
- `com.apple.developer.kernel.extended-virtual-addressing = true`
- `get-task-allow = true`

---

## 4. QEMU 10.0.12 TCG Flags (`-cpu max,pauth=off` & `virtualization=off`)

Under QEMU TCG software emulation on ARM64, two architectural features add substantial per-instruction / exception-level overhead if left enabled:

1. **ARMv8.3 Pointer Authentication (`pauth`):** Emulating `PAC*` / `AUT*` instructions in TCG slows userspace and kernel branches significantly. Passing `-cpu max,pauth=off` via `QEMU.AdditionalArguments` in `config.plist` disables pointer authentication cleanly (`paca`/`pacg` disappear from `/proc/cpuinfo`) without relying on `CPUFlagsRemove` formatting quirks.
2. **EL2 Nested Virtualization (`virtualization=on`):** By default, UTM appends `virtualization=on` to `-machine virt,...`. Setting `QEMU.MachinePropertyOverride = "virtualization=off"` forces `-machine virt,virtualization=off`, avoiding EL2 hypervisor emulation overhead inside TCG.

Combined with Apple Metal GPU acceleration (`Display[0].Hardware = "virtio-gpu-gl-pci"`), 4 vCPUs (`ForceMulticore = true`), 3072 MiB RAM, and a 256 MiB `JITCacheSize`, `Omarchy iPad JIT v2` drops `hyprctl` round-trip latency from `627 ms` to `30–51 ms` and lowers iPad CPU usage from `99–101%` down to `51%` with zero thermal throttling.

---

## 5. On-Device Pairing & 1-Tap Apple Shortcuts Launch

Once paired on-device with a `.mobiledevicepairing` record inside StikDebug 3.2.2 and a local loopback VPN (`LocalDevVPN`) active:

1. **Connect `LocalDevVPN`** (enables the local tunnel for `debugserver` / `dtx` without a Mac).
2. **Run StikDebug: Enable JIT** targeting `UTM` (attaches over the local loopback tunnel, selects `legacy.js` automatically, handles `brk #0x69`, and detaches).
3. **Run UTM: Start Virtual Machine** targeting your `Omarchy iPad JIT v2` VM UUID.

Chaining those three actions in a single Apple Shortcut pinned to the iPadOS Home Screen gives true one-tap cold boots (~17.4s systemd boot) or near-instant resumes from UTM Live Snapshots.
