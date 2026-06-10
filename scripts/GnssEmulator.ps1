#Requires -Version 5.1
<#
.SYNOPSIS
    Menu for installing and controlling the GNSS UMDF location emulator.

.DESCRIPTION
    Emulates GPS at 51.5085 N, 0.1257 W (Greenwich, London).
    Requires Administrator for install/start/stop operations.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'

$HardwareId = 'Root\gnssUmdf'
$DeviceFriendlyName = 'Gnss UMDF Device'
$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptRoot
$DefaultLatitude = 51.5085
$DefaultLongitude = -0.1257
$GnssInterfaceGuid = [Guid]'{3336E5E4-018A-4669-84C5-BD05F3BD368B}'
$IoctlSetLocation = 0x00222000
$IoctlGetLocation = 0x00222004
$GnssEmulatorIoctlVersion = 1

function Initialize-GnssIoctl {
  if ('GnssEmulator.Native' -as [type]) {
    return
  }

  Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace GnssEmulator
{
    [StructLayout(LayoutKind.Sequential, Pack = 8)]
    public struct GnssEmulatorLocation
    {
        public uint Size;
        public uint Version;
        public double Latitude;
        public double Longitude;
        public double Altitude;
        public uint AccuracyMeters;
    }

    public static class Native
    {
        private const int DIGCF_PRESENT = 0x00000002;
        private const int DIGCF_DEVICEINTERFACE = 0x00000010;
        private const uint GENERIC_READ = 0x80000000;
        private const uint GENERIC_WRITE = 0x40000000;
        private const uint FILE_SHARE_READ = 0x00000001;
        private const uint FILE_SHARE_WRITE = 0x00000002;
        private const uint OPEN_EXISTING = 3;

        [StructLayout(LayoutKind.Sequential)]
        private struct SP_DEVICE_INTERFACE_DATA
        {
            public int cbSize;
            public Guid InterfaceClassGuid;
            public int Flags;
            public IntPtr Reserved;
        }

        [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr SetupDiGetClassDevs(
            ref Guid classGuid,
            string enumerator,
            IntPtr hwndParent,
            int flags);

        [DllImport("setupapi.dll", SetLastError = true)]
        private static extern bool SetupDiEnumDeviceInterfaces(
            IntPtr deviceInfoSet,
            IntPtr deviceInfoData,
            ref Guid interfaceClassGuid,
            int memberIndex,
            ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData);

        [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool SetupDiGetDeviceInterfaceDetail(
            IntPtr deviceInfoSet,
            ref SP_DEVICE_INTERFACE_DATA deviceInterfaceData,
            IntPtr deviceInterfaceDetailData,
            int deviceInterfaceDetailDataSize,
            out int requiredSize,
            IntPtr deviceInfoData);

        [DllImport("setupapi.dll", SetLastError = true)]
        private static extern bool SetupDiDestroyDeviceInfoList(IntPtr deviceInfoSet);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(
            string fileName,
            uint desiredAccess,
            uint shareMode,
            IntPtr securityAttributes,
            uint creationDisposition,
            uint flagsAndAttributes,
            IntPtr templateFile);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool DeviceIoControl(
            SafeFileHandle hDevice,
            uint ioControlCode,
            ref GnssEmulatorLocation input,
            int inputSize,
            ref GnssEmulatorLocation output,
            int outputSize,
            out int bytesReturned,
            IntPtr overlapped);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool DeviceIoControl(
            SafeFileHandle hDevice,
            uint ioControlCode,
            IntPtr input,
            int inputSize,
            ref GnssEmulatorLocation output,
            int outputSize,
            out int bytesReturned,
            IntPtr overlapped);

        public static string FindDevicePath(Guid interfaceGuid)
        {
            IntPtr deviceInfo = SetupDiGetClassDevs(
                ref interfaceGuid,
                null,
                IntPtr.Zero,
                DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);

            if (deviceInfo == IntPtr.Zero || deviceInfo == new IntPtr(-1))
            {
                return null;
            }

            try
            {
                SP_DEVICE_INTERFACE_DATA interfaceData = new SP_DEVICE_INTERFACE_DATA();
                interfaceData.cbSize = Marshal.SizeOf(typeof(SP_DEVICE_INTERFACE_DATA));

                for (int index = 0; SetupDiEnumDeviceInterfaces(deviceInfo, IntPtr.Zero, ref interfaceGuid, index, ref interfaceData); index++)
                {
                    int requiredSize = 0;
                    SetupDiGetDeviceInterfaceDetail(deviceInfo, ref interfaceData, IntPtr.Zero, 0, out requiredSize, IntPtr.Zero);

                    IntPtr detailDataBuffer = Marshal.AllocHGlobal(requiredSize);
                    try
                    {
                        Marshal.WriteInt32(detailDataBuffer, IntPtr.Size == 8 ? 8 : 4 + Marshal.SystemDefaultCharSize);
                        if (!SetupDiGetDeviceInterfaceDetail(deviceInfo, ref interfaceData, detailDataBuffer, requiredSize, out requiredSize, IntPtr.Zero))
                        {
                            continue;
                        }

                        IntPtr pathPtr = detailDataBuffer + 4;
                        string path = Marshal.PtrToStringUni(pathPtr);
                        if (!string.IsNullOrEmpty(path))
                        {
                            return path;
                        }
                    }
                    finally
                    {
                        Marshal.FreeHGlobal(detailDataBuffer);
                    }
                }
            }
            finally
            {
                SetupDiDestroyDeviceInfoList(deviceInfo);
            }

            return null;
        }

        public static GnssEmulatorLocation GetLocation(string devicePath, uint ioctlGetLocation)
        {
            using (SafeFileHandle handle = CreateFile(
                devicePath,
                GENERIC_READ | GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                IntPtr.Zero,
                OPEN_EXISTING,
                0,
                IntPtr.Zero))
            {
                if (handle.IsInvalid)
                {
                    throw new InvalidOperationException("CreateFile failed with error " + Marshal.GetLastWin32Error());
                }

                GnssEmulatorLocation output = new GnssEmulatorLocation();
                int bytesReturned = 0;
                if (!DeviceIoControl(handle, ioctlGetLocation, IntPtr.Zero, 0, ref output, Marshal.SizeOf(typeof(GnssEmulatorLocation)), out bytesReturned, IntPtr.Zero))
                {
                    throw new InvalidOperationException("DeviceIoControl(GET) failed with error " + Marshal.GetLastWin32Error());
                }

                return output;
            }
        }

        public static void SetLocation(string devicePath, uint ioctlSetLocation, GnssEmulatorLocation location)
        {
            using (SafeFileHandle handle = CreateFile(
                devicePath,
                GENERIC_READ | GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                IntPtr.Zero,
                OPEN_EXISTING,
                0,
                IntPtr.Zero))
            {
                if (handle.IsInvalid)
                {
                    throw new InvalidOperationException("CreateFile failed with error " + Marshal.GetLastWin32Error());
                }

                GnssEmulatorLocation output = new GnssEmulatorLocation();
                int bytesReturned = 0;
                if (!DeviceIoControl(handle, ioctlSetLocation, ref location, Marshal.SizeOf(typeof(GnssEmulatorLocation)), ref output, 0, out bytesReturned, IntPtr.Zero))
                {
                    throw new InvalidOperationException("DeviceIoControl(SET) failed with error " + Marshal.GetLastWin32Error());
                }
            }
        }
    }
}
'@
}

function Get-GnssDevicePath {
  Initialize-GnssIoctl
  return [GnssEmulator.Native]::FindDevicePath($GnssInterfaceGuid)
}

function Get-EmulatedLocationFromDriver {
  $devicePath = Get-GnssDevicePath
  if (-not $devicePath) {
    return $null
  }

  try {
    $location = [GnssEmulator.Native]::GetLocation($devicePath, [uint32]$IoctlGetLocation)
    return [PSCustomObject]@{
      Latitude  = $location.Latitude
      Longitude = $location.Longitude
      Altitude  = $location.Altitude
      Accuracy  = $location.AccuracyMeters
    }
  }
  catch {
    return $null
  }
}

function Set-EmulatedLocationInDriver {
  param(
    [double]$Latitude,
    [double]$Longitude,
    [double]$Altitude = 0.0,
    [uint32]$AccuracyMeters = 10
  )

  Initialize-GnssIoctl

  $devicePath = Get-GnssDevicePath
  if (-not $devicePath) {
    Write-Status 'GNSS device interface not found. Install and start the emulator first.' Red
    return $false
  }

  $location = New-Object GnssEmulator.GnssEmulatorLocation
  $location.Size = 40
  $location.Version = [uint32]$GnssEmulatorIoctlVersion
  $location.Latitude = $Latitude
  $location.Longitude = $Longitude
  $location.Altitude = $Altitude
  $location.AccuracyMeters = $AccuracyMeters

  try {
    [GnssEmulator.Native]::SetLocation($devicePath, [uint32]$IoctlSetLocation, $location)
    $latHemisphere = if ($Latitude -ge 0) { 'N' } else { 'S' }
    $lonHemisphere = if ($Longitude -ge 0) { 'E' } else { 'W' }
    Write-Status ("Location updated: {0:F4} {1}, {2:F4} {3}" -f [Math]::Abs($Latitude), $latHemisphere, [Math]::Abs($Longitude), $lonHemisphere) Green
    return $true
  }
  catch {
    Write-Status "Failed to set location: $($_.Exception.Message)" Red
    return $false
  }
}

function Read-Coordinate {
  param(
    [string]$Prompt,
    [double]$DefaultValue
  )

  $inputValue = Read-Host "$Prompt [$DefaultValue]"
  if ([string]::IsNullOrWhiteSpace($inputValue)) {
    return $DefaultValue
  }

  return [double]::Parse($inputValue, [System.Globalization.CultureInfo]::InvariantCulture)
}

function Set-EmulatedLocationInteractive {
  $current = Get-EmulatedLocationFromDriver
  $defaultLat = if ($current) { $current.Latitude } else { $DefaultLatitude }
  $defaultLon = if ($current) { $current.Longitude } else { $DefaultLongitude }

  Write-Status 'Enter coordinates in decimal degrees. West/South are negative.' Gray
  $latitude = Read-Coordinate -Prompt 'Latitude' -DefaultValue $defaultLat
  $longitude = Read-Coordinate -Prompt 'Longitude' -DefaultValue $defaultLon

  if ($latitude -lt -90 -or $latitude -gt 90) {
    Write-Status 'Latitude must be between -90 and 90.' Red
    return
  }

  if ($longitude -lt -180 -or $longitude -gt 180) {
    Write-Status 'Longitude must be between -180 and 180.' Red
    return
  }

  Set-EmulatedLocationInDriver -Latitude $latitude -Longitude $longitude | Out-Null
}

function Get-LocationDisplayText {
  $current = Get-EmulatedLocationFromDriver
  if ($current) {
    return ('{0:N4} N, {1:N4} E/W' -f $current.Latitude, $current.Longitude)
  }

  return ('{0:N4} N, {1:N4} W (default)' -f $DefaultLatitude, $DefaultLongitude)
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-Status {
    param(
        [string]$Message,
        [ConsoleColor]$Color = [ConsoleColor]::Gray
    )
    Write-Host $Message -ForegroundColor $Color
}

function Wait-ForContinue {
    Write-Host ''
    Read-Host 'Press Enter to continue'
}

function Format-HResult {
    param([int]$ExitCode)

    if ($ExitCode -eq 0) { return '0x00000000' }

    $hex = '{0:X8}' -f [uint32][int32]$ExitCode
    $messages = @{
        '800B0109' = 'Untrusted test certificate (CERT_E_UNTRUSTEDROOT)'
        '800B010C' = 'Driver signature is invalid (TRUST_E_BAD_DIGEST)'
        '800F0247' = 'Driver package rejected by system policy'
    }

    if ($messages.ContainsKey($hex)) {
        return "0x$hex - $($messages[$hex])"
    }

    return "0x$hex"
}

function Find-TestCertificate {
    param([string]$PackageDirectory)

    $searchDirs = @(
        $PackageDirectory,
        (Split-Path -Parent $PackageDirectory)
    )

    foreach ($dir in $searchDirs) {
        $cer = Get-ChildItem -Path $dir -Filter 'gnssUmdf.cer' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cer) { return $cer.FullName }
    }

    return $null
}

function Test-TestCertificateInstalled {
    param([string]$CerPath)

    $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($CerPath)
    $thumbprint = $cert.Thumbprint

    $root = Get-ChildItem Cert:\LocalMachine\Root -ErrorAction SilentlyContinue |
        Where-Object { $_.Thumbprint -eq $thumbprint }

    return ($null -ne $root)
}

function Install-TestSigningCertificate {
    param([string]$CerPath)

    if (-not $CerPath -or -not (Test-Path $CerPath)) {
        Write-Status 'WDK test certificate (gnssUmdf.cer) not found. Rebuild the driver in Visual Studio.' Yellow
        return $false
    }

    if (Test-TestCertificateInstalled -CerPath $CerPath) {
        Write-Status 'WDK test certificate is already trusted.' Gray
        return $true
    }

    Write-Status "Installing test certificate: $CerPath" Gray
  foreach ($store in @('Root', 'TrustedPublisher')) {
    $result = certutil.exe -addstore $store $CerPath 2>&1
    $result | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) {
      Write-Status "Failed to add certificate to $store store." Red
      return $false
    }
  }

    Write-Status 'Test certificate installed to Root and TrustedPublisher.' Green
    return $true
}

function Get-TestSigningState {
    $output = bcdedit.exe /enum `{current`} 2>&1 | Out-String
    if ($output -match 'testsigning\s+Yes') {
        return $true
    }
    return $false
}

