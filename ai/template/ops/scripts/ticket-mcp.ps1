# ticket-mcp.ps1 -- shared helper for an external ticket system's MCP endpoint (HTTP, JSON-RPC).
# Guide: docs/guide/external-tickets.md. Use it only when the session cannot reach the service directly;
# then call it from a seat-runner quick job (docs/guide/seat-runner.md).
#
#   . .\ops\scripts\ticket-mcp.ps1 -Service <services id in ops/machines.json>
#   Tk-Init; Tk-Call 'whoami'; Tk-Call 'ticket_get' @{ key = 'ABC-1' }; Tk-Tools; Tk-Download $url $path
#
# Address: ops/machines.json -> services[id] -> protocol://host:port + mcp_path (default /api/mcp).
# Token:   the identity file on the Requester's own machine (services[id].identity_file, default ~/.tickets/identities.json),
#          entry whose name = services[id].identity (or -Identity). The token is never printed, logged or written anywhere.
# Pitfalls handled here: $args is reserved in PowerShell 5.1 (never use it as a parameter name); responses are decoded
# as UTF-8 from RawContentStream; a text/event-stream reply is reduced to its last `data:` line.
param([string]$Service = 'tickets', [string]$Identity = '')

[Console]::OutputEncoding = [Text.Encoding]::UTF8
$script:TkUtf8 = New-Object System.Text.UTF8Encoding($false)
$script:TkN = 0
$script:TkTok = $null

$tkRoot = $PSScriptRoot   # walk up to the repo root (the folder that holds ops\machines.json)
while ($tkRoot -and -not (Test-Path (Join-Path $tkRoot 'ops\machines.json'))) { $tkRoot = Split-Path -Parent $tkRoot }
if (-not $tkRoot) { throw "ticket-mcp: ops/machines.json not found above $PSScriptRoot" }
$tkMachines = Join-Path $tkRoot 'ops\machines.json'
$tkSvc = ((Get-Content -Raw -Encoding UTF8 $tkMachines | ConvertFrom-Json).services | Where-Object { $_.id -eq $Service } | Select-Object -First 1)
if (-not $tkSvc) { throw "ticket-mcp: no services entry with id '$Service' in ops/machines.json" }
$tkProto = if ($tkSvc.protocol) { $tkSvc.protocol } else { 'http' }
$tkPort  = if ($tkSvc.port) { ":$($tkSvc.port)" } else { '' }
$tkPath  = if ($tkSvc.mcp_path) { $tkSvc.mcp_path } else { '/api/mcp' }
$script:TkSrv = "${tkProto}://$($tkSvc.host)$tkPort"
$script:TkMcp = "$($script:TkSrv)$tkPath"
$script:TkIdName = if ($Identity) { $Identity } else { $tkSvc.identity }
$script:TkIdFile = if ($tkSvc.identity_file) { $tkSvc.identity_file -replace '^~', $HOME } else { Join-Path $HOME '.tickets\identities.json' }
if (-not $script:TkIdName) { throw "ticket-mcp: services '$Service' has no identity name (field identity, or pass -Identity)" }

function Tk-Token {
  if (-not (Test-Path $script:TkIdFile)) { throw "ticket-mcp: identity file not found: $($script:TkIdFile)" }
  $j = Get-Content -Raw -Encoding UTF8 $script:TkIdFile | ConvertFrom-Json
  $e = $j.identities | Where-Object { $_.name -eq $script:TkIdName } | Select-Object -First 1
  if (-not $e -or -not $e.token) { throw "ticket-mcp: identity '$($script:TkIdName)' not found in the identity file" }
  return $e.token
}
function Tk-Save($path, $text) { [IO.File]::WriteAllText($path, [string]$text, $script:TkUtf8) }
function Tk-SafeName($s) { ($s -replace '[\\/:*?"<>|\s]+', '_') }
function Tk-Rpc($method, $params) {
  if (-not $script:TkTok) { $script:TkTok = Tk-Token }
  $script:TkN++
  $body = @{ jsonrpc = '2.0'; id = $script:TkN; method = $method; params = $params } | ConvertTo-Json -Depth 30 -Compress
  $h = @{ Authorization = "Bearer $($script:TkTok)"; Accept = 'application/json, text/event-stream' }
  $r = Invoke-WebRequest -UseBasicParsing -Uri $script:TkMcp -Method Post -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 60
  $ms = New-Object IO.MemoryStream; $r.RawContentStream.Position = 0; $r.RawContentStream.CopyTo($ms)
  $txt = [Text.Encoding]::UTF8.GetString($ms.ToArray())
  $m = [regex]::Matches($txt, '(?m)^data: (.*)$')
  if ($m.Count -gt 0) { $txt = $m[$m.Count - 1].Groups[1].Value }
  return $txt
}
function Tk-Init { [void](Tk-Rpc 'initialize' @{ protocolVersion = '2025-06-18'; capabilities = @{}; clientInfo = @{ name = 'frame-ticket-mcp'; version = '1' } }) }
function Tk-Call($tool, $targs) {
  if ($null -eq $targs) { $targs = @{} }
  $d = (Tk-Rpc 'tools/call' @{ name = $tool; arguments = $targs }) | ConvertFrom-Json
  if ($d.error) { return 'RPC_ERROR ' + ($d.error | ConvertTo-Json -Compress -Depth 10) }
  $t = ($d.result.content | ForEach-Object { $_.text }) -join "`n"
  if ($d.result.isError) { return 'TOOL_ERROR ' + $t }
  return $t
}
function Tk-Tools { return (Tk-Rpc 'tools/list' @{}) }
# Attachment links are often signed and expire (24 h in practice): on a 403/404, ticket_get again for a fresh link.
# A signed link is fetched without the token first (some storage rejects an extra Authorization header); 401 -> retry with it.
function Tk-Download($url, $path) {
  $u = if ($url -match '^https?://') { $url } else { "$($script:TkSrv)$url" }
  try { Invoke-WebRequest -UseBasicParsing -Uri $u -OutFile $path -TimeoutSec 120 }
  catch {
    if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 401) {
      if (-not $script:TkTok) { $script:TkTok = Tk-Token }
      Invoke-WebRequest -UseBasicParsing -Uri $u -Headers @{ Authorization = "Bearer $($script:TkTok)" } -OutFile $path -TimeoutSec 120
    } else { throw }
  }
}
