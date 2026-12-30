<#
.SYNOPSIS
  Interactive launcher for Hemisphere's Firebase Client-SDK production smoke test.
.DESCRIPTION
  Prompts for two dedicated test account emails and masked passwords.
  Credentials exist strictly in process memory, are never printed/persisted,
  and are cleared in the finally block.
#>

$ErrorActionPreference = "Stop"

function ConvertFrom-SecureStringPlain {
    param([Parameter(Mandatory=$true)][System.Security.SecureString]$Secure)
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $PSScriptRoot "smoke_test_prod.js"

# Locate or install the Firebase Client SDK in a temp folder (never modifies repo package.json)
$sdkDir = Join-Path $env:TEMP "hemisphere-smoke-sdk"
if (-not (Test-Path (Join-Path $repoRoot "node_modules\firebase"))) {
    if (-not (Test-Path (Join-Path $sdkDir "node_modules\firebase"))) {
        Write-Host "Installing firebase client SDK into temp dir: $sdkDir" -ForegroundColor Cyan
        New-Item -ItemType Directory -Path $sdkDir -Force | Out-Null
        Push-Location $sdkDir
        if (-not (Test-Path "package.json")) { '{"name":"hemisphere-smoke-sdk","private":true}' | Set-Content "package.json" }
        npm install --no-audit --no-fund firebase@^10.14.1 | Out-Null
        Pop-Location
    }
    $env:NODE_PATH = Join-Path $sdkDir "node_modules"
}

Write-Host ""
Write-Host "Hemisphere Production Smoke Test (neighbourhood-hub-bbb75)" -ForegroundColor Yellow
Write-Host "Enter two DEDICATED test accounts (credentials stay in memory only)." -ForegroundColor Yellow
Write-Host ""

$emailA = (Read-Host "Test Account A Email").Trim()
$secPassA = Read-Host "Test Account A Password" -AsSecureString
$emailB = (Read-Host "Test Account B Email").Trim()
$secPassB = Read-Host "Test Account B Password" -AsSecureString

$plainA = $null
$plainB = $null

try {
    $plainA = ConvertFrom-SecureStringPlain -Secure $secPassA
    $plainB = ConvertFrom-SecureStringPlain -Secure $secPassB

    $env:TEST_USER_A_EMAIL = $emailA
    $env:TEST_USER_A_PASSWORD = $plainA
    $env:TEST_USER_B_EMAIL = $emailB
    $env:TEST_USER_B_PASSWORD = $plainB

    Write-Host "`nRunning client-SDK smoke test against live Firestore rules..." -ForegroundColor Cyan
    node $scriptPath
    $exitCode = $LASTEXITCODE
} finally {
    Remove-Item Env:TEST_USER_A_EMAIL -ErrorAction SilentlyContinue
    Remove-Item Env:TEST_USER_A_PASSWORD -ErrorAction SilentlyContinue
    Remove-Item Env:TEST_USER_B_EMAIL -ErrorAction SilentlyContinue
    Remove-Item Env:TEST_USER_B_PASSWORD -ErrorAction SilentlyContinue
    Remove-Item Env:NODE_PATH -ErrorAction SilentlyContinue
    $plainA = $null
    $plainB = $null
    $emailA = $null
    $emailB = $null
    $secPassA = $null
    $secPassB = $null
    [GC]::Collect()
    Write-Host "`nTemporary credential variables cleared." -ForegroundColor DarkGray
}

exit $exitCode
