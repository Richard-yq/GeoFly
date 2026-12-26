<p align="center"><img src="docs/icon.png" width="160" alt="GeoFly 圖示：有翅膀的馬鈴薯"></p>

# GeoFly

在 MacBook 上模擬 iPhone 的 GPS 位置，支援傳輸線與 Wi‑Fi。不需要越獄、管理員密碼或 API key。

- **定點**：搜尋地點、輸入座標或點地圖，直接傳送過去
- **路線**：點幾個位置，沿著道路移動，可單程、來回或循環
- **搖桿**：用搖桿、方向鍵或 WASD 自由移動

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

需要 Xcode Command Line Tools 和 [uv](https://docs.astral.sh/uv/)：

```bash
xcode-select --install
```

```bash
brew install uv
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

測試（`swift test` 需要完整的 Xcode；後端測試要先建置過一次）：

```bash
swift test
```

```bash
.build/python-runtime/bin/python3.13 backend/test_geofly_helper.py
```

不接手機測試介面，會出現兩台虛擬 iPhone：

```bash
open --env GEOFLY_FAKE=1 dist/GeoFly.app
```

接著傳輸線測試 Wi‑Fi 時，把 `GEOFLY_FAKE=1` 換成 `GEOFLY_NO_USB=1`。

## 注意

請只用在自己的裝置上。有些遊戲和 App 禁止模擬定位，使用後可能被停權。

## 授權

GeoFly 以 [GPL‑3.0](LICENSE) 授權釋出，使用並內附 [pymobiledevice3](https://github.com/doronz88/pymobiledevice3)（GPL‑3.0）。
