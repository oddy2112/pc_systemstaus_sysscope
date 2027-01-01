$ErrorActionPreference = 'SilentlyContinue'
function GB([int64]$b){ if($b -le 0){0}else{[math]::Round($b/1GB,2)} }
function FmtDate($d){ if($null -eq $d){$null}else{ try{ ([datetime]$d).ToString('yyyy-MM-dd HH:mm') }catch{ $null } } }

$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$bb = Get-CimInstance Win32_BaseBoard
$enc = Get-CimInstance Win32_SystemEnclosure | Select-Object -First 1
$boot = $os.LastBootUpTime

# ---------- licensing / security posture ----------
$lic = Get-CimInstance SoftwareLicensingProduct | Where-Object { $_.PartialProductKey -and $_.Name -like '*Windows*' } | Select-Object -First 1
$sb = $null; try { $sb = [bool](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop).UEFISecureBootEnabled } catch {}; if($null -eq $sb){ try { $sb = Confirm-SecureBootUEFI } catch {} }
$tpm = $null; try { $tpm = Get-Tpm } catch {}
$bitlocker = @()
try { $bitlocker = @(Get-BitLockerVolume | ForEach-Object { [pscustomobject][ordered]@{ mount=$_.MountPoint; protection=$_.ProtectionStatus.ToString(); encryption=$_.VolumeStatus.ToString(); pctEncrypted=[int]$_.EncryptionPercentage } }) } catch {}
$def = $null; try { $def = Get-MpComputerStatus } catch {}
$fw = @(); try { $fw = @(Get-NetFirewallProfile | ForEach-Object { [pscustomobject][ordered]@{ name=$_.Name; enabled=[bool]$_.Enabled } }) } catch {}
$pendingReboot = [bool]((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'))
$pfro = $null; try { $pfro = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction Stop).PendingFileRenameOperations.Count } catch {}
$hotfixes = @(Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 12 | ForEach-Object { [pscustomobject][ordered]@{ id=$_.HotFixID; installedOn=(FmtDate $_.InstalledOn); desc=$_.Description } })

# ---------- CPU / memory static ----------
$cpuInfo = @(Get-CimInstance Win32_Processor | ForEach-Object {
  [pscustomobject][ordered]@{ name=$_.Name.Trim(); cores=$_.NumberOfCores; logical=$_.NumberOfLogicalProcessors; maxClockMHz=$_.MaxClockSpeed; socket=$_.SocketDesignation; l2MB=if($_.L2CacheSize){[math]::Round($_.L2CacheSize/1024,2)}else{0}; l3MB=if($_.L3CacheSize){[math]::Round($_.L3CacheSize/1024,1)}else{0}; virtFirmware=$_.VirtualizationFirmwareEnabled; slat=$_.SecondLevelAddressTranslationExtensions; depAvail=$_.DataExecutionPrevention_Available; addrWidth=$_.AddressWidth; deviceId=$_.DeviceID }
})
$totalBytes = [int64]$os.TotalVisibleMemorySize * 1KB
$freeBytes  = [int64]$os.FreePhysicalMemory * 1KB
$mods = @(Get-CimInstance Win32_PhysicalMemory | ForEach-Object { [pscustomobject][ordered]@{ slot=$_.DeviceLocator; capacityGB=GB $_.Capacity; speedMHz=$_.Speed; configuredMHz=$_.ConfiguredClockSpeed; manufacturer=$_.Manufacturer; partNumber=(($_.PartNumber -replace '\s+$','').Trim()) } })
$pagefiles = @(Get-CimInstance Win32_PageFileUsage | ForEach-Object { [pscustomobject][ordered]@{ file=$_.Name; allocatedGB=[math]::Round($_.AllocatedBaseSize/1024,2); currentGB=[math]::Round($_.CurrentUsage/1024,2); peakGB=[math]::Round($_.PeakUsage/1024,2) } })

# ---------- disks ----------
$vols = @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
  [pscustomobject][ordered]@{ device=$_.DeviceID; label=$_.VolumeName; fs=$_.FileSystem; sizeGB=GB $_.Size; freeGB=GB $_.FreeSpace; usedPct=if($_.Size){[math]::Round((1-$_.FreeSpace/$_.Size)*100,1)}else{0}; serial=$_.VolumeSerialNumber }
})
$pdisks = @(Get-PhysicalDisk | ForEach-Object {
  $rc = $null; try { $rc = $_ | Get-StorageReliabilityCounter } catch {}
  [pscustomobject][ordered]@{ model=$_.FriendlyName; media=$_.MediaType.ToString(); bus=$_.BusType.ToString(); sizeGB=GB $_.Size; health=$_.HealthStatus.ToString(); usage=$_.Usage.ToString(); wearPct=if($rc){$rc.Wear}else{$null}; tempC=if($rc){$rc.Temperature}else{$null}; powerOnHours=if($rc){$rc.PowerOnHours}else{$null}; readErr=if($rc){$rc.ReadErrorsTotal}else{$null}; writeErr=if($rc){$rc.WriteErrorsTotal}else{$null} }
})
$parts = @(Get-CimInstance Win32_DiskPartition | ForEach-Object { [pscustomobject][ordered]@{ disk=[int]$_.DiskIndex; part=[int]$_.Index; sizeGB=GB $_.Size; type=$_.Type; bootable=$_.Bootable } })

