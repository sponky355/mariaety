@echo off
setlocal EnableDelayedExpansion
title Gokboru / Moriarty - Web Workspace
color 0B

cd /d "%~dp0"

set "NO_BROWSER=0"
if /I "%~1"=="--no-browser" set "NO_BROWSER=1"

echo ============================================================
echo   GOKBORU / MORIARTY - INSTALADOR + WEB WORKSPACE
echo ============================================================
echo.

REM ============================================================
REM  FASE 1: DETECTAR SI HACE FALTA INSTALAR
REM ============================================================
set "NECESITA_INSTALAR=0"

if not exist ".venv\Scripts\python.exe" (
    set "NECESITA_INSTALAR=1"
    goto :instalar
)

call ".venv\Scripts\activate.bat" >nul 2>&1
python -c "import moriarty" >nul 2>&1
if !errorlevel! NEQ 0 (
    echo [INFO] El venv existe pero moriarty no es importable. Reinstalando...
    set "NECESITA_INSTALAR=1"
    goto :instalar
)

python -c "from playwright.sync_api import sync_playwright; p=sync_playwright().start(); p.chromium.launch(headless=True).close(); p.stop()" >nul 2>&1
if !errorlevel! NEQ 0 (
    if "!NO_BROWSER!"=="0" (
        echo [AVISO] Chromium de Playwright no parece estar instalado.
        echo         Las fuentes de navegador pueden fallar.
        echo         Instalalo con: .venv\Scripts\python -m playwright install chromium
        echo.
    )
)

echo [INFO] Entorno ya instalado. Saltando instalacion.
goto :arrancar

REM ============================================================
REM  FASE 2: INSTALACION
REM ============================================================
:instalar
echo.
echo ============================================================
echo   INSTALANDO ENTORNO (esto solo pasa la primera vez)
echo ============================================================
echo.

echo [1/6] Detectando Python 3.11+...
set "PY_CMD="

py -3.11 --version >nul 2>&1
if !errorlevel! EQU 0 (
    set "PY_CMD=py -3.11"
    goto :python_ok
)
py -3 --version >nul 2>&1
if !errorlevel! EQU 0 (
    set "PY_CMD=py -3"
    goto :python_ok
)
python --version >nul 2>&1
if !errorlevel! EQU 0 (
    set "PY_CMD=python"
    goto :python_ok
)

echo [ERROR] No se encontro Python 3.11+ instalado.
if "!NO_BROWSER!"=="0" pause
exit /b 1

:python_ok
for /f "tokens=*" %%v in ('!PY_CMD! --version 2^>^&1') do set "PY_VER=%%v"
echo       Python detectado: !PY_CMD!  (!PY_VER!)

!PY_CMD! -c "import sys; sys.exit(0 if sys.version_info >= (3,11) else 1)" >nul 2>&1
if !errorlevel! NEQ 0 (
    echo [ERROR] Se requiere Python 3.11 o superior. Version actual: !PY_VER!
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)

echo.
echo [2/6] Verificando entorno virtual (.venv)...
if exist ".venv\Scripts\python.exe" (
    echo       Ya existe un entorno virtual. Se reutiliza.
    goto :activar
)

echo       Creando entorno virtual...
!PY_CMD! -m venv .venv
if !errorlevel! NEQ 0 (
    echo [ERROR] No se pudo crear el entorno virtual.
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)
echo       Entorno virtual creado en: %~dp0.venv

:activar
echo.
echo [3/6] Activando entorno virtual...
call ".venv\Scripts\activate.bat"
if !errorlevel! NEQ 0 (
    echo [ERROR] No se pudo activar el entorno virtual.
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)
echo       Entorno virtual activo.

echo.
echo [4/6] Instalando dependencias (pyproject.toml)...
if not exist "pyproject.toml" (
    echo [ERROR] No existe pyproject.toml en esta carpeta.
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)

python -m pip install --upgrade pip setuptools wheel >nul 2>&1

echo       Ejecutando: pip install -e .
python -m pip install -e .
if !errorlevel! EQU 0 (
    echo       Dependencias instaladas correctamente.
    goto :playwright
)

