# DUYFIX-PHONE: 2.3.2
# Windows (Retail/OEM/MAK) and Office phone activation with a licensed key.
# A user-supplied key is installed only with confirmation. The PC's own firmware
# OEM key may be installed automatically when it matches the Windows edition.
# Keep console text ASCII: East Asian consoles cannot render Vietnamese diacritics.
param(
    [ValidateSet('Windows','Office')]
    [string]$Product = 'Windows'
)

$ErrorActionPreference = 'Stop'
$ApiUrl = 'https://tritran.pitvncommunity.com/api/cid'
# PITVN API keys in order of use, for both Windows and Office. When one is used up
# or rejected, the next is tried automatically. Add key 2 on its own line below.
$ApiKeys = @(
    'pk_sH7CrNn75rbMwAccW9rLIb6CEhvLY1LfYFzW3wMb_kw'
)
$WindowsAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'
$ProductKeyPattern = '^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$'
# Microsoft setup default keys (Pro, Home, Home SL, Education, Enterprise).
# They only activate online through an existing digital license, never by phone.
$GenericKeyLastFive = @('3V66T','8HVX7','6F4BT','7CFBY','8HV2C')

function Test-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Cscript {
    param([string]$Path, [string[]]$Arguments)
    $out = (& "$env:windir\System32\cscript.exe" //nologo $Path @Arguments 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0) {
        throw ('Windows Script Host error (exit ' + $LASTEXITCODE + '): ' + $out.Trim())
    }
    return $out
}

