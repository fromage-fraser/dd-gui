[CmdletBinding()]
param(
    [switch]$SkipBuild,
    [switch]$CheckOnly
)

$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$credentialFile = Join-Path $projectRoot ".dd-gui-ftp.netrc"
$ftpHost = "nosferatu.smihilist.com"
$remoteDirectory = "/var/www/smihilist.com/dd4/web/main/gui"
$publicUrl = "https://www.dragons-domain.org/main/gui"
$packageFiles = @("DD_GUI.mpackage", "DD_GUI.xml")

function Get-DDGUIBuildVersion {
    $manifest = Get-Content -LiteralPath "$projectRoot/mfile" -Raw | ConvertFrom-Json
    $version = [string]$manifest.version
    if ($manifest.package -cne "DD_GUI" -or $version.Length -gt 31 -or $version -cnotmatch '\A[0-9]+\.[0-9]+\.[0-9]+\z') {
        throw "Expected DD_GUI and a three-part numeric version in mfile."
    }

    # Check what Mudlet will actually unpack, even if the maintainer skipped the build.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead("$projectRoot/build/DD_GUI.mpackage")
    try {
        $reader = [IO.StreamReader]::new($archive.GetEntry("config.lua").Open())
        try { $config = $reader.ReadToEnd() } finally { $reader.Dispose() }
        $xml = $archive.GetEntry("DD_GUI.xml").Open()
        try { $embeddedHash = (Get-FileHash -InputStream $xml -Algorithm SHA256).Hash }
        finally { $xml.Dispose() }
    }
    finally { $archive.Dispose() }

    $escaped = [regex]::Escape($version)
    if ($config -cnotmatch '(?m)^mpackage = \[\[DD_GUI\]\]\r?$' -or
        $config -cnotmatch "(?m)^version = \[\[$escaped\]\]\r?$" -or
        $embeddedHash -ne (Get-FileHash -LiteralPath "$projectRoot/build/DD_GUI.xml").Hash) {
        throw "The Muddler archive, XML and mfile must describe the same release."
    }
    foreach ($script in @("src/scripts/DD/folder.lua", "build/DD_GUI.xml")) {
        $code = Get-Content -LiteralPath "$projectRoot/$script" -Raw
        if ($code -cnotmatch ('(?m)^DD_GUI\.package_version = "' + $escaped + '"\r?$')) {
            throw "Expected DD_GUI.package_version $version in $script."
        }
    }
    # The Windows Java default can turn one UTF-8 character into two.
    $package = [xml]::new()
    $package.Load("$projectRoot/build/DD_GUI.xml")
    $school = $package.SelectSingleNode("//Script[name='MudSchool']/script")
    $source = [IO.File]::ReadAllText("$projectRoot/src/scripts/DD/MudSchool.lua")
    if (!$school -or $school.InnerText.Replace("`r`n", "`n").Trim() -cne $source.Replace("`r`n", "`n").Trim()) {
        throw "The packaged Mud School script differs from the UTF-8 source."
    }
    return $version
}

function Publish-DDGUIFile([string]$Name) {
    # Upload beside the old file and rename it once complete. Players can connect mid-upload.
    $source = Join-Path $projectRoot "build/$Name"
    $staged = "$remoteDirectory/.$Name.$([guid]::NewGuid().ToString('N')).tmp"
    & curl.exe --fail --silent --show-error --netrc-file $credentialFile --upload-file $source `
        --quote "-RNFR $staged" --quote "-RNTO $remoteDirectory/$Name" "ftp://$ftpHost/$staged"
    if ($LASTEXITCODE -ne 0) { throw "Could not publish $Name." }
}

function Assert-DDGUIOnline([string]$Name) {
    $download = Join-Path $projectRoot "build/verify-$([guid]::NewGuid().ToString('N')).tmp"
    try {
        & curl.exe --fail --silent --show-error --max-time 120 --output $download "$publicUrl/$Name"
        if ($LASTEXITCODE -ne 0 -or
            (Get-FileHash -LiteralPath $download).Hash -ne (Get-FileHash -LiteralPath "$projectRoot/build/$Name").Hash) {
            throw "The public $Name doesn't match the build. Check the upload before trying again."
        }
    }
    finally {
        if (Test-Path -LiteralPath $download) { Remove-Item -LiteralPath $download -Force }
    }
}

if ($CheckOnly) {
    Write-Output "Verified local DD_GUI $(Get-DDGUIBuildVersion)."
    return
}

if (-not (Test-Path -LiteralPath $credentialFile -PathType Leaf)) {
    throw "Missing local FTP credentials at $credentialFile."
}

if (-not $SkipBuild) {
    Push-Location $projectRoot
    $previousOptions = $env:JAVA_TOOL_OPTIONS
    try {
        $env:JAVA_TOOL_OPTIONS = "$previousOptions -Dfile.encoding=UTF-8".Trim()
        & muddle
        if ($LASTEXITCODE -ne 0) {
            throw "muddle failed with exit code $LASTEXITCODE."
        }
    }
    finally {
        $env:JAVA_TOOL_OPTIONS = $previousOptions
        Pop-Location
    }
}

$version = Get-DDGUIBuildVersion
foreach ($file in $packageFiles) { Publish-DDGUIFile $file }
foreach ($file in $packageFiles) { Assert-DDGUIOnline $file }

# DD4 reads this file on connection. Announce the release only after both downloads match.
$marker = Join-Path $projectRoot "build/DD_GUI.version"
[IO.File]::WriteAllText($marker, $version + [char]10, [Text.Encoding]::ASCII)
Publish-DDGUIFile "DD_GUI.version"
Assert-DDGUIOnline "DD_GUI.version"

# A local DD4 checkout opts in by keeping its own ignored copy.
$devMarker = Join-Path $projectRoot "../dd4/server/DD_GUI.version"
if (Test-Path -LiteralPath $devMarker -PathType Leaf) {
    Copy-Item -LiteralPath $marker -Destination $devMarker
}
Write-Output "Verified and published DD_GUI $version."
