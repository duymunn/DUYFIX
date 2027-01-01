# DUYFIX v2.3.6 — Office Active không bị license KMS chặn

- Máy có license KMS (tạm thời) và một key Retail/MAK chưa kích hoạt: tool bỏ qua KMS và lấy CID cho key Retail/MAK ngay, không hỏi.
- Kết quả chỉ xét theo đúng key đã chọn. Lỗi `/actcid` hoặc `/act` của key khác (như KMS) không còn làm tool báo thất bại.
- `/act` chỉ chạy khi nạp CID xong mà key vẫn chưa Licensed.
- Vẫn hỏi `Enter / T` khi Office đã có license Retail/MAK/tài khoản Microsoft, hoặc khi phát hiện `sppc.dll` không phải của Microsoft.

---

# DUYFIX v2.3.5 — Windows Active lấy CID ngay

- Bỏ bước thử `/ato` trước khi lấy CID và bỏ câu hỏi `Enter / K / 0` với key OEM. Mọi key Retail, OEM, MAK chạy thẳng tới bước lấy CID.
- Key mặc định của bộ cài không lấy được CID, nên tool chuyển sang key BIOS hoặc hỏi nhập key.
- `/ato` chỉ còn chạy sau khi nạp CID mà Windows vẫn chưa Licensed.

---

# DUYFIX v2.3.4 — Nhận diện Office đã kích hoạt

- Office Active kiểm tra mọi license Office trước khi lấy CID: Retail, MAK, KMS (`ospp.vbs /dstatus`) và license theo tài khoản Microsoft (`vNextDiag.ps1`).
- Office đã kích hoạt nhưng máy còn key cũ: báo đã kích hoạt, liệt kê key cũ, chỉ lấy CID nếu KTV chọn `T`.
- Windows không ghi nhận license nào nhưng thư mục Office có `sppc.dll` không phải của Microsoft: báo `[CHECK]`, không tự lấy CID, không xoá file.
- Một key chỉ hiện một lần dù máy có nhiều file `OSPP.VBS`.

**Kiểm thử:** 14 tình huống Office giả lập. Chưa chạy trên máy Windows thật.

---

# DUYFIX v2.3.3 — Tự chuyển API Key khi hết lượt

- API key đặt sẵn trong danh sách `$ApiKeys` ở đầu `DuyFix.PhoneActivation.ps1`, dùng chung cho Windows và Office. Không có menu quản lý key và không hỏi KTV.
- Key 1 hết lượt hoặc bị từ chối (HTTP 401/402/403/429, hoặc máy chủ báo hết quota/hết hạn) thì tự dùng key 2, rồi các key sau.
- Lỗi khác (IID bị từ chối, lỗi máy chủ, mất mạng) thì dừng, không gọi key tiếp theo.
- Thêm key 2: thêm một dòng vào `$ApiKeys`, merge vào `main`, Cloudflare `/w` sẽ dùng ngay. `DuyFix.cmd` và link GitHub raw chỉ nhận key mới sau khi ghim lại commit SHA.

**Kiểm thử:** 11 tình huống với máy chủ HTTP giả lập. Chưa thử với phản hồi hết lượt thật của PITVN.

---

# DUYFIX v2.3.2 — Windows Active: key OEM/BIOS và Windows không phải tiếng Anh

- **Windows tiếng Trung và ngôn ngữ khác:** đọc Installation ID từ WMI (`OfflineInstallationId`) thay vì tìm nhãn tiếng Anh trong `slmgr /dti`. Thông báo của module và menu dùng chữ không dấu để console không hiện ô vuông.
- **Kênh key:** nhận Retail, OEM (`OEM_DM`, `OEM_COA`, `OEM_SLP`) và MAK. KMS không dùng luồng CID.
- **Thứ tự chọn key:** key đã cài → key OEM trong BIOS (chỉ khi trùng edition) → hỏi nhập key. Key mặc định của bộ cài chỉ được thử `/ato` (giấy phép số). Nếu key `OEM_DM` đang cài khác key BIOS của máy (ổ đĩa clone), dùng key BIOS.
- **Key OEM** thử `/ato` trước; nếu lỗi, KTV chọn lấy CID, nhập key khác hoặc quay lại.
- `/dti`, `/atp`, `/ato` chạy đúng ActivationID của key đã chọn.

