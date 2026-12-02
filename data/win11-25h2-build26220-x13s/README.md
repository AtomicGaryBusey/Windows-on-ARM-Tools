# Second machine: Lenovo ThinkPad X13s, Snapdragon 8cx Gen 3 (2026-12-01)

The same tools and probes as [`../win11-26h1-build28000/`](../win11-26h1-build28000/) (an NVIDIA
RTX Spark), run on different hardware and a different Windows build. The question was whether
those results describe Prism, or only that one machine.

## The machine

| | X13s (this folder) | RTX Spark (`../win11-26h1-build28000/`) |
|---|---|---|
| Hardware | Lenovo 21BX0016US, Snapdragon 8cx Gen 3 @ 3.0 GHz, 8 cores, 31.4 GB | Microsoft Surface Laptop Ultra, NVIDIA RTX Spark N1X, 20 cores, 128 GB |
| Windows | 11 Pro 25H2, build **26220.9836** (BuildLabEx 26100.6.arm64fre.ge_release_flt.260716-1700) | 11 Pro 26H1, build **28000.3620** |
| Prism `xtajit.dll` / `xtajit64.dll` | **10.0.26100.9756** (1,035,400 / 1,456,936 bytes) | **10.0.28000.3614** (1,530,344 / 1,898,448 bytes) |
| `acppage.dll` | string 10.0.26100.8941, numeric 10.0.26100.9836 | string 10.0.28000.3620, numeric 10.0.28000.3614 |
| Display language | en-US | en-US |

`acppage.dll`'s version *string* and its *numeric* version disagree on both machines. Windows'
registry `ProductName` on the X13s reads "Windows 10 Pro", a known quirk; it is Windows 11.

## How it was run

By a Claude Code session on the X13s, following the plan in this repo, and relayed to the
maintainers as text (these files are transcriptions of its output, not file copies).
- Probes built on the X13s with Zig 0.17.1 (`zig-aarch64-windows`) from `probes/` at v0.1.6
  (unchanged in v0.1.7), using the README's flags.
- `tests/Test-SetPrismFlags.ps1` (v0.1.6): 30/30, with the X13s's stock **8.3 short-form
  `%TEMP%`**. That short form is what exposed the path bugs fixed in v0.1.6 and v0.1.7.
- `Measure-PrismFlagEffects.ps1` (v0.1.7): exit 0, and the positive control
  (SHOWAVX→cpuidprobe32) FIRED. Cleanup removed 135 values, and an independent registry count
  found 0 left. The x87 control was not run (no `x87prec.32` build here), so `ARM64ENABLESTRONGFLOAT`
  had nothing that could show its effect.
- `-List` and the `ARM64*` strings in this machine's `acppage.dll` (UTF-16; 0 ASCII hits) are the
  **same 15 names**: none extra, none missing.

Files: [`effects.tsv`](effects.tsv) (every stable line a flag changed, 44 rows),
[`probe-defaults.txt`](probe-defaults.txt) (each probe once at Default) and
[`prism-dialog-survey.tsv`](prism-dialog-survey.tsv). The X13s session checked the first two
against its raw files: `effects.tsv` is byte-identical. In `probe-defaults.txt` trailing spaces
had been lost in transcription and are restored, including the one in the 12-byte vendor
string `"Virtual CPU "`.

## What matched the RTX Spark

Every behavioural result:
- **Self-modifying code:** a 64-bit process that rewrites the very next instruction runs the
  **OLD** code at Default (case D, cold and hot); 32-bit runs NEW. *Strict self-modifying code
  support* and the Strict / Very strict presets fix it. **So this is Prism's behaviour on two
  Prism builds and two SoCs, not one machine's.**
- **Store ordering:** 0 TSO violations in every kind, 32- and 64-bit.
- **Hybrid system DLLs:** 32-bit `ntdll` / `kernel32` / `kernelbase` are hybrid (CHPE) and
  `user32` is plain x86. *Disable hybrid execution* and all three presets make them plain x86.
- **Flags:** FORCEX86ONLY gives `GetNativeSystemInfo` arch 9 (AMD64) → 0 (x86) and clears CPUID
  LM/LAHF64. SHOWAVX turns AVX/AVX2/XSAVE on for 32-bit, and HIDEAVX turns them off for 64-bit.
  SINGLECORESPECIFIC puts every thread on one CPU while the APIs still report all of them.
- **Inline hooks** on `d3d11` / `dxgi` exports work from x64, through the same ARM64X
  fast-forward sequence.
- **No effect seen**, on both machines: JITCACHEDISABLED, MISCLIGHTWEIGHTFIXES,
  FASTSELFMODDISABLED, BARRIERSX87_SIMD_ATOMIC, BARRIERSSTRINGSTORES.

## What differed

**32-bit CPUID at Default advertises three fewer features on the X13s:**

| 32-bit process, Default | RTX Spark (Prism 28000.3614) | X13s (Prism 26100.9756) |
|---|---|---|
| leaf 1 EDX bit 11, SEP (`SYSENTER`) | 1 (`edx=17808911`) | **0** (`edx=17808111`) |
| leaf 7.0 EBX bit 13 (FPU CS/DS deprecated) | 1 (`ebx=00002000`) | **0** (`ebx=00000000`) |
| leaf 8000_0001 EDX bit 11, SYSCALL | 1 (`edx=28100800`) | **0** (`edx=28100000`) |

On the X13s, *Show newer emulated CPU features* also turns SEP and SYSCALL on, along with
AVX/AVX2/XSAVE. On the RTX Spark they were already on. The 64-bit answers are identical apart
from the logical-processor-count byte (20 vs 8) and the APIC id. The brand string is
`Virtual CPU @ <host clock>` on both (4.00 GHz vs 2.99 GHz).

**Which of the two causes this is not established.** These machines differ in both hardware and
Prism build (26100 vs 28000). The Prism build is the more plausible cause, since CPUID here is
emulator policy, but separating the two would need either machine on the other's Windows build.

Smaller differences, all expected from the hardware: 8 CPUs instead of 20, and threads landed on
5 of 8 CPUs at Default.

## The dialog survey

[`prism-dialog-survey.tsv`](prism-dialog-survey.tsv) is **identical to the RTX Spark's**: all 15
options write the same 15 names, on both architectures. A value appears only at the Properties
sheet's OK (never at the emulation dialog's own OK). The two "(x86 apps only)" boxes are disabled
for an x64 program, and "Fast", "nothing changed" and "advanced on" alone write nothing. Run on
v0.1.7: 84 s, exit 0, 0 values left. The x86 exe was a copy of `SysWOW64\cmd.exe`, and the x64
exe was the Zig-built `prism-env64.exe`.

**It ran with a one-line local patch,** and the run is labelled as such. The stock v0.1.7 script
failed outright here ("Properties for surveyx86 did not appear"). This machine has Explorer set
to show file extensions (`HideFileExt=0`), which makes the sheet's title
`surveyx86.exe Properties` instead of `surveyx86 Properties`. The patch accepted both titles; the
same change is now in the script itself (v0.1.9).

**The shipped fix is confirmed.** The unmodified v0.1.9 script, with extensions still shown, ran
with exit 0 in 83 s and left 0 values. Its 35-line TSV is identical to the patched run's, and to
the file in this folder.

## Not yet run here

- `Test-PrismAppCache.ps1` (needs admin).
- The x87 probes (they are built by DGXSparkGaming's kit, not by this repo).
