$ErrorActionPreference = 'SilentlyContinue'
function MB($b){ if($null -eq $b){0}else{[math]::Round($b/1MB,1)} }
function R1($v){ [math]::Round([double]$v,1) }

# ---------- processes: two samples 1s apart for real CPU% ----------
$p1 = @{}
Get-Process | ForEach-Object { $p1[$_.Id] = $_.CPU }
Start-Sleep -Milliseconds 1000
$ncpu = [Environment]::ProcessorCount
$procList = [System.Collections.Generic.List[object]]::new()
Get-Process | ForEach-Object {
  $delta = 0
  if($p1.ContainsKey($_.Id) -and $null -ne $_.CPU -and $null -ne $p1[$_.Id]){ $delta = $_.CPU - $p1[$_.Id] }
  $st = $null; try { $st = $_.StartTime.ToString('yyyy-MM-dd HH:mm:ss') } catch {}
  $mw = $null; try { if($_.MainWindowTitle){ $mw = $_.MainWindowTitle } } catch {}
  $pth = $null; try { $pth = $_.Path } catch {}
  $bpri = $null; try { $bpri = $_.BasePriority } catch {}
  $procList.Add([pscustomobject][ordered]@{
    pid = $_.Id; name = $_.ProcessName
    cpuPct = [math]::Round($delta * 100 / $ncpu, 1)
    cpuSec = if($null -ne $_.CPU){[math]::Round($_.CPU,1)}else{0}
    memMB = MB $_.WorkingSet64
    privateMB = MB $_.PrivateMemorySize64
    virtualMB = MB $_.VirtualMemorySize64
    threads = $_.Threads.Count; handles = $_.HandleCount
    priority = $bpri
    startTime = $st; mainWindow = $mw; path = $pth
    ioReadKBs = 0; ioWriteKBs = 0; pageFaults = 0; peakWsMB = 0
  })
}
# merge perf counters (IO rates, page faults, peak working set) by PID
try {
  $perfMap = @{}
  Get-CimInstance Win32_PerfFormattedData_PerfProc_Process | Where-Object { $_.IDProcess -gt 0 } | ForEach-Object { $perfMap[[int]$_.IDProcess] = $_ }
  foreach($p in $procList){
    if($perfMap.ContainsKey($p.pid)){
      $f = $perfMap[$p.pid]
      $p.ioReadKBs = [math]::Round([double]$f.IOReadBytesPersec/1KB,1)
      $p.ioWriteKBs = [math]::Round([double]$f.IOWriteBytesPersec/1KB,1)
      $p.pageFaults = [int]$f.PageFaultsPersec
      $p.peakWsMB = [math]::Round([double]$f.WorkingSetPeak/1MB,1)
    }
  }
} catch {}

# ---------- CPU / system / memory / disk / network perf ----------
$cpuPerf = Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor
$cpuTotal = $cpuPerf | Where-Object Name -eq '_Total' | Select-Object -First 1
$cores = @($cpuPerf | Where-Object Name -ne '_Total' | ForEach-Object {
  [pscustomobject][ordered]@{ core=[int]$_.Name; utilPct=R1 $_.PercentProcessorTime; perfPct=[int]$_.PercentProcessorPerformance }
})
$perfAvgRaw = ($cores | Where-Object { $_.perfPct -gt 0 } | Measure-Object perfPct -Average).Average
$perfAvg = if($perfAvgRaw){ [int]$perfAvgRaw } else { $null }
$sysPerf = Get-CimInstance Win32_PerfFormattedData_PerfOS_System | Select-Object -First 1
$memPerf = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory | Select-Object -First 1
$diskPerf = @(Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk | ForEach-Object {
  [pscustomobject][ordered]@{
    name=$_.Name; utilPct=R1 $_.PercentDiskTime; idlePct=R1 $_.PercentIdleTime
    queue=[int]$_.CurrentDiskQueueLength
    readKBs=[math]::Round([double]$_.DiskReadBytesPersec/1KB,1); writeKBs=[math]::Round([double]$_.DiskWriteBytesPersec/1KB,1)
    readMs=[math]::Round([double]$_.AvgDisksecPerRead*1000,2); writeMs=[math]::Round([double]$_.AvgDisksecPerWrite*1000,2)
  }
})
$netPerf = @(Get-CimInstance Win32_PerfFormattedData_Tcpip_NetworkInterface | Where-Object { $_.BytesTotalPersec -gt 0 } | ForEach-Object {
  [pscustomobject][ordered]@{ name=$_.Name; recvKBs=[math]::Round([double]$_.BytesReceivedPersec/1KB,1); sentKBs=[math]::Round([double]$_.BytesSentPersec/1KB,1) }
})

