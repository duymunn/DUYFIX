# DUYFIX-PHONE: 2.4.0
# Windows / Office Retail phone activation with an existing licensed key.
# The tool may install a user-supplied Retail key only with confirmation.
# 2.4.0: clear step/result output, multiple PITVN API keys with automatic
#        fallback to the next key when one is exhausted or rejected.
# -Product Keys opens the API key manager (no activation changes).
param(
    [ValidateSet('Windows','Office','Keys')]
    [string]$Product = 'Windows'
)

$ErrorActionPreference = 'Stop'
$ApiUrl = 'https://tritran.pitvncommunity.com/api/cid'
$WindowsAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'

# Built-in key: used LAST, after the keys saved on this PC and environment keys.
$BuiltInApiKey = 'pk_sH7CrNn75rbMwAccW9rLIb6CEhvLY1LfYFzW3wMb_kw'

# Saved keys are encrypted with Windows DPAPI (current Windows user), one per line.
$KeyStoreDir = Join-Path $env:LOCALAPPDATA 'DUYFIX'
$KeyStorePath = Join-Path $KeyStoreDir 'pitvn-keys.dat'

try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

# ---------------------------------------------------------------- UI helpers

function Write-Ok([string]$Text)   { Write-Host ('  [OK]   ' + $Text) -ForegroundColor Green }
function Write-Info([string]$Text) { Write-Host ('  [i]    ' + $Text) -ForegroundColor Gray }
function Write-Warn([string]$Text) { Write-Host ('  [!]    ' + $Text) -ForegroundColor Yellow }
function Write-Fail([string]$Text) { Write-Host ('  [X]    ' + $Text) -ForegroundColor Red }

function Show-ActivationBanner([string]$Name) {
    $script:ActivationName = $Name
    $script:ActivationStage = 'Khởi động'
    Write-Host ''
    Write-Host ('  ' + ('=' * 52)) -ForegroundColor DarkCyan
    Write-Host ('   DUYFIX  |  ' + $Name) -ForegroundColor Cyan
    Write-Host ('  ' + ('=' * 52)) -ForegroundColor DarkCyan
}

function Write-ActivationStage {
    param([int]$Step, [int]$Total, [string]$Message)
    $script:ActivationStage = ('{0}/{1} - {2}' -f $Step, $Total, $Message)
    Write-Host ''
    Write-Host ('  [{0}/{1}] {2}' -f $Step, $Total, $Message) -ForegroundColor Cyan
}

function Show-ResultBox {
    param(
        [ValidateSet('Success','Already','Fail','Warn')][string]$Kind,
        [string]$Title,
        [string[]]$Lines = @()
    )
    $color = switch ($Kind) {
        'Success' { 'Green' } 'Already' { 'Green' } 'Fail' { 'Red' } default { 'Yellow' }
    }
    $icon = switch ($Kind) {
        'Success' { '[ THÀNH CÔNG ]' } 'Already' { '[ ĐÃ KÍCH HOẠT ]' } 'Fail' { '[ THẤT BẠI ]' } default { '[ CẦN KIỂM TRA ]' }
    }
    $bar = '  ' + ('#' * 52)
    Write-Host ''
    Write-Host $bar -ForegroundColor $color
    Write-Host ('   ' + $icon + '  ' + $Title) -ForegroundColor $color
    Write-Host ('  ' + ('-' * 52)) -ForegroundColor $color
    foreach ($line in $Lines) {
        if ($null -ne $line) { Write-Host ('   ' + $line) }
    }
    Write-Host $bar -ForegroundColor $color
}

function Stop-Activation([string]$Message, [string]$Detail) {
    # Show raw tool output (dimmed) before the result box, then abort the workflow.
    if (-not [string]::IsNullOrWhiteSpace($Detail)) {
        Write-Host ''
        foreach ($line in ($Detail.Trim() -split '\r?\n')) {
            Write-Host ('         ' + $line) -ForegroundColor DarkGray
        }
    }
    throw $Message
}

