<#
.SYNOPSIS
    PA-200 OpenWrt Provisioning Script for Windows (USB Native + SSD via WSL2).

.DESCRIPTION
    Automatically downloads and SHA-256 verifies the latest (or specified) OpenWrt
    release from GitHub (ph7ti/port_openwrt_to_pa200) into .\release\, then:
      - Mode 'usb' (default, 100% native Windows): prepares a USB flash drive with
        \pa200-install\, \pa200-update\, \pa200-backup\, and Linux-compatible SHA256SUMS
        (for TFTP+USB no-disassembly install or offline/zero-touch USB upgrades).
      - Mode 'ssd' (requires Administrator + WSL2): attaches the target SATA SSD to
        WSL2 (`wsl --mount --bare`) and runs `./scripts/flash_pa200_ssd.sh`.
      - Mode 'download': only downloads and verifies the release files into .\release\.

.EXAMPLE
    .\scripts\provision_pa200_windows.ps1 -DriveLetter E
    Downloads the latest release and prepares USB drive E:\ for PA-200 provisioning.

.EXAMPLE
    .\scripts\provision_pa200_windows.ps1 -DriveLetter E -Format -AutoFlash
    Formats USB drive E:\ as FAT32 (PA200_USB) and enables zero-touch AUTO_FLASH_YES.

.EXAMPLE
    .\scripts\provision_pa200_windows.ps1 -Mode ssd -DiskNumber 2 -Ram 8
    Downloads the latest release and flashes PhysicalDrive2 via WSL2 for an 8 GB PA-200.

.EXAMPLE
    .\scripts\provision_pa200_windows.ps1 -Mode download -Version v5.4.0
    Downloads and verifies release v5.4.0 into .\release\ only.
#>

[CmdletBinding()]
param(
    [ValidateSet("usb", "ssd", "download")]
    [string]$Mode = "usb",

    [string]$DriveLetter = "",

    [int]$DiskNumber = -1,

    [string]$Version = "",

    [string]$Ram = "4",

    [string]$BinDir = "",

    [switch]$Format,

    [switch]$AutoFlash,

    [switch]$CleanReset,

    [switch]$WithInitramfs,

    [switch]$ForceDownload,

    [switch]$NoDownload
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Ensure TLS 1.2 for GitHub downloads on Windows PowerShell 5.1
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

$ScriptDir   = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjDir     = (Resolve-Path (Join-Path $ScriptDir "..")).Path
$ReleaseDir  = if ($BinDir) { $BinDir } else { Join-Path $ProjDir "release" }
$GithubRepo  = if ($env:PA200_GITHUB_REPO) { $env:PA200_GITHUB_REPO } else { "ph7ti/port_openwrt_to_pa200" }
$FallbackTag = "v5.4.0"

$AssetSysupgrade = "openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz"
$AssetTftp       = "openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf"
$AssetInitramfs  = "openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin"

function Test-IsAdministrator {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Resolve-LatestTag {
    $apiUrl = "https://api.github.com/repos/$GithubRepo/releases/latest"
    try {
        $resp = Invoke-RestMethod -Uri $apiUrl -Headers @{ "User-Agent" = "PA200-Provisioner-Win" } -TimeoutSec 20
        if ($resp.tag_name) { return [string]$resp.tag_name }
    } catch {
        Write-Warning "Could not query GitHub latest release API; falling back to $FallbackTag."
    }
    return $FallbackTag
}

function Get-ExpectedHash([string]$SumFile, [string]$FileName) {
    if (-not (Test-Path $SumFile)) { return $null }
    foreach ($line in (Get-Content -Path $SumFile)) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^([0-9a-fA-F]{64})\s+\*?(.+)$') {
            if ($Matches[2].Trim() -eq $FileName) {
                return $Matches[1].ToLowerInvariant()
            }
        }
    }
    return $null
}

function Test-FileSha256([string]$SumFile, [string]$FilePath) {
    if (-not (Test-Path $FilePath)) { return $false }
    $fileName = Split-Path -Leaf $FilePath
    $expected = Get-ExpectedHash -SumFile $SumFile -FileName $fileName
    if (-not $expected) { return $true }
    $actual = (Get-FileHash -Path $FilePath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        Write-Error "SHA-256 mismatch for ${fileName}!`n  Expected: $expected`n  Actual  : $actual"
        return $false
    }
    return $true
}

