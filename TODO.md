# TODO

Ideas held for later. Nothing here is scheduled.

## A compiled `Set-PrismFlags` (Rust)

A single native ARM64 `.exe` doing what `prism-flags/Set-PrismFlags.ps1` does: set, show and
clear a program's Prism flags, with every change read back.

**Why:** the script needs PowerShell and an execution policy that allows it. A signed or simply
downloaded exe is easier to hand to someone who just wants to tick an emulation box from a
command line, and it can be scripted from anywhere (cmd, batch, an installer, a game launcher).

**Keep from the script:**
- the same registry location and format (`HKCU`/`HKLM` `…\AppCompatFlags\Layers`, value = full
  exe path, data `~ FLAG …`), and other compatibility layers kept untouched;
- a known-flag table, refusing unknown names, and the architecture-mismatch warning (read the
  PE machine field);
- read-back verification and the same exit codes, so either tool can be swapped for the other;
- the exact registry API calls rather than anything wildcard-based (the PowerShell
  `*-ItemProperty -Name` wildcard bug is the reason the script uses .NET `RegistryKey`).

**Out of scope:** the probes in `probes/` stay in C. They are mostly inline assembly and raw
Win32 calls, a litmus test needs exact control over the emitted instructions, and the
emulator maintainers who would read a reproducer read C.

**Done when:** it passes the same cases as the script's test suite, and a short note in the
README says which to use.