function Enable-TestSigningMode {
    if (-not (Ensure-Administrator)) { return }

    if (Get-TestSigningState) {
        Write-Status 'Test signing is already enabled.' Yellow
        return
    }

    Write-Status 'Enabling test signing (bcdedit /set testsigning on)...' Gray
    $result = bcdedit.exe /set testsigning on 2>&1
    $result | ForEach-Object { Write-Host $_ }

    if ($LASTEXITCODE -ne 0) {
        Write-Status 'Failed to enable test signing.' Red
        return
    }

    Write-Status 'Test signing enabled. Reboot Windows, then run Install again.' Yellow
}

function Find-DriverPackage {
    $candidates = @(
        (Join-Path $ProjectRoot 'gnssUmdf\bin\x64\Release\gnssUmdf'),
        (Join-Path $ProjectRoot 'gnssUmdf\bin\x64\Debug\gnssUmdf'),
        (Join-Path $ProjectRoot 'gnssUmdf\bin\x64\Release'),
        (Join-Path $ProjectRoot 'gnssUmdf\bin\x64\Debug')
    )

    foreach ($dir in $candidates) {
        if (-not (Test-Path $dir)) { continue }

        $inf = Get-ChildItem -Path $dir -Filter 'gnssUmdf.inf' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        $dll = Get-ChildItem -Path $dir -Filter 'gnssUmdf.dll' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        $cat = Get-ChildItem -Path $dir -Filter '*.cat' -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($inf -and $dll -and $cat) {
            return [PSCustomObject]@{
                Directory = $dir
                InfPath   = $inf.FullName
                DllPath   = $dll.FullName
                CatPath   = $cat.FullName
                CerPath   = (Find-TestCertificate -PackageDirectory $dir)
            }
        }
    }

    return $null
}

