# Push this repo to GitHub using credentials from .env
# Usage: powershell -ExecutionPolicy Bypass -File .\scripts\push.ps1
#
# .env format (see .env.example):
#   GITHUB_USER=your-name
#   GITHUB_TOKEN=ghp_xxx        <- Personal Access Token, NOT your password
#   GITHUB_REPO=https://github.com/your-name/remote-stream.git

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$envFile = Join-Path $repo '.env'

if (-not (Test-Path $envFile)) {
    Write-Output "missing .env - copy .env.example to .env and fill it in"
    exit 1
}

$cfg = @{}
Get-Content $envFile | ForEach-Object {
    if ($_ -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)\s*$') {
        $cfg[$Matches[1]] = $Matches[2].Trim('"').Trim("'")
    }
}

$user  = $cfg['GITHUB_USER']
$token = $cfg['GITHUB_TOKEN']
$url   = $cfg['GITHUB_REPO']

if (-not $user -or -not $token -or -not $url) {
    Write-Output "GITHUB_USER / GITHUB_TOKEN / GITHUB_REPO must all be set in .env"
    exit 1
}

if ($token -notmatch '^(ghp_|github_pat_|gho_|ghs_)') {
    Write-Output "WARNING: token does not look like a GitHub token."
    Write-Output "GitHub does NOT accept account passwords for git push. See .env.example."
    exit 1
}

Push-Location $repo
try {
    if (-not (Test-Path (Join-Path $repo '.git'))) {
        git init | Out-Null
    }
    git add -A
    $status = git status --porcelain
    if ($status) {
        git -c user.name=$user -c user.email="$user@users.noreply.github.com" commit -m "chore: update" | Out-Null
        Write-Output "committed pending changes"
    } else {
        Write-Output "nothing to commit"
    }

    $authUrl = $url -replace '^https://', ("https://{0}:{1}@" -f $user, $token)

    # github.com sometimes needs a proxy in CN networks; use the Windows system proxy
    # only when its port is actually listening, otherwise go direct.
    $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($ie.ProxyEnable -eq 1 -and $ie.ProxyServer) {
        $proxyAlive = $false
        try {
            $parts = $ie.ProxyServer -split ':'
            $ph = $parts[0]
            $pp = if ($parts.Count -gt 1) { [int]$parts[1] } else { 80 }
            $client = New-Object System.Net.Sockets.TcpClient
            $null = $client.ConnectAsync($ph, $pp).Wait(800)
            $proxyAlive = $client.Connected
            $client.Close()
        } catch { }
        if ($proxyAlive) {
            git config http.proxy ("http://" + $ie.ProxyServer) | Out-Null
            Write-Output "using system proxy: $($ie.ProxyServer)"
        } else {
            git config --unset http.proxy 2>$null
            Write-Output "system proxy not listening, using direct connection"
        }
    }

    # git writes progress to stderr; with ErrorActionPreference=Stop PowerShell
    # would abort on it, so relax it locally and check $LASTEXITCODE instead
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = git push $authUrl HEAD:master 2>&1
    $pushCode = $LASTEXITCODE
    if ($pushCode -ne 0) {
        # retry once without any proxy (proxy may be half-configured)
        git config --unset http.proxy 2>$null
        $out = git push $authUrl HEAD:master 2>&1
        $pushCode = $LASTEXITCODE
    }
    $ErrorActionPreference = $prevEap
    $out | ForEach-Object { $_ }
    if ($pushCode -ne 0) {
        Write-Output "push failed (exit $pushCode)"
        exit 1
    }

    # keep origin clean (no token stored in .git/config)
    if (git remote get-url origin 2>$null) {
        git remote set-url origin $url
    } else {
        git remote add origin $url
    }
    Write-Output "pushed to $url"
}
finally {
    Pop-Location
}
