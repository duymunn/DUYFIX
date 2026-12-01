# DUYFIX v1.9.1 — Active Office MAK / Retail detection fix

## Fix Office Professional Plus 2021 license detection

Previous v1.9 filtered only `RETAIL` entries from `ospp.vbs /dstatus`. As a result, a legitimate pre-installed `VOLUME_MAK` key on Office Professional Plus 2021 could be incorrectly described as missing, prompting needless key re-entry.

Version 1.9.1:
- Reads actual installed Office licenses with `ospp.vbs /dstatus`, including Retail and `VOLUME_MAK`.
- Selects an unlicensed, phone-eligible Office license and shows its name, channel, status, and only the last five key characters.
- Keeps `/dinstid` -> direct IID/CID request -> `/actcid:<CID>` -> `/act`.
- If a phone-eligible license cannot be determined, prints the existing `ospp.vbs /dstatus` output rather than **claiming the product key is absent** or asking for another key.
- Does not overwrite or remove an installed Office key.
- Does not add KMS/MAK-unsupported workarounds; Microsoft documents MAK telephone activation for eligible volume license keys.
- Windows Active unchanged; menu 6–7 remain paused.

**Validation:** GitHub source and menu/launcher revisions verified. Activation has not been tested against this user's Office installation. The Office Activation Wizard screenshot alone cannot verify the installed channel or whether the IID and CID will be accepted.

Run in elevated CMD:

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

---

# Previous version notes: v1.9

## Active Office (menu 2)

- **Step 1:** Find `OSPP.VBS` under both `Program Files (x86)\Microsoft Office` and `Program Files\Microsoft Office`; change the current directory to the selected script's folder before running commands.
- **Step 2:** Run `cscript ospp.vbs /dinstid` and parse the Installation ID.
- **Step 3:** Send IID using the same configured direct CID API as Windows Active. In CMD, display `API Key: ****` and stage progress `0% → 25% → 50% → 100%`. No API URL or API response JSON is printed during a successful request.
- **Step 4:** Run `cscript ospp.vbs /actcid:<CID>`, then `cscript ospp.vbs /act`. Read the final Office license state using `ospp.vbs /dstatus`.

If no eligible Retail key is installed, DUYFIX prompts for a legitimately held Office key and asks before using `ospp.vbs /inpkey:`. If multiple unactivated Retail licenses are detected, it asks which license to process. No MAK/KMS or Microsoft 365 subscription activation flow is added.

The original direct CID provider configuration remains in public source as requested by the repository owner. Masking API Key in CMD is **display-only**, not source-code obfuscation.

Menu 1 Windows Active unchanged. Menu 6 and 7 remain paused. The supported commands depend on the installed Office edition and the OSPP tooling shipped with it.

**Verification:** GitHub source has been statically checked; no Windows machine, live PITVN request, or real Office license was used to test this release.

---

# Previous version notes: v1.8.1

## v1.8.1 - PITVN display

Trong mục **1. Windows Active**, bước [3] hiển thị `API Key: ****` (chỉ che thông tin trong cửa sổ lệnh). Hiển thị tiến trình theo mốc `0%`, `25%`, `50%` (chờ PITVN trả lời) và `100%` (CID đã nhận và xác thực định dạng). Đây là **mốc bước xử lý**, không phải tỷ lệ thời gian/bytes hoàn thành trên máy chủ. Nếu yêu cầu lỗi hoặc hết thời gian, chương trình không in 100%.

Module không in ra toàn bộ JSON trả về từ PITVN ở bước [3]; xử lý CID trong bộ nhớ. Khóa thật vẫn tồn tại trong mã nguồn công khai theo cấu hình hiện tại; việc che dấu sao không che khóa khỏi người xem GitHub.


Mục **1. Windows Active** sử dụng quy trình kích hoạt Windows Retail qua điện thoại. Khi máy chưa cài Retail key, DUYFIX cho nhập và xác nhận cài key trước.

