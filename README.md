<p align="center"><img src="docs/icon.png" width="160" alt="GeoFly 圖示：有翅膀的馬鈴薯"></p>

# GeoFly

模擬 iPhone 的 GPS 位置。可以從 MacBook 用傳輸線或 Wi‑Fi 控制，也可以把 GeoFly 裝進 iPhone，**不帶 Mac 直接在手機上改**。不需要越獄、管理員密碼或 API key。

- **定點**：搜尋地點、輸入座標或點地圖，直接傳送過去
- **路線**：點幾個位置，沿著道路移動，可單程、來回或循環
- **搖桿**：用搖桿、方向鍵或 WASD 自由移動

| 你想要 | 看這裡 |
| --- | --- |
| 從 Mac 控制 iPhone | [第一次安裝](#第一次安裝) |
| 直接在 iPhone 上改位置 | 先完成上面那項，再看 [iPhone 版](#iphone-版) |

## 開始之前

| 需要 | 怎麼確認 |
| --- | --- |
| Apple 晶片的 Mac（M1 以上） | 左上角蘋果選單 › 關於這台 Mac，「晶片」顯示 Apple M 開頭。Intel Mac 不支援 |
| macOS 14 以上 | 同一個畫面的「macOS」 |
| iPhone，iOS 17.4 以上 | 設定 › 一般 › 關於本機 |
| 可以傳資料的傳輸線 | 第一次連線一定要用；只能充電的線不行 |

## 第一次安裝

### 1. 安裝 GeoFly

1. 到 [Releases](../../releases/latest) 下載 `GeoFly-mac-arm64.zip`，點兩下解壓縮。
2. 把 `GeoFly.app` 拖進「應用程式」資料夾。
3. 打開 GeoFly。第一次 macOS 會說無法驗證開發者，這是因為 App 沒有 Apple 的付費開發者簽章。先按「完成」（不要丟到垃圾桶）。
4. 打開 **系統設定 › 隱私權與安全性**，捲到最下面，在 GeoFly 旁按「**強制打開**」，再輸入 Mac 的登入密碼。

只有第一次需要這樣做。請只對從本頁面下載的版本放行；不放心的話，可以[自己建置](#自己建置)。

### 2. 打開 iPhone 的開發者模式

1. 用傳輸線接上 Mac，解鎖 iPhone，按「**信任**」並輸入手機密碼。
2. 在 iPhone 打開 **設定 › 隱私權與安全性 › 開發者模式**，開啟後手機會重新開機。
3. 開機後解鎖，在跳出的視窗按「**開啟**」。

> 找不到「開發者模式」？先讓 GeoFly 開著並接上手機，再重新打開「設定」。還是沒有的話，在 Mac 安裝免費的 Xcode，打開後接上手機，選項就會出現。

### 3. 確認連線

GeoFly 右上角顯示手機名稱和**綠燈**就完成了。第一次可能要下載 Apple 的開發者映像檔，請保持網路連線並稍等。

## 使用

1. 點地圖或搜尋地點，按「**傳送到這裡**」。
2. 在 iPhone 打開「地圖」確認位置。
3. 用完按右上角的「**恢復真實位置**」，或直接關閉 GeoFly。

模擬期間請讓 GeoFly 開著，Mac 不要闔上。

**路線**：切到「路線」，依序點地圖加點，選擇速度後按「開始移動」。

**搖桿**：切到「搖桿」，點地圖選起點，再拖曳搖桿或按住方向鍵。

### 改用 Wi‑Fi

1. 先用傳輸線成功連線一次。
2. 確認 Mac 與 iPhone 在**同一個 Wi‑Fi**，拔掉傳輸線。
3. macOS 詢問是否允許尋找區域網路上的裝置時，按「**允許**」。
4. 幾秒後右上角會顯示「Wi‑Fi」。

點右上角的手機名稱可以開關 Wi‑Fi 連線。這個功能會開啟 iPhone 的 Wi‑Fi 連線設定，和 Finder 裡「連上 Wi‑Fi 時顯示這部 iPhone」是同一個。

### 多台 iPhone

點右上角的手機名稱選擇要用哪一台，一次使用一台。選定後，斷線也不會自動換到別台。切換時，原本那台若仍連線，會先恢復真實位置。

## iPhone 版

需要 GeoFly 1.3 以上。裝好後，地圖、搜尋、收藏、路線和搖桿都能直接在手機上使用。

### 1. 準備

| 需要 | 說明 |
| --- | --- |
| Xcode 16 以上 | 到 Mac 的 App Store 免費下載，**打開一次**並完成安裝，有詢問時請勾選 iOS |
| Apple ID | 在 Xcode › Settings › Accounts 登入，免費的就可以 |
| WireGuard | 在 iPhone 的 [App Store](https://apps.apple.com/app/id1441195209) 免費下載，先不用設定 |

GeoFly 使用 Xcode 裡的帳號簽章，不會看到你的 Apple ID 密碼。

### 2. 從 Mac 安裝

1. 用傳輸線接上 iPhone 並解鎖，等 GeoFly 右上角亮**綠燈**。
2. 點右上角的手機名稱，在「iPhone 版 GeoFly」按「**安裝**」，再按「**開始安裝**」。
3. macOS 若詢問鑰匙圈，輸入 Mac 的登入密碼並按「**永遠允許**」。
4. 在 iPhone 打開 **設定 › 一般 › VPN 與裝置管理**，點你的 Apple ID，按「**信任**」。

### 3. 在 iPhone 上設定（只要一次）

1. 打開 GeoFly，會看到「連線設定」。第 1 項「和 Mac 配對」應該已經打勾。
2. 按「**將通道加入 WireGuard**」，在分享選單選 WireGuard，並允許加入 VPN 設定。
3. 在 WireGuard 打開 **GeoFly** 的開關，再回到 GeoFly，第 2 項會打勾。
4. 允許使用位置。沒有這個權限，離開 GeoFly 後位置就會恢復。

這個通道只在手機內部運作，讓 iPhone 連回自己，不會把上網流量送到別處。iPhone 一次只能開一個 VPN，所以模擬時不能同時使用其他 VPN。

### 4. 使用

打開 WireGuard 的 GeoFly 開關，選好地點按「**傳送到這裡**」。用完按「**恢復**」。模擬期間請讓 GeoFly 留在背景，不要從 App 切換器滑掉。

> 目前在 iOS 26.6.1 上確認過傳送與恢復。長時間鎖定畫面，以及只用行動網路的情況還沒有完整測試。

### 7 天後要更新

免費 Apple ID 的簽章只有 7 天，這是 Apple 的限制；付費開發者帳號約一年。到期後 App 會打不開，更新後就能繼續用，收藏和設定都會保留。

- **手動**：Mac 和 iPhone 在同一個 Wi‑Fi，點 GeoFly 右上角的手機名稱，按「**更新**」。不用接線。
- **自動**：在同一個地方打開「**到期前自動續簽**」。Mac 上的 GeoFly 要開著，會在到期前兩天重新安裝；iPhone 正在使用 GeoFly 時會先等待。

請不要從 iPhone 刪除 GeoFly，否則收藏會消失，通道也要重新設定。

### iPhone 版遇到問題

| 狀況 | 解決方式 |
| --- | --- |
| 需要 Xcode／Xcode 少了 iOS 元件 | 打開 Xcode 完成安裝，到 Settings › Components 安裝 iOS |
| 請登入 Apple ID | Xcode › Settings › Accounts，按 ＋ 加入帳號 |
| 第一次安裝需要傳輸線 | 接上傳輸線並解鎖 iPhone，再按「再試一次」 |
| 安裝沒有完成 | 解鎖 iPhone 再試；Wi‑Fi 不穩時改用傳輸線 |
| 最多同時安裝 3 個自簽 App | 免費帳號的限制，先從 iPhone 刪除一個自簽 App |
| 打開時顯示「不受信任的開發者」 | 見步驟 2 的「信任」 |
| 通道沒有開啟 | 打開 WireGuard 的 GeoFly 開關。開過其他 VPN 的話，要重新打開 |
| 只有行動網路時連不上 | 先連上 Wi‑Fi 開始模擬。也可以試試開啟飛航模式再傳送，成功後關閉（尚未實測） |
| 配對已失效 | 在 Mac 刪除 `~/Library/Application Support/GeoFly/pairings` 裡的檔案，接上傳輸線重新安裝 |

安裝記錄在 `~/Library/Logs/GeoFly-iPhone.log`，公開貼出前請先檢查，裡面可能有裝置識別碼和 Apple ID。

**配對檔是手機的鑰匙。** `pairings` 資料夾裡的檔案不要傳給別人，也不要上傳。

## 遇到問題

| 狀況 | 解決方式 |
| --- | --- |
| 請用傳輸線連接 iPhone | 換一條能傳資料的線，解鎖手機後重新插拔 |
| 請點「信任這部電腦」 | 解鎖 iPhone 按「信任」；沒有跳出視窗就重新插拔 |
| 請開啟開發者模式 | 見上方步驟 2 |
| 找不到手機（Wi‑Fi） | 解鎖 iPhone，確認是同一個 Wi‑Fi。公用或訪客網路常會阻擋，請改用傳輸線 |
| 請允許使用「區域網路」 | 系統設定 › 隱私權與安全性 › 區域網路，開啟 GeoFly，再重新打開 App |
| 手機重新開機後連不上 Wi‑Fi | 解鎖手機，接傳輸線連線一次 |
| 按了恢復，位置還是不對 | 在 iPhone 關閉再開啟「定位服務」，或重新開機 |

仍無法解決時，附上記錄檔 `~/Library/Logs/GeoFly.log`。它會在每次開啟 App 時清空，請在重開之前先複製；內容可能包含裝置識別碼，公開貼出前請先檢查。

## 自己建置

需要 Xcode、[uv](https://docs.astral.sh/uv/) 和 Rust：

```bash
brew install uv rustup
```

```bash
/opt/homebrew/opt/rustup/bin/rustup default stable
```

```bash
/opt/homebrew/opt/rustup/bin/rustup target add aarch64-apple-ios aarch64-apple-ios-sim
```

按本頁綠色的 **Code** 按鈕取得專案，在專案資料夾執行：

```bash
./scripts/build_app.sh
```

成品是 `dist/GeoFly.app`，以及可以傳給別台 Mac 的 `dist/GeoFly-mac-arm64.zip`。自己建置的 App 不會被 macOS 擋下。

## 開發

| 路徑 | 內容 |
| --- | --- |
| `Sources/GeoFly` | SwiftUI 介面與狀態 |
| `Sources/GeoFlyCore` | 座標與路線計算 |
| `backend/geofly_helper.py` | 透過 pymobiledevice3 與 iPhone 溝通，以 JSON lines 和 App 交換訊息 |
| `backend/install_iphone.py` | 用 Xcode 簽章，並把 iPhone 版裝進手機 |
| `ios/GeoFly` | iPhone 版介面 |
| `ios/core` | iPhone 版的 Rust 核心：手機內的 WireGuard 對端，以及定位模擬 |

測試（`swift test` 需要完整的 Xcode；後端測試要先建置過一次）：

```bash
swift test
```

```bash
.build/python-runtime/bin/python3.13 backend/test_geofly_helper.py
```

```bash
.build/python-runtime/bin/python3.13 backend/test_install_iphone.py
```

```bash
/opt/homebrew/opt/rustup/bin/cargo test --manifest-path ios/core/Cargo.toml --features probe
```

不接手機測試介面，會出現兩台虛擬 iPhone：

```bash
open --env GEOFLY_FAKE=1 dist/GeoFly.app
```

接著傳輸線測試 Wi‑Fi 時，把 `GEOFLY_FAKE=1` 換成 `GEOFLY_NO_USB=1`。

## 注意

請只用在自己的裝置上。有些遊戲和 App 禁止模擬定位，使用後可能被停權。

## 授權

GeoFly 以 [GPL‑3.0](LICENSE) 授權釋出，使用並內附 [pymobiledevice3](https://github.com/doronz88/pymobiledevice3)（GPL‑3.0）。iPhone 版使用 [idevice](https://github.com/jkcoxson/idevice)（MIT）和 [BoringTun](https://github.com/cloudflare/boringtun)（BSD‑3‑Clause）。

WireGuard 是 Jason A. Donenfeld 的註冊商標，本專案與其無關。
