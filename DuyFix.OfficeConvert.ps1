# DUYFIX-OFFICE-CONVERT: 1.1.0
# Replace an eligible Office Click-to-Run suite using the official ODT.
# No activation bypass. Existing Office is replaced only after explicit confirmations.
param([switch]$DryRun)

$ErrorActionPreference = 'Stop'

$Targets = @(
    [pscustomobject]@{ Number='1'; Name='Office LTSC Professional Plus 2021 Volume'; Id='ProPlus2021Volume'; Channel='PerpetualVL2021'; Kind='Volume' },
    [pscustomobject]@{ Number='2'; Name='Office Home & Business 2024 Retail'; Id='HomeBusiness2024Retail'; Channel='Current'; Kind='Retail' },
    [pscustomobject]@{ Number='3'; Name='Office LTSC Professional Plus 2024 Volume'; Id='ProPlus2024Volume'; Channel='PerpetualVL2024'; Kind='Volume' },
    [pscustomobject]@{ Number='4'; Name='Office Professional Plus 2024 Retail (license required)'; Id='ProPlus2024Retail'; Channel='Current'; Kind='Retail' }
)

# A deliberately conservative allowlist for an existing single C2R suite.
# Mixed installations, Microsoft 365 subscriptions, Visio/Project and unknown
# product identifiers must not be removed or altered by this workflow.
$SupportedSources = @(
    'ProPlus2021Retail', 'ProPlus2021Volume',
    'Professional2021Retail', 'HomeBusiness2021Retail', 'HomeStudent2021Retail',
    'ProPlus2024Volume', 'Standard2024Volume', 'Standard2021Volume',
    'HomeBusiness2024Retail', 'Home2024Retail', 'Professional2024Retail', 'ProPlus2024Retail'
)