# ---------------------------------------------------------------- API key store

function ConvertTo-PlainText([Security.SecureString]$Secure) {
    return ([pscredential]::new('k', $Secure)).GetNetworkCredential().Password
}

function Hide-ApiKey([string]$Key) {
    if ([string]::IsNullOrEmpty($Key)) { return '' }
    if ($Key.Length -le 10) { return ('*' * $Key.Length) }
    return ($Key.Substring(0, 3) + '****' + $Key.Substring($Key.Length - 4))
}

function Split-ApiKeys([string]$Text) {
    # Accept one or several keys separated by ; , space or new lines.
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    return @($Text -split '[;,\s]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Test-ApiKeyFormat([string]$Key) {
    return ($Key.Length -ge 8 -and $Key.Length -le 256 -and $Key -match '^[\x21-\x7E]+$')
}

function Read-SavedApiKeys {
    $keys = New-Object System.Collections.Generic.List[string]
    if (-not (Test-Path -LiteralPath $KeyStorePath -PathType Leaf)) { return ,$keys }
    foreach ($line in [IO.File]::ReadAllLines($KeyStorePath)) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        try {
            $keys.Add((ConvertTo-PlainText (ConvertTo-SecureString -String $line.Trim())))
        } catch {
            Write-Warn 'Bỏ qua 1 key đã lưu không giải mã được (lưu bởi tài khoản Windows khác).'
        }
    }
    return ,$keys
}

function Save-ApiKeys([string[]]$Keys) {
    if (-not (Test-Path -LiteralPath $KeyStoreDir -PathType Container)) {
        New-Item -ItemType Directory -Path $KeyStoreDir -Force | Out-Null
    }
    $lines = @(foreach ($k in $Keys) {
        ConvertTo-SecureString -String $k -AsPlainText -Force | ConvertFrom-SecureString
    })
    [IO.File]::WriteAllLines($KeyStorePath, [string[]]$lines)
}

function Add-SavedApiKeys([string[]]$NewKeys) {
    $saved = Read-SavedApiKeys
    $added = 0
    foreach ($k in $NewKeys) {
        if (-not (Test-ApiKeyFormat $k)) { Write-Warn ('Bỏ qua key sai định dạng: ' + (Hide-ApiKey $k)); continue }
        if ($saved.Contains($k)) { Write-Info ('Key đã có sẵn: ' + (Hide-ApiKey $k)); continue }
        $saved.Add($k)
        $added++
    }
    if ($added -gt 0) { Save-ApiKeys -Keys $saved.ToArray() }
    return $added
}

function Get-ApiKeyPool {
    # Order: saved keys (top to bottom) -> environment keys -> built-in key.
    $pool = New-Object System.Collections.Generic.List[object]
    $seen = New-Object System.Collections.Generic.HashSet[string]
    $n = 0
    foreach ($k in (Read-SavedApiKeys)) {
        $n++
        if ($seen.Add($k)) { $pool.Add([pscustomobject]@{ Token = $k; Source = ('Đã lưu #' + $n) }) }
    }
    foreach ($k in (Split-ApiKeys ($env:DUYFIX_PITVN_API_KEYS + ';' + $env:DUYFIX_PITVN_API_KEY))) {
        if ((Test-ApiKeyFormat $k) -and $seen.Add($k)) { $pool.Add([pscustomobject]@{ Token = $k; Source = 'Biến môi trường' }) }
    }
    if ((Test-ApiKeyFormat $BuiltInApiKey) -and $seen.Add($BuiltInApiKey)) {
        $pool.Add([pscustomobject]@{ Token = $BuiltInApiKey; Source = 'Mặc định' })
    }
    return ,$pool
}

