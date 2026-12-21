@echo off
setlocal EnableExtensions
set "HERE=%~dp0"

rem Locate Vivado: VIVADO environment variable, then XILINX_VIVADO, then PATH.
if not defined VIVADO if defined XILINX_VIVADO set "VIVADO=%XILINX_VIVADO%\bin\vivado.bat"
if not defined VIVADO for %%I in (vivado.bat) do set "VIVADO=%%~$PATH:I"
if not defined VIVADO (
    echo ERROR: vivado.bat not found. Set VIVADO to the full path of vivado.bat
    echo        or add your Vivado bin folder to PATH.
    exit /b 1
)
if not exist "%VIVADO%" (
    echo ERROR: Vivado not found at "%VIVADO%"
    exit /b 1
)
cd /d "%HERE%"
call "%VIVADO%" -mode batch -notrace -source "%HERE%build_bitstream.tcl" -log "%HERE%build.log" -journal "%HERE%build.journal"
if errorlevel 1 (
    echo ERROR: Vivado build failed. See "%HERE%build.log"
    exit /b %errorlevel%
)
echo Build finished. Bitstream: "%HERE%out\uart_register_bridge.bit"
endlocal