Bốn bước khi thực hiện kích hoạt:

1. `sc config Winmgmt start= demand` rồi `net start Winmgmt`; `sc config LicenseManager start= auto` rồi `net start LicenseManager`; `sc config wuauserv start= auto` rồi `net start wuauserv`. Các lệnh cấu hình thay đổi startup type của dịch vụ.
2. `cscript %windir%\system32\slmgr.vbs /dti`; đọc `Installation ID` từ đầu ra.
3. POST JSON `{"iid":"..."}` tới endpoint PITVN `https://tritran.pitvncommunity.com/api/cid`, gửi header `Authorization: Bearer <configured key>`, đọc `cid` từ phản hồi.
4. Chạy `cscript slmgr.vbs /atp <cid>` rồi `cscript slmgr.vbs /ato`, đọc lại `LicenseStatus`.

API Key PITVN được cấu hình trực tiếp trong **module Windows Active** theo yêu cầu của chủ repository. Repository này công khai; key trong commit có thể được truy cập qua lịch sử Git. Không sao chép key ra README hay log.

Mục **2. Active Office** giữ nguyên quy trình hiện tại. Mục **6 và 7** tiếp tục tạm dừng, chọn vào chỉ hiện thông báo.

Lệnh chạy CMD (Administrator):

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

**Tình trạng kiểm thử:** Mã đã được cập nhật trên GitHub; chưa kiểm thử trong Windows thực tế với request PITVN và một IID hợp lệ. DUYFIX không thể bảo đảm Microsoft chấp nhận CID, chỉ hiển thị kết quả do Windows trả về.

---

# Archive: DUYFIX v1.7 notes

## PITVN API Key: secure configuration

DUYFIX is a **public** GitHub repository. Do **not** commit a live PITVN API Key or put it in `DuyFix.ps1`, `DuyFix.PhoneActivation.ps1`, or the README. Git history and caches can preserve leaked credentials even if subsequently removed.

The activation module supports the optional, **process-scoped** environment variable `DUYFIX_PITVN_API_KEY`. When set, it is used automatically after the user explicitly approves sending the installation ID (IID); otherwise DUYFIX prompts for the key securely. The variable is not written into repository files or into persistent system/user environment variables.

Example for a technician to use on one computer (enter the key at a hidden prompt):

```cmd
powershell -NoProfile -Command "$s=Read-Host 'PITVN API Key' -AsSecureString; $c=[pscredential]::new('pitvn',$s); $env:DUYFIX_PITVN_API_KEY=$c.GetNetworkCredential().Password; try { iex (irm 'https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1') } finally { Remove-Item Env:\DUYFIX_PITVN_API_KEY -ErrorAction SilentlyContinue }"
```

**Limitation:** Environment variables configured this way work only in that one PowerShell process. For unattended deployment across many customer PCs *without exposing the provider key*, a protected server-side relay is needed (for example, a serverless function storing the PITVN key as a secret, authenticating technicians, and rate limiting). GitHub Actions secrets alone do not turn a static GitHub repository into such a relay.

## Start from CMD (Run as Administrator)

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

Menu:
1. Active Windows (Retail - Phone)
2. Active Office (Retail - Phone)
3. Windows license cleanup preview (no removal)
4. Office license cleanup preview (no removal)
5. Office uninstall preview (no removal)
6. WPS removal **PAUSED** (does not execute)
7. 360 removal **PAUSED** (does not execute)
0. Exit

### Phone activation

Module: `DuyFix.PhoneActivation.ps1`, fetched from an immutable GitHub commit. Existing **Retail** product keys only. No key installation or key removal. Windows uses the installed licensing product's OfflineInstallationId (fallback: `slmgr.vbs /dti <ActivationID>`) and `slmgr.vbs /atp <CID> <ActivationID>`. Office checks suitable OSPP.VBS Retail records, uses `/dinstid` and `/actcid:<CID>`. Microsoft 365 subscriptions are not supported by this OSPP flow.