function Write-LinuxSha256Sums([string]$Directory, [string[]]$Files) {
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($f in $Files) {
        $full = Join-Path $Directory $f
        if (Test-Path $full) {
            $hash = (Get-FileHash -Path $full -Algorithm SHA256).Hash.ToLowerInvariant()
            $lines.Add("$hash  $f")
        }
    }
    $content = ($lines -join "`n") + "`n"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path $Directory "SHA256SUMS"), $content, $utf8NoBom)
}

function Download-File([string]$Url, [string]$OutFile) {
    $tmp = "$OutFile.part"
    if (Test-Path $tmp) { Remove-Item -Force $tmp }
    $prevPref = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -Headers @{ "User-Agent" = "PA200-Provisioner-Win" }
    } finally {
        $ProgressPreference = $prevPref
    }
    Move-Item -Force $tmp $OutFile
}

function Ensure-ReleaseAssets {
    $sysupgradePath = Join-Path $ReleaseDir $AssetSysupgrade
    $needDownload = $ForceDownload.IsPresent -or ([string]::IsNullOrWhiteSpace($Version) -eq $false) -or (-not (Test-Path $sysupgradePath))

    if (-not $needDownload) {
        Write-Host "Using cached release binaries in: $ReleaseDir" -ForegroundColor Cyan
        return
    }

    if ($NoDownload) {
        throw "Required PA-200 image not found in $ReleaseDir (and -NoDownload was specified)."
    }

    $tag = if ($Version) { $Version } else { Resolve-LatestTag }
    $baseUrl = "https://github.com/$GithubRepo/releases/download/$tag"
    $sumFile = Join-Path $ReleaseDir "SHA256SUMS"

    if (-not (Test-Path $ReleaseDir)) {
        New-Item -ItemType Directory -Path $ReleaseDir | Out-Null
    }

    Write-Host "=== Downloading PA-200 release $tag from $GithubRepo -> $ReleaseDir ===" -ForegroundColor Cyan
    try {
        Download-File -Url "$baseUrl/SHA256SUMS" -OutFile $sumFile
        Write-Host "  Downloaded SHA256SUMS"
    } catch {
        Write-Warning "SHA256SUMS not found in release $tag; checksum verification will be skipped."
        if (Test-Path $sumFile) { Remove-Item -Force $sumFile }
    }

    $assets = @($AssetSysupgrade)
    if ($Mode -eq "usb" -or $Mode -eq "download") {
        $assets += $AssetTftp
    }
    if ($WithInitramfs) {
        $assets += $AssetInitramfs
    }

    foreach ($asset in $assets) {
        $target = Join-Path $ReleaseDir $asset
        if ((Test-Path $target) -and (Test-Path $sumFile)) {
            $expected = Get-ExpectedHash -SumFile $sumFile -FileName $asset
            if ($expected -and ((Get-FileHash -Path $target -Algorithm SHA256).Hash.ToLowerInvariant() -eq $expected)) {
                Write-Host "  Cached & verified: $asset" -ForegroundColor Green
                continue
            }
        }
        if ($asset -ne $AssetSysupgrade -and (Test-Path $sumFile)) {
            if (-not (Get-ExpectedHash -SumFile $sumFile -FileName $asset)) {
                continue
            }
        }
        Write-Host "  Downloading: $asset ..."
        try {
            Download-File -Url "$baseUrl/$asset" -OutFile $target
            if (Test-Path $sumFile) {
                if (-not (Test-FileSha256 -SumFile $sumFile -FilePath $target)) {
                    Remove-Item -Force $target
                    throw "Checksum verification failed for $asset."
                }
                Write-Host "  Verified SHA-256: $asset" -ForegroundColor Green
            }
        } catch {
            if ($asset -eq $AssetSysupgrade) {
                throw "Failed to download mandatory image $baseUrl/${asset}: $_"
            } else {
                Write-Warning "Optional asset $asset not available in $tag, skipping."
            }
        }
    }
}

