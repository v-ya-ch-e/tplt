
<#
.SYNOPSIS
    Snippet Manager (PowerShell Version)
.DESCRIPTION
    Manage and insert code templates.
.EXAMPLE
    tplt list
    tplt add java/class -y
    tplt create new/template
#>

param(
    [string]$Command,
    [switch]$y, # Global -y flag if passed as named parameter
    [string[]]$RestArgs
)

# 1. Setup Environment
$TPLT_REPO = $env:TPLT_REPO
if ([string]::IsNullOrEmpty($TPLT_REPO)) {
    $TPLT_REPO = Join-Path $HOME "Snippets"
}

# Helper to resolve paths
function Resolve-TemplatePath {
    param([string[]]$Parts)
    # Join parts and trim slashes
    $PathStr = ($Parts -join "\").Trim("\").Replace("/", "\")
    return $PathStr
}

# Helper: Confirm action
function Confirm-Action {
    param([string]$Message)
    if ($y -or $Global:ArgsContainsY) { return $true }
    
    Write-Host "⚠️  $Message" -ForegroundColor Yellow
    $Response = Read-Host "Are you sure? [y/N]"
    if ($Response -match "^[yY]$") { return $true }
    return $false
}

# Helper: Check for nested templates (Anti-Nesting)
function Test-IsNested {
    param([string]$Path)
    $Target = $Path
    while ($Target -and $Target.Length -gt $TPLT_REPO.Length) {
        $Target = Split-Path $Target -Parent
        if ($Target -eq $TPLT_REPO) { break }
        
        # Check if parent has files (excluding .DS_Store, desktop.ini)
        if (Test-Path $Target) {
            $Files = Get-ChildItem -Path $Target -File -Force | Where-Object { $_.Name -notin @(".DS_Store", "desktop.ini") }
            if ($Files) {
                Write-Error "Parent folder '$($Target.Replace($TPLT_REPO, '').Trim('\'))' contains files."
                return $true
            }
        }
    }
    return $false
}

# Helper: Sync with .tpltignore support (Mirrors rsync --delete --delete-excluded)
function Sync-Template {
    param($Src, $Dest)
    
    $IgnoreFile = Join-Path $Src ".tpltignore"
    $Excludes = @(".git", ".tpltignore", ".DS_Store", "desktop.ini")
    
    if (Test-Path $IgnoreFile) {
        # Read files, trim whitespace, ignore comments
        $UserExcludes = Get-Content $IgnoreFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and -not $_.Trim().StartsWith("#") } | ForEach-Object { $_.Trim() }
        $Excludes += $UserExcludes
    } else {
        if (-not $y -and -not $Global:ArgsContainsY) {
            Write-Host "⚠️  No .tpltignore found." -ForegroundColor Yellow
            $Resp = Read-Host "Include ALL files? [y/N]"
            if ($Resp -notmatch "^[yY]$") { return $false }
        }
    }

    # 1. Build map of Valid Source Files
    $SrcItem = Get-Item $Src
    $SrcPathLen = $SrcItem.FullName.Length
    $ValidRelPaths = @()

    # Get all source files
    $AllSrcFiles = Get-ChildItem -Path $Src -Recurse -Force

    foreach ($Item in $AllSrcFiles) {
        $RelPath = $Item.FullName.Substring($SrcPathLen + 1)
        
        # ignore check
        $Skip = $false
        foreach ($Ex in $Excludes) {
            # Normalize slashes for regex
            $NormEx = [regex]::Escape($Ex).Replace("/", "\\")
            # Pattern: 
            # 1. Exact Name match (e.g. file.txt)
            # 2. Path match (e.g. dir\file.txt)
            # 3. Directory match (contains \dir\)
            
            # Simple check: Does RelPath contain the excluded token bounded by slashes or start/end?
            if ($RelPath -match "(^|\\)$NormEx($|\\)") { 
                $Skip = $true; break 
            }
            if ($Item.Name -eq $Ex) { 
                $Skip = $true; break 
            }
        }

        if (-not $Skip) {
            $ValidRelPaths += $RelPath
            
            $DestFull = Join-Path $Dest $RelPath
            if ($Item.PSIsContainer) {
                if (-not (Test-Path $DestFull)) {
                    New-Item -ItemType Directory -Path $DestFull -Force | Out-Null
                }
            } else {
                # Copy/Overwrite
                $Parent = Split-Path $DestFull
                if (-not (Test-Path $Parent)) { New-Item -ItemType Directory -Path $Parent -Force | Out-Null }
                Copy-Item -Path $Item.FullName -Destination $DestFull -Force
            }
        }
    }

    # 2. Delete Stale Files in Dest (Sync logic)
    if (Test-Path $Dest) {
        $DestItem = Get-Item $Dest
        $DestPathLen = $DestItem.FullName.Length
        
        Get-ChildItem -Path $Dest -Recurse -Force | ForEach-Object {
            $Rel = $_.FullName.Substring($DestPathLen + 1)
            
            # If it's a file and not in Valid list, delete it
            if (-not $_.PSIsContainer) {
                if ($Rel -notin $ValidRelPaths) {
                    Write-Host "Deleting stale: $Rel" -ForegroundColor DarkGray
                    Remove-Item $_.FullName -Force
                }
            }
            # If it's a folder ... cleaning empty folders is optional/tricky in a single pass.
            # We'll leave empty folders for now or do a second pass.
        }
        
        # Cleanup empty folders
        Get-ChildItem -Path $Dest -Recurse -Directory | Sort-Object FullName -Descending | ForEach-Object {
            if ((Get-ChildItem -Path $_.FullName -Force | Measure-Object).Count -eq 0) {
                Remove-Item $_.FullName -Force
            }
        }
    }
    
    return $true
}