echo.
echo [AVISO] Fallo la instalacion completa.
echo         Reintentando sin paquetes problematicos (zxing-cpp / Pillow)...
python -m pip install phonenumbers pypdf dnspython playwright telethon textual
if !errorlevel! NEQ 0 (
    echo [ERROR] No se pudieron instalar las dependencias.
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)
echo       Dependencias instaladas (sin zxing-cpp / Pillow).

:playwright
echo.
echo [5/6] Instalando Chromium para Playwright...
python -m playwright install chromium
if !errorlevel! NEQ 0 (
    echo [AVISO] No se pudo instalar Chromium automaticamente.
) else (
    echo       Chromium instalado.
)

echo.
echo [6/6] Verificando modulos criticos...
python -c "import moriarty" 2>nul
if !errorlevel! NEQ 0 (
    echo [ERROR] El paquete moriarty no se puede importar.
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)
echo       moriarty OK

if not exist "moriarty-local.bat" (
    (
    echo @echo off
    echo setlocal
    echo cd /d "%%~dp0"
    echo call ".venv\Scripts\activate.bat"
    echo python -m moriarty %%*
    ) > "moriarty-local.bat"
    echo       Lanzador creado: %~dp0moriarty-local.bat
)

REM ============================================================
REM  FASE 3: ARRANCAR WEB WORKSPACE
REM ============================================================
:arrancar
echo.
echo ============================================================
echo   INICIANDO WEB WORKSPACE
echo ============================================================
echo.

if not exist ".venv\Scripts\python.exe" (
    echo [ERROR] No existe el entorno virtual .venv
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)
call ".venv\Scripts\activate.bat" >nul 2>&1

python -c "import moriarty" >nul 2>&1
if !errorlevel! NEQ 0 (
    echo [ERROR] El paquete moriarty no esta instalado en el venv.
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)

echo [1/3] Levantando servidor web en http://127.0.0.1:8765/ ...
start "Gokboru Web Server" /MIN cmd /c ".venv\Scripts\python.exe -m moriarty.web_workspace_entry --no-browser"

echo [2/3] Esperando a que el servidor este listo...
set "READY=0"
for /L %%i in (1,1,30) do (
    if !READY! EQU 0 (
        powershell -NoProfile -Command "try { $r = Invoke-RestMethod -Uri 'http://127.0.0.1:8765/api/health' -TimeoutSec 2; if ($r.status -eq 'ok') { exit 0 } else { exit 1 } } catch { exit 1 }" >nul 2>&1
        if !errorlevel! EQU 0 (
            set "READY=1"
        ) else (
            timeout /t 1 /nobreak >nul
        )
    )
)

if !READY! EQU 0 (
    echo [ERROR] El servidor no respondio en 30 segundos.
    if "!NO_BROWSER!"=="0" pause
    exit /b 1
)
echo       Servidor listo.

echo [3/3] Verificando configuracion inicial...
powershell -NoProfile -Command "try { $c = Invoke-RestMethod -Uri 'http://127.0.0.1:8765/api/config' -TimeoutSec 5; if (-not $c.ready) { $body = '{\"setup_complete\": true}'; Invoke-RestMethod -Uri 'http://127.0.0.1:8765/api/config' -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 5 | Out-Null; Write-Host '      setup_complete marcado como true.' } else { Write-Host '      Configuracion ya lista.' } } catch { Write-Host '      [AVISO] No se pudo verificar la configuracion: ' $_.Exception.Message }"

REM Si es modo --no-browser, NO abrir navegador ni pause: salir limpio.
if "!NO_BROWSER!"=="1" (
    echo [INFO] --no-browser: no se abre navegador. Servicio en segundo plano.
    exit /b 0
)

echo.
echo Abriendo http://127.0.0.1:8765/ ...
start "" "http://127.0.0.1:8765/"

echo.
echo ============================================================
echo   SERVIDOR WEB EN EJECUCION
echo ============================================================
echo.
echo   URL: http://127.0.0.1:8765/
echo   Para detenerlo: cierra la ventana "Gokboru Web Server"
echo.
pause
endlocal