# Step 1: Ensure release binaries are present & verified
Ensure-ReleaseAssets

if ($Mode -eq "download") {
    Write-Host "`nSUCCESS! Verified PA-200 release files are ready in: $ReleaseDir" -ForegroundColor Green
    Get-ChildItem $ReleaseDir | Format-Table Name, Length, LastWriteTime -AutoSize
    exit 0
}

# Step 2A: Native Windows USB Provisioning Mode
if ($Mode -eq "usb") {
    if ([string]::IsNullOrWhiteSpace($DriveLetter)) {
        Write-Host "`nAvailable removable / USB drives:" -ForegroundColor Yellow
        Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq "Removable" } |
            Format-Table DriveLetter, FileSystemLabel, FileSystem, @{N="SizeGB";E={[math]::Round($_.Size/1GB,2)}} -AutoSize
        $DriveLetter = Read-Host "Enter target USB drive letter (e.g. E)"
    }

    $letter = $DriveLetter.Trim().TrimEnd('\').TrimEnd(':').ToUpperInvariant()
    if ($letter.Length -ne 1 -or $letter -notmatch '^[A-Z]$') {
        throw "Invalid drive letter: '$DriveLetter'."
    }
    $sysLetter = $env:SystemDrive.TrimEnd(':').ToUpperInvariant()
    if ($letter -eq $sysLetter) {
        throw "Refusing to touch system drive ${letter}:\!"
    }

    $vol = Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue
    if (-not $vol) {
        throw "Drive ${letter}:\ not found."
    }

    if ($Format) {
        if (-not (Test-IsAdministrator)) {
            throw "-Format requires running PowerShell as Administrator."
        }
        Write-Host "`nWARNING: ALL DATA ON ${letter}:\ ($($vol.FileSystemLabel)) WILL BE ERASED!" -ForegroundColor Red
        $confirm = Read-Host "Type 'YES-USB' to format ${letter}:\ as FAT32 (PA200_USB)"
        if ($confirm -ne "YES-USB") { throw "Aborted by user." }
        Format-Volume -DriveLetter $letter -FileSystem FAT32 -NewFileSystemLabel "PA200_USB" -Confirm:$false | Out-Null
    }

    $root       = "${letter}:\"
    $installDir = Join-Path $root "pa200-install"
    $updateDir  = Join-Path $root "pa200-update"
    $backupDir  = Join-Path $root "pa200-backup"

    New-Item -ItemType Directory -Force -Path $installDir, $updateDir, $backupDir | Out-Null

    Write-Host "`n=== Preparing PA-200 USB Provisioning Drive at $root ===" -ForegroundColor Cyan

    $installFiles = New-Object System.Collections.Generic.List[string]
    foreach ($asset in @($AssetSysupgrade, $AssetTftp, $AssetInitramfs)) {
        $src = Join-Path $ReleaseDir $asset
        if (Test-Path $src) {
            Write-Host "  Copying $asset -> \pa200-install\"
            Copy-Item -Force $src (Join-Path $installDir $asset)
            $installFiles.Add($asset)
        }
    }
    if ($installFiles.Count -gt 0) {
        Write-LinuxSha256Sums -Directory $installDir -Files $installFiles.ToArray()
    }

    $sysSrc = Join-Path $ReleaseDir $AssetSysupgrade
    if (Test-Path $sysSrc) {
        Write-Host "  Copying $AssetSysupgrade -> \pa200-update\"
        Copy-Item -Force $sysSrc (Join-Path $updateDir $AssetSysupgrade)
        Write-LinuxSha256Sums -Directory $updateDir -Files @($AssetSysupgrade)
    }

    $trigFile  = Join-Path $updateDir "AUTO_FLASH_YES"
    $resetFile = Join-Path $updateDir "CLEAN_RESET"
    if ($AutoFlash) {
        New-Item -ItemType File -Force -Path $trigFile | Out-Null
        Write-Host "  Enabled Zero-Touch Auto-Flash trigger: \pa200-update\AUTO_FLASH_YES" -ForegroundColor Yellow
        if ($CleanReset) {
            New-Item -ItemType File -Force -Path $resetFile | Out-Null
            Write-Host "  Enabled Clean Reset marker: \pa200-update\CLEAN_RESET" -ForegroundColor Yellow
        }
    } else {
        if (Test-Path $trigFile)  { Remove-Item -Force $trigFile }
        if (Test-Path $resetFile) { Remove-Item -Force $resetFile }
    }

    Write-Host "`n=== SUCCESS! USB Provisioning Drive Ready (${root}) ===" -ForegroundColor Green
    Write-Host "How to use:"
    Write-Host "  1. Existing OpenWrt PA-200: plug USB in -> https://192.168.1.1 -> PA-200 Appliance -> USB Provisioner"
    Write-Host "  2. Stock PAN-OS PA-200 (No Disassembly): serve .\release\$AssetTftp via TFTP (e.g. Tftpd64)"
    Write-Host "     and run: pa200-install-from-usb --ram auto --backup-panos"
    exit 0
}

