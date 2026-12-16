# Starts the bare llama.cpp engine without the InferenceOne window: just an OpenAI-compatible HTTP endpoint on localhost.
# MSI Claw (Intel Arc 140V, Vulkan): full 1M context, KV q4_0, model memory-mapped (see app\core\engine.py for the numbers).
param(
    [string]$Model = "C:\LLMs\AtomicChat\Qwen4-35B-A3B-Uncensored-GGUF\Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf",
    [int]$Ctx = 1048576,
    [int]$Port = 8080
)

$server = Join-Path $PSScriptRoot "engine-vulkan\llama-server.exe"

& $server `
    -m $Model `
    -c $Ctx `
    --parallel 1 --no-context-shift `
    --load-mode mmap --no-host --no-repack `
    --fit on --fit-ctx $Ctx --fit-target 4096 `
    -fa on --cache-type-k q4_0 --cache-type-v q4_0 `
    --spec-type none `
    --jinja `
    --reasoning-format deepseek `
    --no-webui `
    --host 127.0.0.1 --port $Port