# ---------- GPU / display / audio / input ----------
$gpus = @(Get-CimInstance Win32_VideoController | ForEach-Object {
  [pscustomobject][ordered]@{ name=$_.Name; driverVersion=$_.DriverVersion; driverDate=FmtDate $_.DriverDate; vramGB=GB $_.AdapterRAM; status=$_.Status; videoMode=$_.VideoModeDescription; pnp=$_.PNPDeviceID; currentRes=if($_.CurrentHorizontalResolution){"$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution) @ $($_.CurrentRefreshRate)Hz"}else{$null} }
})
$mons = @(Get-CimInstance -Namespace root\wmi WmiMonitorID | ForEach-Object {
  $n = ($_.UserFriendlyName | Where-Object {$_ -ne 0} | ForEach-Object {[char]$_}) -join ''
  $mf = ($_.ManufacturerName | Where-Object {$_ -ne 0} | ForEach-Object {[char]$_}) -join ''
  $ser = (($_.SerialNumberId | Where-Object {$_ -ne 0} | ForEach-Object {[char]$_}) -join '').Trim()
  [pscustomobject][ordered]@{ name=$n; manufacturer=$mf; serial=$ser; active=$_.Active; year=$_.YearOfManufacture }
})
$monSizes = @(Get-CimInstance -Namespace root\wmi WmiMonitorBasicDisplayParams | ForEach-Object {
  $w=$_.MaxHorizontalImageSize; $h=$_.MaxVerticalImageSize
  [pscustomobject][ordered]@{ widthCm=$w; heightCm=$h; diagonalIn=if($w -and $h){[math]::Round([math]::Sqrt($w*$w+$h*$h)/2.54,1)}else{$null} }
})
$audio = @(Get-CimInstance Win32_SoundDevice | ForEach-Object { [pscustomobject][ordered]@{ name=$_.Name; manufacturer=$_.Manufacturer; status=$_.Status } })
$inputDevs = @()
try { $inputDevs += @(Get-CimInstance Win32_Keyboard | ForEach-Object { $_.Name }) } catch {}
try { $inputDevs += @(Get-CimInstance Win32_PointingDevice | ForEach-Object { $_.Name }) } catch {}

# ---------- network static ----------
$adapters = @(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" | ForEach-Object {
  [pscustomobject][ordered]@{ name=$_.Description; mac=$_.MACAddress; ips=@($_.IPAddress); gateway=if($_.DefaultIPGateway){$_.DefaultIPGateway[0]}else{$null}; gatewayMetric=$_.DefaultIPGateway[1]; dhcpServer=if($_.DHCPEnabled){$_.DHCPServer}else{'—'}; dhcpLeaseExpires=FmtDate $_.DHCPLeaseExpires; dnsDomain=$_.DNSDomainName }
})
$dnsServers = @(); try { $dnsServers = @(Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object ServerAddresses | ForEach-Object { $_.ServerAddresses }) } catch {}
$route = $null; try { $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1 } catch {}
$wifi = $null
try {
  $wl = netsh wlan show interfaces 2>$null
  $map = @{}
  foreach($line in $wl){ if($line -match '^\s*([^:]+?)\s*:\s*(.+)$'){ $map[$Matches[1].Trim()] = $Matches[2].Trim() } }
  if($map.ContainsKey('SSID')){ $wifi = [pscustomobject][ordered]@{ ssid=$map['SSID']; state=$map['State']; band=$map['Band']; channel=$map['Channel']; radio=$map['Radio type']; signal=$map['Signal']; recvRate=$map['Receive rate']; sendRate=$map['Transmit rate']; auth=$map['Authentication']; cipher=$map['Cipher'] } }
} catch {}
# Public-IP geolocation intentionally disabled: SysScope makes no external lookup.