# Step 2B: SSD Flashing Mode via WSL2
if ($Mode -eq "ssd") {
    if (-not (Test-IsAdministrator)) {
        throw "-Mode ssd requires running PowerShell as Administrator (for wsl --mount)."
    }
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
        throw "WSL2 is not installed. Either install WSL2 ('wsl --install') OR use native Windows USB+TFTP provisioning: .\scripts\provision_pa200_windows.ps1 -Mode usb -DriveLetter E"
    }

    Write-Host "`nAvailable physical disks:" -ForegroundColor Yellow
    Get-Disk | Format-Table Number, FriendlyName, BusType, @{N="SizeGB";E={[math]::Round($_.Size/1GB,2)}}, PartitionStyle, IsSystem -AutoSize

    if ($DiskNumber -lt 0) {
        $DiskNumber = [int](Read-Host "Enter target SATA SSD Disk Number (NOT your Windows system disk)")
    }

    $disk = Get-Disk -Number $DiskNumber -ErrorAction Stop
    if ($disk.IsSystem -or $disk.IsBoot) {
        throw "Refusing to flash Disk $DiskNumber because it is your Windows system/boot disk!"
    }

    Write-Host "`nWARNING: ALL DATA ON Disk $DiskNumber ($($disk.FriendlyName), $([math]::Round($disk.Size/1GB,2)) GB) WILL BE PERMANENTLY ERASED!" -ForegroundColor Red
    $confirm = Read-Host "Type 'YES-PA200' to attach Disk $DiskNumber to WSL2 and flash OpenWrt"
    if ($confirm -ne "YES-PA200") { throw "Aborted by user." }

    $physPath = "\\.\PHYSICALDRIVE$DiskNumber"
    $beforeDevs = @(wsl.exe -e sh -c "lsblk -dn -o NAME" | ForEach-Object { $_.Trim() } | Where-Object { $_ })

    Write-Host "Attaching $physPath to WSL2..." -ForegroundColor Cyan
    wsl.exe --mount $physPath --bare
    Start-Sleep -Seconds 2

    try {
        $afterDevs = @(wsl.exe -e sh -c "lsblk -dn -o NAME" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $newDev = $afterDevs | Where-Object { $beforeDevs -notcontains $_ } | Select-Object -First 1
        if (-not $newDev) {
            throw "Could not detect newly attached block device inside WSL2."
        }
        $wslDev = "/dev/$newDev"
        $wslProj = (wsl.exe -e wslpath -a ($ProjDir -replace '\\', '/')).Trim()
        Write-Host "Detected WSL2 device: $wslDev — launching flash_pa200_ssd.sh (--ram $Ram)..." -ForegroundColor Cyan
        wsl.exe -u root -e bash -c "cd '$wslProj' && ./scripts/flash_pa200_ssd.sh '$wslDev' --ram '$Ram' --no-download --yes"
        if ($LASTEXITCODE -ne 0) {
            throw "flash_pa200_ssd.sh exited with code $LASTEXITCODE."
        }
    } finally {
        Write-Host "Detaching $physPath from WSL2..." -ForegroundColor Cyan
        wsl.exe --unmount $physPath | Out-Null
    }

    Write-Host "`nSUCCESS! Safely disconnect Disk $DiskNumber, install it into your PA-200, and power on." -ForegroundColor Green
}
