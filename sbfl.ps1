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
    # PowerShell names ignore case: $f would overwrite $F, so use $lineEf / $lineEp
    $lineEf = [int]$ef[$n]; $lineEp = [int]$ep[$n]
    $score = if ($lineEf -eq 0) { 0 } else { $lineEf / [Math]::Sqrt($F * ($lineEf + $lineEp)) }
    [PSCustomObject]@{ Line = $n; ef = $lineEf; ep = $lineEp; Ochiai = [Math]::Round($score, 4) }
}

$sorted = $rows | Sort-Object -Property @{Expression = "Ochiai"; Descending = $true}, @{Expression = "Line"; Descending = $false}
$sorted | Format-Table -AutoSize
$sorted | Export-Csv sbfl_results.csv -NoTypeInformation
Write-Host "Saved sbfl_results.csv"