function Show-ApiKeyManager {
    while ($true) {
        Clear-Host
        Show-ActivationBanner -Name 'QUẢN LÝ API KEY PITVN'
        Write-Host ''
        Write-Info 'Khi kích hoạt, tool dùng lần lượt từng key theo thứ tự bên dưới.'
        Write-Info 'Key hết lượt / bị từ chối sẽ tự chuyển sang key tiếp theo.'
        Write-Info ('Lưu tại: ' + $KeyStorePath + ' (mã hoá theo tài khoản Windows)')
        Write-Host ''
        $saved = Read-SavedApiKeys
        for ($i = 0; $i -lt $saved.Count; $i++) {
            Write-Host ('   {0,2}. {1}' -f ($i + 1), (Hide-ApiKey $saved[$i]))
        }
        if ($saved.Count -eq 0) { Write-Host '   (Chưa lưu key nào)' -ForegroundColor DarkGray }
        foreach ($k in (Split-ApiKeys ($env:DUYFIX_PITVN_API_KEYS + ';' + $env:DUYFIX_PITVN_API_KEY))) {
            Write-Host ('    -  {0}  (biến môi trường)' -f (Hide-ApiKey $k)) -ForegroundColor DarkGray
        }
        if (Test-ApiKeyFormat $BuiltInApiKey) {
            Write-Host ('    -  {0}  (mặc định, dùng sau cùng)' -f (Hide-ApiKey $BuiltInApiKey)) -ForegroundColor DarkGray
        }
        Write-Host ''
        Write-Host '   [A] Thêm key      [X] Xoá 1 key      [U] Đưa key lên đầu'
        Write-Host '   [C] Xoá tất cả key đã lưu            [0] Quay lại'
        Write-Host ''
        $choice = (Read-Host '  Chọn').Trim().ToUpperInvariant()
        switch ($choice) {
            '0' { return }
            '' { return }
            'A' {
                Write-Info 'Dán 1 hoặc nhiều key, cách nhau bằng dấu ; hoặc dấu phẩy (ký tự bị ẩn).'
                $secure = Read-Host '  API Key' -AsSecureString
                $plain = ConvertTo-PlainText $secure
                $added = Add-SavedApiKeys -NewKeys (Split-ApiKeys $plain)
                $plain = $null
                if ($added -gt 0) { Write-Ok ('Đã thêm ' + $added + ' key.') } else { Write-Warn 'Không thêm key nào.' }
            }
            'X' {
                $n = 0
                if ([int]::TryParse((Read-Host '  Số thứ tự key cần xoá'), [ref]$n) -and $n -ge 1 -and $n -le $saved.Count) {
                    $removed = $saved[$n - 1]
                    $saved.RemoveAt($n - 1)
                    Save-ApiKeys -Keys $saved.ToArray()
                    Write-Ok ('Đã xoá key ' + (Hide-ApiKey $removed))
                } else { Write-Warn 'Số thứ tự không hợp lệ.' }
            }
            'U' {
                $n = 0
                if ([int]::TryParse((Read-Host '  Số thứ tự key đưa lên đầu'), [ref]$n) -and $n -ge 1 -and $n -le $saved.Count) {
                    $item = $saved[$n - 1]
                    $saved.RemoveAt($n - 1)
                    $saved.Insert(0, $item)
                    Save-ApiKeys -Keys $saved.ToArray()
                    Write-Ok ('Key ' + (Hide-ApiKey $item) + ' sẽ được dùng đầu tiên.')
                } else { Write-Warn 'Số thứ tự không hợp lệ.' }
            }
            'C' {
                if ((Read-Host '  Xoá toàn bộ key đã lưu? Nhập XOA') -ceq 'XOA') {
                    Save-ApiKeys -Keys @()
                    Write-Ok 'Đã xoá toàn bộ key đã lưu.'
                } else { Write-Info 'Đã huỷ.' }
            }
            default { Write-Warn 'Lựa chọn không hợp lệ.' }
        }
        Start-Sleep -Milliseconds 1200
    }
}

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
        throw 'Installation ID không hợp lệ. Chưa gửi yêu cầu CID.'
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

    Write-Info ('Giấy phép Office đã chọn: ' + $LicenseName)
    Write-Info 'Các giấy phép do /dinstid trả về:'
    foreach ($entry in $entries) {
        Write-Info (' - ' + $entry.Name)
    }
    # This is a selection issue, not a Microsoft error code.
    throw 'Không khớp được đúng 1 Installation ID với giấy phép Office đã chọn.'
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
    Write-Ok 'Winmgmt / LicenseManager / wuauserv đang chạy'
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

