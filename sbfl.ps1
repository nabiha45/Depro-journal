$cov = @{}; $F = 0; $P = 0
Get-ChildItem tests\*.in | ForEach-Object {
  Remove-Item buggy.gcda -ErrorAction SilentlyContinue
  cmd /c "buggy.exe < `"$($_.FullName)`" > out.txt"
  gcov -o . buggy.cpp | Out-Null
  $failed = $_.Name -like 'fail*'
  if ($failed) { $F++ } else { $P++ }
  Get-Content buggy.cpp.gcov | ForEach-Object {
    if ($_ -match '^\s*(\d+)\*?:\s*(\d+):') {
      $ln = [int]$Matches[2]
      if (-not $cov.ContainsKey($ln)) { $cov[$ln] = @(0,0) }
      if ($failed) { $cov[$ln][0]++ } else { $cov[$ln][1]++ }
    }
  }
}
"Failing tests: $F   Passing tests: $P"
$cov.Keys | ForEach-Object {
  $ef = $cov[$_][0]; $ep = $cov[$_][1]
  $s = if ($ef -eq 0) {0} else { $ef / [math]::Sqrt($F * ($ef + $ep)) }
  [pscustomobject]@{Line=$_; ef=$ef; ep=$ep; Ochiai=[math]::Round($s,3)}
} | Sort-Object Ochiai -Descending | Format-Table