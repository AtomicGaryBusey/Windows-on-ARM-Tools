<#
.SYNOPSIS
  Regression suite for prism-flags/Set-PrismFlags.ps1 (30 cases). No admin: it touches only HKCU
  values for files in a throwaway folder under %TEMP%, and removes them afterwards.

.DESCRIPTION
  Every case is a real command, checked against the registry value it should leave behind rather
  than the script's own output. It covers:
    - add, remove, set and clear;
    - refusing unknown names, and -WhatIf;
    - keeping unrelated compatibility layers;
    - comma lists under -File;
    - literal paths containing commas and [ ], with a decoy file that the [ ] would match as a
      wildcard;
    - the x86/x64 architecture warning.

  The x86 test exe is a copy of Windows' own SysWOW64\cmd.exe (PE machine 0x14C), so the suite
  needs nothing machine-specific. Pass -X86Exe to use another one.

.EXAMPLE
  pwsh -NoProfile -File tests\Test-SetPrismFlags.ps1   # PASS/FAIL per case; exits 1 on any FAIL
#>
param([string]$X86Exe = (Join-Path $env:SystemRoot 'SysWOW64\cmd.exe'))

$ErrorActionPreference = 'Continue'
$tool = Join-Path $PSScriptRoot '..\prism-flags\Set-PrismFlags.ps1'
# %TEMP% can be an 8.3 short path (e.g. C:\Users\ALEXHA~1\... when the user name has characters
# 8.3 cannot hold). Set-PrismFlags writes the LONG path, as the Compatibility dialog does, so the
# test must build its expected value names from the long form too. Found on a Snapdragon X13s,
# where the short form made 17 cases fail and the cleanup leak 4 values.
$d = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName 'pf-test'
$sub = 'Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
# Literal registry access (Get-/Remove-ItemProperty -Name are wildcard patterns).
function RegGet([string]$n) { $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($sub); if (-not $k) { return $null }; try { $k.GetValue($n, $null) } finally { $k.Dispose() } }
function RegSet([string]$n, [string]$v) { $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($sub); try { $k.SetValue($n, $v) } finally { $k.Dispose() } }
function RegDelUnder([string]$prefix) {
  $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($sub, $true)
  if (-not $k) { return 0 }
  try { $names = @($k.GetValueNames() | Where-Object { $_.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) }); foreach ($n in $names) { $k.DeleteValue($n) }; $names.Count } finally { $k.Dispose() }
}

$bytes = [IO.File]::ReadAllBytes($X86Exe); $peOff = [BitConverter]::ToInt32($bytes, 0x3C)
if ([BitConverter]::ToUInt16($bytes, $peOff + 4) -ne 0x14C) { "-X86Exe must be an x86 exe (PE machine 0x14C): $X86Exe"; exit 2 }

