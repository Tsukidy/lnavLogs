if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
{
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = 'powershell.exe'
  $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
  $psi.Verb = 'runas'
  try
  {
    [System.Diagnostics.Process]::Start($psi) | Out-Null
  } catch
  {
    Write-Host "Administrator privileges are required. Exiting."
  }
  exit
}

Add-Type -AssemblyName System.Windows.Forms
$folderBrowser = New-Object System.Windows.Forms.FolderBrowserDialog
$folderBrowser.Description = "Select the folder where you want to save the logs zip file"
$folderBrowser.ShowNewFolderButton = $true
$dialogResult = $folderBrowser.ShowDialog()
if ($dialogResult -ne [System.Windows.Forms.DialogResult]::OK)
{
  Write-Host "No folder selected. Exiting."
  exit
}
$selectedPath = $folderBrowser.SelectedPath
$zipFile = Join-Path $selectedPath "windows_logs_lnav.zip"
$logTypes = @(
  @{Name="System"; File="system_logs_lnav.log"},
  @{Name="Application"; File="application_logs_lnav.log"}
)
function Format-LnavLogEntry
{
  param($entry)
  $timestamp = $entry.TimeCreated.ToString("yyyy-MM-dd HH:mm:ss")
  $hostname = $env:COMPUTERNAME
  $severity = $entry.LevelDisplayName
  $program = $entry.ProviderName
  $processID = $entry.ProcessId
  $message = $entry.Message -replace "`r`n|`r|`n", " " # Single-line
  return "$timestamp $hostname $severity $program[$processID]: $message"
}
foreach ($log in $logTypes)
{
  $entries = Get-WinEvent -LogName $log.Name -MaxEvents 75000 | ForEach-Object {
    Format-LnavLogEntry $_
  }
  $entries | Set-Content -Path $log.File -Encoding UTF8
  (Get-Content $log.File) -replace "`r`n", "`n" | Set-Content $log.File -Encoding UTF8
}
if (Test-Path $zipFile)
{ 
  Remove-Item $zipFile 
}

# Prepare files to zip
$filesToZip = $logTypes | ForEach-Object { $_.File }

# Add Minidump files if any
$minidumpDir = "C:\Windows\Minidump"
$minidumpFiles = @()
if (Test-Path $minidumpDir)
{
  $minidumpFiles = Get-ChildItem -Path $minidumpDir -File -Filter *.dmp -ErrorAction SilentlyContinue
  foreach ($file in $minidumpFiles)
  {
    # Copy to temp Minidump folder for zipping
    $tempMinidumpDir = Join-Path $PWD "Minidump"
    if (-not (Test-Path $tempMinidumpDir))
    { New-Item -ItemType Directory -Path $tempMinidumpDir | Out-Null 
    }
    Copy-Item $file.FullName -Destination $tempMinidumpDir
  }
  if ($minidumpFiles.Count -gt 0)
  {
    $filesToZip += (Join-Path $PWD "Minidump")
  }
}

Compress-Archive -Path $filesToZip -DestinationPath $zipFile

if (Test-Path $zipFile)
{
  foreach ($log in $logTypes)
  {
    Remove-Item $log.File
  }
  if ($minidumpFiles.Count -gt 0 -and (Test-Path $tempMinidumpDir))
  {
    Remove-Item $tempMinidumpDir -Recurse -Force
  }
}
Write-Host "Logs collected, saved to separate files, and zipped as $zipFile"
if ($minidumpFiles.Count -gt 0)
{
  Write-Host "Minidump files included in the zip under the 'Minidump' folder."
}
