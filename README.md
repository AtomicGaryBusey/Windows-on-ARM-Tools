# Windows-on-ARM-Tools

Tools and probes for **Windows on Arm**: script and verify the per-program x86 emulation
settings of Microsoft's **Prism** emulator, and measure what each one actually changes.

> **Unofficial and not affiliated with Microsoft.** Microsoft, Windows and Prism are trademarks
> of Microsoft Corporation, used here only to name the software these tools work with. Nothing
> here is endorsed by Microsoft. NVIDIA and RTX Spark are trademarks of NVIDIA Corporation, named
> only to identify the machine the measurements were taken on.

## Why this exists

On Windows on Arm, x86 and x64 programs run under emulation, and every program can be given its
own emulation settings: Properties → Compatibility → *Windows on Arm* → *Change emulation
settings*. Microsoft [documents what each option does](https://learn.microsoft.com/windows/arm/apps-on-arm-program-compat-troubleshooter),
but not how it is stored, so the options can only be set by clicking through a dialog, one
program at a time, with no record of which mode a run used. That makes A/B testing slow, and
results you can't attribute to a mode.

This repo provides:
- **the registry name of every option.** All 15, each proven by driving the real dialog and
  reading back what it writes.
- **a script that sets, reads back and clears them.**
- **probes that measure what each option changes**, so "this setting does X" is a measurement
  rather than folklore.

## The settings, measured

Per program, under `HKCU\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers`
(`HKLM` for all users). The value name is the exe's full path and the data is `~ FLAG FLAG …`.
The flag names come from `C:\Windows\System32\acppage.dll`, the Compatibility page itself.

| Flag | Dialog option | For | Measured effect when set by script |
|---|---|---|---|
| `ARM64FORCEX86ONLY` | Hide x64 emulation capability | x86 | CPUID drops long mode / SYSCALL / LAHF64; `GetNativeSystemInfo` reports x86 |
| `ARM64SHOWAVX` | Show newer emulated CPU features | x86 | CPUID reports XSAVE, OSXSAVE, AVX, AVX2 (hidden from 32-bit by default) |
| `ARM64HIDEAVX` | Hide newer emulated CPU features | x64 | CPUID hides AVX, AVX2, FMA, F16C, XSAVE/OSXSAVE, MOVBE, RDRAND, BMI1/2, LZCNT |
| `ARM64JITCACHEDISABLED` | Disable application cache | both | not yet measured (`Test-PrismAppCache.ps1`, needs admin) |
| `ARM64CHPEDISABLED` | Disable hybrid execution mode | x86 | `ntdll`, `kernel32` and `kernelbase` load as plain x86 instead of hybrid (CHPE) |
| `ARM64MISCLIGHTWEIGHTFIXES` | Additional lightweight emulation protections | both | none seen; it concerns binaries carrying MSVC volatile metadata |
| `ARM64INTERNALSELFMODRESTRICTED` | Strict self-modifying code support | both | **fixes stale self-modifying code** in 64-bit processes (see below) |
| `ARM64FASTSELFMODDISABLED` | Disable RWX page performance optimization | both | none seen |
| `ARM64ENABLESTRONGFLOAT` | Disable floating point optimization | both | x87 becomes 80-bit; precision and status flags match the Intel SDM |
| `ARM64SAFEEMULATION` | Emulation settings group: Safe emulation | both | same as hybrid execution off, on these probes |
| `ARM64STRICTEXECUTION` | Emulation settings group: Strict execution | both | hybrid execution off **and** strict self-modifying code |
| `ARM64VERYSTRICTEXECUTION` | Emulation settings group: Very strict execution | both | same as Strict, on these probes |
| `ARM64BARRIERSX87_SIMD_ATOMIC` | Multi-core settings: Strict multi-core operation | both | none seen (no ordering violations to fix even at Fast) |
| `ARM64BARRIERSSTRINGSTORES` | Multi-core settings: Very strict multi-core operation | both | none seen (same) |
| `ARM64SINGLECORESPECIFIC` | Multi-core settings: Force single-core operation | both | all threads run on one CPU; the APIs still report every CPU |

The defaults ("Default" group, "Fast" multi-core) write nothing. The x86-only options are greyed
out in the dialog for x64 programs and vice versa; the script warns if you set one anyway.

**Practical findings:**
- **None of the presets turns on 80-bit x87**, not even *Very strict*. For old x87-heavy
  software, set *Disable floating point optimization* on its own.
- **At Default, a 64-bit program that rewrites the very next instruction and runs straight into
  it gets the old code.** The Intel SDM requires the new code; no x86 hardware was measured here.
  The 32-bit build of the same probe is correct, and *Strict self-modifying code support* (or
  the Strict / Very strict presets) fixes it. It reproduces on both measured machines (two SoCs,
  two Prism builds). The same probe under Wine+FEX and Wine+Box64 (on an NVIDIA DGX Spark) runs
  the new code in every case, so among those three the gap is Prism's.
- **No x86 store-ordering violation was observed under Prism, even at "Fast"**, for plain, SSE, x87 and string
  stores, in a message-passing litmus test.

"None seen" means these probes did not see an effect, not that the option does nothing. Full
data, per machine:
- [`data/win11-26h1-build28000/`](data/win11-26h1-build28000/): NVIDIA RTX Spark, the complete set
  (dialog survey, x87 probes, both positive controls).
- [`data/win11-25h2-build26220-x13s/`](data/win11-25h2-build26220-x13s/): Snapdragon 8cx Gen 3. Every
  behavioural result matches. One difference: at Default, 32-bit CPUID advertises SEP and SYSCALL
  on the RTX Spark but not on the X13s. The older Prism build is the more plausible cause, but
  that is not established.

## Contents

| Path | What it is |
|---|---|
| [`prism-flags/Set-PrismFlags.ps1`](prism-flags/Set-PrismFlags.ps1) | Set, show and clear a program's Prism flags. Reads every change back, keeps unrelated compatibility layers, refuses unknown names. No admin needed (`-AllUsers` for HKLM). |
| [`prism-flags/Survey-PrismDialog.ps1`](prism-flags/Survey-PrismDialog.ps1) | Proves which flag each dialog option writes, by driving the real dialog on throwaway copies. **Re-run after every Windows update.** |
| [`prism-flags/Measure-PrismFlagEffects.ps1`](prism-flags/Measure-PrismFlagEffects.ps1) | Runs any set of probes against every flag and reports only the answers that move. Noise-masked, with positive controls that must fire. |
| [`prism-flags/Test-PrismAppCache.ps1`](prism-flags/Test-PrismAppCache.ps1) | Elevated check of *Disable application cache* via `C:\Windows\XtaCache`. |
| [`probes/prism-env.c`](probes/prism-env.c) | What a process sees: CPU counts vs where threads land, `IsWow64Process2` / `GetMachineTypeAttributes`, hybrid (CHPE) system DLLs. |
| [`probes/prism-smc.c`](probes/prism-smc.c) | Self-modifying code: does fresh code run after a patch, in four situations? |
| [`probes/prism-memorder.c`](probes/prism-memorder.c) | x86 store-ordering (TSO) litmus test with plain, SSE, x87 and string stores. |
| [`probes/arm64x-export-hook.c`](probes/arm64x-export-hook.c) | Can an x64 program inline-hook `d3d11`/`dxgi` exports (as ReShade-style tools do)? Also dumps the ARM64X fast-forward sequence. |
| [`probes/cpuidprobe.c`](probes/cpuidprobe.c) | The CPUID answers a program sees. The flag matrix's buildable positive control (32-bit build: *Show newer emulated CPU features* must turn AVX on). |
| [`tests/Test-SetPrismFlags.ps1`](tests/Test-SetPrismFlags.ps1) | Regression suite for `Set-PrismFlags.ps1`: 30 cases, no admin. |
| [`data/`](data/) | Measured results, per Windows build. |

## Prerequisites

**Everyone:**
- **Windows 11 on Arm (ARM64).** Prism and its per-program settings exist only there. Measured on
  build 28000; other builds may differ (see *Scope and honesty*).
- **PowerShell 7** (`pwsh`, from the Microsoft Store or `winget install Microsoft.PowerShell`).
  `Set-PrismFlags.ps1` also runs in the built-in Windows PowerShell 5.1. The other scripts call
  `pwsh` themselves.
- **Git** to clone the repo (`winget install Git.Git`). If you download a ZIP instead, Windows
  marks the scripts as downloaded and the default execution policy blocks them: run
  `Get-ChildItem -Recurse *.ps1 | Unblock-File` once, or start each one with
  `pwsh -ExecutionPolicy Bypass -File ...`.

**Per script:**

| Script | Admin | Also needs |
|---|---|---|
| `Set-PrismFlags.ps1` | no (`-AllUsers` writes HKLM, which does) | nothing else |
| `tests/Test-SetPrismFlags.ps1` | no | nothing: it copies Windows' own `SysWOW64\cmd.exe` |
| `Measure-PrismFlagEffects.ps1` | no | probe exes (build them as below). Include `cpuidprobe32.exe`, the positive control you can build; without a control the run ends with *no verdict* (exit 4) |
| `Survey-PrismDialog.ps1` | no | `pwsh -STA`; an **interactive, unlocked desktop** (it drives real windows for about 2 minutes, so don't click in them); an **English Windows display language**, because it finds the dialogs and the *Compatibility* page by their English names (Explorer's *File name extensions* setting may be either way; both window titles are handled since v0.1.9); one x86 and one x64 exe to copy |
| `Test-PrismAppCache.ps1` | **yes** | read access to `C:\Windows\XtaCache`; a probe exe |

**To build the probes:** a C compiler that targets x86/x64 Windows. Either
[Zig](https://ziglang.org) on the Arm machine itself (`winget install --id zig.zig --architecture arm64`),
or mingw-w64 on another machine (`gcc-mingw-w64` on Debian/Ubuntu). No Visual Studio is needed.

**Notes for automated agents** (an AI coding agent driving these scripts, or a CI job):
- Run each script as `pwsh -NoProfile -File <script> ...` and read its **exit code**. Each
  script's header documents its codes; a non-zero exit is a result, not noise.
- **HKCU is per user.** An elevated shell started with a *different* administrator account reads
  and writes that account's HKCU, not yours. Set flags as the user who will run the program.
- **Never edit the `Layers` key with `Set-ItemProperty`/`Remove-ItemProperty`:** their `-Name` is
  a wildcard pattern, and exe paths can contain `[ ]`. Use `Set-PrismFlags.ps1`, which uses
  literal registry access.
- **Do not run the survey from a session without a visible desktop** (an SSH session, a scheduled
  task, a service), and tell the person at the machine before it starts.
- From Git Bash, pass Windows-style paths (`C:\...`) to these scripts.
- A flag value in the registry is a request, not proof of an effect. Pair any change with a probe
  whose answer should move.

## Quick start

```powershell
# What does each flag do, and how is that known?
.\prism-flags\Set-PrismFlags.ps1 -List

# Show, set, clear (paths may be comma lists or wildcards)
.\prism-flags\Set-PrismFlags.ps1 -Path C:\Games\Old\game.exe
.\prism-flags\Set-PrismFlags.ps1 -Path C:\Games\Old\game.exe -Add ARM64ENABLESTRONGFLOAT
.\prism-flags\Set-PrismFlags.ps1 -Path C:\Games\Old\game.exe -Clear
```

**Record the flags with every result.** A run is only attributable to a Prism mode if you can
show the exe's `Layers` value at the time: `Set-PrismFlags.ps1 -Path <exe>` prints it.

## Building the probes

Cross-compiled with mingw-w64; no toolchain is needed on the Arm machine itself.

```sh
i686-w64-mingw32-gcc-win32   -O1 -o prism-env32.exe      probes/prism-env.c -lpsapi
x86_64-w64-mingw32-gcc-win32 -O1 -o prism-env64.exe      probes/prism-env.c -lpsapi
i686-w64-mingw32-gcc-win32   -O1 -o prism-smc32.exe      probes/prism-smc.c
x86_64-w64-mingw32-gcc-win32 -O1 -o prism-smc64.exe      probes/prism-smc.c
i686-w64-mingw32-gcc-win32   -O2 -msse2 -o prism-memorder32.exe probes/prism-memorder.c
x86_64-w64-mingw32-gcc-win32 -O2 -o prism-memorder64.exe probes/prism-memorder.c
x86_64-w64-mingw32-gcc-win32 -O0 -o arm64x-hook64.exe    probes/arm64x-export-hook.c
i686-w64-mingw32-gcc-win32   -O1 -o cpuidprobe32.exe     probes/cpuidprobe.c
x86_64-w64-mingw32-gcc-win32 -O1 -o cpuidprobe64.exe     probes/cpuidprobe.c
```

**Or on the Arm machine itself, with Zig** (`winget install zig.zig --architecture arm64`;
`zig cc` is clang with mingw headers bundled). Use `-target x86-windows-gnu` for 32-bit and
`-target x86_64-windows-gnu` for 64-bit, with the same flags as above, e.g.
`zig cc -target x86_64-windows-gnu -O1 -o prism-smc64.exe probes/prism-smc.c`. On the RTX Spark,
Zig builds gave the same answers as the mingw builds for every probe. A `-O0` Zig build turns on
undefined-behaviour checks, which is how a misaligned read in `arm64x-export-hook.c` was found
and fixed.

Each file's header says why it exists, what it measures, and how to read its output.

## Testing the flag script

```powershell
pwsh -NoProfile -File tests\Test-SetPrismFlags.ps1
```

30 cases, no admin. Each one runs a real command and checks the registry value it leaves behind.
They use a copy of Windows' own `SysWOW64\cmd.exe` in `%TEMP%` and remove their values afterwards.

## Scope and honesty

- **Measured on two machines,** on 2026-12-01:
  - an NVIDIA RTX Spark (Microsoft Surface Laptop Ultra), Windows 11 Pro 26H1, build 28000.3620,
    Prism 10.0.28000.3614;
  - a Lenovo ThinkPad X13s (Snapdragon 8cx Gen 3), Windows 11 Pro 25H2, build 26220.9836, Prism
    10.0.26100.9756.

  The same 15 flag names on both, and the dialog survey maps them identically on both. Every
  flag effect measured on both matches. Other Windows builds may add, rename or change
  flags, so re-run `Survey-PrismDialog.ps1` and `Measure-PrismFlagEffects.ps1` before relying on
  the table.
- **Two machines that differ in both hardware and Windows build** cannot separate the two
  causes. The one difference found (32-bit CPUID feature bits) is attributed to neither.
- Results are probe results, not game results.

## Origin

These tools began in [DGXSparkGaming](https://github.com/AtomicGaryBusey/DGXSparkGaming), a
compatibility log for gaming on NVIDIA's Spark platforms, and were moved here with their git
history because they are useful to anyone on Windows on Arm. That project uses this one as a
dependency.

## License

[MIT](LICENSE).
