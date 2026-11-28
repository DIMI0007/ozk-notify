param(
    [Parameter(Mandatory=$true)][string]$ObsRoot,
    [Parameter(Mandatory=$true)][string]$PayloadDir,
    [ValidateSet('Standard','Portable','Auto')][string]$Mode='Auto',
    [string]$ReportPath=(Join-Path $env:TEMP 'OZKNotify-install-report.txt'),
    [string]$StandardPluginRoot=''
)
$ErrorActionPreference='Stop'
$report=New-Object System.Collections.Generic.List[string]
$previousBackup=''
$target=''
$startedInstall=$false
function Note([string]$message) {
    $line=('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date),$message)
    $report.Add($line)
    Write-Output $line
}
function WriteReport {
    $parent=Split-Path -Parent $ReportPath
    if($parent){New-Item -ItemType Directory -Path $parent -Force | Out-Null}
    [IO.File]::WriteAllLines($ReportPath,$report,[Text.UTF8Encoding]::new($false))
}
function SafeChild([string]$parent,[string]$child) {
    $base=[IO.Path]::GetFullPath($parent).TrimEnd('\','/')
    $full=[IO.Path]::GetFullPath((Join-Path $base $child))
    if(!$full.StartsWith($base+'\',[StringComparison]::OrdinalIgnoreCase)){throw "Unsafe installation path: $full"}
    return $full
}
function Machine([string]$path) {
    $stream=[IO.File]::OpenRead($path)
    try {
        $reader=[IO.BinaryReader]::new($stream)
        if($reader.ReadUInt16() -ne 0x5A4D){return 'invalid'}
        $stream.Position=0x3C
        $offset=$reader.ReadInt32()
        if($offset -lt 64 -or $offset -gt $stream.Length-6){return 'invalid'}
        $stream.Position=$offset
        if($reader.ReadUInt32() -ne 0x4550){return 'invalid'}
        return ('0x{0:X4}' -f $reader.ReadUInt16())
    } finally {$stream.Dispose()}
}
try {
    Note "OZK Notify installer: mode=$Mode"
    if([Environment]::Is64BitProcess -ne $true){throw 'Use 64-bit PowerShell on Windows x64'}
    $root=(Resolve-Path -LiteralPath $ObsRoot).Path.TrimEnd('\','/')
    $payload=(Resolve-Path -LiteralPath $PayloadDir).Path.TrimEnd('\','/')
    $exe=SafeChild $root 'bin\64bit\obs64.exe'
    if(!(Test-Path -LiteralPath $exe -PathType Leaf)){throw "OBS executable not found: $exe"}
    $version=[version]([Diagnostics.FileVersionInfo]::GetVersionInfo($exe).FileVersion)
    if($version.Major -ne 33){throw "This build requires OBS Studio 33 x64; found $version"}
    if((Machine $exe) -ne '0x8664'){throw 'OBS executable is not Windows x64'}
    $bin=SafeChild $root 'bin\64bit'
    foreach($name in 'obs.dll','obs-frontend-api.dll','Qt6Core.dll','Qt6Gui.dll','Qt6Widgets.dll','Qt6Network.dll') {
        if(!(Test-Path -LiteralPath (SafeChild $bin $name) -PathType Leaf)){throw "OBS dependency missing: $name"}
        if((Machine (SafeChild $bin $name)) -ne '0x8664'){throw "OBS dependency is not Windows x64: $name"}
    }
    foreach($name in 'MSVCP140.dll','VCRUNTIME140.dll','VCRUNTIME140_1.dll') {
        if(!(Test-Path -LiteralPath (Join-Path $env:WINDIR ('System32\'+$name)) -PathType Leaf)){
            throw "Microsoft Visual C++ runtime missing: $name"
        }
    }
    $qt=[version]([Diagnostics.FileVersionInfo]::GetVersionInfo((SafeChild $bin 'Qt6Core.dll')).FileVersion)
    if($qt.Major -ne 6 -or $qt.Minor -ne 11 -or $qt.Build -ne 1){throw "Qt runtime is $qt; this plugin requires Qt 6.11.1"}
    if(Get-CimInstance Win32_Process -Filter "Name='obs64.exe'" -ErrorAction SilentlyContinue){throw 'Close every OBS Studio process before installing'}
    $portableMarker=(Test-Path -LiteralPath (SafeChild $root 'portable_mode.txt')) -or
        (Test-Path -LiteralPath (SafeChild $root 'portable_mode'))
    if($Mode -eq 'Auto'){$Mode=if($portableMarker){'Portable'}else{'Standard'}}
    if($Mode -eq 'Standard' -and $portableMarker){throw 'Portable OBS detected. Select Portable mode'}
    $parent=if($Mode -eq 'Portable'){SafeChild $root 'plugins'}elseif($StandardPluginRoot){[IO.Path]::GetFullPath($StandardPluginRoot)}else{Join-Path $env:ProgramData 'obs-studio\plugins'}
    $target=SafeChild $parent 'stream-notify'
    $manifestPath=SafeChild $payload 'INSTALL-MANIFEST.json'
    if(!(Test-Path -LiteralPath $manifestPath -PathType Leaf)){throw 'Package manifest is missing'}
    $manifest=Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if($manifest.version -ne '1.0.25'){throw 'Unexpected package version'}
    if(!$manifest.files -or @($manifest.files).Count -lt 3){throw 'Package manifest is incomplete'}
    foreach($item in $manifest.files){
        if($item.path -notmatch '^[A-Za-z0-9._/-]+$' -or $item.path -match '(^|/)\.\.?(/|$)'){throw 'Unsafe file name in manifest'}
        $source=SafeChild $payload ($item.path -replace '/','\')
        if(!(Test-Path -LiteralPath $source -PathType Leaf)){throw "Package file missing: $($item.path)"}
        if((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $item.sha256){throw "Package file corrupted: $($item.path)"}
    }
    $dll=SafeChild $payload 'stream-notify.dll'
    if((Machine $dll) -ne '0x8664'){throw 'Plugin DLL is not Windows x64'}
    foreach($name in 'Qt6WebSockets.dll','data\qt-plugins\tls\qschannelbackend.dll'){
        if((Machine (SafeChild $payload $name)) -ne '0x8664'){throw "Package dependency is not Windows x64: $name"}
    }
    Note "OBS $version; Qt $qt; OBS root=$root"
    Note "Installing to $target ($Mode)"
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    if(Test-Path -LiteralPath $target){
        $backupRoot=Join-Path $env:LOCALAPPDATA 'OZKStreamKit\backups'
        New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
        $previousBackup=SafeChild $backupRoot ("stream-notify-"+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N'))
        Move-Item -LiteralPath $target -Destination $previousBackup
        Note "Previous plugin backed up to $previousBackup"
    }
    $startedInstall=$true
    foreach($item in $manifest.files){
        $relative=$item.path -replace '/','\'
        $source=SafeChild $payload $relative
        $dest=SafeChild $target $relative
        New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $dest -Force
        if((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne $item.sha256){throw "Installed file verification failed: $($item.path)"}
        Note "Verified $($item.path)"
    }
    $legacy=SafeChild $root 'obs-plugins\64bit\stream-notify.dll'
    if(Test-Path -LiteralPath $legacy -PathType Leaf){
        $oldBackup=SafeChild $target 'legacy-stream-notify.dll.bak'
        Copy-Item -LiteralPath $legacy -Destination $oldBackup -Force
        Remove-Item -LiteralPath $legacy -Force
        Note "Old OBS Program Files plugin copy backed up and removed"
    }
    Note 'Installation verified. Start OBS and look under Docks > OZK Notify.'
    WriteReport
    exit 0
} catch {
    Note ("INSTALLATION FAILED: "+$_.Exception.Message)
    if($startedInstall -and $previousBackup){
        try {
            if(Test-Path -LiteralPath $target){Remove-Item -LiteralPath $target -Recurse -Force}
            Move-Item -LiteralPath $previousBackup -Destination $target
            Note 'Previous plugin restored after installation failure'
        } catch { Note ("RESTORE FAILED: "+$_.Exception.Message) }
    }
    WriteReport
    exit 1
}