# ---------- services / drivers / startup / tasks ----------
$svc = Get-Service
$svcRunning = @($svc | Where-Object Status -eq 'Running')
$svcList = @($svcRunning | Select-Object -First 80 | ForEach-Object { [pscustomobject][ordered]@{ name=$_.Name; display=$_.DisplayName; startType=$_.StartType.ToString() } })
$drivers = @(); $driverCount = 0
try { $rd = @(Get-CimInstance Win32_SystemDriver | Where-Object State -eq 'Running'); $driverCount = $rd.Count; $drivers = @($rd | Select-Object -First 40 | ForEach-Object { $_.Name }) } catch {}
$startup = @(Get-CimInstance Win32_StartupCommand | ForEach-Object { [pscustomobject][ordered]@{ name=$_.Name; command=$_.Command; location=$_.Location; user=$_.User } })
$tasks = [pscustomobject][ordered]@{ total=0; enabled=0; upcoming=@() }
try {
  $all = @(Get-ScheduledTask); $tasks.total = $all.Count; $tasks.enabled = @($all | Where-Object State -ne 'Disabled').Count
  $tasks.upcoming = @($all | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' } | Select-Object -First 60 | ForEach-Object { $i = $_ | Get-ScheduledTaskInfo; [pscustomobject][ordered]@{ name=$_.TaskName; path=$_.TaskPath; nextRun=FmtDate $i.NextRunTime; lastResult=$i.LastTaskResult } } | Where-Object nextRun | Sort-Object nextRun | Select-Object -First 10)
} catch {}

# ---------- battery static ----------
$batStatic = $null
try {
  $bs = Get-CimInstance -Namespace root\wmi BatteryStaticData | Select-Object -First 1
  $bf = Get-CimInstance -Namespace root\wmi BatteryFullChargedCapacity | Select-Object -First 1
  $bc = Get-CimInstance -Namespace root\wmi BatteryCycleCount | Select-Object -First 1
  $design = if($bs){$bs.DesignedCapacity}else{$null}; $full = if($bf){$bf.FullChargedCapacity}else{$null}
  $batStatic = [pscustomobject][ordered]@{ designMWh=$design; fullMWh=$full; wearPct=if($design -and $full){[math]::Round((1-$full/$design)*100,1)}else{$null}; cycleCount=if($bc){$bc.CycleCount}else{$null}; serial=if($bs){$bs.SerialNumber}else{$null}; manufactureDate=if($bs){$bs.ManufactureDate}else{$null} }
} catch {}

# ---------- security detail ----------
$def2 = $null
if($def){
  $sig = $null; try { $sig = ([datetime]$def.AntivirusSignatureLastUpdated).ToString('yyyy-MM-dd HH:mm') } catch {}
  $def2 = [pscustomobject][ordered]@{ antivirus=[bool]$def.AntivirusEnabled; realtime=[bool]$def.RealTimeProtectionEnabled; behaviorMonitoring=[bool]$def.BehaviorMonitorEnabled; ioav=[bool]$def.IOAVProtectionEnabled; nis=[bool]$def.NISEnabled; tamper=[bool]$def.IsTamperProtected; signatureAgeDays=$def.AntivirusSignatureAge; signatureUpdated=$sig; engineVersion=$def.AMEngineVersion; platformVersion=$def.AMProductVersion; lastQuickScan=FmtDate $def.QuickScanEndTime; lastFullScan=FmtDate $def.FullScanEndTime }
}

# ---------- devices / printers / users ----------
$printers = @(Get-CimInstance Win32_Printer | ForEach-Object { [pscustomobject][ordered]@{ name=$_.Name; default=$_.Default; shared=$_.Shared; network=$_.Network; driver=$_.DriverName; port=$_.PortName; status=$_.PrinterStatus } })
$usb = @(); $bt = @()
try { $pnp = @(Get-CimInstance Win32_PnPEntity); $usb = @($pnp | Where-Object { $_.PNPClass -eq 'USB' } | Select-Object -First 25 | ForEach-Object { [pscustomobject][ordered]@{ name=$_.Name; status=$_.Status; manufacturer=$_.Manufacturer } }); $bt = @($pnp | Where-Object { $_.PNPClass -eq 'Bluetooth' } | Select-Object -First 15 | ForEach-Object { $_.Name }) } catch {}
$loggedUsers = @((Get-CimInstance Win32_LoggedOnUser | ForEach-Object { $_.Antecedent.Name }) | Select-Object -Unique)
$localUsers = @(); try { $localUsers = @(Get-CimInstance Win32_UserAccount -Filter "LocalAccount=True" | ForEach-Object { [pscustomobject][ordered]@{ name=$_.Name; enabled=if($null -eq $_.Disabled){$null}else{-not $_.Disabled}; fullName=$_.FullName } }) } catch {}
$quser = @(); try { $quser = @(quser 2>$null | ForEach-Object { $_.Trim() }) } catch {}

# ---------- events ----------
function EvCount($log,$lvl,$hrs){ try { @((Get-WinEvent -FilterHashtable @{LogName=$log; Level=$lvl; StartTime=(Get-Date).AddHours(-$hrs)} -MaxEvents 500 -ErrorAction Stop)).Count } catch { 0 } }
$evSysErr24 = EvCount 'System' 2 24; $evSysWarn24 = EvCount 'System' 3 24; $evAppErr24 = EvCount 'Application' 2 24
$evRecent = @()
try { $evRecent = @(Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2; StartTime=(Get-Date).AddHours(-48)} -MaxEvents 10 -ErrorAction Stop | ForEach-Object { [pscustomobject][ordered]@{ time=$_.TimeCreated.ToString('yyyy-MM-dd HH:mm'); id=$_.Id; provider=$_.ProviderName; level=$_.LevelDisplayName; msg=(($_.Message -split "`n")[0]).Trim() } }) } catch {}
$bootDurMs = $null
try {
  $be = Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Diagnostics-Performance/Operational'; Id=100} -MaxEvents 1 -ErrorAction Stop
  if($be.Message -match 'Boot Duration\s*:\s*(\d+)'){ $bootDurMs = [int]$Matches[1] }
} catch {}

