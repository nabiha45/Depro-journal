# Depro-journal

# SBFL for buggy Codeforces submissions (DePro)

Steps to run spectrum-based fault localization (SBFL) with the Ochiai formula on a buggy Codeforces C++ submission. This is the fault localization step of the DePro journal extension: the ranked lines (expanded to their enclosing block) are what we give the LLM as the suspicious code.

Environment: Windows PowerShell, MinGW g++ 8.1 (CodeBlocks), `gcov` from the same MinGW install.

> PowerShell is not bash. `rm -f` and `<` redirection do not work. Use `Remove-Item` and run redirections through `cmd /c "..."`.

## Folder layout

```
buggy.cpp        # original non-Accepted submission (unchanged)
gen.cpp          # random / edge-case input generator, takes a seed
brute.cpp        # brute-force reference solution (oracle)
sbfl.ps1         # SBFL script
tests\
  t1.in  t1.out  # input + expected output (from brute)
  t2.in  t2.out
  ...
```

Check that the tools are on PATH:

```powershell
g++ --version
gcov --version
```

## 1. Create the tests with DePro stress testing

SBFL needs at least one failing test and several passing tests. Create them the DePro way: an LLM writes a brute-force solution and a generator, and we stress test the buggy code against the brute force.

1. **brute.cpp**: a simple, obviously correct solution (exhaustive search is fine) that only needs to handle small inputs. It is the oracle, so check it by hand on the problem's sample tests.
   **Never use the original submitter's Accepted code as the oracle.** It leaks the fix and invalidates the experiment.
2. **gen.cpp**: prints one small input. It reads a seed from `argv[1]` (for example `mt19937 rng(atoi(argv[1]));`) so every test can be regenerated. Mix random inputs with edge cases (minimum n, equal values, maximum values within small limits).
3. **One test case per file.** If the problem has multiple test cases, the generator prints `1` as the count (tc = 1). Otherwise coverage from passing and failing cases is mixed inside one run and SBFL cannot separate them.

Build everything (the plain `buggy_plain` build is only for stress testing):

```powershell
g++ -O2 gen.cpp -o gen
g++ -O2 brute.cpp -o brute
g++ -O2 buggy.cpp -o buggy_plain
New-Item -ItemType Directory -Force tests | Out-Null
```

Generate 50 inputs (seeds 1 to 50):

```powershell
1..50 | ForEach-Object { cmd /c "gen.exe $_ > tests\t$_.in" }
```

Generate the expected outputs with the brute force:

```powershell
Get-ChildItem tests\*.in | ForEach-Object {
    $out = $_.FullName -replace '\.in$', '.out'
    cmd /c "brute.exe < `"$($_.FullName)`" > `"$out`""
}
```

Check how many tests the buggy code fails (stress test):

```powershell
Get-ChildItem tests\*.in | ForEach-Object {
    $exp = $_.FullName -replace '\.in$', '.out'
    cmd /c "buggy_plain.exe < `"$($_.FullName)`" > out.txt"
    $a = ((Get-Content out.txt -Raw) -split '\s+' | Where-Object { $_ }) -join ' '
    $b = ((Get-Content $exp -Raw) -split '\s+' | Where-Object { $_ }) -join ' '
    if ($a -ne $b) { "FAIL  $($_.Name)" }
}
```

If nothing fails, generate more seeds (`51..500`) or bias the generator towards edge cases. Keep the seed range in your notes so anyone can rebuild the same tests.

Notes:

- If the problem accepts several correct answers, exact output comparison is wrong. Use a checker instead.
- The buggy code may crash or loop forever on some inputs. A crash counts as a failing test. Remove inputs that hang.

## 2. Build the buggy code with coverage

Two steps, so the coverage files are simply `buggy.gcno` and `buggy.gcda`:

```powershell
g++ --coverage -O0 -c buggy.cpp -o buggy.o
g++ --coverage buggy.o -o buggy
```

`-O0` keeps line numbers faithful to the source.

## 3. Check coverage for one test (manual)

```powershell
Remove-Item buggy.gcda -ErrorAction SilentlyContinue
cmd /c "buggy.exe < tests\t1.in > out.txt"
gcov -o . buggy.cpp
notepad buggy.cpp.gcov
```

`gcov` also writes `.gcov` files for library headers. Ignore them; only `buggy.cpp.gcov` matters.

The `buggy.gcda` counts accumulate across runs, which is why it is removed before every test.

### Reading buggy.cpp.gcov

```
        -:    0:Runs:1
        5:   12:    for (int i = 0; i < n; i++)
    #####:   15:        ans = -1;
        -:   16:    }
```

| First column | Meaning                                              |
| ------------ | ---------------------------------------------------- |
| a number     | times the line executed                              |
| `#####`      | executable line that never ran                       |
| `-`          | non-executable line (braces, comments, declarations) |

The header line `Runs:` gives the number of program runs recorded. `Runs:0` means the program did not run (or crashed before writing coverage), so the test gave no data.

## 4. Run SBFL on all tests

```powershell
powershell -ExecutionPolicy Bypass -File sbfl.ps1
```

For each `tests\*.in` the script removes `buggy.gcda`, runs the program, decides pass or fail, runs `gcov`, and records every executed line of `buggy.cpp`. It then prints `F`, `P` and a table sorted by Ochiai score, and saves `sbfl_results.csv`.

- **Pass/fail:** the output is compared with the matching `.out` file after trimming and joining whitespace. A non-zero exit code (crash) is a fail.
- **Fallback:** if a test has no `.out` file, it is labelled by name: `fail*.in` is failing, anything else is passing.

Ochiai for line _s_:

```
Ochiai(s) = ef / sqrt(F * (ef + ep))      (0 when ef = 0)
```

- `ef` = failing tests that executed _s_
- `ep` = passing tests that executed _s_
- `F` = total failing tests

### sbfl.ps1

```powershell
# sbfl.ps1 - Spectrum-based fault localization (Ochiai) for one C++ file
# Run: powershell -ExecutionPolicy Bypass -File sbfl.ps1
# Needs: buggy.exe built with --coverage, tests\*.in, and (preferably) tests\*.out

$src  = "buggy.cpp"
$gcda = "buggy.gcda"
$gcov = "buggy.cpp.gcov"

$ef = @{}   # line -> number of failing tests that executed it
$ep = @{}   # line -> number of passing tests that executed it
$F = 0
$P = 0

# Trim and join all whitespace so "1 2\n" and "1  2" compare equal
function Normalize($path) {
    $t = Get-Content $path -Raw
    if ($null -eq $t) { return "" }
    return (($t -split '\s+') | Where-Object { $_ -ne '' }) -join ' '
}

$tests = Get-ChildItem tests\*.in | Sort-Object Name
if ($tests.Count -eq 0) { Write-Host "No tests\*.in found."; exit 1 }

foreach ($t in $tests) {
    $in  = $t.FullName
    $exp = [IO.Path]::ChangeExtension($in, ".out")

    # 1. Fresh coverage for this test only
    Remove-Item $gcda -ErrorAction SilentlyContinue
    cmd /c "buggy.exe < `"$in`" > out.txt"
    $exitCode = $LASTEXITCODE

    # 2. Pass or fail
    if (Test-Path $exp) {
        $failed = ($exitCode -ne 0) -or ((Normalize "out.txt") -ne (Normalize $exp))
    } else {
        # Fallback: label by file name (fail*.in = failing)
        $failed = $t.Name -like "fail*"
    }
    if ($failed) { $F++ } else { $P++ }

    # 3. Coverage for this test (a crash can stop buggy.gcda being written)
    if (-not (Test-Path $gcda)) { Write-Host "Warning: no $gcda after $($t.Name) (crash?)" }
    Remove-Item $gcov -ErrorAction SilentlyContinue
    gcov -o . $src 2>&1 | Out-Null
    if (-not (Test-Path $gcov)) { Write-Host "No $gcov for $($t.Name), skipped"; continue }

    foreach ($line in Get-Content $gcov) {
        if ($line -match '^\s*(\d+)\*?:\s*(\d+):') {
            $n = [int]$Matches[2]
            if ($failed) { $ef[$n] = [int]$ef[$n] + 1 } else { $ep[$n] = [int]$ep[$n] + 1 }
        }
    }

    $label = if ($failed) { "FAIL" } else { "pass" }
    Write-Host ("{0,-20} {1}" -f $t.Name, $label)
}

Write-Host ""
Write-Host "F (failing tests) = $F"
Write-Host "P (passing tests) = $P"
if ($F -eq 0) { Write-Host "No failing test: Ochiai is undefined. Add a failing input."; exit 1 }

# 4. Ochiai = ef / sqrt(F * (ef + ep))
$lines = @($ef.Keys) + @($ep.Keys) | Sort-Object -Unique
$rows = foreach ($n in $lines) {
    $f = [int]$ef[$n]; $p = [int]$ep[$n]
    $score = if ($f -eq 0) { 0 } else { $f / [Math]::Sqrt($F * ($f + $p)) }
    [PSCustomObject]@{ Line = $n; ef = $f; ep = $p; Ochiai = [Math]::Round($score, 4) }
}

$sorted = $rows | Sort-Object -Property @{Expression = "Ochiai"; Descending = $true}, @{Expression = "Line"; Descending = $false}
$sorted | Format-Table -AutoSize
$sorted | Export-Csv sbfl_results.csv -NoTypeInformation
Write-Host "Saved sbfl_results.csv"
```

## 5. Interpret the ranking

- **Ties are normal.** Straight-line code (lines that always run together) gets identical scores. Treat a tied group as one unit.
- **Correlation, not causation.** A high score means the line runs mostly in failing tests. It does not prove the line is wrong.
- **The top line is often where the failure shows, not where the fault is.** For example, an output line or a later use of a wrongly computed value. Look upward to where that value is produced.
- Lines that run in every test (input reading, `main`) score `sqrt(F/(F+P))` and usually carry no signal.
- More varied passing tests make the ranking sharper. With one failing test and few passing tests, many lines tie at the top.

## 6. Pick the suspicious block for the LLM

1. Take the top-ranked line or tied group.
2. Expand it to the smallest enclosing block (the loop, `if` branch, or function).
3. Record the line range (for example `L12-L27`), the top Ochiai scores, `F` and `P`.
4. Give that block to the LLM as the suspicious code in the DePro repair step.

Keep `sbfl_results.csv` with each trial so the localization can be reproduced.

## Cleanup

```powershell
Remove-Item *.gcda, *.gcno, *.gcov, *.o, out.txt -ErrorAction SilentlyContinue
```
