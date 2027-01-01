@echo off
chcp 65001 >nul
setlocal EnableDelayedExpansion
rem 分卷合并：把 .part01 拖到本批处理上，或把本批处理放到分卷目录双击（自动合并目录里所有分卷组）
rem 合并成功后删除分卷；失败不动分卷。

if not "%~1"=="" (
    call :merge_one "%~1"
    goto :end
)

set FOUND=0
for %%F in ("%~dp0*.part01") do (
    set FOUND=1
    call :merge_one "%%~fF"
)
if "!FOUND!"=="0" echo 本目录没找到 *.part01 分卷。把分卷和本批处理放同一目录，或把 .part01 拖到本批处理上。

:end
echo.
pause
exit /b

:merge_one
set "FIRST=%~1"
for %%I in ("%FIRST%") do set "DIR=%%~dpI"
for %%I in ("%FIRST%") do set "NAME=%%~nxI"
rem 去掉 .part01 后缀得到原文件名
set "BASE=%NAME:.part01=%"
if "%BASE%"=="%NAME%" (
    echo 跳过（不是 .part01）：%NAME%
    exit /b
)
set "OUT=%DIR%%BASE%"
set "LIST="
set COUNT=0
for /L %%N in (1,1,99) do (
    set "NUM=0%%N"
    set "NUM=!NUM:~-2!"
    if exist "%DIR%%BASE%.part!NUM!" (
        if defined LIST (set "LIST=!LIST!+"%DIR%%BASE%.part!NUM!"") else (set "LIST="%DIR%%BASE%.part!NUM!"")
        set /a COUNT+=1
    )
)
if %COUNT% LSS 2 (
    echo %BASE%：只找到 %COUNT% 卷，不合并。
    exit /b
)
echo 合并 %BASE%（共 %COUNT% 卷）...
copy /b !LIST! "%OUT%" >nul
if errorlevel 1 (
    echo 合并失败，分卷保留未删。
    exit /b
)
rem 校验：合并后大小 = 各卷大小之和
set EXPECT=0
for /L %%N in (1,1,99) do (
    set "NUM=0%%N"
    set "NUM=!NUM:~-2!"
    if exist "%DIR%%BASE%.part!NUM!" for %%S in ("%DIR%%BASE%.part!NUM!") do set /a EXPECT+=%%~zS
)
for %%S in ("%OUT%") do set ACTUAL=%%~zS
if not "!EXPECT!"=="!ACTUAL!" (
    echo 大小对不上（应 !EXPECT!，实 !ACTUAL!），分卷保留未删，请检查。
    exit /b
)
for /L %%N in (1,1,99) do (
    set "NUM=0%%N"
    set "NUM=!NUM:~-2!"
    if exist "%DIR%%BASE%.part!NUM!" del "%DIR%%BASE%.part!NUM!"
)
echo 成功：%OUT%（!ACTUAL! 字节），分卷已删除。
exit /b
