# InferenceOne

Desktop console for a local LLM engine (llama.cpp `llama-server`), built with PySide6 / QML.
Pick a folder with `.gguf` models, choose a model and context size, press **RUN** — the app starts
an OpenAI-compatible server and shows VRAM / RAM / GPU / CPU load, tokens per second and the engine log.

The interface is styled as a carbon-fibre instrument panel: twill carbon plates on Torx screws,
anodized aluminium buttons with turquoise LED backlight and a red flash on press, green displays.

## Run

1. Install Python 3 (tick "Add Python to PATH").
2. Put a llama.cpp build (`llama-server.exe` with its DLLs, e.g. the ROCm/HIP or CUDA release
   from <https://github.com/ggml-org/llama.cpp/releases>) into the `engine/` folder.
   It is not in the repository because of its size. Another location can be set in **ADVANCED → ENGINE**.
3. Double-click `InferenceOne.bat` (installs PySide6 on first run) or run `python -m app.main`.

Settings and tokens are stored in `%APPDATA%\InferenceOne`, not in the project folder.

## Other scripts

- `run-server.ps1 -Model path\to\model.gguf` — start the bare engine without the GUI.
- `chat.ps1` — simple console chat against the running server.
