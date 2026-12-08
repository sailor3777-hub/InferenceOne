@echo off
rem InferenceOne — local LLM engine console. First run installs PySide6 if it is missing.
cd /d "%~dp0"
where python >nul 2>&1
if errorlevel 1 (
    echo Python not found. Get it from https://www.python.org/downloads/ and tick "Add Python to PATH".
    pause
    exit /b 1
)
python -c "import PySide6" >nul 2>&1
if errorlevel 1 (
    echo Installing PySide6, one moment...
    python -m pip install -r requirements.txt
    if errorlevel 1 (
        echo Install FAILED.
        pause
        exit /b 1
    )
)
start "" pythonw -m app.main