function Find-WdkTool {
    param([string]$ToolName)

    $bundled = Join-Path $ScriptRoot "tools\$ToolName"
    if (Test-Path $bundled) {
        return $bundled
    }

    $searchRoots = @(
        (Join-Path $env:ProgramFiles 'Windows Kits\10\Tools'),
        (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\Tools'),
        (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin')
    )

    foreach ($root in $searchRoots) {
        if (-not (Test-Path $root)) { continue }

        $matches = @(Get-ChildItem -Path $root -Filter $ToolName -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\x64\\' })

        if ($matches.Count -gt 0) {
            return ($matches | Sort-Object FullName -Descending | Select-Object -First 1).FullName
        }
    }

    $pathMatch = Get-Command $ToolName -ErrorAction SilentlyContinue
    if ($pathMatch) {
        return $pathMatch.Source
    }

    return $null
}

function Invoke-ExternalCommand {
    param(
        [string]$FilePath,
        [string[]]$Arguments
    )

    $output = & $FilePath @Arguments 2>&1
    $output | ForEach-Object { Write-Host $_ }
    return $LASTEXITCODE
}

function Install-RootGnssDevice {
    param([string]$InfPath)

    $devgen = Find-WdkTool 'devgen.exe'
    if ($devgen) {
        Write-Status "Creating root device with devgen ($devgen)..." Gray
        $exitCode = Invoke-ExternalCommand -FilePath $devgen -Arguments @(
            '/add', '/bus', 'ROOT', '/hardwareid', $HardwareId
        )

        if ($exitCode -eq 0) {
            Write-Status 'Binding driver to the new device...' Gray
            $null = Invoke-ExternalCommand -FilePath 'pnputil.exe' -Arguments @(
                '/add-driver', $InfPath, '/install'
            )
            $null = Invoke-ExternalCommand -FilePath 'pnputil.exe' -Arguments @('/scan-devices')
            return $true
        }

        Write-Status "devgen failed (exit $exitCode)." Yellow
    }

    $devcon = Find-WdkTool 'devcon.exe'
    if ($devcon) {
        Write-Status "Creating root device with devcon ($devcon)..." Gray
        $exitCode = Invoke-ExternalCommand -FilePath $devcon -Arguments @(
            'install', $InfPath, $HardwareId
        )
        return ($exitCode -eq 0)
    }

    Write-Status 'Cannot create root device: devgen.exe and devcon.exe were not found.' Red
    Write-Status 'Install WDK tools or copy devgen.exe to scripts\tools\' Yellow
    Write-Status 'WDK path example: C:\Program Files (x86)\Windows Kits\10\Tools\<version>\x64\devgen.exe' Yellow
    Write-Status 'Manual command (admin): devgen /add /bus ROOT /hardwareid Root\gnssUmdf' Yellow
    Write-Status "Then: pnputil /add-driver `"$InfPath`" /install" Yellow
    return $false
}

function Get-GnssDevice {
  param(
    [switch]$PresentOnly
  )

  $devices = @(Get-PnpDevice -ErrorAction SilentlyContinue |
    Where-Object {
      $_.InstanceId -like "*gnssUmdf*" -or
      ($_.HardwareID -and ($_.HardwareID -contains $HardwareId))
    })

  if ($PresentOnly) {
    $devices = @($devices | Where-Object { $_.Status -ne 'Unknown' })
  }

  return $devices
}

function Ensure-Administrator {
  if (-not (Test-IsAdministrator)) {
    Write-Status 'This action requires Administrator rights. Restart the script as Administrator.' Yellow
    return $false
  }
  return $true
}

function Install-GnssDriver {
  if (-not (Ensure-Administrator)) { return }

  $package = Find-DriverPackage
  if (-not $package) {
    Write-Status 'Driver package not found. Build the solution in Visual Studio (x64 Debug/Release) first.' Red
    Write-Status 'Expected: gnssUmdf.inf, gnssUmdf.dll and *.cat in bin\x64\Release\gnssUmdf\' Yellow
    return
  }

  Write-Status "Using driver package: $($package.Directory)" Cyan

  if (-not (Install-TestSigningCertificate -CerPath $package.CerPath)) {
    Write-Status 'Cannot install driver without trusting the WDK test certificate.' Red
    return
  }

  if (-not (Get-TestSigningState)) {
    Write-Status 'Test signing is OFF. Trying install anyway; if it fails, use menu option 5 and reboot.' Yellow
  }

  Write-Status 'Adding driver to the driver store...' Gray
  $addResult = pnputil.exe /add-driver $package.InfPath /install 2>&1
  $addResult | ForEach-Object { Write-Host $_ }

  if ($LASTEXITCODE -ne 0) {
    $hresult = Format-HResult -ExitCode $LASTEXITCODE
    Write-Status "pnputil /add-driver failed: $hresult" Red
    Write-Status 'Try: menu option 5 (Enable test signing), reboot, then install again.' Yellow
    return
  }

  $existing = @(Get-GnssDevice)
  if ($existing.Count -eq 0) {
    Write-Status "Creating root device ($HardwareId)..." Gray
    if (-not (Install-RootGnssDevice -InfPath $package.InfPath)) {
      return
    }

    $existing = @(Get-GnssDevice)
    if ($existing.Count -eq 0) {
      Write-Status 'Device node was not created. Check output above for errors.' Red
      return
    }
  }
  else {
    Write-Status 'GNSS device already present in the system.' Yellow
    $null = Invoke-ExternalCommand -FilePath 'pnputil.exe' -Arguments @(
      '/add-driver', $package.InfPath, '/install'
    )
  }

  Start-GnssEmulator
  Write-Status 'Driver installed successfully.' Green
}

function Start-GnssEmulator {
  if (-not (Ensure-Administrator)) { return }

  $devices = @(Get-GnssDevice)
  if ($devices.Count -eq 0) {
    Write-Status 'GNSS device not found. Run option 1 (Install) first.' Red
    return
  }

  foreach ($device in $devices) {
    if ($device.Status -eq 'OK') {
      Write-Status "Device already running: $($device.FriendlyName) [$($device.InstanceId)]" Yellow
      continue
    }

    Write-Status "Starting: $($device.FriendlyName) [$($device.InstanceId)]" Gray
    try {
      Enable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
      Write-Status 'Emulator started. Enable Windows Location Services to use it in apps.' Green
    }
    catch {
      Write-Status "Failed to start device: $($_.Exception.Message)" Red
    }
  }
}

function Stop-GnssEmulator {
  if (-not (Ensure-Administrator)) { return }

  $devices = @(Get-GnssDevice -PresentOnly)
  if ($devices.Count -eq 0) {
    Write-Status 'GNSS device not found.' Red
    return
  }

  foreach ($device in $devices) {
    if ($device.Status -ne 'OK') {
      Write-Status "Device already stopped: $($device.FriendlyName)" Yellow
      continue
    }

    Write-Status "Stopping: $($device.FriendlyName) [$($device.InstanceId)]" Gray
    try {
      Disable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
      Write-Status 'Emulator stopped.' Green
    }
    catch {
      Write-Status "Failed to stop device: $($_.Exception.Message)" Red
    }
  }
}

function Get-InstalledGnssDriverNames {
  $driverNames = @()
  $publishedName = $null

  $lines = @(pnputil.exe /enum-drivers 2>&1)
  foreach ($line in $lines) {
    if ($line -match 'Published Name:\s+(\S+)') {
      $publishedName = $Matches[1]
      continue
    }

    if ($publishedName -and ($line -match 'Original Name:\s+(\S+)')) {
      if ($Matches[1] -match 'gnssumdf') {
        $driverNames += $publishedName
      }
      $publishedName = $null
    }
  }

  return @($driverNames | Select-Object -Unique)
}

function Remove-GnssDevices {
  $devices = @(Get-GnssDevice)
  if ($devices.Count -eq 0) {
    Write-Status 'No GNSS device nodes found.' Gray
    return
  }

  foreach ($device in $devices) {
    if ($device.Status -eq 'OK') {
      Write-Status "Stopping: $($device.FriendlyName) [$($device.InstanceId)]" Gray
      try {
        Disable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
      }
      catch {
        # Continue with removal even if disable fails.
      }
    }
  }

  Write-Status "Removing device nodes ($HardwareId)..." Gray
  $exitCode = Invoke-ExternalCommand -FilePath 'pnputil.exe' -Arguments @(
    '/remove-device', '/deviceid', $HardwareId, '/subtree', '/force'
  )

  if ($exitCode -ne 0) {
    foreach ($device in $devices) {
      Write-Status "Removing: $($device.InstanceId)" Gray
      $null = Invoke-ExternalCommand -FilePath 'pnputil.exe' -Arguments @(
        '/remove-device', $device.InstanceId, '/subtree', '/force'
      )
    }
  }

  $null = Invoke-ExternalCommand -FilePath 'pnputil.exe' -Arguments @('/scan-devices')

  $remaining = @(Get-GnssDevice)
  if ($remaining.Count -gt 0) {
    Write-Status 'Some device nodes may still be present. Reboot and run uninstall again if needed.' Yellow
  }
  else {
    Write-Status 'Device nodes removed.' Green
  }
}

function Uninstall-GnssDriver {
  if (-not (Ensure-Administrator)) { return }

  $confirm = Read-Host 'Remove GNSS emulator device and driver from the system? [y/N]'
  if ($confirm -notmatch '^[yY]') {
    Write-Status 'Uninstall cancelled.' Yellow
    return
  }

  Write-Status 'Stopping emulator and removing device...' Cyan
  Remove-GnssDevices

  $driverNames = @(Get-InstalledGnssDriverNames)
  if ($driverNames.Count -eq 0) {
    Write-Status 'GNSS driver package not found in the driver store.' Yellow
    return
  }

  foreach ($driverName in $driverNames) {
    Write-Status "Removing driver package: $driverName" Gray
    $exitCode = Invoke-ExternalCommand -FilePath 'pnputil.exe' -Arguments @(
      '/delete-driver', $driverName, '/uninstall', '/force'
    )

    if ($exitCode -ne 0) {
      Write-Status "Failed to remove $driverName (exit $exitCode)." Red
    }
    else {
      Write-Status "Removed $driverName." Green
    }
  }

  $remainingDrivers = @(Get-InstalledGnssDriverNames)
  $remainingDevices = @(Get-GnssDevice)

  if ($remainingDrivers.Count -eq 0 -and $remainingDevices.Count -eq 0) {
    Write-Status 'Driver uninstalled successfully.' Green
  }
  else {
    Write-Status 'Uninstall completed with warnings. Check status (option 4) or reboot if needed.' Yellow
  }
}

function Show-DeviceStatus {
  $package = Find-DriverPackage
  Write-Host ''
  Write-Status '=== GNSS Emulator Status ===' Cyan
  if ($package) {
    Write-Status "Driver package: $($package.Directory)" Gray
    if ($package.CerPath) {
      $certInstalled = Test-TestCertificateInstalled -CerPath $package.CerPath
      Write-Status "Test certificate: $(if ($certInstalled) { 'trusted' } else { 'not installed' })" Gray
    }
  }
  else {
    Write-Status 'Driver package: not built yet' Yellow
  }
  Write-Status "Test signing: $(if (Get-TestSigningState) { 'ON' } else { 'OFF' })" Gray
  Write-Status "Emulated coordinates: $(Get-LocationDisplayText)" Gray

  $installedDrivers = @(Get-InstalledGnssDriverNames)
  if ($installedDrivers.Count -gt 0) {
    Write-Status ("Installed driver(s): {0}" -f ($installedDrivers -join ', ')) Gray
  }
  else {
    Write-Status 'Installed driver(s): none' Yellow
  }

  $devices = @(Get-GnssDevice)
  if ($devices.Count -eq 0) {
    Write-Status 'Device: not installed' Yellow
  }
  else {
    foreach ($device in $devices) {
      Write-Status "Device: $($device.FriendlyName) | Status: $($device.Status) | Id: $($device.InstanceId)" Gray
    }
  }
  Write-Host ''
}

function Show-Menu {
  Clear-Host
  Write-Status '========================================' Cyan
  Write-Status '   GNSS UMDF Location Emulator' Cyan
  Write-Status "   Location: $(Get-LocationDisplayText)" Cyan
  Write-Status '========================================' Cyan
  Write-Host ''
  Write-Host '  1) Install driver'
  Write-Host '  2) Start emulator'
  Write-Host '  3) Stop emulator'
  Write-Host '  4) Show status'
  Write-Host '  5) Enable test signing (reboot required)'
  Write-Host '  6) Set location coordinates'
  Write-Host '  7) Uninstall driver'
  Write-Host '  0) Exit'
  Write-Host ''
}

do {
  Show-Menu
  $choice = Read-Host 'Select option'

  if ($choice -eq '0') {
    break
  }

  try {
    switch ($choice) {
      '1' { Install-GnssDriver }
      '2' { Start-GnssEmulator }
      '3' { Stop-GnssEmulator }
      '4' { Show-DeviceStatus }
      '5' { Enable-TestSigningMode }
      '6' { Set-EmulatedLocationInteractive }
      '7' { Uninstall-GnssDriver }
      default {
        Write-Status 'Invalid option.' Red
        Start-Sleep -Seconds 1
      }
    }
  }
  catch {
    Write-Status "Unexpected error: $($_.Exception.Message)" Red
    if ($_.ScriptStackTrace) {
      Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
    }
  }

  Wait-ForContinue
} while ($true)

Wait-ForContinue