function Test-KeyProblemMessage([string]$Message) {
    # Server text that means "this API key cannot be used now" (try the next key).
    if ([string]::IsNullOrWhiteSpace($Message)) { return $false }
    return ($Message -match '(?i)(quota|credit|balance|exhaust|exceed|insufficient|rate.?limit|too many|limit reached|out of|expired|unauthori[sz]ed|forbidden|(invalid|wrong|bad|missing|revoked|disabled).{0,20}(api|key|token)|(api|key|token).{0,20}(invalid|expired|revoked|disabled)|hết lượt|hết hạn|hết quota|vượt|không đủ)')
}

function Invoke-CidApi([string]$Iid, [string]$Token) {
    # One request with one key. Kind: Ok | Key (try next key) | Fatal (stop).
    $body = @{ iid = $Iid } | ConvertTo-Json -Compress
    $headers = @{ Authorization = ('Bearer ' + $Token) }
    try {
        $reply = Invoke-RestMethod -Uri $ApiUrl -Method Post -Headers $headers -ContentType 'application/json' -Body $body -TimeoutSec 45 -ErrorAction Stop
    } catch {
        $failure = $_
        $response = $failure.Exception.Response
        if ($null -eq $response) {
            return [pscustomobject]@{ Kind = 'Fatal'; Code = $null; Cid = $null
                Message = 'Không kết nối được máy chủ CID (mạng, TLS hoặc hết thời gian chờ).' }
        }
        $code = $null
        $rawBody = $null
        try { $code = [int]$response.StatusCode } catch { }
        if ($failure.ErrorDetails -and $failure.ErrorDetails.Message) {
            $rawBody = [string]$failure.ErrorDetails.Message
        } else {
            try {
                $stream = $response.GetResponseStream()
                if ($null -ne $stream) {
                    $reader = New-Object System.IO.StreamReader($stream)
                    try { $rawBody = $reader.ReadToEnd() } finally { $reader.Dispose() }
                }
            } catch { }
        }
        $message = Get-CidServerMessage -ResponseText $rawBody -Iid $Iid -Token $Token
        $isKeyProblem = ($code -in @(401, 402, 403, 429)) -or (Test-KeyProblemMessage $message)
        return [pscustomobject]@{
            Kind = $(if ($isKeyProblem) { 'Key' } else { 'Fatal' })
            Code = $code; Cid = $null; Message = $message
        }
    }

    $cid = ([string]$reply.cid) -replace '[ \-]', ''
    if ($cid -match '^(?:[0-9]{48}|[0-9]{54})$') {
        return [pscustomobject]@{ Kind = 'Ok'; Code = 200; Cid = $cid; Message = $null }
    }
    # HTTP 200 without a usable CID: some gateways report quota errors this way.
    $text = $null
    try { $text = $reply | ConvertTo-Json -Compress -Depth 4 } catch { $text = [string]$reply }
    $message = Get-CidServerMessage -ResponseText $text -Iid $Iid -Token $Token
    return [pscustomobject]@{
        Kind = $(if (Test-KeyProblemMessage $message) { 'Key' } else { 'Fatal' })
        Code = 200; Cid = $null
        Message = $(if ($message) { $message } else { 'Máy chủ không trả về CID hợp lệ.' })
    }
}