Module `DuyFix.PhoneActivation.ps1` 2.3.0. Luồng Office Active không đổi.

**Kiểm thử:** mô phỏng 15 tình huống bằng PowerShell 7 với dịch vụ cấp phép giả lập. **Chưa chạy trên máy Windows thật.**

**Phát hành:** các file ghim nhau theo commit SHA, nên merge vào `main` bằng *merge commit*, không dùng squash/rebase.

---

# DUYFIX v2.3.1 — Change Office Volume - Retail

Menu **3** hiện là `Change Office Volume - Retail`, thay cho `Windows Repair` ở menu chính. Các mục Windows Active (1), Office Active (2), Office Repair (4), 5–7 giữ nguyên.

Đây là **thay SKU/kênh cài đặt Office Click-to-Run bằng Microsoft Office Deployment Tool**, không phải tạo key, chuyển quyền cấp phép, kích hoạt trái phép hoặc sao chép cơ chế sửa license của C2R-R2V-AIO.

### Lựa chọn (mục 3)

1. Office LTSC Professional Plus **2021 Volume** — `ProPlus2021Volume` / `PerpetualVL2021`
2. Office Home & Business **2024 Retail** — `HomeBusiness2024Retail` / `Current`
3. Office LTSC Professional Plus **2024 Volume** — `ProPlus2024Volume` / `PerpetualVL2024`
4. Office Professional Plus **2024 Retail** — `ProPlus2024Retail` / `Current` — ODT nhận diện ID này, nhưng phải có giấy phép/entitlement phù hợp; **không đồng nghĩa Microsoft bán SKU Retail này đại trà**.

Office Home & Business 2024 **Volume (LTSC)** không có trong danh sách ODT chính thức, do đó không được hiển thị như một phiên bản Volume có thể cài.

### Biện pháp bảo vệ

- Chỉ làm việc khi xác định được đúng **một bộ Office Click-to-Run** thuộc allowlist, không tự sửa Microsoft 365/Visio/Project hoặc máy có nhiều SKU.
- Giữ nguyên kiến trúc Office (32/64-bit) và ngôn ngữ; dùng XML cấu hình ODT được tạo bằng DOM.
- Hiển thị cấu hình và cho phép **review-only**; khi thực thi phải có quyền Administrator, đóng các ứng dụng Office, ODT `setup.exe` có chữ ký số Microsoft, và hai lần xác nhận rõ ràng.
- **Tải trước bộ cài đích** bằng `ODT /download`, kiểm tra dữ liệu đã tải, rồi mới `ODT /configure`. Nếu tải lỗi, không gỡ Office cũ.
- ODT có thể gỡ bản đang có và làm mất kích hoạt; cần lưu Outlook PST và tài liệu quan trọng trước khi thao tác. SKU mới vẫn cần license hợp lệ.
- Chỉ thông báo chuyển xong nếu registry Click-to-Run có ProductReleaseId của SKU đích; chưa xác minh trạng thái kích hoạt là Licensed.

**Không thay đổi luồng API PITVN hoặc logic Windows/Office Active đang dùng.** Module: [`DuyFix.OfficeConvert.ps1`](DuyFix.OfficeConvert.ps1). Giao diện Cloudflare: `/w` (DUYFIX 2.3.1), `/convert` (Office Convert 1.1.0).