For both paths, the user chooses a CID from PITVN (after explicitly approving IID transfer) or enters a legitimately obtained CID. The user must type `APPLY` to install the CID. The program checks the corresponding license afterwards. An authenticated PITVN POST has **not** been tested on a real target PC.

Protect API keys: enter when prompted; never commit them to public GitHub. The tool cannot guarantee Microsoft will accept a CID, even when correctly formatted. Follow the applicable license terms and check official activation status.

### Testing and safety

**No live Windows/Office activation test has been performed for v1.7.** Review the module before using on customer devices, back up where appropriate, and test only on properly licensed, authorized systems. The script downloaded from the moving `main` branch should not be used in untrusted environments. Antivirus may block remote PowerShell execution.

---

# Archive: DUYFIX v1.6 (previous design; 360 now paused)

## Lệnh CMD (menu)

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

Menu mục **7. Gỡ phần mềm 360** gọi module `Remove360.ps1` bản cố định. Chỉ cần chọn 7, module sẽ tự:

1. Yêu cầu UAC nếu chưa có quyền Administrator.
2. Tìm ứng dụng Qihoo/360 từ uninstall registry (HKLM/HKCU, 32/64-bit).
3. Chạy trình gỡ đã đăng ký; dùng chế độ im lặng nếu đăng ký hoặc là MSI/Inno với tham số có thể nhận diện.
4. Nếu phần mềm vẫn đăng ký, dừng dọn cưỡng bức và thông báo. Một số bản 360 có thể cần bấm xác nhận trong trình gỡ.
5. Khi ứng dụng đã gỡ, quét process/service/driver/task trỏ về thư mục 360 đã xác định; dọn đúng các thành phần đó, nhánh registry riêng của 360, thư mục 360 được chỉ định.
6. Kiểm tra lại và thông báo thành phần còn sót, yêu cầu người dùng **tự reboot nếu cần**.

**Không tự khởi động lại.** **Không dùng file EXE tham khảo**.

Quan trọng: Đây là code chưa được kiểm thử chạy trên Windows có 360. Không thể cam kết xóa sạch 100% với mọi bản 360, nhất là driver tự bảo vệ, uninstaller yêu cầu thao tác, bản portable/Store hoặc các thư mục ngoài phạm vi. Chế độ này có thao tác xóa thực sự và có thể xóa cấu hình/dữ liệu cá nhân của sản phẩm 360 (như profile trình duyệt). Hãy thử trên máy ảo/snapshot hoặc thiết bị được phép thao tác; sao lưu dữ liệu quan trọng trước.

Các mục 1–6 vẫn là phần kiểm tra và xem trước như v1.5, chưa tự kích hoạt hoặc thực hiện gỡ hàng loạt.

## Bảo mật

Không đưa PITVN API Key thật lên GitHub. Script từ nhánh `main` thay đổi theo commit; nên kiểm tra mã và dùng bản pin cố định trước khi triển khai rộng. Các lệnh tải chạy trực tiếp từ Internet có rủi ro chuỗi cung ứng.

---

# Lịch sử: DUYFIX v1.5 — Interactive menu

Chạy từ CMD (hoặc PowerShell) bằng một lệnh; mặc định mở menu 7 chức năng:

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

Các chức năng trong bản 1.5:
1. Active Windows: chỉ chẩn đoán trạng thái/license và C020/C008; chưa kích hoạt
2. Active Office: liệt kê phần mềm Office, thử đọc license với OSPP.VBS nếu có; chưa kích hoạt
3. Xóa Windows key/crack: xem trước, không xóa
4. Xóa Office key/crack: xem trước, không xóa
5. Gỡ Office: liệt kê từ uninstall registry, chọn một hoặc ALL (xem trước), chưa gỡ
6. Gỡ WPS Office: phát hiện từ uninstall registry, chưa gỡ
7. Gỡ phần mềm 360: phát hiện từ uninstall registry, chưa gỡ

0. Thoát.