function Convert-ValidIid([string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    if ($Value -notmatch '^[0-9 \-]+$') { return $null }
    $digits = $Value -replace '[ \-]', ''
    if ($digits.Length -lt 45 -or $digits.Length -gt 90) { return $null }
    return $digits
}

function Get-IidFromText {
    param([string]$Text, [switch]$AnyLabel)
    # -AnyLabel accepts localized labels: any line that ends with a 45-90 digit ID.
    $label = if ($AnyLabel) { '^.*?' } else { '^[ \t]*Installation[ \t]+ID[ \t]*:[ \t]*' }
    # Wrap the FINAL pipeline in @(...). Without this, one matching IID is
    # returned as a scalar string, and indexing [0] selects just one digit.
    $candidates = @(
        foreach ($line in ($Text -split '\r?\n')) {
            $m = [regex]::Match($line, ($label + '([0-9][0-9 \-]*)[ \t]*$'), 'IgnoreCase')
            if ($m.Success) {
                $candidate = Convert-ValidIid $m.Groups[1].Value
                if ($candidate) { $candidate }
            }
        }
    )
    $ids = @($candidates | Select-Object -Unique)
    if ($ids.Count -ne 1) {
        throw 'Khong doc duoc duy nhat mot Installation ID. Vui long kiem tra kich hoat thu cong.'
    }
    $iid = [string]$ids[0]
    if ($iid -notmatch '^[0-9]{45,90}$') {
        throw 'Installation ID khong hop le. Khong gui yeu cau CID.'
    }
    return $iid
}

function Get-OfficeIidForLicense {
    param(
        [string]$Text,
        [string]$LicenseName
    )

    # Office /dinstid may report several products:
    # Installation ID for: Office 21, Example_Retail edition: 0123...
    # Installation ID for: Office 21, Example_Grace edition: 4567...
    # Match the license selected from /dstatus; never use the first IID by default.
    $lines = @(($Text -replace '\r\n?', [string][char]10) -split '\n')
    $entries = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $m = [regex]::Match(
            $lines[$i],
            '^[ \t]*Installation[ \t]+ID[ \t]+for[ \t]*:[ \t]*(.+?)[ \t]*:[ \t]*([0-9][0-9 \-]*)[ \t]*$',
            [Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
        if (-not $m.Success) { continue }

        $name = ($m.Groups[1].Value -replace '\s+', ' ').Trim()
        $digits = $m.Groups[2].Value -replace '[^0-9]', ''

        # Long IDs can wrap onto a following digit-only line.
        while (($i + 1) -lt $lines.Count -and
               $lines[$i + 1] -match '^[ \t]*[0-9][0-9 \-]*[ \t]*$') {
            $digits += ($lines[$i + 1] -replace '[^0-9]', '')
            $i++
        }

        if ($digits.Length -ge 45 -and $digits.Length -le 90) {
            $entries += [pscustomobject]@{ Name = $name; Iid = $digits }
        }
    }

    if ($entries.Count -eq 0) {
        # Older Office versions may show the original single "Installation ID:" form.
        return Get-IidFromText -Text $Text
    }

    $expected = ($LicenseName -replace '\s+', ' ').Trim()
    $matching = @($entries | Where-Object { $_.Name -ieq $expected } |
        Select-Object -ExpandProperty Iid -Unique)

    if ($matching.Count -eq 1) {
        return [string]$matching[0]
    }

    Write-Host ('Selected Office license: ' + $LicenseName)
    Write-Host 'Office license names returned by /dinstid:'
    foreach ($entry in $entries) {
        Write-Host (' - ' + $entry.Name)
    }
    # This is a selection issue, not a Microsoft error code.
    throw 'Cannot match exactly one Installation ID to the selected Office license.'
}

function Get-ConfirmationId([string]$Iid) {
    Write-Host ''
    Write-Host '1. Lay CID qua PITVN API'
    Write-Host '2. Nhap CID da duoc cap hop le'
    Write-Host '0. Quay lai'
    $choice = Read-Host 'Chon'
    if ($choice -eq '0') { throw 'Da huy yeu cau.' }

    if ($choice -eq '1') {
        if ((Read-Host 'Gui IID may nay den PITVN? Nhap YES') -cne 'YES') {
            throw 'Da huy gui IID.'
        }
        # Optionally load the API credential from the current process environment.
        # The real key must never be committed into public source control.
        $token = $env:DUYFIX_PITVN_API_KEY
        $secret = $null
        $cred = $null
        if ([string]::IsNullOrWhiteSpace($token)) {
            $secret = Read-Host 'PITVN API Key (an)' -AsSecureString
            if ($secret.Length -lt 8) { throw 'API Key khong hop le.' }
            $cred = [pscredential]::new('pitvn', $secret)
            $token = $cred.GetNetworkCredential().Password
        }
        try {
            $body = @{ iid = $Iid } | ConvertTo-Json -Compress
            try {
                $reply = Invoke-RestMethod -Uri $ApiUrl -Method Post -ContentType 'application/json' -Body $body -Headers @{ Authorization = ('Bearer ' + $token) } -MaximumRedirection 0 -TimeoutSec 45 -ErrorAction Stop
            } catch {
                $response = $_.Exception.Response
                if ($null -ne $response) {
                    $status = [int]$response.StatusCode
                    throw ('PITVN API tra ve HTTP ' + $status + '. Kiem tra API Key, quyen truy cap hoac han muc.')
                }
                throw 'Khong the goi PITVN API (mang, TLS hoac timeout).'
            }
            if ($null -eq $reply -or $null -eq $reply.cid) { throw 'PITVN khong tra ve truong cid.' }
            $rawCid = [string]$reply.cid
        } finally {
            $token = $null
            $cred = $null
            $secret = $null
        }
    } elseif ($choice -eq '2') {
        $rawCid = Read-Host 'Nhap Confirmation ID'
    } else {
        throw 'Lua chon khong hop le.'
    }

    if ($rawCid -notmatch '^[0-9 \-]+$') {
        throw 'Confirmation ID khong phai chuoi so hop le.'
    }
    $cid = $rawCid -replace '[ \-]', ''
    if ($cid.Length -notin @(48,54)) {
        throw 'Confirmation ID phai co 48 hoac 54 chu so.'
    }
    return $cid
}

function Confirm-Activation {
    if ((Read-Host 'Nap CID cho giay phep hien tai? Nhap APPLY') -cne 'APPLY') {
        throw 'Da huy nap CID. Khong thay doi giay phep.'
    }
}

function Show-ActivationBanner([string]$Name) {
    $script:ActivationName = $Name
    $script:ActivationStage = 'Khoi dong'
    Write-Host ''
    Write-Host ('DUYFIX | ' + $Name) -ForegroundColor Cyan
    Write-Host ('-' * 34) -ForegroundColor DarkGray
}

function Write-ActivationStage {
    param([int]$Step, [int]$Total, [string]$Message)
    # One compact status line per workflow step; no duplicate percentages/bars.
    $script:ActivationStage = ('{0}/{1} - {2}' -f $Step,$Total,$Message)
    Write-Host ('[{0}/{1}] {2}' -f $Step,$Total,$Message)
}

function Start-WindowsActivationServices {
    $items = @(
        @{ Name='Winmgmt'; Mode='demand' },
        @{ Name='LicenseManager'; Mode='auto' },
        @{ Name='wuauserv'; Mode='auto' }
    )
    foreach ($item in $items) {
        # Retain the documented startup modes but suppress NET HELPMSG 2182 noise.
        $response = & sc.exe config $item.Name start= $item.Mode 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw (('sc config {0}: ' -f $item.Name) + ($response | Out-String).Trim())
        }
        $service = Get-Service -Name $item.Name -ErrorAction Stop
        if ($service.Status -ne 'Running') {
            $response = & net.exe start $item.Name 2>&1
            $service = Get-Service -Name $item.Name -ErrorAction Stop
            if ($service.Status -ne 'Running') {
                throw (('net start {0}: ' -f $item.Name) + ($response | Out-String).Trim())
            }
        }
    }
    Write-Host '[OK] Winmgmt / LicenseManager / wuauserv'
}

function Get-CidServerMessage {
    param([string]$ResponseText, [string]$Iid, [string]$Token)

    if ([string]::IsNullOrWhiteSpace($ResponseText)) { return $null }
    $message = $null
    try {
        $parsed = ConvertFrom-Json -InputObject $ResponseText -ErrorAction Stop
        foreach ($name in @('message','detail','error_description','error','reason','title')) {
            if ($null -eq $parsed -or $null -eq $parsed.PSObject) { continue }
            $field = $parsed.PSObject.Properties[$name]
            if ($null -eq $field -or $null -eq $field.Value) { continue }
            if ($field.Value -is [string] -and $field.Value.Trim()) {
                $message = [string]$field.Value
                break
            }
            $subMessage = $field.Value.PSObject.Properties['message']
            if ($null -ne $subMessage -and $subMessage.Value -is [string] -and $subMessage.Value.Trim()) {
                $message = [string]$subMessage.Value
                break
            }
        }
    } catch {
        # Non-JSON responses are common for gateways.
    }

    if (-not $message) {
        $plain = $ResponseText.Trim()
        if ($plain -match '^[^<{][^\r\n]{1,300}$') { $message = $plain }
    }
    if (-not $message) { return $null }

    if ($Token) { $message = $message.Replace($Token, '[REDACTED]') }
    if ($Iid) { $message = $message.Replace($Iid, '[IID]') }
    $message = $message -replace '(?i)pk_[A-Za-z0-9_-]+', '[REDACTED]'
    $message = $message -replace '(?i)https?://[^\s"<>]+', '[URL]'
    $message = $message -replace '(?<!\d)[0-9]{45,90}(?!\d)', '[IID]'
    $message = $message -replace '[\x00-\x1F]+', ' '
    if ($message.Length -gt 250) { $message = $message.Substring(0,250) }
    return $message.Trim()
}

function Test-ApiKeyUnavailable([object]$Code, [string]$Message) {
    # True only when this API key is used up or rejected. Problems with the IID
    # itself (e.g. "Exceeded IID") must not spend a request on the next key.
    if ($Code -in @(401, 402, 403, 429)) { return $true }
    $patterns = @(
        'quota|credit|balance|insufficient|rate.?limit|daily.?limit|too many requests'
        'limit (was |has been )?(reached|exceeded)'
        '(api.?key|token).{0,30}(expired|invalid|revoked|disabled|exhausted)'
        '(expired|invalid|revoked|disabled).{0,20}(api.?key|token)'
        'h\u1EBFt (l\u01B0\u1EE3t|h\u1EA1n)|het (luot|han)'
    )
    return ($Message -match ('(?i)(' + ($patterns -join '|') + ')'))
}

function Invoke-CidApi([string]$Iid, [string]$ApiKey) {
    # One request with one key. Cid is $null on failure.
    $result = [pscustomobject]@{ Cid = $null; Code = $null; Message = $null }
    $rawBody = $null
    try {
        $body = @{ iid = $Iid } | ConvertTo-Json -Compress
        $headers = @{ Authorization = ('Bearer ' + $ApiKey) }
        $reply = Invoke-RestMethod -Uri $ApiUrl -Method Post -Headers $headers -ContentType 'application/json' -Body $body -TimeoutSec 45 -ErrorAction Stop
        $result.Code = 200
        $cid = [string]$reply.cid
        if ($cid -match '^(?:[0-9]{48}|[0-9]{54})$') {
            $result.Cid = $cid
            return $result
        }
        # Some gateways report an exhausted key as HTTP 200 with an error body.
        $rawBody = if ($reply -is [string]) { $reply } else { $reply | ConvertTo-Json -Compress -Depth 4 }
    } catch {
        $failure = $_
        $response = $failure.Exception.Response
        if ($null -eq $response) {
            $result.Message = $failure.Exception.Message
            return $result
        }
        try { $result.Code = [int]$response.StatusCode } catch { }
        # PowerShell has normally consumed the stream already and kept the body here.
        if ($failure.ErrorDetails) { $rawBody = [string]$failure.ErrorDetails.Message }
        if (-not $rawBody) {
            try {
                $reader = New-Object System.IO.StreamReader($response.GetResponseStream())
                try { $rawBody = $reader.ReadToEnd() } finally { $reader.Dispose() }
            } catch {
                # Diagnostic parsing must not hide the original HTTP failure.
            }
        }
    }
    $result.Message = Get-CidServerMessage -ResponseText $rawBody -Iid $Iid -Token $ApiKey
    return $result
}

function Request-PhoneCID([string]$Iid, [int]$Step = 3, [int]$Total = 4) {
    # Block truncated IIDs before any HTTP request; preserve leading zeros.
    if ($Iid -notmatch '^[0-9]{45,90}$') {
        Write-Host ('IID length: ' + $Iid.Length + ' digits')
        throw 'Installation ID is invalid. No CID request was sent.'
    }
    Write-ActivationStage -Step $Step -Total $Total -Message 'Dang chuan bi yeu cau CID'
    Write-Host 'API Key: ****'
    Write-Host '       Dang cho he thong tra CID...'

    $keys = @($ApiKeys | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    for ($i = 0; $i -lt $keys.Count; $i++) {
        $result = Invoke-CidApi -Iid $Iid -ApiKey $keys[$i]
        if ($result.Cid) {
            Write-Host '[OK] CID da nhan va kiem tra dinh dang'
            return $result.Cid
        }

        if ($null -eq $result.Code) { throw ('Khong ket noi duoc may chu CID: ' + $result.Message) }
        $detail = if ($result.Message) { $result.Message } else { 'No readable error detail returned.' }
        Write-Host ('[HTTP] ' + $result.Code)
        Write-Host ('[SERVER RESPONSE] ' + $detail)
        if (-not (Test-ApiKeyUnavailable -Code $result.Code -Message $result.Message)) {
            # The next key would fail the same way; do not spend its quota.
            throw 'May chu khong tra ve CID hop le.'
        }
        if ($i + 1 -lt $keys.Count) {
            Write-Host ('[API] Key {0} het luot hoac bi tu choi; chuyen sang key {1}...' -f ($i + 1), ($i + 2)) -ForegroundColor Yellow
        }
    }
    $hint = if ($result.Code -eq 429) { ' HTTP 429: het luot hoac goi qua nhanh; thu lai sau hoac them key.' } else { '' }
    throw ('Da het API Key kha dung (' + $keys.Count + ' key).' + $hint)
}

function Get-WindowsKeyChannel([string]$Description) {
    # Channel tokens in the license description are not localized by Windows.
    if ($Description -match '(?i)KMS') { return $null }
    if ($Description -match '(?i)VOLUME_MAK') { return 'MAK' }
    if ($Description -match '(?i)OEM_DM') { return 'OEM_DM' }
    if ($Description -match '(?i)OEM') { return 'OEM' }
    if ($Description -match '(?i)RETAIL') { return 'Retail' }
    return $null
}

function Get-WindowsActivationProducts {
    # Server-side WMI filtering avoids loading unrelated license records.
    $query = "ApplicationID = '$WindowsAppId' AND PartialProductKey IS NOT NULL"
    return @(
        Get-CimInstance -ClassName SoftwareLicensingProduct -Filter $query -Property @('ID','Name','Description','LicenseStatus','PartialProductKey','LicenseIsAddon') -ErrorAction Stop |
        Where-Object { $_.Name -like 'Windows*' -and -not $_.LicenseIsAddon }
    )
}

function Get-WindowsLicenseState([string]$ActivationId) {
    # Check the chosen Windows license only after /atp or /ato.
    $license = Get-CimInstance -ClassName SoftwareLicensingProduct -Filter ("ID = '" + $ActivationId + "'") -Property @('ID','LicenseStatus') -ErrorAction Stop
    if ($null -eq $license) { return $null }
    return [int]$license.LicenseStatus
}

function Get-WindowsInstallationId([string]$ActivationId) {
    # slmgr.vbs prints localized labels (e.g. Chinese Windows), so read the same
    # value from the licensing service and keep /dti only as a fallback.
    try {
        $license = Get-CimInstance -ClassName SoftwareLicensingProduct -Filter ("ID = '" + $ActivationId + "'") -Property @('ID','OfflineInstallationId') -ErrorAction Stop
        $iid = Convert-ValidIid ([string]$license.OfflineInstallationId)
        if ($iid) { return $iid }
    } catch {
        Write-Host '       Khong doc duoc IID tu WMI; dang thu slmgr /dti...'
    }
    $text = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dti', $ActivationId)
    return Get-IidFromText -Text $text -AnyLabel
}

function Get-WindowsBiosKey {
    # OEM key stored in firmware (ACPI MSDM). Returns $null when there is none.
    try {
        $service = Get-CimInstance -Query 'SELECT * FROM SoftwareLicensingService' -ErrorAction Stop
        $key = ([string]$service.OA3xOriginalProductKey).Trim().ToUpperInvariant()
    } catch { return $null }
    if ($key -notmatch $ProductKeyPattern) { return $null }

    # Description example: "[4.0] CoreSingleLanguage OEM:DM"
    $edition = $null
    $m = [regex]::Match([string]$service.OA3xOriginalProductKeyDescription, '\]\s*(\S+)\s+OEM', 'IgnoreCase')
    if ($m.Success) { $edition = $m.Groups[1].Value }
    return [pscustomobject]@{ Key = $key; LastFive = $key.Substring(24, 5); Edition = $edition }
}

function Install-WindowsKey([string]$ProductKey) {
    # Installs a key and returns its license record; never prints the full key.
    $lastFive = $ProductKey.Substring(24, 5)
    try {
        [void](Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/ipk', $ProductKey))
    } catch {
        throw ($_.Exception.Message -replace [regex]::Escape($ProductKey), '[KEY REDACTED]')
    }
    $installed = @(Get-WindowsActivationProducts | Where-Object { $_.PartialProductKey -eq $lastFive })
    if ($installed.Count -ne 1) {
        throw ('Da chay /ipk nhung khong tim thay duy nhat giay phep Windows co key ' + $lastFive + '.')
    }
    if (-not (Get-WindowsKeyChannel $installed[0].Description)) {
        throw ('Kenh key khong ho tro lay CID: ' + $installed[0].Description)
    }
    Write-Host ('[OK] Da cai key ' + $lastFive + ' | ' + (Get-WindowsKeyChannel $installed[0].Description))
    return $installed[0]
}

function Read-WindowsKey {
    # Returns the installed license record, or $null when the technician cancels.
    $secureKey = Read-Host 'Nhap Product Key Windows - Retail/OEM/MAK (an, Enter de huy)' -AsSecureString
    if ($null -eq $secureKey -or $secureKey.Length -eq 0) { return $null }
    $productKey = [pscredential]::new('product', $secureKey).GetNetworkCredential().Password.Trim().ToUpperInvariant()
    if ($productKey -notmatch $ProductKeyPattern) {
        Write-Host 'Product Key format: XXXXX-XXXXX-XXXXX-XXXXX-XXXXX'
        return $null
    }
    if ((Read-Host 'Cai key nay vao Windows? Nhap INSTALL') -cne 'INSTALL') { return $null }
    return Install-WindowsKey -ProductKey $productKey
}

function Invoke-WindowsOnlineActivation([string]$ActivationId) {
    # The license state decides the result, not localized slmgr.vbs text.
    try {
        $text = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/ato', $ActivationId)
    } catch {
        $text = $_.Exception.Message
    }
    if ((Get-WindowsLicenseState -ActivationId $ActivationId) -eq 1) { return $true }
    $code = [regex]::Match($text, '(?i)0x(?!0{8})[0-9a-f]{8}').Value
    if ($code) { Write-Host ('       /ato chua thanh cong: ' + $code) }
    else { Write-Host '       /ato chua thanh cong.' }
    return $false
}

function Select-WindowsLicense([object[]]$Products) {
    # Pick the license to activate: installed key, then firmware key, then manual entry.
    $pending = @($Products | Where-Object { Get-WindowsKeyChannel $_.Description })
    if ($pending.Count -gt 1) {
        Write-Host (Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dli'))
        throw 'Co nhieu key Windows chua kich hoat; khong tu chon.'
    }
    $target = if ($pending.Count -eq 1) { $pending[0] } else { $null }
    if ($target -and $target.PartialProductKey -in $GenericKeyLastFive) {
        Write-Host ('[INFO] Key ' + $target.PartialProductKey + ' la key mac dinh cua bo cai; dang thu giay phep so (/ato)...')
        if (Invoke-WindowsOnlineActivation -ActivationId ([string]$target.ID)) { return $target }
        $target = $null
    }

    # An OEM_DM key is only valid on the board that carries it. A cloned disk
    # brings the source PC's key, so prefer this PC's own firmware key.
    if ($null -eq $target -or (Get-WindowsKeyChannel $target.Description) -eq 'OEM_DM') {
        $bios = Get-WindowsBiosKey
        if ($bios -and ($null -eq $target -or $bios.LastFive -ne $target.PartialProductKey)) {
            $edition = [string](Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue).EditionID
            Write-Host ('[INFO] Key OEM trong BIOS: ' + $bios.LastFive + ' | ' + $bios.Edition)
            if ($bios.Edition -and $bios.Edition -ieq $edition) {
                try { return Install-WindowsKey -ProductKey $bios.Key }
                catch { Write-Host ('[WARN] Khong cai duoc key BIOS: ' + $_.Exception.Message) }
            } else {
                Write-Host ('[SKIP] Key BIOS khong khop phien ban Windows dang cai (' + $edition + ').')
            }
        }
    }
    if ($target) { return $target }

    Write-Host '[INFO] Chua co key Windows dung de kich hoat.'
    return Read-WindowsKey
}

function Activate-Windows {
    Show-ActivationBanner -Name 'WINDOWS ACTIVE'
    Write-ActivationStage -Step 1 -Total 5 -Message 'Dang kiem tra giay phep Windows'
    $products = @(Get-WindowsActivationProducts)
    $licensed = @($products | Where-Object { $_.LicenseStatus -eq 1 })
    if ($licensed.Count -gt 0) {
        Write-Host ('[OK] Windows da kich hoat | Key : ' + $licensed[0].PartialProductKey) -ForegroundColor Green
        return
    }

    $target = Select-WindowsLicense -Products $products
    if ($null -eq $target) { return }
    $channel = Get-WindowsKeyChannel $target.Description
    Write-Host ('[OK] Windows ' + $channel + ' | Key : ' + $target.PartialProductKey)

    Write-ActivationStage -Step 2 -Total 5 -Message 'Dang chuan bi dich vu'
    Start-WindowsActivationServices

    # OEM keys normally activate online; only spend a CID request if that fails.
    while ($channel -like 'OEM*') {
        Write-Host '       Key OEM: dang thu kich hoat online (/ato)...'
        if (Invoke-WindowsOnlineActivation -ActivationId ([string]$target.ID)) {
            Write-Host '[SUCCESS] Windows: Licensed' -ForegroundColor Green
            return
        }
        $choice = (Read-Host 'Enter = lay CID | K = nhap key khac | 0 = quay lai').Trim()
        if ($choice -eq '0') { return }
        if ($choice -ne 'K') { break }
        $target = Read-WindowsKey
        if ($null -eq $target) { return }
        $channel = Get-WindowsKeyChannel $target.Description
    }

    # Installing a key can activate Windows immediately (digital license).
    $activationId = [string]$target.ID
    if ((Get-WindowsLicenseState -ActivationId $activationId) -eq 1) {
        Write-Host '[SUCCESS] Windows: Licensed' -ForegroundColor Green
        return
    }

    Write-ActivationStage -Step 3 -Total 5 -Message 'Dang lay Installation ID'
    $iid = Get-WindowsInstallationId -ActivationId $activationId
    Write-Host ('[OK] IID: ' + $iid)

    # [4] PITVN IID -> CID
    $cid = Request-PhoneCID -Iid $iid -Step 4 -Total 5

    Write-ActivationStage -Step 5 -Total 5 -Message 'Dang nap CID va xac minh'
    # A rejected CID makes slmgr.vbs exit non-zero, which Invoke-Cscript throws on.
    $atp = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/atp', $cid, $activationId)
    if ($atp -match '(?i)0x(?!0{8})[0-9a-f]{8}') {
        Write-Host $atp.Trim()
        return
    }

    # /ato requests online activation. Skip it if /atp has already licensed Windows.
    $isLicensed = (Get-WindowsLicenseState -ActivationId $activationId) -eq 1
    if (-not $isLicensed) {
        Write-Host '       Chua Licensed sau CID; dang thu /ato...'
        $isLicensed = Invoke-WindowsOnlineActivation -ActivationId $activationId
    }

    if ($isLicensed) {
        Write-Host '[SUCCESS] Windows: Licensed' -ForegroundColor Green
    } else {
        Write-Host '[NOT LICENSED] Windows chua bao LicenseStatus = 1.'
        Write-Host (Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dli'))
    }
}

function Get-OfficeScripts {
    # Equivalent to dir /s /b ...\Microsoft Office\ospp.vbs on both architectures.
    # Search Program Files (x86) first, then Program Files.
    $roots = @([Environment]::GetFolderPath('ProgramFilesX86'), $env:ProgramFiles)
    $found = @(
        foreach ($root in ($roots | Select-Object -Unique)) {
            if ([string]::IsNullOrWhiteSpace($root)) { continue }
            $officeDir = Join-Path $root 'Microsoft Office'
            if (-not (Test-Path -LiteralPath $officeDir -PathType Container)) { continue }
            Get-ChildItem -LiteralPath $officeDir -Filter 'OSPP.VBS' -File -Recurse -ErrorAction SilentlyContinue |
                ForEach-Object { $_.FullName }
        }
    )
    return @($found | Select-Object -Unique)
}

function Get-OfficeRecords([string]$Ospp) {
    $text = Invoke-Cscript -Path $Ospp -Arguments @('/dstatus')
    # Windows cscript produces CRLF. Multiline $ in .NET matches before LF,
    # not before CRLF; normalize so SKU IDs parse correctly.
    $text = $text -replace '\r\n?', "`n"
    $sections = [regex]::Split($text, '(?im)(?=^[ \t]*SKU ID:)')
    foreach ($section in $sections) {
        $skuMatch = [regex]::Match($section, '(?im)^[ \t]*SKU ID:[ \t]*([0-9a-f-]{36})[ \t]*$', 'IgnoreCase')
        if (-not $skuMatch.Success) { continue }
        $descMatch = [regex]::Match($section, '(?im)^[ \t]*LICENSE DESCRIPTION:[ \t]*(.+)$', 'IgnoreCase')
        $nameMatch = [regex]::Match($section, '(?im)^[ \t]*LICENSE NAME:[ \t]*(.+)$', 'IgnoreCase')
        $statusMatch = [regex]::Match($section, '(?im)^[ \t]*LICENSE STATUS:[ \t]*(.+)$', 'IgnoreCase')
        $lastKeyMatch = [regex]::Match($section, '(?im)^[ \t]*Last 5 characters of installed product key:[ \t]*([A-Z0-9]{5})[ \t]*$', 'IgnoreCase')
        [pscustomobject]@{
            LastFive = $lastKeyMatch.Groups[1].Value
            Sku = $skuMatch.Groups[1].Value
            Description = $descMatch.Groups[1].Value.Trim()
            Name = $nameMatch.Groups[1].Value.Trim()
            Status = $statusMatch.Groups[1].Value.Trim()
            Ospp = $Ospp
        }
    }
}

function Invoke-VNextDiag([string]$Path) {
    # Microsoft's read-only diagnostic, in a child process because it is a script file.
    $ErrorActionPreference = 'Continue'
    return (& "$PSHOME\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $Path -action list 2>$null | Out-String)
}

function Get-OfficeAccountLicenses([string[]]$Scripts) {
    # Licenses tied to a Microsoft account/device (vNext) never appear in /dstatus.
    $names = @(
        foreach ($folder in @($Scripts | ForEach-Object { Split-Path -Parent $_ } | Select-Object -Unique)) {
            $diag = Join-Path $folder 'vNextDiag.ps1'
            if (-not (Test-Path -LiteralPath $diag -PathType Leaf)) { continue }
            try { $text = Invoke-VNextDiag -Path $diag } catch { continue }
            foreach ($entry in ($text -split '\}')) {
                if ($entry -notmatch '(?i)"LicenseSta(?:te|tus)"\s*:\s*"Licensed"') { continue }
                $product = [regex]::Match($entry, '(?i)"Product"\s*:\s*"([^"]+)"').Groups[1].Value
                if ($product -match '(?i)(Visio|Project)') { continue }
                if ($product) { $product } else { 'Microsoft Office' }
            }
        }
    )
    return @($names | Select-Object -Unique)
}

function Find-OfficeLicensePatch([string[]]$Scripts) {
    # A non-Microsoft sppc.dll inside Office makes Word/Excel report "activated"
    # although Windows holds no license. Read-only check; nothing is removed.
    foreach ($folder in @($Scripts | ForEach-Object { Split-Path -Parent $_ } | Select-Object -Unique)) {
        $parent = Split-Path -Parent $folder
        foreach ($relative in @('root\vfs\System','root\vfs\SystemX86','vfs\System','vfs\SystemX86')) {
            $dll = Join-Path (Join-Path $parent $relative) 'sppc.dll'
            if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { continue }
            $signature = Get-AuthenticodeSignature -LiteralPath $dll -ErrorAction SilentlyContinue
            if ($signature.Status -eq 'Valid' -and $signature.SignerCertificate.Subject -match '(?i)Microsoft') { continue }
            return $dll
        }
    }
    return $null
}

function Activate-OfficeRetail {
    Show-ActivationBanner -Name 'OFFICE ACTIVE'
    Write-ActivationStage -Step 1 -Total 4 -Message 'Dang tim va kiem tra giay phep Office'
    $scripts = @(Get-OfficeScripts)
    if ($scripts.Count -eq 0) {
        Write-Host 'OSPP.VBS not found under Microsoft Office folders.'
        return
    }

    # /dstatus lists installed product-key licenses. Do not assume Office
    # Professional Plus 2021 is Retail: Office LTSC 2021 commonly uses MAK.
    $records = @(
        foreach ($script in $scripts) {
            Get-OfficeRecords -Ospp $script
        }
    )

    # Office may register a separate Retail(Grace) SKU alongside the
    # installed Retail/MAK product key. That is NOT a second Office install.
    # Ignore Grace and other non-target products when choosing an IID.
    # Keep OOB_GRACE as a valid *status* for an installed Retail key.
    # Several OSPP.VBS copies read the same license store, so the same key can be
    # reported once per copy; compare by SKU and key, not by script path.
    $candidates = @($records | Where-Object {
        $_.Description -match '(?i)(RETAIL|VOLUME_MAK)' -and
        $_.Description -notmatch '(?i)(KMS|GRACE)' -and
        $_.Name -notmatch '(?i)(Visio|Project|_Grace)' -and
        $_.LastFive -match '^[A-Z0-9]{5}$'
    } | Sort-Object Sku, LastFive -Unique)

    $pending = @($candidates | Where-Object { $_.Status -notmatch '(?i)---LICENSED---' })

    # Office may already be licensed through another channel (KMS, another key or a
    # Microsoft account) while an old unactivated key is still installed.
    $activeLicenses = @(
        $records | Where-Object {
            $_.Status -match '(?i)---LICENSED---' -and $_.Name -notmatch '(?i)(Visio|Project)'
        } | Sort-Object Sku, LastFive -Unique |
            ForEach-Object { '{0} | {1} | *****{2}' -f $_.Name, $_.Description, $_.LastFive }
        Get-OfficeAccountLicenses -Scripts $scripts | ForEach-Object { $_ + ' | Tai khoan Microsoft' }
    )
    $patch = $null
    if ($activeLicenses.Count -gt 0) {
        foreach ($name in $activeLicenses) {
            Write-Host ('[OK] Office da kich hoat | ' + $name) -ForegroundColor Green
        }
        if ($pending.Count -eq 0) { return }
    } elseif ($pending.Count -gt 0) {
        $patch = Find-OfficeLicensePatch -Scripts $scripts
        if ($patch) {
            Write-Host '[CHECK] Windows chua ghi nhan license Office nao.' -ForegroundColor Yellow
            Write-Host '        Word/Excel co the van hien da kich hoat do file khong phai cua Microsoft:'
            Write-Host ('        ' + $patch)
        }
    }
    if ($activeLicenses.Count -gt 0 -or $patch) {
        foreach ($item in $pending) {
            Write-Host ('[INFO] Key chua kich hoat con trong may: {0} | *****{1}' -f $item.Name, $item.LastFive)
        }
        # Do not spend a CID request unless the technician asks for it.
        if ((Read-Host 'Enter = quay lai | T = van kich hoat key nay').Trim() -ne 'T') { return }
    }

    # A non-Retail channel is NOT evidence that the user has no key.
    # Show the actual OSPP status instead of requesting a replacement key.
    if ($candidates.Count -eq 0) {
        Write-Host '[OFFICE LICENSE STATUS - FROM OSPP]'
        foreach ($script in $scripts) {
            $status = Invoke-Cscript -Path $script -Arguments @('/dstatus')
            Write-Host $status.Trim()
        }
        return
    }

    if ($pending.Count -gt 1) {
        Write-Host 'Choose the installed Office license:'
        for ($i=0; $i -lt $pending.Count; $i++) {
            $item = $pending[$i]
            Write-Host ('{0}. {1} | {2} | {3} | *****{4}' -f ($i+1), $item.Name, $item.Description, $item.Status, $item.LastFive)
        }
        $choice = Read-Host 'License number (0 to cancel)'
        $number = 0
        if (-not [int]::TryParse($choice, [ref]$number) -or $number -lt 1 -or $number -gt $pending.Count) { return }
        $target = $pending[$number-1]
    } else {
        $target = $pending[0]
        Write-Host '[AUTO] Selected installed Office product key (non-Grace).'
    }

    Write-Host ('Office: ' + $target.Name)
    Write-Host ('Channel: ' + $target.Description)
    Write-Host ('Status: ' + $target.Status)
    Write-Host ('Installed product key last 5: ' + $target.LastFive)

    # [1] Work from the exact Office installation directory selected above.
    $folder = Split-Path -Parent $target.Ospp
    Write-Host ('OSPP.VBS directory: ' + $folder)
    Push-Location -LiteralPath $folder
    try {
        # [2] Installation ID (IID) for the existing installed product key.
        Write-ActivationStage -Step 2 -Total 4 -Message 'Dang lay Installation ID Office'
        $iidText = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @('/dinstid')
        try {
            $iid = Get-OfficeIidForLicense -Text $iidText -LicenseName $target.Name
        } catch {
            Write-Host $iidText
            throw
        }
        Write-Host ('[OK] IID: ' + $iid.Length + ' chu so')

        # [3] Direct API call with masked console display and milestone progress.
        $cid = Request-PhoneCID -Iid $iid -Step 3 -Total 4

        Write-ActivationStage -Step 4 -Total 4 -Message 'Dang nap CID vao Office'
        $cidResult = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @(('/actcid:' + $cid))
        if ($cidResult -match '(?im)^\s*ERROR CODE:\s*0x(?!00000000)[0-9a-f]{8}') {
            Write-Host $cidResult.Trim()
            return
        }

        Write-Host '       Dang kich hoat va xac minh Office...'
        $activationResult = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @('/act')
        if ($activationResult -match '(?im)^\s*ERROR CODE:\s*0x(?!00000000)[0-9a-f]{8}') {
            Write-Host $activationResult.Trim()
            return
        }

        $current = @(Get-OfficeRecords -Ospp $target.Ospp | Where-Object { $_.Sku -eq $target.Sku })
        if (@($current | Where-Object { $_.Status -match '(?i)---LICENSED---' }).Count -gt 0) {
            Write-Host ('[SUCCESS] Office: Licensed | Key *****' + $target.LastFive) -ForegroundColor Green
        } else {
            Write-Host '[NOT LICENSED] Office chua bao LICENSED.'
            foreach ($license in $current) {
                Write-Host ('Office license status: ' + $license.Status)
            }
        }
    } finally {
        Pop-Location
    }
}

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if (-not (Test-Admin)) { throw 'Hay mo CMD bang Run as administrator.' }
    if ($Product -eq 'Windows') { Activate-Windows }
    else { Activate-OfficeRetail }
} catch {
    if ($script:ActivationStage) {
        Write-Host ('[FAILED AT] ' + $script:ActivationStage)
    }
    Write-Host ('[ERROR] ' + $_.Exception.Message) -ForegroundColor Red
} finally {
    # No progress bar to clear; leave last stage and diagnostic visible.
}
