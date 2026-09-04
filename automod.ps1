#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"



$Script:AppName = "AutoMod+"
$Script:Version = "2.0"
$Script:Changes = [System.Collections.Generic.List[string]]::new()

$Host.UI.RawUI.WindowTitle = "$Script:AppName v$Script:Version - Intel iGPU Driver Mod Tool"



function Write-Banner {
    Clear-Host

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host "                    AutoMod+ v$Script:Version" -ForegroundColor Cyan
    Write-Host "              Intel iGPU Driver Modification Tool" -ForegroundColor DarkCyan
    Write-Host "============================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Write-Status {
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet("INFO", "SUCCESS", "WARNING", "ERROR")]
        [string]$Type = "INFO"
    )

    $color = switch ($Type) {
        "INFO"    { "Cyan" }
        "SUCCESS" { "Green" }
        "WARNING" { "Yellow" }
        "ERROR"   { "Red" }
    }

    $prefix = switch ($Type) {
        "INFO"    { "[*]" }
        "SUCCESS" { "[+]" }
        "WARNING" { "[!]" }
        "ERROR"   { "[-]" }
    }

    Write-Host "$prefix $Message" -ForegroundColor $color
}

function Confirm-Action {
    param(
        [Parameter(Mandatory)]
        [string]$Title,

        [Parameter(Mandatory)]
        [string]$Question,

        [bool]$DefaultYes = $false
    )

    $choices = [System.Management.Automation.Host.ChoiceDescription[]]@(
        (New-Object System.Management.Automation.Host.ChoiceDescription "&Yes"),
        (New-Object System.Management.Automation.Host.ChoiceDescription "&No")
    )

    $default = if ($DefaultYes) { 0 } else { 1 }

    $decision = $Host.UI.PromptForChoice(
        $Title,
        $Question,
        $choices,
        $default
    )

    return ($decision -eq 0)
}


function Find-DriverInf {
    $candidates = @(
        ".\Graphics\iigd_dch.inf",
        ".\Graphics\igdlh64.inf",
        ".\Graphics\igdlh.inf"
    )

    foreach ($file in $candidates) {
        if (Test-Path $file -PathType Leaf) {
            Write-Status "Detected driver INF: $file" "SUCCESS"
            return (Resolve-Path $file).Path
        }
    }

    Write-Status "Automatic INF detection failed." "WARNING"

    $path = Read-Host "Drag and drop the driver INF file here"

    $path = $path.Trim().Trim('"')

    if (-not (Test-Path $path -PathType Leaf)) {
        throw "Invalid INF file path: $path"
    }

    return (Resolve-Path $path).Path
}