Đây là **bản menu/preview**, không thực hiện xóa key, file, task, service hoặc gỡ cài đặt. Hãy kiểm tra danh sách nhận diện trước khi thêm các thao tác xóa có xác nhận, sao lưu và biện pháp khôi phục. Bộ lọc danh sách phần mềm không bảo đảm phát hiện mọi loại cài đặt, đặc biệt ứng dụng Store, bản portable và thành phần lỗi.

Các chế độ riêng của script vẫn có: `--dry-run`, `--api-test`, `--cid-test`, `--self-test`. Không thử nghiệm CID thật hay kích hoạt Windows/Office ở bản menu này.

**Bảo mật:** Script tải và thực thi nội dung mới nhất trên `main`; kiểm tra nội dung mã nguồn trước khi chạy. Không được đưa API Key cá nhân lên repository. Dùng git commit cố định khi phát hành bản cho khách. Phần mềm có thể chạy trong RAM nhưng hệ thống vẫn có thể lưu nhật ký bảo mật.

---

# DUYFIX v1.5

Windows activation diagnostics, optional PITVN endpoint connectivity test and CID-request test. **No Windows activation changes** in this version. Intended for appropriately licensed Windows machines.

## How to run (CMD)

Recommended no-file command, tested by the user on Windows 10 only for earlier versions; v1.3 requires a real Windows test:

```cmd
powershell.exe -NoProfile -Command "$ErrorActionPreference='Stop';$u='https://raw.githubusercontent.com/duymunn/DUYFIX/d2a02f8fe9be8271dc16d5eb88dce36fa18d960c/DuyFix.ps1';$s=(Invoke-WebRequest -UseBasicParsing -Uri $u -TimeoutSec 30).Content;if(-not $s.StartsWith('# DUYFIX-PS1: 1.3')){throw 'Unexpected version'};& ([scriptblock]::Create($s)) -Mode '--dry-run'"
```

Switch `--dry-run` to `--self-test` or `--api-test` as needed.

Alternative using the short CMD launcher in GitHub (creates one downloaded CMD file; the child PowerShell script runs from memory):

```cmd
curl.exe -fsSL "https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.cmd?v=1.4" -o "%TEMP%\DuyFix.cmd" && (call "%TEMP%\DuyFix.cmd" --dry-run & del /f /q "%TEMP%\DuyFix.cmd" >nul 2>&1)
```

If CMD is forcibly closed during the latter command, the downloaded CMD file may remain. The first, fileless command avoids this cleanup dependency. Neither method can promise to erase Windows histories, OS logging or traces from network devices.

## Modes

- `--self-test`: Check that code starts; no licensing query or PITVN request.
- `--dry-run`: Read local Windows licensing and service status; no changes.
- `--api-test`: Run read-only diagnostics and send an unauthenticated HEAD request; an HTTP 404 or 405 is **not** proof that POST GetCID works.
- `--cid-test`: Only for eligible, unactivated installations. Asks for approval, IID submission and a hidden API key, then validates the returned CID in memory. Does not apply CID or activate Windows. An API request may consume provider credits.

## Security notes

The PowerShell URL references a fixed Git commit. Never publish a real PITVN API Key in this repository. Anyone with control of the target PC may still inspect data in a running process; this is not secure API-key storage. Review code before running. No test against PITVN's authenticated POST endpoint was carried out during the v1.3 update.


## Short CMD command (v1.4, read-only default)

The shortest practical command with the existing public GitHub repository is:

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

This executes whatever is currently on the `main` branch. Review the script before use; it is not pinned to a revision. No DUYFIX file is written to disk by this command. For a fixed revision use the commit-pinned URL in the longer command above. By default, the script runs `--dry-run`.

C008 commonly relates to activation limit/key-use issues, particularly Retail. C020 specifically means a MAK exceeded its activation limit. Classification should read both the observed error code and license channel rather than infer one from the other. An already licensed PC is never flagged from its channel alone. These are diagnostic outputs, not instructions to bypass license limits.
