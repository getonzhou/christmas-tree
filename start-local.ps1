$ErrorActionPreference = "Stop"
$root = [System.IO.Path]::GetFullPath($PSScriptRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
$port = 5174
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$port/")
$mimeTypes = @{
    ".html" = "text/html; charset=utf-8"
    ".css" = "text/css; charset=utf-8"
    ".js" = "text/javascript; charset=utf-8"
    ".mjs" = "text/javascript; charset=utf-8"
    ".json" = "application/json; charset=utf-8"
    ".png" = "image/png"
    ".jpg" = "image/jpeg"
    ".jpeg" = "image/jpeg"
    ".gif" = "image/gif"
    ".webp" = "image/webp"
    ".bmp" = "image/bmp"
    ".wasm" = "application/wasm"
    ".task" = "application/octet-stream"
    ".tgz" = "application/gzip"
}

function Send-Response {
    param(
        [System.Net.HttpListenerContext]$Context,
        [int]$StatusCode,
        [string]$ContentType,
        [byte[]]$Body
    )

    $Context.Response.StatusCode = $StatusCode
    $Context.Response.ContentType = $ContentType
    $Context.Response.ContentLength64 = $Body.Length
    if ($Body.Length -gt 0) {
        $Context.Response.OutputStream.Write($Body, 0, $Body.Length)
    }
    $Context.Response.Close()
}

try {
    $listener.Start()
    $url = "http://127.0.0.1:$port/"
    Write-Host "Serving locally at $url. Close this window to stop."
    Start-Process $url

    while ($listener.IsListening) {
        $context = $listener.GetContext()
        try {
            if ($context.Request.HttpMethod -ne "GET") {
                Send-Response $context 405 "text/plain; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes("405 Method Not Allowed"))
                continue
            }

            $urlPath = [System.Uri]::UnescapeDataString($context.Request.Url.AbsolutePath)
            if ($urlPath -eq "/api/photos") {
                $photos = @(
                    Get-ChildItem -LiteralPath $root -File |
                        Where-Object { @(".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp") -contains $_.Extension.ToLowerInvariant() } |
                        Sort-Object LastWriteTimeUtc |
                        ForEach-Object {
                            $baseName = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
                            $title = if ($baseName -match "^[0-9a-f]{16,}$") { "" } else { $baseName }
                            @{
                                name = $title
                                url = "/" + [System.Uri]::EscapeDataString($_.Name)
                                mtime = [double]($_.LastWriteTimeUtc - [datetime]"1970-01-01").TotalMilliseconds
                            }
                        }
                )
                $json = ConvertTo-Json -InputObject @{ photos = $photos } -Compress
                $body = [System.Text.Encoding]::UTF8.GetBytes($json)
                $context.Response.Headers.Add("Cache-Control", "no-store")
                Send-Response $context 200 "application/json; charset=utf-8" $body
                continue
            }

            $relativePath = $urlPath.TrimStart("/").Replace("/", [System.IO.Path]::DirectorySeparatorChar)
            if ([string]::IsNullOrWhiteSpace($relativePath)) {
                $relativePath = "index.html"
            }
            $filePath = [System.IO.Path]::GetFullPath((Join-Path $root $relativePath))
            $rootPrefix = $root + [System.IO.Path]::DirectorySeparatorChar
            if (-not $filePath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                Send-Response $context 403 "text/plain; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes("403 Forbidden"))
                continue
            }
            if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
                Send-Response $context 404 "text/plain; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes("404 Not Found"))
                continue
            }

            $extension = [System.IO.Path]::GetExtension($filePath).ToLowerInvariant()
            $contentType = if ($mimeTypes.ContainsKey($extension)) { $mimeTypes[$extension] } else { "application/octet-stream" }
            Send-Response $context 200 $contentType ([System.IO.File]::ReadAllBytes($filePath))
        } catch {
            Write-Warning "Request failed: $($_.Exception.Message)"
            if (-not $context.Response.OutputStream.CanWrite) {
                continue
            }
            Send-Response $context 500 "text/plain; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes("500 Internal Server Error"))
        }
    }
} finally {
    if ($listener.IsListening) {
        $listener.Stop()
    }
    $listener.Close()
}
