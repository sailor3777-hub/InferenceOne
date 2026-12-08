# Starts the bare llama.cpp engine from .\engine (ROCm build of llama-server).
# No Studio, no Python, no web UI: just an OpenAI-compatible HTTP endpoint on localhost.
param(
    [Parameter(Mandatory = $true)][string]$Model,
    [int]$Ctx = 32768,
    [int]$Port = 8080
)

$server = Join-Path $PSScriptRoot "engine\llama-server.exe"

& $server `
    -m $Model `
    -c $Ctx `
    --fit on `
    -fa on `
    --jinja `
    --reasoning-format deepseek `
    --no-webui `
    --host 127.0.0.1 --port $Port