function Format-CidFailure([object]$Result) {
    $label = switch ($Result.Code) {
        401 { 'Key không hợp lệ' }
        402 { 'Key hết lượt' }
        403 { 'Key bị từ chối' }
        429 { 'Key hết lượt / quá giới hạn' }
        $null { 'Lỗi kết nối' }
        default { $(if ($Result.Kind -eq 'Key') { 'Key không dùng được' } else { 'Lỗi máy chủ' }) }
    }
    $text = $label
    if ($null -ne $Result.Code) { $text += (' (HTTP ' + $Result.Code + ')') }
    if ($Result.Message) { $text += (': ' + $Result.Message) }
    return $text
}

function Request-PhoneCID([string]$Iid, [int]$Step = 3, [int]$Total = 4) {
    # Block truncated IIDs before any HTTP request; preserve leading zeros.
    if ($Iid -notmatch '^[0-9]{45,90}$') {
        Write-Info ('Độ dài IID: ' + $Iid.Length + ' chữ số')
        throw 'Installation ID không hợp lệ. Chưa gửi yêu cầu CID.'
    }
    Write-ActivationStage -Step $Step -Total $Total -Message 'Lấy Confirmation ID (CID) từ máy chủ PITVN'
    $pool = Get-ApiKeyPool
    if ($pool.Count -gt 1) {
        Write-Info ('Có ' + $pool.Count + ' API Key. Key nào hết lượt sẽ tự chuyển sang key tiếp theo.')
    }
    $lastResult = $null
    try {
        for ($i = 0; $i -lt $pool.Count; $i++) {
            $entry = $pool[$i]
            Write-Host ('         Key {0}/{1}  {2}  ({3}) ... ' -f ($i + 1), $pool.Count, (Hide-ApiKey $entry.Token), $entry.Source) -NoNewline
            $result = Invoke-CidApi -Iid $Iid -Token $entry.Token
            if ($result.Kind -eq 'Ok') {
                Write-Host 'OK' -ForegroundColor Green
                Write-Ok ('Đã nhận CID (' + $result.Cid.Length + ' chữ số)')
                return $result.Cid
            }
            Write-Host (Format-CidFailure $result) -ForegroundColor Yellow
            $lastResult = $result
            if ($result.Kind -eq 'Fatal') {
                # Not a key problem: another key would not help and may waste quota.
                throw ('Máy chủ CID từ chối yêu cầu. ' + (Format-CidFailure $result))
            }
        }

        if ($pool.Count -eq 0) { Write-Warn 'Chưa có API Key nào.' }
        else { Write-Warn 'Tất cả API Key đều hết lượt hoặc không dùng được.' }

        while ($true) {
            $secure = Read-Host '         Nhập API Key khác để thử tiếp (Enter để dừng)' -AsSecureString
            $typed = Split-ApiKeys (ConvertTo-PlainText $secure)
            if ($typed.Count -eq 0) {
                throw 'Không còn API Key khả dụng. Vào menu [8] Quản lý API Key để thêm key mới.'
            }
            foreach ($key in $typed) {
                if (-not (Test-ApiKeyFormat $key)) { Write-Warn 'Key sai định dạng, bỏ qua.'; continue }
                Write-Host ('         Key mới  {0} ... ' -f (Hide-ApiKey $key)) -NoNewline
                $result = Invoke-CidApi -Iid $Iid -Token $key
                if ($result.Kind -eq 'Ok') {
                    Write-Host 'OK' -ForegroundColor Green
                    Write-Ok ('Đã nhận CID (' + $result.Cid.Length + ' chữ số)')
                    if ((Read-Host '         Lưu key này cho lần sau? (Y/N)') -match '^(?i)y') {
                        [void](Add-SavedApiKeys -NewKeys @($key))
                        Write-Ok 'Đã lưu key.'
                    }
                    return $result.Cid
                }
                Write-Host (Format-CidFailure $result) -ForegroundColor Yellow
                if ($result.Kind -eq 'Fatal') {
                    throw ('Máy chủ CID từ chối yêu cầu. ' + (Format-CidFailure $result))
                }
            }
        }
    } finally {
        $pool = $null
    }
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

function Get-WindowsCaption {
    try { return [string](Get-CimInstance -ClassName Win32_OperatingSystem -Property Caption -ErrorAction Stop).Caption }
    catch { return 'Windows' }
}

function Activate-WindowsRetail {
    Show-ActivationBanner -Name 'KÍCH HOẠT WINDOWS'
    $edition = Get-WindowsCaption

    Write-ActivationStage -Step 1 -Total 5 -Message 'Kiểm tra giấy phép Windows'
    $products = @(Get-WindowsActivationProducts)
    $active = @($products | Where-Object { $_.LicenseStatus -eq 1 })
    if ($active.Count -gt 0) {
        Write-Ok 'Windows đã có giấy phép hợp lệ.'
        Show-ResultBox -Kind Already -Title 'WINDOWS ĐÃ ĐƯỢC KÍCH HOẠT TỪ TRƯỚC' -Lines @(
            ('Phiên bản  : ' + $edition),
            ('Key cuối   : ' + $active[0].PartialProductKey),
            'Trạng thái : Licensed - không cần làm gì thêm.'
        )
        return
    }

    $pending = @($products | Where-Object { $_.LicenseStatus -ne 1 -and $_.Description -match '(?i)RETAIL' -and $_.Description -notmatch '(?i)VOLUME|MAK|KMS' })
    if ($pending.Count -eq 0) {
        Write-Warn 'Máy chưa cài Product Key Windows Retail.'
        $secureKey = Read-Host '         Nhập Product Key Retail (ký tự bị ẩn, Enter để huỷ)' -AsSecureString
        if ($secureKey.Length -eq 0) { throw 'Đã huỷ: chưa nhập Product Key.' }
        $credential = [pscredential]::new('product', $secureKey)
        $productKey = $credential.GetNetworkCredential().Password.Trim().ToUpperInvariant()
        if ($productKey -notmatch '^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$') {
            throw 'Product Key sai định dạng XXXXX-XXXXX-XXXXX-XXXXX-XXXXX.'
        }
        if ((Read-Host '         Cài key này vào Windows? Nhập INSTALL') -cne 'INSTALL') { throw 'Đã huỷ cài Product Key.' }
        $lastFive = $productKey.Substring(24, 5)
        try {
            [void](Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/ipk', $productKey))
            Write-Ok ('Đã cài Product Key *****' + $lastFive)
        } finally {
            $productKey = $null
            $credential = $null
            $secureKey = $null
        }
        $products = @(Get-WindowsActivationProducts)
        $active = @($products | Where-Object { $_.LicenseStatus -eq 1 })
        if ($active.Count -gt 0) {
            Show-ResultBox -Kind Success -Title 'KÍCH HOẠT WINDOWS THÀNH CÔNG' -Lines @(
                ('Phiên bản  : ' + $edition),
                ('Key cuối   : ' + $active[0].PartialProductKey),
                'Trạng thái : Licensed'
            )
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
        Stop-Activation -Message 'Không xác định được đúng 1 giấy phép Windows Retail cần kích hoạt.' `
            -Detail (Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dli'))
    }
    $target = $pending[0]
    Write-Ok ('Phiên bản : ' + $edition)
    Write-Ok ('Kênh      : Retail  |  Key cuối: ' + $target.PartialProductKey)

    Write-ActivationStage -Step 2 -Total 5 -Message 'Khởi động dịch vụ cấp phép'
    Start-WindowsActivationServices

    Write-ActivationStage -Step 3 -Total 5 -Message 'Lấy Installation ID (IID)'
    $iidOutput = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dti')
    $iid = Get-IidFromText $iidOutput
    Write-Ok ('IID: ' + $iid)

    $cid = Request-PhoneCID -Iid $iid -Step 4 -Total 5

    Write-ActivationStage -Step 5 -Total 5 -Message 'Nạp CID và xác minh kích hoạt'
    $atp = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/atp', $cid)
    if ($atp -match '(?im)^\s*(?:Error:|ERROR CODE:)') {
        Stop-Activation -Message 'Windows từ chối CID (slmgr /atp báo lỗi).' -Detail $atp
    }
    Write-Ok 'Đã nạp CID.'

    # /ato requests online activation. Skip it if /atp has already licensed Windows.
    $licenseStatus = Get-WindowsLicenseState -ActivationId ([string]$target.ID)
    if ($licenseStatus -ne 1) {
        Write-Info 'Chưa Licensed sau khi nạp CID, đang thử xác nhận lại (/ato)...'
        $ato = Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/ato')
        if ($ato -match '(?im)^\s*(?:Error:|ERROR CODE:)') {
            Stop-Activation -Message 'Windows chưa kích hoạt được (slmgr /ato báo lỗi).' -Detail $ato
        }
        $licenseStatus = Get-WindowsLicenseState -ActivationId ([string]$target.ID)
    }

    if ($licenseStatus -eq 1) {
        Write-Ok 'Windows báo LicenseStatus = Licensed.'
        Show-ResultBox -Kind Success -Title 'KÍCH HOẠT WINDOWS THÀNH CÔNG' -Lines @(
            ('Phiên bản  : ' + $edition),
            ('Key cuối   : ' + $target.PartialProductKey),
            'Trạng thái : Licensed (đã xác minh lại với Windows)'
        )
    } else {
        Stop-Activation -Message 'Đã nạp CID nhưng Windows vẫn chưa báo Licensed.' `
            -Detail (Invoke-Cscript -Path "$env:windir\System32\slmgr.vbs" -Arguments @('/dli'))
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
    Show-ActivationBanner -Name 'KÍCH HOẠT OFFICE'
    Write-ActivationStage -Step 1 -Total 4 -Message 'Tìm và kiểm tra giấy phép Office'
    $scripts = @(Get-OfficeScripts)
    if ($scripts.Count -eq 0) {
        throw 'Không tìm thấy OSPP.VBS trong thư mục Microsoft Office. Office chưa cài hoặc là bản Microsoft 365.'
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
        $detail = (@(foreach ($script in $scripts) { Invoke-Cscript -Path $script -Arguments @('/dstatus') }) -join "`n")
        Stop-Activation -Message 'Không có giấy phép Office Retail/MAK nào để kích hoạt bằng CID.' -Detail $detail
    }

    $pending = @($candidates | Where-Object { $_.Status -notmatch '(?i)---LICENSED---' })
    if ($pending.Count -eq 0) {
        Write-Ok 'Office đã có giấy phép hợp lệ.'
        $lines = @(foreach ($c in $candidates) { ('Office     : ' + $c.Name + '  |  Key *****' + $c.LastFive) })
        Show-ResultBox -Kind Already -Title 'OFFICE ĐÃ ĐƯỢC KÍCH HOẠT TỪ TRƯỚC' -Lines ($lines + 'Trạng thái : LICENSED - không cần làm gì thêm.')
        return
    }

    if ($pending.Count -gt 1) {
        Write-Host ''
        Write-Host '         Máy có nhiều giấy phép Office chưa kích hoạt:'
        for ($i = 0; $i -lt $pending.Count; $i++) {
            $item = $pending[$i]
            Write-Host ('         {0}. {1} | {2} | *****{3}' -f ($i + 1), $item.Name, $item.Status, $item.LastFive)
        }
        $choice = Read-Host '         Chọn số thứ tự (0 để huỷ)'
        $number = 0
        if (-not [int]::TryParse($choice, [ref]$number) -or $number -lt 1 -or $number -gt $pending.Count) {
            throw 'Đã huỷ chọn giấy phép Office.'
        }
        $target = $pending[$number - 1]
    } else {
        $target = $pending[0]
    }

    Write-Ok ('Office    : ' + $target.Name)
    Write-Ok ('Kênh      : ' + $target.Description)
    Write-Ok ('Trạng thái: ' + $target.Status + '  |  Key cuối: ' + $target.LastFive)

    # Work from the exact Office installation directory selected above.
    $folder = Split-Path -Parent $target.Ospp
    Push-Location -LiteralPath $folder
    try {
        Write-ActivationStage -Step 2 -Total 4 -Message 'Lấy Installation ID (IID) của Office'
        $iidText = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @('/dinstid')
        try {
            $iid = Get-OfficeIidForLicense -Text $iidText -LicenseName $target.Name
        } catch {
            Stop-Activation -Message $_.Exception.Message -Detail $iidText
        }
        Write-Ok ('IID: ' + $iid.Length + ' chữ số')

        $cid = Request-PhoneCID -Iid $iid -Step 3 -Total 4

        Write-ActivationStage -Step 4 -Total 4 -Message 'Nạp CID và xác minh kích hoạt Office'
        $cidResult = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @(('/actcid:' + $cid))
        if ($cidResult -match '(?im)^\s*ERROR CODE:\s*0x(?!00000000)[0-9a-f]{8}') {
            Stop-Activation -Message 'Office từ chối CID (OSPP /actcid báo lỗi).' -Detail $cidResult
        }
        Write-Ok 'Đã nạp CID.'

        $activationResult = Invoke-Cscript -Path '.\OSPP.VBS' -Arguments @('/act')
        if ($activationResult -match '(?im)^\s*ERROR CODE:\s*0x(?!00000000)[0-9a-f]{8}') {
            Stop-Activation -Message 'Office chưa kích hoạt được (OSPP /act báo lỗi).' -Detail $activationResult
        }

        $current = @(Get-OfficeRecords -Ospp $target.Ospp | Where-Object { $_.Sku -eq $target.Sku })
        if (@($current | Where-Object { $_.Status -match '(?i)---LICENSED---' }).Count -gt 0) {
            Write-Ok 'Office báo LICENSE STATUS = LICENSED.'
            Show-ResultBox -Kind Success -Title 'KÍCH HOẠT OFFICE THÀNH CÔNG' -Lines @(
                ('Office     : ' + $target.Name),
                ('Key cuối   : ' + $target.LastFive),
                'Trạng thái : LICENSED (đã xác minh lại với OSPP)'
            )
        } else {
            $status = (@($current | ForEach-Object { 'LICENSE STATUS: ' + $_.Status }) -join "`n")
            Stop-Activation -Message 'Đã nạp CID nhưng Office vẫn chưa báo LICENSED.' -Detail $status
        }
    } finally {
        Pop-Location
    }
}

function Get-FailureHint([string]$Message) {
    if ($Message -match '(?i)API Key') { return 'Thêm key mới tại menu [8] Quản lý API Key rồi chạy lại.' }
    if ($Message -match '(?i)kết nối|mạng|TLS') { return 'Kiểm tra Internet / tường lửa rồi chạy lại.' }
    if ($Message -match '(?i)administrator') { return 'Đóng CMD, chuột phải > Run as administrator.' }
    if ($Message -match '(?i)huỷ') { return 'Không có thay đổi nào trên máy.' }
    return 'Chụp màn hình toàn bộ cửa sổ này và gửi cho kỹ thuật viên.'
}

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if ($Product -eq 'Keys') {
        Show-ApiKeyManager
        return
    }
    if (-not (Test-Admin)) { throw 'Cần chạy CMD bằng quyền Administrator.' }
    if ($Product -eq 'Windows') { Activate-WindowsRetail }
    else { Activate-OfficeRetail }
} catch {
    $title = if ($Product -eq 'Office') { 'KÍCH HOẠT OFFICE CHƯA THÀNH CÔNG' } else { 'KÍCH HOẠT WINDOWS CHƯA THÀNH CÔNG' }
    $lines = @()
    if ($script:ActivationStage) { $lines += ('Dừng tại   : Bước ' + $script:ActivationStage) }
    $lines += ('Lý do      : ' + $_.Exception.Message)
    $lines += ('Gợi ý      : ' + (Get-FailureHint $_.Exception.Message))
    Show-ResultBox -Kind Fail -Title $title -Lines $lines
}