# ---------- TCP connections / listening ports ----------
$tcpStates = [ordered]@{}; $listeners = @()
try {
  $conns = Get-NetTCPConnection -ErrorAction Stop
  $conns | Group-Object State | ForEach-Object { $tcpStates[$_.Name] = $_.Count }
  $nameMap = @{}; $procList | ForEach-Object { $nameMap[$_.pid] = $_.name }
  $listeners = @($conns | Where-Object State -eq 'Listen' | Sort-Object LocalPort | ForEach-Object {
    [pscustomobject][ordered]@{ port=[int]$_.LocalPort; addr=$_.LocalAddress; pid=[int]$_.OwningProcess; proc=$nameMap[[int]$_.OwningProcess] }
  })
} catch {
  try {
    $nameMap = @{}; $procList | ForEach-Object { $nameMap[$_.pid] = $_.name }
    netstat -ano | Select-String 'LISTENING' | ForEach-Object {
      $parts = ($_.Line.Trim() -split '\s+')
      if($parts.Count -ge 5){ $addr = $parts[1]; $port = [int](($addr -split ':')[-1]); $listeners += [pscustomobject][ordered]@{ port=$port; addr=$addr; pid=[int]$parts[-1]; proc=$nameMap[[int]$parts[-1]] } }
    }
  } catch {}
}

# ---------- GPU engine utilization (best effort) ----------
$gpuEng = @()
try {
  $gpuEng = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop | Where-Object { [double]$_.UtilizationPercentage -gt 0 } | Sort-Object UtilizationPercentage -Descending | Select-Object -First 8 | ForEach-Object {
    $eng = if($_.Name -match 'engtype_([A-Za-z0-9_]+)$'){ $Matches[1] } else { $_.Name }
    $epid = if($_.Name -match '^pid_(\d+)'){ $Matches[1] } else { '' }
    [pscustomobject][ordered]@{ engine=$eng; pid=$epid; utilPct=R1 $_.UtilizationPercentage }
  })
} catch {}

# ---------- battery (dynamic part) ----------
$bat = Get-CimInstance Win32_Battery | Select-Object -First 1
$battery = $null
if($bat){
  $statusMap = @{1='Discharging';2='On AC';3='Fully charged';4='Low';5='Critical';6='Charging';7='Charging (high)';8='Charging (low)';9='Charging (critical)';10='Undefined';11='Partially charged'}
  $mins = $bat.EstimatedRunTime
  $battery = [pscustomobject][ordered]@{
    pct=$bat.EstimatedChargeRemaining
    statusCode=$bat.BatteryStatus; status=$statusMap[[int]$bat.BatteryStatus]
    charging=($bat.BatteryStatus -ge 6 -and $bat.BatteryStatus -le 9)
    estMinutes=if($mins -eq 71582788 -or $null -eq $mins){$null}else{$mins}
    chemistry=$bat.Chemistry
  }
}

$uptimeMs = [Environment]::TickCount
if($uptimeMs -lt 0){ $uptimeMs = [int64]$uptimeMs + 4294967296 }
$out = [pscustomobject][ordered]@{
  capturedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
  uptimeSec = [int]($uptimeMs/1000)
  cpuTotalPct = R1 $cpuTotal.PercentProcessorTime
  cpuIdlePct = R1 $cpuTotal.PercentIdleTime
  cpuDpcPct = R1 $cpuTotal.PercentDPCTime
  cpuInterruptPct = R1 $cpuTotal.PercentInterruptTime
  cpuPerfPct = $perfAvg
  cores = $cores
  system = [pscustomobject][ordered]@{
    contextSwitches=[int]$sysPerf.ContextSwitchesPersec; sysCalls=[int]$sysPerf.SystemCallsPersec
    queueLen=[int]$sysPerf.ProcessorQueueLength; processes=[int]$sysPerf.Processes; threads=[int]$sysPerf.Threads
  }
  memoryPerf = [pscustomobject][ordered]@{
    availableMB=[int]$memPerf.AvailableMBytes
    committedGB=[math]::Round([double]$memPerf.CommittedBytes/1GB,2); commitLimitGB=[math]::Round([double]$memPerf.CommitLimit/1GB,2)
    committedPct=R1 $memPerf.PercentCommittedBytesInUse
    cacheMB=[math]::Round([double]$memPerf.CacheBytes/1MB,1)
    poolPagedMB=[math]::Round([double]$memPerf.PoolPagedBytes/1MB,1); poolNonpagedMB=[math]::Round([double]$memPerf.PoolNonpagedBytes/1MB,1)
    pagesPerSec=[int]$memPerf.PagesPersec; pageFaultsPerSec=[int]$memPerf.PageFaultsPersec
    pageReadsPerSec=[int]$memPerf.PageReadsPersec; pageWritesPerSec=[int]$memPerf.PageWritesPersec
    standbyMB=[math]::Round([double]$memPerf.StandbyCacheNormalPriorityBytes/1MB,1)
    modifiedMB=[math]::Round([double]$memPerf.ModifiedPageListBytes/1MB,1)
  }
  diskPerf = $diskPerf
  netPerf = $netPerf
  tcpStates = $tcpStates
  listeners = @($listeners)
  gpuEngines = $gpuEng
  batteryDyn = $battery
  processes = [pscustomobject][ordered]@{
    count=$procList.Count
    threadsTotal=($procList | Measure-Object threads -Sum).Sum
    handlesTotal=($procList | Measure-Object handles -Sum).Sum
    byCpu=@($procList | Sort-Object cpuPct -Descending | Select-Object -First 30)
    byMem=@($procList | Sort-Object memMB -Descending | Select-Object -First 30)
    byIo=@($procList | Sort-Object { $_.ioReadKBs + $_.ioWriteKBs } -Descending | Select-Object -First 15)
    all=@($procList | Sort-Object memMB -Descending | Select-Object -First 300)
  }
}
$out | ConvertTo-Json -Depth 5 -Compress
