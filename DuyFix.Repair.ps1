# DUYFIX-REPAIR: 2.0
# Windows/Office repair via documented Microsoft tools. Destructive actions require explicit consent.
param(
    [ValidateSet('Windows','Office')]
    [string]$Category = 'Windows'
)
$ErrorActionPreference = 'Stop'

function Test-DuyFixAdmin {
    $principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Confirm-DuyFix([string]$Message, [string]$Phrase) {
    Write-Host ''
    Write-Host $Message
    return ((Read-Host "Nhap $Phrase de tiep tuc") -ceq $Phrase)
}

function Invoke-DuyFixCommand([string]$Program, [string[]]$Arguments) {
    Write-Host ('> ' + [IO.Path]::GetFileName($Program) + ' ' + ($Arguments -join ' '))
    & $Program @Arguments
    $code = $LASTEXITCODE
    if ($code -ne 0) { throw ($Program + ' returned exit code ' + $code) }
}

function Wait-DuyFixMenu { [void](Read-Host 'Nhan Enter de quay lai') }

function Repair-WindowsTokens {
    Write-Host '1. Rebuild Windows activation tokens / Tao lai token kich hoat'
    Write-Host '[CANH BAO] Trang thai kich hoat Windows co the mat. Co the can nhap lai Product Key.'
    Write-Host '[CANH BAO] Can luu tru key hop le va sao luu du lieu truoc khi thuc hien.'
    $store = Join-Path $env:windir 'System32\spp\store\2.0'
    $tokens = Join-Path $store 'tokens.dat'
    if (-not (Test-Path -LiteralPath $tokens -PathType Leaf)) {
        Write-Host ('[NOT FOUND] ' + $tokens)
        return
    }
    if (-not (Confirm-DuyFix 'Doi ten tokens.dat, khoi dong lai sppsvc, sau do chay slmgr /rilc.' 'REBUILD TOKENS')) { return }

    $backupName = 'tokens.dat.duyfix.' + (Get-Date -Format 'yyyyMMddHHmmss') + '.bak'
    $serviceWasStopped = $false
    try {
        $svc = Get-Service -Name 'sppsvc' -ErrorAction Stop
        if ($svc.Status -ne 'Stopped') {
            Stop-Service -Name 'sppsvc' -Force -ErrorAction Stop
            (Get-Service 'sppsvc').WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
        }
        $serviceWasStopped = $true
        Rename-Item -LiteralPath $tokens -NewName $backupName -ErrorAction Stop
        Write-Host ('[BACKUP] ' + (Join-Path $store $backupName))
    }
    finally {
        if ($serviceWasStopped) {
            try { Start-Service -Name 'sppsvc' -ErrorAction Stop }
            catch { Write-Host ('[SERVICE] ' + $_.Exception.Message) }
        }
    }
    Invoke-DuyFixCommand -Program (Join-Path $env:windir 'System32\cscript.exe') -Arguments @(
        '//nologo', (Join-Path $env:windir 'System32\slmgr.vbs'), '/rilc'
    )
    Write-Host '[INFO] Can khoi dong lai may va kiem tra tinh trang kich hoat.'
    Write-Host '[INFO] Neu Windows yeu cau, cai lai Product Key hop le; DUYFIX khong tu xoa key.'
}

function Repair-Wmi {
    Write-Host '2. Repair WMI repository / Sua kho WMI'
    Write-Host '[CHECK] Dang kiem tra WMI repository bang lenh chinh thuc cua Windows.'
    $exe = Join-Path $env:windir 'System32\wbem\winmgmt.exe'
    & $exe /verifyrepository
    $initialCode = $LASTEXITCODE
    Write-Host ('[VERIFY EXIT CODE] ' + $initialCode)
    if ($initialCode -eq 0) {
        Write-Host '[INFO] Khong thuc hien rebuild neu lenh kiem tra chua bao loi.'
        return
    }
    Write-Host '[WARNING] Chi tiep tuc neu da xac minh WMI repository hu hong, khong phai loi provider hay phan mem.'
    if (-not (Confirm-DuyFix 'Thu salvagerepository truoc; khong xoa folder WMI bang tay.' 'REPAIR WMI')) { return }

    $backupDir = Join-Path $env:ProgramData 'DUYFIX\WMI-Backups'
    [void](New-Item -Path $backupDir -ItemType Directory -Force)
    $backupFile = Join-Path $backupDir ('repository-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.bak')
    & $exe /backup $backupFile
    $backupCode = $LASTEXITCODE
    Write-Host ('[WMI BACKUP EXIT CODE] ' + $backupCode)
    if ($backupCode -ne 0) {
        if (-not (Confirm-DuyFix 'Khong the sao luu WMI; viec sua chua co rui ro cao hon.' 'CONTINUE WITHOUT BACKUP')) { return }
    } else {
        Write-Host ('[BACKUP] ' + $backupFile)
    }
    & $exe /salvagerepository
    $salvageCode = $LASTEXITCODE
    Write-Host ('[SALVAGE EXIT CODE] ' + $salvageCode)
    & $exe /verifyrepository
    $verifyAgain = $LASTEXITCODE
    Write-Host ('[VERIFY AFTER SALVAGE] ' + $verifyAgain)
    if ($verifyAgain -eq 0) {
        Write-Host '[OK] WMI verification returned 0. Khong reset repository.'
        return
    }
    Write-Host '[RISK] WMI reset se dua repository ve trang thai he dieu hanh ban dau.'
    Write-Host '[RISK] Phan mem ben thu ba co the can cai lai WMI provider.'
    if (-not (Confirm-DuyFix 'Buoc cuoi: winmgmt /resetrepository. Chi chon khi chac chan WMI bi hong.' 'RESET WMI')) { return }
    & $exe /resetrepository
    $resetCode = $LASTEXITCODE
    Write-Host ('[RESET EXIT CODE] ' + $resetCode)
    & $exe /verifyrepository
    Write-Host ('[VERIFY AFTER RESET] ' + $LASTEXITCODE)
    Write-Host '[INFO] Can khoi dong lai va kiem tra phan mem su dung WMI.'
}

function Get-C2RRepairExe {
    $roots = @($env:ProgramFiles, [Environment]::GetFolderPath('ProgramFilesX86')) | Select-Object -Unique
    foreach ($root in $roots) {
        if (-not $root) { continue }
        $path = Join-Path $root 'Common Files\Microsoft Shared\ClickToRun\OfficeClickToRun.exe'
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    return $null
}

function Repair-OfficeInstallation {
    Write-Host '1. Sua Office - Quick Repair / Online Repair'
    Write-Host '1. Sua nhanh (Quick Repair) - tai nguyen co san tren may'
    Write-Host '2. Sua truc tuyen (Online Repair) - tai lai thanh phan tu Microsoft'
    Write-Host '0. Quay lai'
    $choice = Read-Host 'Lua chon'
    if ($choice -notin @('1','2')) { return }
    $exe = Get-C2RRepairExe
    if (-not $exe) {
        Write-Host '[INFO] Khong tim thay OfficeClickToRun.exe tren may.'
        Write-Host '[INFO] Mo Settings > Installed apps > Microsoft Office > Modify de chon Repair.'
        Start-Process 'ms-settings:appsfeatures'
        return
    }
    $regPath = 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
    $cfg = Get-ItemProperty -LiteralPath $regPath -ErrorAction SilentlyContinue
    $platform = if ($cfg.Platform -in @('x86','x64')) { $cfg.Platform } else { if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' } }
    $culture = if ([string]$cfg.ClientCulture -match '^[a-z]{2}-[a-z]{2}$') { [string]$cfg.ClientCulture } else { 'en-us' }
    $kind = if ($choice -eq '1') { 'QuickRepair' } else { 'FullRepair' }
    Write-Host ('[REPAIR TYPE] ' + $kind)
    Write-Host '[WARNING] Luu file va dong Word, Excel, Outlook, PowerPoint truoc khi chay.'
    if ($kind -eq 'FullRepair') { Write-Host '[WARNING] Can Internet; co the can dang nhap hoac kich hoat lai Office.' }
    if (-not (Confirm-DuyFix 'Bat dau trinh sua chua Click-to-Run cua Microsoft?' 'REPAIR OFFICE')) { return }
    $args = @('scenario=Repair', ('platform=' + $platform), ('culture=' + $culture), ('RepairType=' + $kind), 'DisplayLevel=True', 'forceappshutdown=False')
    $process = Start-Process -FilePath $exe -ArgumentList $args -Wait -PassThru -ErrorAction Stop
    Write-Host ('[OFFICE REPAIR PROCESS EXIT CODE] ' + $process.ExitCode)
    Write-Host '[INFO] Kiem tra ket qua cua trinh sua Office tren man hinh; ma thoat khong bao dam da sua thanh cong.'
}

function Repair-OfficeSpp {
    Write-Host '2. Dat lai dich vu ban quyen SPP'
    Write-Host '[INFO] Thao tac la khoi dong lai dich vu sppsvc va osppsvc (neu co).'
    Write-Host '[WARNING] Khong tu xoa tokens.dat hay Office product key.'
    Write-Host '[WARNING] Mot so may co the can kiem tra / kich hoat lai Office sau khi sua.'
    if (-not (Confirm-DuyFix 'Khoi dong lai nhung dich vu dang ton tai?' 'RESET SPP SERVICE')) { return }
    foreach ($name in @('osppsvc','sppsvc')) {
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($null -eq $svc) { Write-Host ('[SKIP] ' + $name + ' (khong ton tai)'); continue }
        Write-Host ('[SERVICE] ' + $name + ' current=' + $svc.Status)
        try {
            if ($svc.Status -ne 'Stopped') {
                Stop-Service -Name $name -Force -ErrorAction Stop
                (Get-Service -Name $name).WaitForStatus('Stopped', [TimeSpan]::FromSeconds(30))
            }
            Start-Service -Name $name -ErrorAction Stop
            Write-Host ('[SERVICE] ' + $name + ' => ' + (Get-Service -Name $name).Status)
        } catch {
            Write-Host ('[SERVICE ERROR] ' + $name + ': ' + $_.Exception.Message)
        }
    }
}

function Get-OfficeScriptPaths {
    $roots = @([Environment]::GetFolderPath('ProgramFilesX86'), $env:ProgramFiles) | Select-Object -Unique
    $paths = @(
        foreach ($root in $roots) {
            if (-not $root) { continue }
            $folder = Join-Path $root 'Microsoft Office'
            if (Test-Path -LiteralPath $folder -PathType Container) {
                Get-ChildItem -LiteralPath $folder -Recurse -File -Filter 'OSPP.VBS' -ErrorAction SilentlyContinue |
                    ForEach-Object { $_.FullName }
            }
        }
    )
    return @($paths | Select-Object -Unique)
}

function Remove-OfficeProductKeys {
    Write-Host '[OFFICE LICENSE] Dang go Product Key Office da cai theo OSPP.'
    foreach ($script in (Get-OfficeScriptPaths)) {
        $text = (& "$env:windir\System32\cscript.exe" //nologo $script /dstatus 2>&1 | Out-String)
        $sections = [regex]::Split($text, '(?im)(?=^[ \t]*SKU ID:[ \t]*)')
        foreach ($part in $sections) {
            $name = [regex]::Match($part, '(?im)^[ \t]*LICENSE NAME:[ \t]*(.+)$').Groups[1].Value.Trim()
            if (-not $name -or $name -match '(?i)(Visio|Project)') { continue }
            $lastFive = [regex]::Match($part, '(?im)^[ \t]*Last 5 characters of installed product key:[ \t]*([A-Z0-9]{5})').Groups[1].Value
            if (-not $lastFive) { continue }
            Write-Host ('[UNINSTALL KEY] ' + $name + ' *****' + $lastFive)
            & "$env:windir\System32\cscript.exe" //nologo $script ('/unpkey:' + $lastFive)
            Write-Host ('[OSPP EXIT CODE] ' + $LASTEXITCODE)
        }
    }
}

function Get-OfficialOfficeScrubTool {
    # Microsoft Get Help command-line package. Do not replace with third-party EXEs.
    $working = Join-Path $env:TEMP ('DUYFIX-OfficeScrub-' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -Path $working -ItemType Directory -Force)
    $archive = Join-Path $working 'GetHelp.zip'
    $extract = Join-Path $working 'tool'
    try {
        Write-Host '[DOWNLOAD] Microsoft Get Help command-line files'
        Invoke-WebRequest -Uri 'https://aka.ms/SaRA_EnterpriseVersionFiles' -OutFile $archive -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop
        Expand-Archive -LiteralPath $archive -DestinationPath $extract -Force -ErrorAction Stop
        $exe = Get-ChildItem -LiteralPath $extract -Filter 'GetHelpCmd.exe' -File -Recurse -ErrorAction Stop | Select-Object -First 1
        if (-not $exe) { throw 'Microsoft package did not contain GetHelpCmd.exe.' }
        $signature = Get-AuthenticodeSignature -LiteralPath $exe.FullName
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?i)Microsoft') {
            throw 'Microsoft GetHelpCmd.exe signature could not be verified.'
        }
        return [pscustomobject]@{ Exe = $exe.FullName; TemporaryDirectory = $working }
    } catch {
        Remove-Item -LiteralPath $working -Recurse -Force -ErrorAction SilentlyContinue
        throw
    }
}

function Remove-StoreOffice {
    Write-Host '[MICROSOFT STORE] Dang kiem tra Microsoft.Office.Desktop.'
    $apps = @(Get-AppxPackage -AllUsers -Name 'Microsoft.Office.Desktop' -ErrorAction SilentlyContinue)
    foreach ($app in $apps) {
        Write-Host ('[REMOVE STORE PACKAGE] ' + $app.PackageFullName)
        Remove-AppxPackage -Package $app.PackageFullName -AllUsers -ErrorAction Stop
    }
    $provisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop |
        Where-Object { $_.DisplayName -eq 'Microsoft.Office.Desktop' })
    foreach ($entry in $provisioned) {
        Write-Host ('[REMOVE STORE PROVISIONED] ' + $entry.PackageName)
        Remove-AppxProvisionedPackage -Online -PackageName $entry.PackageName -ErrorAction Stop | Out-Null
    }
    Write-Host ('[STORE OFFICE REMAINING] ' + @(Get-AppxPackage -AllUsers -Name 'Microsoft.Office.Desktop' -ErrorAction SilentlyContinue).Count)
}

function Uninstall-OfficeFull {
    Write-Host '3. Go Office hoan toan (Click-to-Run/MSI, Microsoft Store, Office keys)'
    Write-Host '[WARNING] Giai phap Microsoft OfficeScrubScenario voi -OfficeVersion All.'
    Write-Host '[WARNING] Co the go ca Visio/Project da cai trong bo Office, va mat trang thai kich hoat.'
    Write-Host '[WARNING] Luu tai lieu, dong Office, sao luu key/giay phep hop le truoc khi go.'
    Write-Host '[WARNING] Office Store se duoc go cho cac tai khoan tren may.'
    if (-not (Confirm-DuyFix 'Xac nhan go Office tren may nay?' 'REMOVE OFFICE')) { return }

    # Make sure the official Microsoft tool is ready before removing any license.
    $tool = $null
    try {
        $tool = Get-OfficialOfficeScrubTool
        if (-not (Confirm-DuyFix 'Ban co muon xoa cac Product Key Office da cai truoc khi go Office?' 'DELETE OFFICE KEYS')) {
            Write-Host '[CANCEL] Chua thay doi Office hoac product keys.'
            return
        }
        Remove-OfficeProductKeys
        Write-Host '[OFFICE UNINSTALL] Microsoft Get Help - OfficeScrubScenario'
        $proc = Start-Process -FilePath $tool.Exe -ArgumentList @('-S','OfficeScrubScenario','-AcceptEula','-OfficeVersion','All') -Wait -PassThru -ErrorAction Stop
        Write-Host ('[OFFICE SCRUB EXIT CODE] ' + $proc.ExitCode)
        if ($proc.ExitCode -ne 0) {
            Write-Host '[WARNING] Microsoft scrub returned non-zero exit code. Store component was not removed.'
            return
        }
        Remove-StoreOffice
        Write-Host '[DONE] Da chay Microsoft Office Scrub va quet Office Store.'
        Write-Host '[INFO] Khoi dong lai may va kiem tra Office co con trong Installed Apps hay khong.'
    } finally {
        if ($tool -and $tool.TemporaryDirectory) {
            Remove-Item -LiteralPath $tool.TemporaryDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Show-WindowsRepair {
    while ($true) {
        Write-Host ''
        Write-Host '=============== WINDOWS REPAIR ==============='
        Write-Host '1. Tao lai token kich hoat Windows (Rebuild Windows activation tokens)'
        Write-Host '2. Sua kho WMI (Repair WMI repository)'
        Write-Host '0. Quay lai'
        $choice = Read-Host 'Chon muc'
        try {
            switch ($choice) {
                '1' { Repair-WindowsTokens }
                '2' { Repair-Wmi }
                '0' { return }
                default { Write-Host 'Lua chon khong hop le.'; continue }
            }
        } catch { Write-Host ('[ERROR] ' + $_.Exception.Message) }
        Wait-DuyFixMenu
    }
}

function Show-OfficeRepair {
    while ($true) {
        Write-Host ''
        Write-Host '=============== OFFICE REPAIR ================'
        Write-Host '1. Sua Office (Sua nhanh / Sua truc tuyen)'
        Write-Host '2. Dat lai dich vu ban quyen (SPP)'
        Write-Host '3. Go Office (Click-to-Run, Microsoft Store, Office license)'
        Write-Host '0. Quay lai'
        $choice = Read-Host 'Chon muc'
        try {
            switch ($choice) {
                '1' { Repair-OfficeInstallation }
                '2' { Repair-OfficeSpp }
                '3' { Uninstall-OfficeFull }
                '0' { return }
                default { Write-Host 'Lua chon khong hop le.'; continue }
            }
        } catch { Write-Host ('[ERROR] ' + $_.Exception.Message) }
        Wait-DuyFixMenu
    }
}

try {
    if (-not (Test-DuyFixAdmin)) {
        Write-Host '[ERROR] Can chay CMD/PowerShell bang quyen Administrator.'
        return
    }
    if ($Category -eq 'Windows') { Show-WindowsRepair } else { Show-OfficeRepair }
} catch {
    Write-Host ('[ERROR] ' + $_.Exception.Message)
}