# Parse Args manually to handle "-y" anywhere
$RawArgs = $args
$CmdArgs = @()
$Global:ArgsContainsY = $false
foreach ($arg in $RawArgs) {
    if ($arg -eq "-y") { $Global:ArgsContainsY = $true }
    else { $CmdArgs += $arg }
}

if ($CmdArgs.Count -eq 0) { $Cmd = "help" }
else { $Cmd = $CmdArgs[0] }

# === COMMANDS ===

switch ($Cmd) {
    "list" {
        if (-not (Test-Path $TPLT_REPO)) { Write-Host "Repo not found at $TPLT_REPO"; exit }
        # Simple tree view fallback since tree might not exist
        Get-ChildItem -Path $TPLT_REPO -Recurse -Directory | ForEach-Object {
            $Rel = $_.FullName.Substring($TPLT_REPO.Length + 1)
            $Depth = ($Rel.ToCharArray() | Where-Object { $_ -eq '\' }).Count
            $Indent = "  " * $Depth
            if ($Rel -notmatch "\\\.git") {
                Write-Host "$Indent|-- $($_.Name)"
            }
        }
    }

    "add" {
        $SubPathParts = $CmdArgs[1..($CmdArgs.Count-1)]
        $LimitSlash = Resolve-TemplatePath $SubPathParts
        $Src = Join-Path $TPLT_REPO $LimitSlash
        
        if (-not (Test-Path $Src)) { Write-Error "Template '$LimitSlash' not found."; exit }
        
        Write-Host "📦 Adding template '$LimitSlash'..."
        
        # Copy content FROM template TO current dir
        # For Add, we generally want everything in the template copied, EXCEPT .git/metadata
        # We don't usually use .tpltignore for 'add' (that's for creation), but we exclude system files
        
        Get-ChildItem -Path $Src -Recurse -Force | ForEach-Object {
             $Rel = $_.FullName.Substring($Src.Length + 1)
             # Skip .git in template repo
             if ($Rel -match "(^|\\)\.git($|\\)") { return }
             
             $DestFull = Join-Path (Get-Location) $Rel
             if ($_.PSIsContainer) {
                 New-Item -ItemType Directory -Path $DestFull -Force | Out-Null
             } else {
                 if (Test-Path $DestFull) {
                    if (-not (Confirm-Action "Overwrite $Rel?")) { return }
                 }
                 Copy-Item -Path $_.FullName -Destination $DestFull -Force
             }
        }
        Write-Host "✅ Done!" -ForegroundColor Green
    }

    "create" {
        $SubPathParts = $CmdArgs[1..($CmdArgs.Count-1)]
        $LimitSlash = Resolve-TemplatePath $SubPathParts
        if (-not $LimitSlash) { Write-Error "Specify path."; exit }
        
        $Dest = Join-Path $TPLT_REPO $LimitSlash
        
        # 1. Nesting Check
        if (Test-IsNested $Dest) { exit }

        # 2. Overwrite Check (if destination looks like a template - has content)
        if (Test-Path $Dest) {
            $HasContent = (Get-ChildItem $Dest -Force).Count -gt 0
            if ($HasContent -and -not (Confirm-Action "Template already exists. Sync/Overwrite?")) { exit }
        } else {
            New-Item -ItemType Directory -Path $Dest -Force | Out-Null
        }
        
        # 3. Copy/Sync
        $CurrentDir = Get-Location
        if (Sync-Template $CurrentDir $Dest) {
             # 4. Git Push
             Write-Host "🚀 Pushing to git..."
             Set-Location $TPLT_REPO
             git add .
             git commit -m "Add template: $LimitSlash"
             git push
             Set-Location $CurrentDir
             Write-Host "✅ Template created!" -ForegroundColor Green
        }
    }

    "delete" {
        $SubPathParts = $CmdArgs[1..($CmdArgs.Count-1)]
        $LimitSlash = Resolve-TemplatePath $SubPathParts
        if (-not $LimitSlash) { Write-Error "Specify path."; exit }
        
        $Target = Join-Path $TPLT_REPO $LimitSlash
        
        # Safety
        if ($Target -eq $TPLT_REPO) { Write-Error "Cannot delete root."; exit }
        if (-not (Test-Path $Target)) { Write-Error "Template not found."; exit }
        
        if (Confirm-Action "Permanently delete '$LimitSlash'?") {
            Remove-Item $Target -Recurse -Force
            
            Write-Host "🚀 Pushing deletion..."
            $CurrentDir = Get-Location
            Set-Location $TPLT_REPO
            git add .
            git commit -m "Delete template: $LimitSlash"
            git push
            Set-Location $CurrentDir
            Write-Host "✅ Deleted!" -ForegroundColor Green
        }
    }
    
    "sync" {
        $CurrentDir = Get-Location
        Set-Location $TPLT_REPO
        git pull
        Set-Location $CurrentDir
        Write-Host "✅ Synced." -ForegroundColor Green
    }

    Default {
        Write-Host "Usage: tplt <list|add|create|delete|sync> [args] [-y]"
    }
}