"stale values from earlier runs removed: " + (RegDelUnder "$d\")
Remove-Item -Recurse -Force $d -ErrorAction SilentlyContinue
New-Item -ItemType Directory $d | Out-Null
Copy-Item $X86Exe "$d\a.exe"
Copy-Item "$d\a.exe" "$d\b.exe"
RegSet "$d\b.exe" '~ WIN7RTM'     # an unrelated layer to preserve
$pass = 0; $fail = 0
function Step($desc, $wantRc, $wantData, $exe, [scriptblock]$cmd) {
  $out = & $cmd 2>&1; $rc = $LASTEXITCODE
  $data = RegGet $exe
  $ok = ($rc -eq $wantRc) -and ("$data" -eq "$wantData")
  if ($ok) { $script:pass++ } else { $script:fail++ }
  "{0}  {1,-52} rc={2} reg='{3}'{4}" -f ($(if ($ok) {'PASS'} else {'FAIL'})), $desc, $rc, $data, ($(if ($ok) {''} else {"   WANT rc=$wantRc reg='$wantData'  OUT: $($out -join ' | ')"}))
}
function Check($desc, [bool]$ok, $detail) { if ($ok) { $script:pass++ } else { $script:fail++ }; "{0}  {1,-52} {2}" -f ($(if ($ok) {'PASS'} else {'FAIL'})), $desc, $detail }
$a = "$d\a.exe"; $b = "$d\b.exe"
Step 'show, nothing set'                    0 ''                                   $a { pwsh -NoProfile -File $tool -Path $a }
Step 'add STRONGFLOAT'                      0 '~ ARM64ENABLESTRONGFLOAT'           $a { pwsh -NoProfile -File $tool -Path $a -Add ARM64ENABLESTRONGFLOAT }
Step 'add again is idempotent'              0 '~ ARM64ENABLESTRONGFLOAT'           $a { pwsh -NoProfile -File $tool -Path $a -Add arm64enablestrongfloat }
Step 'add second flag'                      0 '~ ARM64ENABLESTRONGFLOAT ARM64SHOWAVX' $a { pwsh -NoProfile -File $tool -Path $a -Add ARM64SHOWAVX }
Step 'remove one'                           0 '~ ARM64SHOWAVX'                     $a { pwsh -NoProfile -File $tool -Path $a -Remove ARM64ENABLESTRONGFLOAT }
Step 'set replaces ARM64 set'               0 '~ ARM64HIDEAVX ARM64JITCACHEDISABLED' $a { pwsh -NoProfile -File $tool -Path $a -Set ARM64HIDEAVX,ARM64JITCACHEDISABLED }
Step 'clear deletes the value'              0 ''                                   $a { pwsh -NoProfile -File $tool -Path $a -Clear }
Step 'unknown flag refused, nothing written' 2 ''                                  $a { pwsh -NoProfile -File $tool -Path $a -Add ARM64NOTAREALFLAG }
Step 'non-ARM64 name refused'               2 ''                                   $a { pwsh -NoProfile -File $tool -Path $a -Add WIN7RTM }
Step 'whatif writes nothing'                0 ''                                   $a { pwsh -NoProfile -File $tool -Path $a -Add ARM64SHOWAVX -WhatIf }
Step 'missing file refused'                 2 ''                                   "$d\nope.exe" { pwsh -NoProfile -File $tool -Path "$d\nope.exe" -Add ARM64SHOWAVX }
Step 'other layer kept on add'              0 '~ WIN7RTM ARM64SHOWAVX'             $b { pwsh -NoProfile -File $tool -Path $b -Add ARM64SHOWAVX }
Step 'other layer kept on clear'            0 '~ WIN7RTM'                          $b { pwsh -NoProfile -File $tool -Path $b -Clear }
Step 'wildcard set on both'                 0 '~ WIN7RTM ARM64SHOWAVX'             $b { pwsh -NoProfile -File $tool -Path "$d\*.exe" -Set ARM64SHOWAVX }
Check 'wildcard also reached a.exe' ((RegGet $a) -eq '~ ARM64SHOWAVX') "a='$(RegGet $a)'"
# --- multiple paths and literal names ---
$c = "$d\with,comma.exe";  Copy-Item $a $c
$e = "$d\Game [v1.2].exe"; Copy-Item $a $e
$v = "$d\Game v.exe";      Copy-Item $a $v      # matches the [v1.2] character class as a WILDCARD
Step 'comma list under -File sets both (b)'  0 '~ WIN7RTM ARM64HIDEAVX'            $b { pwsh -NoProfile -File $tool -Path "$a,$b" -Set ARM64HIDEAVX }
Check 'comma list also reached a.exe' ((RegGet $a) -eq '~ ARM64HIDEAVX') "a='$(RegGet $a)'"
Step 'real comma in filename is literal'     0 '~ ARM64SHOWAVX'                    $c { pwsh -NoProfile -File $tool -Path $c -Add ARM64SHOWAVX }
Step 'brackets in filename are literal'      0 '~ ARM64SHOWAVX'                    $e { pwsh -NoProfile -File $tool -Path $e -Add ARM64SHOWAVX }
Step 'decoy "Game v.exe" gets its own flag'  0 '~ ARM64HIDEAVX'                    $v { pwsh -NoProfile -File $tool -Path $v -Add ARM64HIDEAVX }
Step 'clear on [v1.2] clears only it'        0 ''                                  $e { pwsh -NoProfile -File $tool -Path $e -Clear }
Check 'decoy untouched by that clear' ((RegGet $v) -eq '~ ARM64HIDEAVX') "decoy='$(RegGet $v)'"
Step 'comma list with one missing -> refuse'  2 '~ WIN7RTM ARM64HIDEAVX'           $b { pwsh -NoProfile -File $tool -Path "$b,$d\nope.exe" -Set ARM64SHOWAVX }
Step 'same file twice is written once'       0 '~ WIN7RTM ARM64SHOWAVX'            $b { pwsh -NoProfile -File $tool -Path "$b,$b" -Set ARM64SHOWAVX }
$n = @(pwsh -NoProfile -File $tool -Path "$b,$b").Count
Check 'duplicate path shown once' ($n -eq 1) "lines=$n"
# --- an 8.3 short path is written under the LONG name (the name the dialog uses) ---
$lf = "$d\Long Folder Name For 83"; New-Item -ItemType Directory $lf | Out-Null
$long = "$lf\long-name-exe.exe"; Copy-Item $a $long
$short = (New-Object -ComObject Scripting.FileSystemObject).GetFile($long).ShortPath
if ($short -eq $long) {
  "SKIP  8.3 short path -> long value name               (8.3 names are disabled on this volume)"
} else {
  Step '8.3 short path writes the long value name'  0 '~ ARM64SHOWAVX'          $long { pwsh -NoProfile -File $tool -Path $short -Add ARM64SHOWAVX }
  Check '...and nothing under the short name' ($null -eq (RegGet $short)) "short='$short'"
}
# --- architecture warning (a.exe is the x86 test exe) ---
$w = pwsh -NoProfile -File $tool -Path $a -Set ARM64HIDEAVX 2>&1 3>&1 | Out-String
Check 'x64-only flag on x86 exe warns but writes' (($w -match 'x64-only') -and (RegGet $a) -eq '~ ARM64HIDEAVX') "reg='$(RegGet $a)'"
$w = pwsh -NoProfile -File $tool -Path $a -Set ARM64SHOWAVX 2>&1 3>&1 | Out-String
Check 'x86 flag on x86 exe: no warning' ($w -notmatch 'WARNING') ''
$l = pwsh -NoProfile -File $tool -List | Out-String
Check '-List: 15 flags, none inferred/ambiguous' ((([regex]::Matches($l, '(?m)^ARM64')).Count -eq 15) -and ($l -notmatch 'inferred|AMBIGUOUS')) ''
"--- list (exit $(& { pwsh -NoProfile -File $tool -List | Out-Null; $LASTEXITCODE }))"
"cleanup: removed $(RegDelUnder "$d\") test value(s); remaining under test dir: $(RegDelUnder "$d\")"
Remove-Item -Recurse -Force $d
"pass=$pass fail=$fail"
exit $(if ($fail) { 1 } else { 0 })