function New-Backup {
    param(
        [Parameter(Mandatory)]
        [string]$FilePath
    )

    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $backupPath = "$FilePath.$timestamp.backup"

    Copy-Item `
        -Path $FilePath `
        -Destination $backupPath `
        -Force

    Write-Status "Backup created: $backupPath" "SUCCESS"

    return $backupPath
}

function Read-FileSafe {
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    return [System.IO.File]::ReadAllText(
        $Path,
        [System.Text.Encoding]::Default
    )
}

function Write-FileSafe {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Content
    )

    [System.IO.File]::WriteAllText(
        $Path,
        $Content,
        [System.Text.Encoding]::Default
    )
}


function Replace-Content {
    param(
        [Parameter(Mandatory)]
        [string]$Content,

        [Parameter(Mandatory)]
        [string]$Original,

        [Parameter(Mandatory)]
        [string]$Replacement,

        [Parameter(Mandatory)]
        [string]$Description
    )

    $escaped = [regex]::Escape($Original)

    if ($Content -match $escaped) {

        $newContent = $Content -replace $escaped, {
            param($match)
            $Replacement
        }

        Write-Status "$Description" "SUCCESS"

        $Script:Changes.Add($Description)

        return $newContent
    }

    Write-Status "Skipped: $Description (pattern not found)" "WARNING"

    return $Content
}

function Apply-PowerPlanMod {
    param(
        [string]$Content
    )

    Write-Host ""
    Write-Status "Power Plan Configuration" "INFO"

    $enable = Confirm-Action `
        -Title "Power Plan Modification" `
        -Question "Enable maximum performance mode on DC power?"

    if (-not $enable) {
        Write-Status "Power plan modification skipped." "INFO"
        return $Content
    }

    $Content = Replace-Content `
        -Content $Content `
        -Original '%AC%, 0' `
        -Replacement '%AC%, 1' `
        -Description "Enabled maximum AC power configuration"

    $Content = Replace-Content `
        -Content $Content `
        -Original '%DC%, 0' `
        -Replacement '%DC%, 2' `
        -Description "Enabled maximum DC power configuration"

    $Content = Replace-Content `
        -Content $Content `
        -Original '%DC%, 1' `
        -Replacement '%DC%, 2' `
        -Description "Upgraded DC power profile"

    return $Content
}

function Apply-MemoryMod {
    param(
        [string]$Content
    )

    Write-Host ""
    Write-Status "Memory Configuration" "INFO"

    $enable = Confirm-Action `
        -Title "Memory Modification" `
        -Question "Increase MaximumDeviceMemoryConfiguration from 512 to 1024?"

    if (-not $enable) {
        return $Content
    }

    return Replace-Content `
        -Content $Content `
        -Original 'MaximumDeviceMemoryConfiguration = 512' `
        -Replacement 'MaximumDeviceMemoryConfiguration = 1024' `
        -Description "Increased maximum device memory configuration"
}

function Apply-OptimizationMods {
    param(
        [string]$Content
    )

    Write-Host ""
    Write-Status "Driver Optimizations" "INFO"

    $enable = Confirm-Action `
        -Title "Driver Optimizations" `
        -Question "Apply experimental driver optimization flags?"

    if (-not $enable) {
        return $Content
    }

    $Content = Replace-Content `
        -Content $Content `
        -Original 'HKR,, AdaptiveVsyncEnable,%REG_DWORD%, 1' `
        -Replacement 'HKR,, AdaptiveVsyncEnable,%REG_DWORD%, 0' `
        -Description "Modified Adaptive VSync configuration"

    $Content = Replace-Content `
        -Content $Content `
        -Original 'HKR,, Disable_OverlayDSQualityEnhancement,  %REG_DWORD%,     0' `
        -Replacement 'HKR,, Disable_OverlayDSQualityEnhancement,  %REG_DWORD%, 1' `
        -Description "Modified Overlay Quality Enhancement"

    return $Content
}



function Apply-CuiMods {

    $cuiPath = ".\Graphics\cui_dch.inf"

    if (-not (Test-Path $cuiPath)) {
        Write-Status "CUI INF file not found. Skipping." "WARNING"
        return
    }

    $enable = Confirm-Action `
        -Title "CUI Modifications" `
        -Question "Apply Common User Interface modifications?"

    if (-not $enable) {
        return
    }

    $fullPath = (Resolve-Path $cuiPath).Path

    New-Backup $fullPath | Out-Null

    $content = Read-FileSafe $fullPath

    $replacement = @"
HKR,,"ShowOptimalBalloon",%REG_DWORD%,0
HKR,,"ShowPromotions",%REG_DWORD%,0
"@

    $content = Replace-Content `
        -Content $content `
        -Original 'HKR,,"ShowOptimalBalloon",%REG_DWORD%,1' `
        -Replacement $replacement.Trim() `
        -Description "Disabled CUI promotional elements"

    Write-FileSafe `
        -Path $fullPath `
        -Content $content

    Write-Status "CUI modifications completed." "SUCCESS"
}



function Apply-DeviceIdMods {
    param(
        [string]$Content
    )

    Write-Host ""
    Write-Status "Device ID Modification" "WARNING"

    Write-Host "This modification can reset graphics settings." -ForegroundColor Yellow
    Write-Host "Only continue if you understand the compatibility risk." -ForegroundColor Yellow

    $enable = Confirm-Action `
        -Title "Device ID Modification" `
        -Question "Continue with Device ID modifications?"

    if (-not $enable) {
        return $Content
    }

    $deviceIds = @(
        'iBXTGTP',
        'iBXTGTP12',
        'iKBLULTGT1',
        'iKBLULTGT2',
        'iKBLULTGT2R',
        'iKBLULTGT2F',
        'iKBLULTGT3E15',
        'iKBLULTGT3E28',
        'iKBLULXGT2',
        'iKBLDTGT1',
        'iKBLDTGT2',
        'iKBLHALOGT1',
        'iKBLHALOGT2',
        'iKBLWGT2',
        'iCFLDTGT1',
        'iCFLDTGT2',
        'iGLKGT2E18',
        'iGLKGT2E12'
    )

    $replacementId = 'INTEL_DEV_9BC6'
    $modifiedCount = 0

    foreach ($id in $deviceIds) {

        $pattern = "\b$([regex]::Escape($id))\b"

        if ($Content -match $pattern) {

            $Content = $Content -replace `
                $pattern, `
                $replacementId

            $modifiedCount++
        }
    }

    if ($modifiedCount -gt 0) {

        Write-Status "Modified $modifiedCount device identifier patterns." "SUCCESS"

        $Script:Changes.Add(
            "Modified $modifiedCount device identifier patterns"
        )

    } else {

        Write-Status "No matching device IDs found." "WARNING"
    }

    return $Content
}



function Show-Summary {

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Green
    Write-Host "                  MODIFICATION SUMMARY" -ForegroundColor Green
    Write-Host "============================================================" -ForegroundColor Green

    if ($Script:Changes.Count -eq 0) {

        Write-Host "No modifications were applied." -ForegroundColor Yellow
        return
    }

    $index = 1

    foreach ($change in $Script:Changes) {

        Write-Host " [$index] $change" -ForegroundColor Cyan
        $index++
    }

    Write-Host ""
    Write-Status "Completed successfully." "SUCCESS"
}


try {

    Write-Banner

    Write-Status "Initializing AutoMod+..." "INFO"

    # Locate INF
    $inffile = Find-DriverInf

    # Backup
    $backup = New-Backup $inffile

    # Read once
    Write-Status "Loading INF file..." "INFO"

    $content = Read-FileSafe $inffile

    # Apply modifications
    $content = Apply-PowerPlanMod $content

    $content = Apply-MemoryMod $content

    $content = Apply-OptimizationMods $content

    $content = Apply-DeviceIdMods $content

    # Write once
    Write-Status "Writing modified INF..." "INFO"

    Write-FileSafe `
        -Path $inffile `
        -Content $content

    # CUI
    Apply-CuiMods

    # Summary
    Show-Summary

    Write-Host ""
    Write-Host "Original backup:" -ForegroundColor DarkGray
    Write-Host $backup -ForegroundColor Gray
}
catch {

    Write-Host ""
    Write-Status "Fatal Error: $($_.Exception.Message)" "ERROR"

    Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray

    exit 1
}
finally {

    Write-Host ""
    Write-Host "Press any key to exit..."
    $null = $Host.UI.RawUI.ReadKey(
        "NoEcho,IncludeKeyDown"
    )
}