Tài liệu: [ODT product IDs](https://learn.microsoft.com/en-us/previous-versions/troubleshoot/microsoft-365/microsoft-365-apps/office-suite-problems/product-ids-supported-office-deployment-click-to-run), [Deploy LTSC 2024](https://learn.microsoft.com/en-us/office/ltsc/2024/deploy), [Deploy LTSC 2021](https://learn.microsoft.com/en-us/office/ltsc/2021/deploy).

**Kiểm thử:** Đã rà soát mã và bộ lọc tĩnh; chưa thực hiện gỡ/cài Office trên máy Windows thật. Hãy kiểm tra trên máy thử nghiệm có giấy phép và bản sao lưu trước khi dùng cho khách.

---

## Lịch sử trước v2.3.1
# DUYFIX v2.2.1 — Windows Active key and IID display

Chỉ thay đổi hai dòng hiển thị của Windows Active (giữ nguyên quy trình kích hoạt):

```text
[1/5] Dang kiem tra giay phep Windows
[OK] Windows Retail | Key : ABCDE

[3/5] Dang lay Installation ID
[OK] IID: <toan bo Installation ID do Windows tra ve>
```

- Key: hiển thị chính xác năm ký tự cuối của Product Key đã cài.
- IID: hiển thị đầy đủ mọi chữ số, kể cả số 0 đầu dãy, từ `slmgr.vbs /dti`.
- Office Active, CID API, Windows Repair và Office Repair không thay đổi.
- Khi chia sẻ ảnh CMD hoặc log, lưu ý IID đầy đủ sẽ xuất hiện trong ảnh.

Chưa kiểm thử trực tiếp trên máy thật; đã xác minh các file và đường dẫn commit GitHub.

---

# Previous version: DUYFIX v2.2

## Thay đổi

- Windows Active bắt đầu bằng một dòng `[LOADING]` ngay khi chọn menu, tiếp theo là tiêu đề duy nhất của module.
- Bỏ thanh `Write-Progress`, thanh ASCII và các dòng `10%, 20%, 30%...`. Hiển thị `[1/5] Dang kiem tra giay phep Windows` và một vài trạng thái `[OK]`, `[SUCCESS]` hoặc lỗi thật.
- Office Active cũng dùng giao diện một dòng theo từng bước, **không thay đổi trình tự kích hoạt Office**.
- Lần truy vấn giấy phép Windows đầu tiên dùng `Get-CimInstance -Filter` và `-Property` để giới hạn các đối tượng/thuộc tính được đọc, thay vì quét toàn bộ `SoftwareLicensingProduct` ở phía PowerShell.
- Sau khi cài Product Key trên máy mới, dùng lại truy vấn có bộ lọc.
- Bước cuối Windows: áp dụng CID bằng `slmgr.vbs /atp`, kiểm tra trạng thái **của đúng ActivationID**. Nếu `LicenseStatus=1`, dừng và báo thành công; **không chạy `/ato` không cần thiết**. Chỉ chạy `/ato` nếu chưa Licensed, rồi kiểm tra lại. Microsoft phân biệt `/atp` là kích hoạt bằng CID với `/ato` là thử kích hoạt trực tuyến.
- Giữ nguyên API, Product Key và các thành phần Windows Repair/Office Repair; mục gỡ WPS/360 tiếp tục tạm khóa.

Các bước hiển thị là trạng thái công việc, **không phải thanh thời gian giả lập**. Không ghi hoặc hiển thị thời gian chi tiết. Bản 2.2 được rà soát tĩnh trên GitHub; **chưa kiểm tra thời gian thực tế trên máy khách** và không cam kết tổng thời gian cụ thể.

### Chạy trong CMD Administrator

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

Tham khảo:
- https://learn.microsoft.com/en-us/powershell/module/cimcmdlets/get-ciminstance
- https://learn.microsoft.com/en-us/windows-server/get-started/activation-slmgr-vbs-options
- https://support.microsoft.com/en-us/windows/activation/activate-windows-online-or-offline-using-installation-and-confirmation-id

---

# Previous release: DUYFIX v2.1

## Những thay đổi về giao diện

Bản này thay đổi phần hiển thị CMD của **Windows Active (1)** và **Office Active (2)**. Khi chọn một trong hai mục, DUYFIX in ngay `[LOADING] Dang nap module kich hoat...` **trước khi tải module từ GitHub**; việc kiểm tra WMI và OSPP cũng có trạng thái mở đầu thay vì một dòng tiêu đề rồi trống lâu.

Sau khi nạp module, DUYFIX hiển thị các mốc công việc dạng `[2/5] [##--------] 20% Dang chuan bi dich vu`, với thanh tiến trình `Write-Progress` và log từng mốc. Phần trăm là **mốc hoàn thành từng bước**, không phải ước lượng thời gian máy chủ sẽ xử lý.

### Windows Active

1. Kiểm tra trạng thái giấy phép, chỉ hỏi key khi chưa có Retail key.
2. Cấu hình/khởi động ba dịch vụ Winmgmt, LicenseManager, wuauserv; nếu dịch vụ đã chạy thì không gọi `net start` vô ích. Các thông báo `NET HELPMSG 2182` được ẩn khỏi console.
3. Lấy Installation ID bằng `slmgr.vbs /dti` và chỉ hiện **độ dài**, không in toàn bộ IID.
4. Gửi IID đã xác minh tới API, hiển thị `API Key: ****` và giữ tiến độ ở mốc "đang chờ" cho đến khi có phản hồi.
5. Nạp CID bằng `slmgr /atp`, kích hoạt bằng `slmgr /ato`, kiểm tra `SoftwareLicensingProduct.LicenseStatus`. Chỉ báo `[SUCCESS]` và `100%` nếu Windows xác nhận trạng thái 1.

### Office Active

1. Tìm và đọc Office license qua `ospp.vbs /dstatus`; bỏ qua bản ghi Grace giả trùng, giữ lựa chọn khi có nhiều giấy phép hợp lệ.
2. Chọn đúng `Installation ID for: <license>` qua `/dinstid`.
3. Gửi IID/nhận CID bằng chính luồng API hiện có.
4. Áp dụng `/actcid`, chạy `/act`, đọc lại `/dstatus`. Chỉ báo `[SUCCESS]` và `100%` nếu giấy phép đã chọn ở trạng thái `LICENSED`.

Thông báo HTTP lỗi vẫn hiển thị `[HTTP]` và `[SERVER RESPONSE]` nếu dịch vụ cung cấp, đồng thời ghi lại bước đang xảy ra lỗi `[FAILED AT]`. Không tự động retry API, không thay đổi logic key hay quyền cấp phép.

Các mục Windows Repair, Office Repair, mục 5, và mục 6–7 tạm dừng **không thay đổi**.

### Chạy thử

Mở CMD bằng Administrator:

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

**Kiểm thử:** Đã kiểm tra mã trên GitHub và các điểm gọi API/cấp phép bằng rà soát tĩnh. Chưa chạy trực tiếp trên PC Windows/Office để xác nhận giao diện, dịch vụ, hay CID thực tế trong bản 2.1; nên thử trên máy đã kích hoạt để quan sát nhánh bỏ qua, sau đó máy có giấy phép hợp lệ.

---

# Previous release: DUYFIX v2.0.5

When `ospp.vbs /dstatus` reports both `Office21ProPlus2021MSDNR_Retail` and `Office21ProPlus2021R_Grace` on the same Office Professional Plus 2021 installation, these are **two license records**, not proof of two Office installations or any previous crack.

**Fix:** Before offering Office license choices, exclude the `RETAIL(Grace)` / `_Grace` entry (and KMS, Visio, Project). Select only Office Retail/MAK records that contain an installed key's last five characters. If exactly one non-Grace, unactivated key remains, use it automatically; if several remain, show the interactive list. An installed Retail key may itself have status `OOB_GRACE` while unactivated, so do **not** filter on license status `OOB_GRACE`.

This does not remove any Office key, Grace record, installer, application, or licensing data, and does not change the existing `/dinstid` → PITVN → `/actcid` → `/act` workflow. Windows Active/Repair modules remain unchanged; menu 6 and 7 remain paused.

**Validation:** Checked GitHub source and simulated both the dual-record case and multiple real non-Grace licenses. Not yet verified on a new customer PC. A license's channel label and successful activation do not independently establish the user's legal licensing entitlement.

---

# Previous release: DUYFIX v2.0.4

## Confirmed root cause of Windows CID HTTP 400

On Windows, `slmgr.vbs /dti` produced a full decimal Installation ID, but DUYFIX printed `IID length: 1 digits` and sent the API only the first character. The bug was in PowerShell array handling, not a verified PITVN service outage:

```powershell
# Old: Select-Object yields a scalar string when one item is present.
$ids = @(...) | Select-Object -Unique
$iid = [string]$ids[0]    # first character, NOT full Installation ID

# New: wrap the final pipeline result to guarantee an array.
$candidates = @( ... )
$ids = @($candidates | Select-Object -Unique)
$iid = [string]$ids[0]    # full Installation ID
```

The module also checks that the IID consists of 45–90 decimal digits **before any POST**. Invalid or truncated IIDs are blocked locally and will not be submitted to PITVN.

**Office Active:** No functional changes in v2.0.4. Field tests previously reported two successful Office activations; no claim is made that Windows CID is now accepted until retested on a real machine. The previous HTTP error diagnosis logic is retained.

Run from an elevated CMD:

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

---

# Previous release: DUYFIX v2.0.3

## Windows Active: HTTP 400 at [3] GET CONFIRMATION ID

Field report: Windows services were started and `slmgr.vbs /dti` produced an Installation ID. The subsequent HTTPS CID request was rejected with `HTTP 400 Bad Request`. This HTTP response is **not** a Windows `slmgr.vbs` error and does not establish that the Product Key is invalid. `/atp` and `/ato` were not run.

Module `DuyFix.PhoneActivation.ps1` **v1.9.4** now:
- Shows IID length (not the full IID) before the HTTP request;
- Displays HTTP status and any readable error `message`, `detail`, `error_description`, or `error` field provided by the server;
- Redacts API tokens, long IID digit strings, and URLs from server diagnostics;
- Never guesses what caused the HTTP 400, alters the IID, or automatically retries failed CID requests;
- Leaves the successful CID request, Office license selection and activation flows unchanged.

If the server does not return an accessible error detail, the program reports that honestly. Diagnose API behavior against its actual documented contract and response; do not infer a license issue from HTTP 400 alone.

Field verification: **Office Active was reported successful on two separate PCs**. Windows CID request on the reported PC was rejected; the detailed server error has not yet been obtained. This update was verified by source inspection and GitHub file reads, not by a live PITVN request.

Run from elevated CMD:

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

---

# Earlier release: DUYFIX v2.0.2

## Reported issue and fix

Office `ospp.vbs /dinstid` can print **more than one** Installation ID, e.g. for `Office21ProPlus2021MSDNR_Retail` and `Office21ProPlus2021R_Grace` on the same PC. Previous DUYFIX versions expected one generic line `Installation ID:` and stopped before requesting CID.

**Fixed in DuyFix.PhoneActivation.ps1 1.9.3:** parse `Installation ID for: <Office license name>: <numeric IID>`, support digits wrapped onto another console line, then match the IID **only** to the exact `LICENSE NAME` chosen from `ospp.vbs /dstatus`. Do not select the first IID or combine two different IDs. If the target cannot be matched uniquely, stop before calling the CID provider and show the license names found.

No product key is reinstalled or removed; Windows Active and Repair modules remain unchanged. Existing license statuses and license rights are determined by Office and Microsoft.

## Run (CMD Administrator)

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

Choose `2. Office Active`. The script will run `ospp.vbs /dinstid` and continue to CID retrieval only if it identifies the selected Office license's IID.

**Testing:** Static source inspection and representative two-IID/wrapped-line parsing scenarios completed. Not yet tested on the user's Office PC or with a real licensing server response.

---

# Earlier release: v2.0.1

## Sửa lỗi đã có key Office 2021 nhưng DUYFIX không nhận diện được

- Trên Windows, `cscript.exe` thường trả kết quả theo dòng `CRLF` (`\r\n`). Regex `SKU ID` của bản cũ dùng ký tự `$` nhưng không xử lý ký tự `\r`, khiến DUYFIX đọc ra 0 giấy phép rồi chỉ in lại `/dstatus`.
- Module v1.9.2 chuẩn hóa kết quả `/dstatus` về dòng `LF` trước khi phân tích; giữ nguyên bản ghi có `LICENSE NAME`, `LICENSE DESCRIPTION`, `LICENSE STATUS`, 5 ký tự cuối Product Key và SKU ID.
- Ví dụ lỗi thực tế: `Office21ProPlus2021MSDNR_Retail edition`, `RETAIL channel`, `---OOB_GRACE---`, key đã cài. **Không yêu cầu người dùng nhập lại key.**
- Chỉ sau khi đọc chính xác giấy phép hiện hữu, DUYFIX mới tiếp tục `/dinstid` → CID từ API → `/actcid` → `/act`.
- Không thay đổi các tính năng Windows Active / Windows Repair / Office Repair, mục 6–7 vẫn tạm dừng.
- Đã kiểm tra mã nguồn và các liên kết GitHub, **chưa kiểm thử thực tế trên máy của khách hàng**.

---
# Ghi chú DUYFIX v2.0

## Chay bang CMD (Run as Administrator)

```cmd
powershell -nop -c "iex (irm https://raw.githubusercontent.com/duymunn/DUYFIX/main/DuyFix.ps1)"
```

## Menu v2.0

1. **Windows Active** - giu nguyen.
2. **Office Active** - doi ten tu "Active Office", luong IID/CID giu nguyen.
3. **Windows Repair**
   - 1. Tao lai token kich hoat Windows (*Rebuild Windows activation tokens*). Canh bao mat trang thai kich hoat; doi ten `%windir%\System32\spp\store\2.0\tokens.dat` thanh ban sao luu cung thu muc, khoi dong lai `sppsvc`, chay `slmgr.vbs /rilc`. Khong xoa key, khong tu khoi dong lai may.
   - 2. Sua kho WMI (*Repair WMI repository*). Kiem tra `winmgmt /verifyrepository`; neu co loi va nguoi dung xac nhan, sao luu `winmgmt /backup` va thu `/salvagerepository`. Chi `/resetrepository` sau khi kiem tra van loi **va co xac nhan rieng**.
4. **Office Repair**
   - 1. **Sua Office** - Quick Repair (tai nguyen tren may) hoac Online Repair (co the tai lai tu Microsoft). Dung `OfficeClickToRun.exe scenario=Repair RepairType=QuickRepair/FullRepair` va giao dien Microsoft. Can dong Office truoc khi bat dau.
   - 2. **Dat lai dich vu ban quyen SPP** - khoi dong lai `osppsvc` va `sppsvc` neu ton tai; khong tu xoa token/giay phep.
   - 3. **Go Office** - sau khi xac nhan, tai ban Microsoft Get Help command-line moi nhat tu `https://aka.ms/SaRA_EnterpriseVersionFiles`, kiem tra chu ky so va chay `OfficeScrubScenario -OfficeVersion All`. Truoc do co xac nhan rieng de go Office product keys qua `ospp.vbs /unpkey:XXXXX`, sau khi Microsoft scrub tra ve thanh cong se go `Microsoft.Office.Desktop` (Store/Appx cho moi user + provisioned package). **Khong xoa bua bai registry keys**; co the go ca Visio/Project va can cai dat/active lai.
5. Go Office - preview cu, chua thay doi.
6. Go WPS - TAM DUNG.
7. Go 360 - TAM DUNG.

## Quan trong

- **Windows/Office Repair va go Office la thao tac that, khong phai dry-run.** Chi dung khi co quyen quan tri may va co giay phep hop le; sao luu tai lieu, Product Key va diem phuc hoi truoc.
- Reset WMI la thu thuat rui ro cao, chi dung khi da xac dinh repository hu hong. Khong dung cho loi WMI provider thong thuong.
- Repair nhanh/truc tuyen phu thuoc vao ban Office da cai. Neu thieu Click-to-Run, cong cu mo Settings Installed Apps de su dung giao dien Microsoft.
- OfficeScrubScenario la cong cu Microsoft va yeu cau ket noi Internet de tai xuong. Neu khong tai duoc hoac signature khong hop le, module se dung truoc khi xoa key. Luu y: Microsoft co the thay doi goi tai ve; GetHelpCmd.exe het han sau khoang 90 ngay nen phai tai ban moi.
- **Khong dam bao Office da go 100%** tren moi ban, khong xoa tai lieu nguoi dung. Kiem tra lai danh sach ung dung va khoi dong lai khi Microsoft yeu cau.
- Module moi: `DuyFix.Repair.ps1`, duoc main menu tai qua URL pin theo GitHub commit. `DuyFix.PhoneActivation.ps1` khong thay doi.
- **Chua kiem thu tren may Windows/Office that**; da ra soat module va duong dan tu GitHub. Truoc khi chay tren may khach, thu tren may ao co snapshot.

## Tham khao

Microsoft:
- https://learn.microsoft.com/en-us/windows-server/get-started/activation-rebuild-tokens-dat-file
- https://learn.microsoft.com/en-us/windows/win32/wmisdk/winmgmt
- https://support.microsoft.com/en-us/office/lifecycle/repair-an-office-application
- https://learn.microsoft.com/en-us/troubleshoot/microsoft-365/admin/miscellaneous/get-help-office-uninstall
- https://learn.microsoft.com/en-us/powershell/module/appx/remove-appxpackage

Office Tool Plus: https://otp.landian.vip/en-us/ — danh sach tinh nang tham khao, khong su dung EXE cua ben thu ba. Link zip Felix Office Tool duoc cung cap chua kiem tra duoc noi dung thuc thi, khong duoc tich hop.

---

# Ghi chu cac phien ban truoc

## Luu tru: DUYFIX v1.9.1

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
