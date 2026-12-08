# Minimal console chat against run-server.ps1. Streams the answer; thinking is shown in grey.
# Commands: /reset clears history, /exit quits.
param(
    [int]$Port = 8080,
    [string]$System = "",
    [double]$Temperature = 0.7
)

[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Console]::InputEncoding  = [Text.Encoding]::UTF8
Add-Type -AssemblyName System.Web.Extensions
$json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$json.MaxJsonLength = [int]::MaxValue

$url = "http://127.0.0.1:$Port/v1/chat/completions"
$history = New-Object System.Collections.ArrayList
function Reset-History { $history.Clear(); if ($System) { [void]$history.Add(@{ role = "system"; content = $System }) } }
Reset-History

while ($true) {
    Write-Host ""
    $prompt = [string](Read-Host ">")
    if (-not $prompt) { continue }
    if ($prompt -eq "/exit") { break }
    if ($prompt -eq "/reset") { Reset-History; Write-Host "(history cleared)" -ForegroundColor DarkGray; continue }

    [void]$history.Add(@{ role = "user"; content = $prompt })
    $body = [Text.Encoding]::UTF8.GetBytes($json.Serialize(@{
        messages = $history.ToArray(); stream = $true; temperature = $Temperature
    }))

    $req = [Net.HttpWebRequest]::Create($url)
    $req.Method = "POST"; $req.ContentType = "application/json"; $req.Timeout = -1; $req.ReadWriteTimeout = -1
    $s = $req.GetRequestStream(); $s.Write($body, 0, $body.Length); $s.Close()

    try {
        $reader = New-Object IO.StreamReader($req.GetResponse().GetResponseStream(), [Text.Encoding]::UTF8)
    } catch {
        Write-Host "Server error: $($_.Exception.Message) (is run-server.ps1 running?)" -ForegroundColor Red
        $history.RemoveAt($history.Count - 1); continue
    }

    $answer = New-Object Text.StringBuilder
    $stats = $null
    while (($line = $reader.ReadLine()) -ne $null) {
        if (-not $line.StartsWith("data: ")) { continue }
        $data = $line.Substring(6)
        if ($data -eq "[DONE]") { break }
        $chunk = $json.DeserializeObject($data)
        if ($chunk.ContainsKey("timings")) { $stats = $chunk["timings"] }
        foreach ($choice in $chunk["choices"]) {
            $d = $choice["delta"]
            if ($d.ContainsKey("reasoning_content") -and $d["reasoning_content"]) { Write-Host -NoNewline $d["reasoning_content"] -ForegroundColor DarkGray }
            if ($d.ContainsKey("content") -and $d["content"]) { Write-Host -NoNewline $d["content"]; [void]$answer.Append($d["content"]) }
        }
    }
    $reader.Close()
    Write-Host ""
    if ($stats) { Write-Host ("[{0:N1} tok/s, {1} tokens]" -f $stats["predicted_per_second"], $stats["predicted_n"]) -ForegroundColor DarkGray }
    [void]$history.Add(@{ role = "assistant"; content = $answer.ToString() })
}
