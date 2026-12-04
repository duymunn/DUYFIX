# DUYFIX-PHONE: 1.9.6
# Windows / Office Retail phone activation with an existing licensed key.
# The tool may install a user-supplied Retail key only with confirmation.
# Windows Active uses the configured four-step phone activation workflow.
param(
    [ValidateSet('Windows','Office')]
    [string]$Product = 'Windows'
)

$ErrorActionPreference = 'Stop'
$ApiUrl = 'https://tritran.pitvncommunity.com/api/cid'
$WindowsAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'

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

function Get-IidFromText([string]$Text) {
    # Wrap the FINAL pipeline in @(...). Without this, one matching IID is
    # returned as a scalar string, and indexing [0] selects just one digit.
    $candidates = @(
        foreach ($line in ($Text -split '\r?\n')) {
            $m = [regex]::Match($line, '^[ \t]*Installation[ \t]+ID[ \t]*:[ \t]*([0-9][0-9 \-]*)[ \t]*$', 'IgnoreCase')
            if ($m.Success) {
                $candidate = Convert-ValidIid $m.Groups[1].Value
                if ($candidate) { $candidate }
            }
        }
    )
    $ids = @($candidates | Select-Object -Unique)
    if ($ids.Count -ne 1) {
        throw 'Không đọc được duy nhất một Installation ID. Vui lòng kiểm tra kích hoạt thủ công.'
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
                    throw ('PITVN API trả về HTTP ' + $status + '. Kiểm tra API Key, quyền truy cập hoặc hạn mức.')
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
    $script:ActivationStage = 'Start'
    Write-Host ''
    Write-Host '=============================================' -ForegroundColor DarkGray
    Write-Host ('   DUYFIX - ' + $Name) -ForegroundColor Cyan
    Write-Host '=============================================' -ForegroundColor DarkGray
}

function Write-ActivationStage {
    param([int]$Step, [int]$Total, [int]$Percent, [string]$Message)
    # Milestones only; percentage does not estimate server processing time.
    $value = [Math]::Max(0,[Math]::Min(100,$Percent))
    $filled = [int][Math]::Floor($value / 10)
    $bar = ('#' * $filled) + ('-' * (10 - $filled))
    $script:ActivationStage = ('{0}/{1} - {2}' -f $Step,$Total,$Message)
    Write-Host ('[{0}/{1}] [{2}] {3,3}%  {4}' -f $Step,$Total,$bar,$value,$Message)
    Write-Progress -Id 7 -Activity ('DUYFIX - ' + $script:ActivationName) -Status $Message -PercentComplete $value
}

function Finish-ActivationProgress {
    Write-Progress -Id 7 -Activity ('DUYFIX - ' + $script:ActivationName) -Completed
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

function Request-PhoneCID([string]$Iid) {
    # Block truncated IIDs before any HTTP request; preserve leading zeros.
    if ($Iid -notmatch '^[0-9]{45,90}$') {
        Write-Host ('IID length: ' + $Iid.Length + ' digits')
        throw 'Installation ID is invalid. No CID request was sent.'
    }
    $activity = '3/4 - Confirmation ID'
    $apikey = $null
    $headers = $null
    $body = $null
    Write-Host '[3] GET CONFIRMATION ID'
    Write-Host 'API Key: ****'
    Write-Host '[  0%] Chuan bi yeu cau'
    Write-Progress -Id 3 -Activity $activity -Status '0% - Chuan bi yeu cau' -PercentComplete 0
    try {
    $apikey = 'pk_sH7CrNn75rbMwAccW9rLIb6CEhvLY1LfYFzW3wMb_kw'
        $body = @{ iid = $Iid } | ConvertTo-Json -Compress
        $headers = @{ Authorization = ('Bearer ' + $apikey) }
        Write-Host '[ 25%] Da tao du lieu IID'
        Write-Progress -Id 3 -Activity $activity -Status '25% - Da tao du lieu IID' -PercentComplete 25

        Write-Host '[ 50%] Dang xu ly CID'
        Write-Progress -Id 3 -Activity $activity -Status '50% - Dang xu ly CID' -PercentComplete 50
        Write-Host ('IID length: ' + $Iid.Length + ' digits')
        try {
            $reply = Invoke-RestMethod -Uri $ApiUrl -Method Post -Headers $headers -ContentType 'application/json' -Body $body -TimeoutSec 45 -ErrorAction Stop
        } catch {
            $failure = $_
            $code = $null
            $reason = $null
            $rawBody = $null
            if ($null -ne $failure.Exception.Response) {
                $webResponse = $failure.Exception.Response
                try {
                    $code = [int]$webResponse.StatusCode
                    $reason = [string]$webResponse.StatusDescription
                    $stream = $webResponse.GetResponseStream()
                    if ($null -ne $stream) {
                        $reader = New-Object System.IO.StreamReader($stream)
                        try { $rawBody = $reader.ReadToEnd() }
                        finally { $reader.Dispose() }
                    }
                } catch {
                    # Diagnostic parsing must not hide the original HTTP failure.
                }
            }
            if ($null -ne $code) {
                Write-Host ('[HTTP] ' + $code + ' ' + $reason)
                $serverMessage = Get-CidServerMessage -ResponseText $rawBody -Iid $Iid -Token $apikey
                if ($serverMessage) {
                    Write-Host ('[SERVER RESPONSE] ' + $serverMessage)
                } else {
                    Write-Host '[SERVER RESPONSE] No readable error detail returned.'
                }
            }
            # No retries or modification of the Windows Installation ID.
            throw $failure
        }

        $cid = [string]$reply.cid
        if ($cid -notmatch '^(?:[0-9]{48}|[0-9]{54})$') {
            throw 'PITVN did not return a numeric CID of the required length.'
        }
        Write-Host '[100%] Da nhan va kiem tra CID'
        Write-Progress -Id 3 -Activity $activity -Status '100% - Da nhan CID' -PercentComplete 100
        return $cid
    } finally {
        $apikey = $null
        $headers = $null
        $body = $null
        Write-Progress -Id 3 -Activity $activity -Completed
    }
}

function Activate-WindowsRetail {
    Show-ActivationBanner -Name 'WINDOWS ACTIVE'
    Write-ActivationStage -Step 1 -Total 5 -Percent 0 -Message 'Dang kiem tra giay phep Windows'
    $products = @(
        Get-CimInstance -ClassName SoftwareLicensingProduct -ErrorAction Stop |
        Where-Object { $_.ApplicationID -eq $WindowsAppId -and $_.PartialProductKey -and $_.Name -like 'Windows*' -and -not $_.LicenseIsAddon }
    )
    if (@($products | Where-Object { $_.LicenseStatus -eq 1 }).Count -gt 0) {
        Write-Host ('[OK] Windows da kich hoat. Key *****' + ($products | Where-Object { $_.LicenseStatus -eq 1 } | Select-Object -First 1).PartialProductKey) -ForegroundColor Green
        return
    }

    $pending = @($products | Where-Object { $_.LicenseStatus -ne 1 -and $_.Description -match '(?i)RETAIL' -and $_.Description -notmatch '(?i)VOLUME|MAK|KMS' })
    if ($pending.Count -eq 0) {
        Write-Host 'No Windows Retail product key is installed.'
        $secureKey = Read-Host 'Enter Retail product key (hidden)' -AsSecureString
        if ($secureKey.Length -eq 0) { return }
        $credential = [pscredential]::new('product', $secureKey)
        $productKey = $credential.GetNetworkCredential().Password.Trim().ToUpperInvariant()
        if ($productKey -notmatch '^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$') {
            Write-Host 'Product Key format: XXXXX-XXXXX-XXXXX-XXXXX-XXXXX'
            return
        }
        if ((Read-Host 'Install this key into Windows? Type INSTALL') -cne 'INSTALL') { return }
        $lastFive = $productKey.Substring(24, 5)
        try {
            $result = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/ipk', $productKey)
            Write-Host (($result -replace [regex]::Escape($productKey), '[KEY REDACTED]').Trim())
        } finally {
            $productKey = $null
            $credential = $null
            $secureKey = $null
        }
        $products = @(
            Get-CimInstance SoftwareLicensingProduct |
            Where-Object { $_.ApplicationID -eq $WindowsAppId -and $_.PartialProductKey -and $_.Name -like 'Windows*' -and -not $_.LicenseIsAddon }
        )
        if (@($products | Where-Object { $_.LicenseStatus -eq 1 }).Count -gt 0) {
            Write-Host 'Windows reports LicenseStatus=1.'
            return
        }
        $pending = @($products | Where-Object {
            $_.LicenseStatus -ne 1 -and
            $_.Description -match '(?i)RETAIL' -and
            $_.Description -notmatch '(?i)VOLUME|MAK|KMS'
        })
        $matching = @($pending | Where-Object { $_.PartialProductKey -eq $lastFive })
        if ($matching.Count -eq 1) { $pending = $matching }
    }

    if ($pending.Count -ne 1) {
        Write-Host (Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dli'))
        return
    }

    Write-Host ('[OK] Windows Retail | Key *****' + $pending[0].PartialProductKey)
    Write-ActivationStage -Step 2 -Total 5 -Percent 20 -Message 'Dang chuan bi dich vu'
    Start-WindowsActivationServices

    Write-ActivationStage -Step 3 -Total 5 -Percent 40 -Message 'Dang lay Installation ID'
    $iidOutput = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dti')
    $iid = Get-IidFromText $iidOutput
    Write-Host ('[OK] IID: ' + $iid.Length + ' chu so')

    # [3] PITVN IID -> CID
    $cid = Request-PhoneCID -Iid $iid -Step 4 -Total 5 -StartPercent 60

    Write-ActivationStage -Step 5 -Total 5 -Percent 80 -Message 'Dang nap CID vao Windows'
    $atp = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/atp', $cid)
    if ($atp -match '(?im)^\s*(?:Error:|ERROR CODE:)') {
        Write-Host $atp.Trim()
        return
    }
    Write-ActivationStage -Step 5 -Total 5 -Percent 90 -Message 'Dang kich hoat va xac minh Windows'
    $ato = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/ato')
    if ($ato -match '(?im)^\s*(?:Error:|ERROR CODE:)') {
        Write-Host $ato.Trim()
        return
    }
    $current = @(Get-CimInstance SoftwareLicensingProduct -ErrorAction Stop | Where-Object {
        $_.ApplicationID -eq $WindowsAppId -and $_.Name -like 'Windows*' -and
        $_.PartialProductKey -and -not $_.LicenseIsAddon
    })
    if (@($current | Where-Object { $_.LicenseStatus -eq 1 }).Count -gt 0) {
        Write-ActivationStage -Step 5 -Total 5 -Percent 100 -Message 'Windows da kich hoat'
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

function Activate-OfficeRetail {
    Show-ActivationBanner -Name 'OFFICE ACTIVE'
    Write-ActivationStage -Step 1 -Total 4 -Percent 0 -Message 'Dang tim va kiem tra giay phep Office'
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
    $candidates = @($records | Where-Object {
        $_.Description -match '(?i)(RETAIL|VOLUME_MAK)' -and
        $_.Description -notmatch '(?i)(KMS|GRACE)' -and
        $_.Name -notmatch '(?i)(Visio|Project|_Grace)' -and
        $_.LastFive -match '^[A-Z0-9]{5}$'
    } | Sort-Object Sku, Ospp -Unique)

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

    $pending = @($candidates | Where-Object { $_.Status -notmatch '(?i)---LICENSED---' })
    if ($pending.Count -eq 0) {
        Write-Host 'Office license status: LICENSED.'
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
        Write-ActivationStage -Step 2 -Total 4 -Percent 25 -Message 'Dang lay Installation ID Office'
        $iidText = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @('/dinstid')
        try {
            $iid = Get-OfficeIidForLicense -Text $iidText -LicenseName $target.Name
        } catch {
            Write-Host $iidText
            throw
        }
        Write-Host ('[OK] IID: ' + $iid.Length + ' chu so')

        # [3] Direct API call with masked console display and milestone progress.
        $cid = Request-PhoneCID -Iid $iid -Step 3 -Total 4 -StartPercent 50

        Write-ActivationStage -Step 4 -Total 4 -Percent 75 -Message 'Dang nap CID vao Office'
        $cidResult = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @(('/actcid:' + $cid))
        if ($cidResult -match '(?im)^\s*ERROR CODE:\s*0x(?!00000000)[0-9a-f]{8}') {
            Write-Host $cidResult.Trim()
            return
        }

        Write-ActivationStage -Step 4 -Total 4 -Percent 90 -Message 'Dang kich hoat va xac minh Office'
        $activationResult = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @('/act')
        if ($activationResult -match '(?im)^\s*ERROR CODE:\s*0x(?!00000000)[0-9a-f]{8}') {
            Write-Host $activationResult.Trim()
            return
        }

        $current = @(Get-OfficeRecords -Ospp $target.Ospp | Where-Object { $_.Sku -eq $target.Sku })
        if (@($current | Where-Object { $_.Status -match '(?i)---LICENSED---' }).Count -gt 0) {
            Write-ActivationStage -Step 4 -Total 4 -Percent 100 -Message 'Office da kich hoat'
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
    if ($Product -eq 'Windows') { Activate-WindowsRetail }
    else { Activate-OfficeRetail }
} catch {
    Write-Host ('[ERROR] ' + $_.Exception.Message)
}