function Get-OfficeC2RState {
    $path = 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
    $config = Get-ItemProperty -Path $path -ErrorAction SilentlyContinue
    if ($null -eq $config) {
        throw 'Khong tim thay Office Click-to-Run. Khong thuc hien chuyen doi.'
    }

    $ids = @(([string]$config.ProductReleaseIds -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if ($ids.Count -ne 1) {
        Write-Host ('[INFO] Office product IDs: ' + ($ids -join ', '))
        throw 'Chi ho tro dung 1 bo Office Click-to-Run. Co nhieu SKU: dung lai de bao ve Project/Visio/Microsoft 365.'
    }
    $current = [string]$ids[0]
    if ($current -cnotin $SupportedSources) {
        throw ('Office hien tai khong nam trong danh sach chuyen doi an toan: ' + $current)
    }

    $platform = [string]$config.Platform
    $bits = if ($platform -match '(?i)x64|64') { '64' } elseif ($platform -match '(?i)x86|32') { '32' } else { $null }
    if (-not $bits) { throw 'Khong xac dinh duoc kien truc Office (32/64-bit).' }

    $language = [string]$config.ClientCulture
    if ($language -notmatch '^[a-zA-Z]{2,3}-[a-zA-Z]{2,4}$') {
        throw 'Khong xac dinh duoc ngon ngu Office. Khong tu thay bang en-us.'
    }

    return [pscustomobject]@{
        Id = $current
        Bits = $bits
        Language = $language.ToLowerInvariant()
        Version = [string]$config.VersionToReport
    }
}

function New-OfficeOdtXml {
    param([object]$Current, [object]$Target)
    # Build XML with DOM rather than interpolating untrusted registry strings.
    $xml = New-Object System.Xml.XmlDocument
    $declaration = $xml.CreateXmlDeclaration('1.0', 'utf-8', $null)
    [void]$xml.AppendChild($declaration)
    $root = $xml.CreateElement('Configuration')
    [void]$xml.AppendChild($root)

    # Only remove the one identified Office suite, NOT Project/Visio or all Office.
    $remove = $xml.CreateElement('Remove')
    $remove.SetAttribute('All','FALSE')
    $removeProduct = $xml.CreateElement('Product')
    $removeProduct.SetAttribute('ID', $Current.Id)
    [void]$remove.AppendChild($removeProduct)
    [void]$root.AppendChild($remove)

    $add = $xml.CreateElement('Add')
    $add.SetAttribute('OfficeClientEdition', $Current.Bits)
    $add.SetAttribute('Channel', $Target.Channel)
    $product = $xml.CreateElement('Product')
    $product.SetAttribute('ID', $Target.Id)
    $lang = $xml.CreateElement('Language')
    $lang.SetAttribute('ID', $Current.Language)
    [void]$product.AppendChild($lang)
    [void]$add.AppendChild($product)
    [void]$root.AppendChild($add)

    $display = $xml.CreateElement('Display')
    $display.SetAttribute('Level','Full')
    $display.SetAttribute('AcceptEULA','FALSE')
    [void]$root.AppendChild($display)

    return $xml
}

function Find-OfficeDeploymentTool {
    $paths = @(
        $env:DUYFIX_ODT,
        (Join-Path $env:USERPROFILE 'Downloads\ODT\setup.exe'),
        (Join-Path $env:USERPROFILE 'Downloads\OfficeDeploymentTool\setup.exe')
    )
    foreach ($candidate in $paths) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

function Test-OfficeDeploymentTool([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw 'Khong tim thay setup.exe cua Microsoft Office Deployment Tool.'
    }
    if ([IO.Path]::GetFileName($Path) -ine 'setup.exe') {
        throw 'Chon dung setup.exe da giai nen tu Office Deployment Tool.'
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($signature.Status -ne 'Valid' -or $null -eq $signature.SignerCertificate -or
        $signature.SignerCertificate.Subject -notmatch '(?i)Microsoft Corporation') {
        throw 'Chu ky so setup.exe khong hop le hoac khong phai Microsoft Corporation.'
    }
}

function Assert-OfficeClosed {
    $names = @('WINWORD','EXCEL','POWERPNT','OUTLOOK','MSACCESS','ONENOTE','MSPUB')
    $running = @(Get-Process -Name $names -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
        Write-Host ('[BLOCK] Dong Office dang chay: ' + (($running | Select-Object -ExpandProperty ProcessName -Unique) -join ', '))
        throw 'Khong tu dong dong hoac kill ung dung Office cua khach.'
    }
}

function Invoke-OfficeChange {
    Write-Host ''
    Write-Host 'DUYFIX | CHANGE OFFICE VOLUME - RETAIL' -ForegroundColor Cyan
    Write-Host '--------------------------------------'
    $state = Get-OfficeC2RState
    Write-Host ('Current: ' + $state.Id + ' | ' + $state.Bits + '-bit | ' + $state.Language)
    Write-Host ''
    foreach ($t in $Targets) {
        Write-Host ('[{0}] {1}' -f $t.Number, $t.Name)
    }
    Write-Host '[0] Cancel'
    $selection = (Read-Host 'Select target').Trim()
    if ($selection -eq '0' -or $selection -eq '') { return }
    $target = @($Targets | Where-Object { $_.Number -eq $selection })
    if ($target.Count -ne 1) { Write-Host '[CANCEL] Invalid selection.'; return }
    $chosen = $target[0]

    if ($state.Id -eq $chosen.Id) {
        Write-Host '[SKIP] Da dung phien ban Office duoc chon.'
        return
    }
    $config = New-OfficeOdtXml -Current $state -Target $chosen
    Write-Host ''
    Write-Host ('From: ' + $state.Id)
    Write-Host ('To:   ' + $chosen.Id + ' | ' + $chosen.Channel)
    Write-Host ('Architecture: ' + $state.Bits + '-bit | Language: ' + $state.Language)
    Write-Host '[WARNING] Chuyen bo Office se go bo bo cu; co the mat kich hoat va can cai lai.'
    Write-Host '[WARNING] Sao luu tai lieu, Outlook PST va thong tin license truoc khi tiep tuc.'
    if ($chosen.Kind -eq 'Volume') {
        Write-Host '[LICENSE] Chi dung neu khach co quyen su dung Office LTSC Volume (MAK/KMS hop le).'
    } else {
        Write-Host '[LICENSE] Retail can key/tai khoan Microsoft co quyen su dung phien ban duoc chon.'
        if ($chosen.Id -eq 'ProPlus2024Retail') {
            Write-Host '[NOTE] ProPlus2024Retail la ODT Product ID, KHONG dam bao co license Retail ban le.'
            Write-Host '[NOTE] Kiem tra dung SKU/quyen su dung truoc khi thay Office cu.'
        }
    }
    Write-Host ''
    Write-Host '[ODT CONFIGURATION PREVIEW]'
    Write-Host $config.OuterXml
    Write-Host ''
    Write-Host '1. Review only (no changes)'
    Write-Host '2. Apply using Microsoft Office Deployment Tool'
    Write-Host '0. Cancel'
    $action = (Read-Host 'Action').Trim()
    if ($action -ne '2' -or $DryRun) {
        if ($DryRun -and $action -eq '2') { Write-Host '[DRY RUN] Khong thuc thi cai dat.' }
        return
    }

    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Mo CMD voi quyen Administrator truoc khi chuyen Office.'
    }
    Assert-OfficeClosed

    $odt = Find-OfficeDeploymentTool
    if (-not $odt) {
        Write-Host '[NEED] Tai Microsoft Office Deployment Tool tu Microsoft:'
        Write-Host 'https://www.microsoft.com/en-us/download/details.aspx?id=49117'
        $odt = (Read-Host 'Nhap duong dan ODT setup.exe (0 de huy)').Trim().Trim('"')
        if ($odt -eq '0' -or -not $odt) { return }
    }
    Test-OfficeDeploymentTool -Path $odt

    if ((Read-Host 'Xac nhan da co license DUNG cho phien ban dich? Nhap YES') -cne 'YES') {
        Write-Host '[CANCEL] Khong thay doi Office.'
        return
    }
    if ((Read-Host 'Go dung SKU Office cu va cai ban moi? Nhap CONVERT') -cne 'CONVERT') {
        Write-Host '[CANCEL] Khong thay doi Office.'
        return
    }

    $directory = Join-Path $env:TEMP ('DUYFIX-OfficeConvert-' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -Path $directory -ItemType Directory -Force -ErrorAction Stop)
    try {
        $xmlPath = Join-Path $directory 'office-convert.xml'
        $sourcePath = Join-Path $directory 'office-files'
        [void](New-Item -Path $sourcePath -ItemType Directory -Force -ErrorAction Stop)
        # Stage the complete destination installation before removing Office.
        # This prevents a failed CDN download from removing the existing suite.
        $addNode = $config.SelectSingleNode('/Configuration/Add')
        $addNode.SetAttribute('SourcePath', $sourcePath)
        $config.Save($xmlPath)
        Write-Host '[ODT] Dang tai Office dich truoc (chua thay doi Office cu)...'
        & $odt /download $xmlPath
        $downloadExit = $LASTEXITCODE
        if ($downloadExit -ne 0) {
            throw ('Tai bo cai Office that bai (ODT exit ' + $downloadExit + '). Office cu duoc giu nguyen.')
        }
        $downloaded = @(Get-ChildItem -LiteralPath $sourcePath -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($downloaded.Count -eq 0) {
            throw 'Khong xac nhan duoc file Office da tai. Dung lai, Office cu duoc giu nguyen.'
        }
        Write-Host '[OK] Da tai bo cai Office dich. Dang thay bo Office theo xac nhan...'
        & $odt /configure $xmlPath
        $code = $LASTEXITCODE
        if ($code -ne 0) {
            Write-Host ('[ERROR] ODT exit code: ' + $code)
            Write-Host 'Kiem tra Office Click-to-Run logs, khong tu xoa key hoac registry.'
            return
        }
        $after = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
        $newIds = @(([string]$after.ProductReleaseIds -split ',') | ForEach-Object { $_.Trim() })
        if ($newIds -contains $chosen.Id) {
            Write-Host ('[OK] Office product: ' + $chosen.Id)
            Write-Host '[INFO] Chuyen SKU xong; kiem tra va kich hoat bang license hop le.'
        } else {
            Write-Host '[CHECK] ODT ket thuc nhung chua xac minh duoc SKU dich.'
            Write-Host 'Khong bao thanh cong khi Office chua chuyen sang Product ID da chon.'
        }
    } finally {
        if (Test-Path -LiteralPath $directory) {
            Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

try {
    Invoke-OfficeChange
} catch {
    Write-Host ('[ERROR] ' + $_.Exception.Message) -ForegroundColor Red
}
