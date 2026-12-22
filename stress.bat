@echo off

@REM if you don't need any color in your terminal, you just comment out the call :echo___ lines and uncomment the echo lines.


rem Define ANSI escape sequences for color
set "ESC="

rem Define color codes
set "GREEN=%ESC%[38;2;0;230;0m"         Green   color
set "RED=%ESC%[38;2;255;0;0m"           Red     color
set "MAGENTA=%ESC%[38;2;190;0;240m"     Magenta color
set "YELLOW=%ESC%[38;2;210;240;0m"      Yellow  color
set "BLUE=%ESC%[38;2;0;10;250m"         Blue    color
set "CYAN=%ESC%[38;2;0;160;160m"        Cyan    color
set "BOLD=%ESC%[1m"                     Bold
set "UNDERLINE=%ESC%[4m"                Underline
set "RESET=%ESC%[0m"

if [%1]==[] (set /A numLoop = 100) else (set /A numLoop = %1)
if [%2]==[] (set /A doComp = 1) else (set /A doComp = %2)

if %doComp% equ 1 (
    call :echoYellow Compiling buggy, gen, correct...
    @REM echo Compiling buggy, gen, correct...
    g++ -std=c++11 gen.cpp -o gen
    g++ -std=c++11 buggy.cpp -o buggy_plain
    g++ -std=c++11 correct.cpp -o correct
    call :echoYellow Compilation completed!
    @REM echo Compilation completed!
    echo.
)

set "missing="
for %%e in (gen buggy_plain correct) do if not exist %%e.exe set "missing=%%e"
if defined missing (
    call :echoRed %missing%.exe was not built. Fix the compile error above and run again.
    exit /b 1
)

rem Every test is saved in tests\ so that sbfl.ps1 can reuse it:
rem   passN.in / failN.in    input (pass or fail = result of buggy.cpp on it)
rem   passN.out / failN.out  expected output, always from correct.cpp
rem Tests from an earlier run are moved to tests_old1, tests_old2, ...
if exist tests\*.in call :backupTests
if not exist tests mkdir tests

set /A numPass = 0
set /A numFail = 0
set "aborted="

for /l %%x in (1, 1, %numLoop%) do if not defined aborted call :runTest %%x

echo.
if defined aborted call :echoRed gen or correct crashed on test %aborted%, so there is no expected output. Fix it and run again.
if not defined aborted if %numFail% equ 0 call :echoBoldDeepGreen All testcases passed :D
if %numFail% gtr 0 call :showFirstFail
echo.
call :echoYellow Saved in tests: %numPass% passing, %numFail% failing
if %numFail% equ 0 call :echoYellow SBFL needs at least one failing test. Run more tests or change gen.cpp.
if %numPass% equ 0 call :echoYellow SBFL needs passing tests too. Run more tests or change gen.cpp.

for %%f in (input.in output.out output2.out first_fail.out diagnostics gen.exe buggy_plain.exe correct.exe) do if exist %%f del %%f
if defined aborted exit /b 1
exit /b 0

:runTest
rem "||" also catches crashes, whose exit codes are negative on Windows
set "failed="
gen > input.in || set "aborted=%1"
if defined aborted exit /b
correct < input.in > output2.out || set "aborted=%1"
if defined aborted exit /b
buggy_plain < input.in > output.out || set "failed=y"
rem /w treats multiple whitespaces as one and ignores them at line ends
fc /w output.out output2.out > diagnostics || set "failed=y"

if defined failed goto :saveFail
set /A numPass += 1
move /y input.in tests\pass%numPass%.in > nul
move /y output2.out tests\pass%numPass%.out > nul
call :echoBoldDeepGreen [ TestCase %1: passed! ]
@REM echo TestCase %1 passed!
exit /b

:saveFail
set /A numFail += 1
move /y input.in tests\fail%numFail%.in > nul
move /y output2.out tests\fail%numFail%.out > nul
if %numFail% equ 1 move /y output.out first_fail.out > nul
call :echoRed [ TestCase %1: failed! ]
@REM echo TestCase %1 failed!
exit /b

:showFirstFail
call :echoRed [   Wrong answer:(   ]
@REM echo Wrong answer:(
echo.
call :echoBoldUnderlineCyan Input: 
@REM echo Input:
echo.
call :echoMagentaFromFile tests\fail1.in
@REM type tests\fail1.in
echo.

call :echoBoldUnderlineCyan Your output:
@REM echo Output:
echo.
call :echoMagentaFromFile first_fail.out
@REM type first_fail.out
echo.

call :echoBoldUnderlineCyan Expected output:
@REM echo Expected:
echo.
call :echoMagentaFromFile tests\fail1.out
@REM type tests\fail1.out
echo.
exit /b

:backupTests
set /A backupNo = 1
:nextBackup
if exist tests_old%backupNo% (
    set /A backupNo += 1
    goto :nextBackup
)
move tests tests_old%backupNo% > nul
call :echoYellow Moved the earlier tests to tests_old%backupNo%
exit /b

:echoGreen
echo off
cmd /c "echo %GREEN%%*%RESET%"
exit /b

:echoBoldDeepGreen
echo off
cmd /c "echo %GREEN%%BOLD%%*%RESET%"
exit /b

:echoRed
echo off
cmd /c "echo %RED%%*%RESET%"
exit /b


:echoMagenta
echo off
cmd /c "echo %MAGENTA%%*%RESET%"
exit /b

:echoBoldUnderlineDeepMagenta
echo off
cmd /c "echo %MAGENTA%%BOLD%%UNDERLINE%%*%RESET%"

exit /b

:echoYellow
echo off
cmd /c "echo %YELLOW%%*%RESET%"
exit /b

:echoBlue
echo off
cmd /c "echo %BLUE%%*%RESET%"
exit /b

:echoCyan
echo off
cmd /c "echo %CYAN%%*%RESET%"
exit /b

:echoRedFromFile
echo off
setlocal enabledelayedexpansion
for /f "tokens=*" %%a in (%1) do (
    echo %RED%%%a%RESET%
)
exit /b

:echoMagentaFromFile
echo off
setlocal enabledelayedexpansion
for /f "tokens=*" %%a in (%1) do (
    echo %MAGENTA%%%a%RESET%
)
exit /b

:echoBoldUnderlineCyan
echo off
cmd /c "echo %CYAN%%BOLD%%UNDERLINE%%*%RESET%"
exit /b
```