# ---------- software / runtimes ----------
$apps = Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object DisplayName | Sort-Object DisplayName -Unique
$appsRecent = @($apps | Sort-Object {[datetime]($_.InstallDate -replace '^(\d{4})(\d{2})(\d{2}).*','$1-$2-$3')} -Descending | Select-Object -First 20 | ForEach-Object { [pscustomobject][ordered]@{ name=$_.DisplayName; version=$_.DisplayVersion; publisher=$_.Publisher; installDate=$_.InstallDate; sizeMB=if($_.EstimatedSize){[math]::Round($_.EstimatedSize/1KB,1)}else{$null} } })
$runtimes = @()
foreach($rt in @(@('node','--version'),@('npm','--version'),@('python','--version'),@('pip','--version'),@('git','--version'),@('dotnet','--version'),@('pwsh','--version'),@('java','-version'),@('code','--version'))){
  $cmd = Get-Command $rt[0] -ErrorAction SilentlyContinue
  if($cmd){ $v = $null; try { $v = ((& $rt[0] $rt[1] 2>&1 | Select-Object -First 1) -join '').Trim() } catch {} ; $runtimes += [pscustomobject][ordered]@{ name=$rt[0]; version=$v; path=$cmd.Source } }
}

# ---------- environment / locale / misc ----------
# Only expose non-secret system variables; never enumerate arbitrary environment values.
$envMap = [ordered]@{}
foreach($name in @('OS','PROCESSOR_ARCHITECTURE','NUMBER_OF_PROCESSORS','PROCESSOR_LEVEL','PROCESSOR_REVISION')) {
  $value = [Environment]::GetEnvironmentVariable($name)
  if($value) { $envMap[$name] = $value }
}
$pathEntries = @(($env:Path -split ';' | Where-Object {$_}))
$hkcu = $null; $locale = [pscustomobject][ordered]@{ culture=(Get-Culture).Name; uiCulture=(Get-UICulture).Name; systemLocale=(Get-WinSystemLocale).Name; userLanguages=@(Get-WinUserLanguageList | ForEach-Object { $_.LanguageTag }); timezone=(Get-TimeZone).DisplayName; tzId=(Get-TimeZone).Id }
try { $hkcu = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http\UserChoice' -ErrorAction Stop).ProgId } catch {}
$ntp = @(); try { $ntp = @((w32tm /query /status 2>$null) | ForEach-Object { $_.Trim() } | Where-Object {$_}) } catch {}
$ps1 = $null; try { $ps1 = ((powercfg /getactivescheme) -join ' '); if($ps1 -match '\(([^)]+)\)'){ $ps1 = $Matches[1].Trim() } } catch {}
$sleepStates = @(); try { $sleepStates = @((powercfg /a 2>$null) | ForEach-Object { $_.Trim() } | Where-Object {$_} | Select-Object -First 14) } catch {}
$hiberGB = $null; try { $hf = Get-Item 'C:\hiberfil.sys' -Force -ErrorAction Stop; $hiberGB = GB $hf.Length } catch {}

function FolderStat($name,$path){
  if(-not (Test-Path -LiteralPath $path)){ return [pscustomobject][ordered]@{ name=$name; path=$path; exists=$false; files=0; sizeGB=0 } }
  $files = Get-ChildItem -LiteralPath $path -Recurse -File -Force -ErrorAction SilentlyContinue
  $sum = ($files | Measure-Object Length -Sum).Sum
  [pscustomobject][ordered]@{ name=$name; path=$path; exists=$true; files=@($files).Count; sizeGB=GB ([int64]$sum) }
}
$folders = @(
  (FolderStat 'Desktop' "$env:USERPROFILE\Desktop"),
  (FolderStat 'Documents' "$env:USERPROFILE\Documents"),
  (FolderStat 'Downloads' "$env:USERPROFILE\Downloads"),
  (FolderStat 'Pictures' "$env:USERPROFILE\Pictures"),
  (FolderStat 'Videos' "$env:USERPROFILE\Videos"),
  (FolderStat 'Music' "$env:USERPROFILE\Music"),
  (FolderStat 'Temp' $env:TEMP)
)
$recycleGB = $null
try { $shell = New-Object -ComObject Shell.Application; $bin = $shell.NameSpace(0xa); $sum = 0; foreach($i in $bin.Items()){ $sum += $i.Size }; $recycleGB = GB ([int64]$sum) } catch {}

$temps = @()
try { $temps = @(Get-CimInstance -Namespace root\wmi MSAcpi_ThermalZoneTemperature | ForEach-Object { [pscustomobject][ordered]@{ instance=$_.InstanceName; tempC=[math]::Round(($_.CurrentTemperature/10)-273.15,1); criticalC=if($_.CriticalTripPoint){[math]::Round(($_.CriticalTripPoint/10)-273.15,1)}else{$null} } }) } catch {}

$hostsCount = 0; try { $hostsCount = @((Get-Content 'C:\Windows\System32\drivers\etc\hosts' | Where-Object { $_ -match '\S' -and $_ -notmatch '^\s*#' })).Count } catch {}
$fontsCount = 0; try { $fontsCount = @(Get-ChildItem 'C:\Windows\Fonts' -File).Count } catch {}
$serial = $bios.SerialNumber; if(-not $serial){ $serial = $cs.IdentNumber }
$chassisMap = @{3='Desktop';4='Low Profile';8='Portable';9='Laptop';10='Notebook';14='Sub-notebook';21='Tablet';30='Tablet';31='Convertible';32='Detachable';35='Hand Held'}

[pscustomobject][ordered]@{
  capturedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  host = [pscustomobject][ordered]@{
    name=$env:COMPUTERNAME; user=$env:USERNAME; domain=$cs.Domain
    manufacturer=$cs.Manufacturer; model=$cs.Model; serial=$serial; sku=$cs.SystemSKUNumber
    chassis=$chassisMap[[int]$enc.ChassisTypes[0]]; hypervisor=$cs.HypervisorPresent
    osCaption=$os.Caption; osVersion=$os.Version; osBuild=$os.BuildNumber; osArch=$os.OSArchitecture
    installDate=FmtDate $os.InstallDate; lastBoot=$boot.ToString('yyyy-MM-dd HH:mm:ss')
    timezone=(Get-TimeZone).DisplayName
    biosVersion=$bios.SMBIOSBIOSVersion; biosDate=FmtDate $bios.ReleaseDate; biosManufacturer=$bios.Manufacturer
    motherboard="$($bb.Manufacturer) $($bb.Product)"; boardVersion=$bb.Version
    licenseStatus=if($lic){[int]$lic.LicenseStatus}else{$null}; licenseDesc=if($lic){($lic.Description -split "`n")[0]}else{$null}
    secureBoot=$sb
    tpm=if($tpm -and $tpm.TpmPresent){[pscustomobject][ordered]@{ present=$true; activated=[bool]$tpm.TpmActivated; ready=[bool]$tpm.TpmReady; version=$tpm.SpecVersion; lockedOut=[bool]$tpm.LockedOut }}else{[pscustomobject][ordered]@{ present=$null; note='needs admin to query' }}
    bitlocker=$bitlocker
    pendingReboot=$pendingReboot; pendingRenameOps=$pfro
  }
  cpu = [pscustomobject][ordered]@{ items=$cpuInfo }
  memory = [pscustomobject][ordered]@{
    totalGB=GB $totalBytes; freeGB=GB $freeBytes; usedGB=[math]::Round((GB $totalBytes)-(GB $freeBytes),2)
    usedPct=if($os.TotalVisibleMemorySize){[math]::Round((1-$os.FreePhysicalMemory/$os.TotalVisibleMemorySize)*100,1)}else{0}
    virtualTotalGB=GB ([int64]$os.TotalVirtualMemorySize*1KB); virtualFreeGB=GB ([int64]$os.FreeVirtualMemory*1KB)
    modules=$mods; pagefiles=$pagefiles
  }
  disks = [pscustomobject][ordered]@{ volumes=$vols; physical=$pdisks; partitions=$parts }
  gpu = [pscustomobject][ordered]@{ items=$gpus; monitors=$mons; monitorSizes=$monSizes; audio=$audio; inputDevices=$inputDevs }
  network = [pscustomobject][ordered]@{ adapters=$adapters; dnsServers=$dnsServers; defaultRoute=if($route){[pscustomobject][ordered]@{ nextHop=$route.NextHop; metric=[int]$route.RouteMetric; ifMetric=[int]$route.InterfaceMetric; interfaceIndex=[int]$route.InterfaceIndex }}else{$null}; wifi=$wifi; publicIp=$null }
  services = [pscustomobject][ordered]@{ total=@($svc).Count; running=@($svcRunning).Count; stopped=@($svc | Where-Object Status -eq 'Stopped').Count; runningList=$svcList; driversRunning=$driverCount; driverNames=$drivers }
  startup = $startup
  tasks = $tasks
  hotfixes = $hotfixes
  bootDurationMs = $bootDurMs
  batteryStatic = $batStatic
  security = [pscustomobject][ordered]@{ defender=$def2; firewall=$fw }
  power = [pscustomobject][ordered]@{ activeScheme=$ps1; sleepStates=$sleepStates; hiberfilGB=$hiberGB }
  printers = $printers
  usb = $usb
  bluetooth = $bt
  users = [pscustomobject][ordered]@{ loggedOn=$loggedUsers; localAccounts=$localUsers; sessions=$quser }
  events = [pscustomobject][ordered]@{ systemErrors24h=$evSysErr24; systemWarnings24h=$evSysWarn24; appErrors24h=$evAppErr24; recentErrors=$evRecent }
  software = [pscustomobject][ordered]@{ installedCount=@($apps).Count; recent=$appsRecent }
  runtimes = $runtimes
  environment = [pscustomobject][ordered]@{ vars=$envMap; pathEntries=$pathEntries }
  locale = $locale
  defaultBrowserProgId = $hkcu
  ntp = $ntp
  folders = $folders
  recycleBinGB = $recycleGB
  temps = $temps
  misc = [pscustomobject][ordered]@{ hostsEntries=$hostsCount; fontsInstalled=$fontsCount; psVersion=$PSVersionTable.PSVersion.ToString(); tempPath=$env:TEMP; userProfile=$env:USERPROFILE }
} | ConvertTo-Json -Depth 6 -Compress
