# BRAM 版 datapath_ila 設計方案

- 日期：2026-12-14
- 狀態：原型已完成（2026-12-14）——`i2s_spdif-fix/rtl/datapath_ila_bram.v` + `tb/tb_datapath_ila_bram.v`，`make sim_ila_bram` PASS；yosys 0.33 `synth_ecp5`（DATA_W=32、DEPTH=512 預設參數）推論為 1× DP16KD、177 LUT4、252 FF、143 CCU2C。尚未整合進 BOARD_SRC / jtag_debug 通道，未上板。
- 追加測試（2026-12-14）：主 TB 加 capture_en=0 拒絕 trigger（並修正 RTL：trig_accept 加 capture_en 門控，否則 FSM 會卡在 POST）、trigger 持續高電位跨 re-arm、arm 中斷 POST、POST 期間 sample gap、reset 中斷 POST、讀指標 wrap；新增 `tb_datapath_ila_bram_params.v`（POST_LEN=0/1、PRE_MIN=0 零歷史 trigger）與 `tb_datapath_ila_bram_rand.v`（30 輪隨機 valid/trigger/capture_en，golden stream 切片比對視窗），三組全 PASS。Synth 掃描：32×256/512 各 1× DP16KD、32×1024 與 64×512 各 2×、28×512 為 1×。全套 `make sim sim_ila sim_peq sim_clkmon sim_jitter` exit 0（23 條 PASS）。
- 邊界 guard + 計數器縮寬（2026-12-14）：參數檢查以 initial $fatal 實作（DEPTH 須為 ≥2 的 2 冪、POST_LEN < DEPTH、PRE_MIN ≤ DEPTH、DATA_W ≥ 1），負向 TB `tb_datapath_ila_bram_guard.v` 三種非法參數都正確觸發（Makefile `sim_ila_bram` 內含此檢查）；pre_count/post_left/capture_len/trig_offset 由 32-bit 縮為 CNT_W=PTR_W+1=10 bit，synth 資源由 177 LUT4/252 FF/143 CCU2C 降為 **64 LUT4/164 FF/59 CCU2C**（仍 1× DP16KD）。主 TB 追加 arm+trigger 同 cycle（arm 勝）、POST 期間 trigger 忽略、capture_en 在 POST 拉低延後凍結。未處理的邊界：未凍結就讀取（靠 host 紀律）、讀超過 capture_len 無 rd_done、status 多位元 CDC 撕裂（frozen 後才安全）、同步 reset、trigger_snapshot 在 sample_valid=0 時 latch 當下 data。
- 邊界加測（2026-12-14）：主 TB 追加 PRE_MIN 恰好邊界（PRE_MIN−1 拒絕、=PRE_MIN 接受）、trig_ptr 繞回 0 且 capture_len=DEPTH 全滿、rewind+advance 同 cycle（rewind 勝）、arm 長時間拉高（樣本/trigger 全丟）、sample_valid 連續每 clk 取樣；參數 TB 追加 DEPTH=2 最小組態與 POST_LEN=DEPTH−1/PRE_MIN=DEPTH 最大組態；guard 擴為 6 種非法參數（含 DEPTH=1、負 POST_LEN/PRE_MIN，PTR_W 改 max(1,$clog2) 讓 guard 訊息能正確觸發，Makefile guard loop 改為 compile 失敗即 fail）；隨機 TB 改 plusarg SEED/ROUNDS 與 CFG_DEPTH/POST/PRE defines，Makefile 固定跑 4 組態×100 輪（16/4/4 兩 seed、8/7/8、64/1/0），另手跑 10 seed×200 輪全 PASS。Synth 資源不變（64 LUT4/1 DP16KD）。
- Burst 讀出 sequencer（2026-12-14，原 Phase 2 提前做進原型）：`rd_burst_start` 脈衝後 rd_data 每筆停留恰好 DATA_W 個 rd_clk、rd_burst_valid 連續高、結束 rd_burst_done 脈衝；rd_ptr 預取一筆使換字落在邊界，rd_data 只在 prime/字邊界 reload。空視窗立即 done、burst 中可 restart。TB 驗證每字 32 cycle 穩定、restart 回 window[0]、空視窗不 valid。成本 +39 LUT4/+28 FF/+13 CCU2C，總計 103 LUT4/192 FF/72 CCU2C/1 DP16KD。整合時 jtag_debug 需以 ER1 長 scan 驅動：JTDO 取 rd_data 的位元、burst_start 由 ER1 capture 觸發、host 一次 shift capture_len×32 bit——512 次 scan/USB 傳輸降為 1 次，讀出估計由 0.1–0.5 s 降至約 3–10 ms（TCK 6 MHz 理論 2.7 ms + 一次 USB，未實測）。Fmax 仍未驗證（無 nextpnr-ecp5，apt 無此套件）；burst 邏輯在 rd_clk/JTCK domain，擷取路徑未變。
- 整合進 i2s_spdif + P&R（2026-12-14）：top 改用 ecp5_jtagg_ila（ch12–14 ILA），spdif_tx 匯出 sample 介面，burst 讀完 auto re-arm，auto-rotate 只掃 user probe channels。nextpnr-ecp5 0.6（apt）+ ecppack（Debian fpga-trellis 1.4-2+b4 解包至 tools/fpga-apt，TRELLIS_DBROOT 指向其 database）跑完整 board P&R PASS：core_clk Fmax 24.36 MHz（實際 5.64）、JTCK Fmax 51.53 MHz（實際 6）、DP16KD 3/56、JTAGG 1、IOLOGIC 打包保留；bitstream 177 KB。尚未上板（板子不在這台機器上）。
- --slow 讀出跳字修正 + random 整合測試（2026-12-20）：新隨機整合 TB `tb_ecp5_jtagg_ila_rand.v`（TAP model 端到端：4 種 trigger source、decoy source-only control write 不 arm、user probe 讀回、burst 長 scan + 逐字 --slow 兩種讀出、burst 完成 auto re-arm 後第二次擷取，monitor 以 `u_ila.trig_accept`/`wr_en` 對照 golden stream，同 tb_datapath_ila_bram_rand 模型）上跑即抓到 **--slow 路徑跳字**：wrapper 的 bit29 預取 advance 在逐字讀出時與 Capture-DR advance 疊加，指標每字推進兩格（實測 100→102→104→106→X）。修正：advance 由 bit_cnt==29 改到「下一個 word 的第一個 shift edge（bit_cnt==0 且 word_cnt≠0 且未到最後字）」——burst 時 TAP 仍在 Shift-DR 該 edge 存在，--slow 時 TAP 已離開 Shift-DR 故 stream_shift 為低，兩模式由 TAP 狀態自然區分，每字恰好一次 advance（capture edge 或字邊界擇一）。修後逐字讀出 100..107 全對、既有 deterministic 整合 TB 與 core 全測不變 PASS；Makefile integration 加 2 seed×12 輪 + DEPTH=32/POST=6/PRE=6/CH=3 組態，sim_ila 加 DEPTH=2 最小組態隨機輪。
- 涵蓋補完（2026-12-20）：隨機整合 TB 加 (a) control write 約半數走 `dr_write8_stretch`（fast path 的 Update-DR 拉長 1–3 TCK，arm/src 仍恰好 commit 一次）；(b) 約 1/4 輪在讀出前過 TAP reset（host recover 路徑：jrstn 清 channel register/IR 但 frozen 擷取與內容不受影響）；deterministic 整合 TB 加越界 channel select 檢查（ER2 readback 保留原始值、ER1 讀取 clamp 到 ch0）；Makefile 加 POST=0/PRE=1（單字窗）與 DEPTH=512/POST=64/PRE=128（板級深度，2 輪）組態。POST=0 組態立刻抓到 **core 第二個 bug：accept cycle 的同拍 sample 會寫入 mem[wr_ptr]，pre_len=DEPTH（全窗）時該位址正是 window[0]**——觸發當拍的 sample 蓋掉視窗最舊一筆（got/exp 固定差 DEPTH）。修正 `wr_en`：`trig_accept && POST_LEN==0` 時抑制該拍寫入（POST=0 依定義無 post 區，該 sample 兩半都不屬於；POST≥1 的同拍寫入是文件化的第一個 post sample，維持不變），與 params TB「POST_LEN=0 → 純 pre-trigger history」契約一致。修後全套 14 RESULT PASS + 6 guard、lint 零警告。
- 工具鏈備註：VM 會被換掉、apt 裝的工具不持久；已把 iverilog/yosys 的 .deb 解到 `~/workspace/tools/fpga-apt/`，用 `make IVERILOG="$T/usr/bin/iverilog -B $T/usr/lib/x86_64-linux-gnu/ivl" VVP="$T/usr/bin/vvp"`（T=~/workspace/tools/fpga-apt），yosys 需 `PATH=$T/usr/bin:$PATH YOSYS_DATDIR=$T/usr/share/yosys`。仍無 nextpnr-ecp5，未跑 P&R。
- 參考：fpgacapZero 的 BRAM 擷取架構（`rtl/dpram.v` + ELA 外圍邏輯），只借架構、不引入其 JTAGG wrapper 與 host 軟體

## 1. 目標與現況問題

現有 `i2s_spdif-fix/rtl/datapath_ila.v` 是 FF 陣列（`mem_flat`）+ 非同步讀 mux，實際在 `spdif_tx` 的實例只有 DEPTH=4、read_addr 接 0、mem_flat 未接出，trigger 只 latch 狀態、不停止擷取。深度無法放大（FF 陣列 + 寬 mux 吃 LUT 與繞線），trigger 後資料會被持續覆寫，host 讀不到完整的事件前後波形。

目標：同樣 observation-only、不進音訊路徑，但深度到 512 筆、trigger 後凍結、經現有 `jtag_debug` 通道讀出，不新增 JTAGG 實例、不改 ER1/ER2 協定外觀。

## 2. 架構

```
sample domain (clk)                     JTCK domain
┌──────────────────────────────┐       ┌────────────────────────────┐
│ capture FSM                  │       │ read pointer + auto-inc    │
│  IDLE → ARMED(滾動寫)         │       │ status snapshot 同步        │
│       → POST(倒數) → FROZEN   │       │                            │
│ wr_ptr / trig_ptr / start_ptr│       │ read_data ──► jtag_debug   │
└──────┬───────────────────────┘       │              probe channel │
       │ Port A write                  └──────▲─────────────────────┘
       ▼                                      │ Port B read
   ┌──────────────────────────────────────────┴──┐
   │ 推論式雙埠 RAM  reg [31:0] mem [0:511]      │
   │ 同步讀、mem 不 reset → yosys 推論 DP16KD    │
   └─────────────────────────────────────────────┘
```

### 2.1 BRAM 推論寫法（借 dpram.v 的慣例）

- `reg [DATA_W-1:0] mem [0:DEPTH-1];`，Port A（clk）寫入、Port B（jtck）唯讀，兩邊都同步讀出（`dout <= mem[addr]`）。
- mem 本體不 reset、不用非同步讀——這是 yosys `synth_ecp5` 推論成 DP16KD 的必要條件。initial 清零可留可不留（ECP5 BRAM 有 init 值）。
- 不抄 `ram_style` attribute（Xilinx 用，yosys 忽略）；dpram.v 是 Apache-2.0，自己寫等效模組即可，不必引入授權聲明。

### 2.2 擷取 FSM（sample domain）

- **ARMED**：每個 sample_valid 寫入 `mem[wr_ptr]`，wr_ptr 環形遞增，滾動保留最近 DEPTH 筆 pre-trigger 歷史。pre_count 累計已存筆數（飽和於 DEPTH），避免 trigger 太早時讀到未寫入區。
- **trigger 命中**（且 pre_count 達門檻，見 §4）：latch trig_ptr = 當下 wr_ptr，進 POST，post_left = POST_LEN。
- **POST**：繼續寫入並倒數，歸零進 FROZEN。
- **FROZEN**：停止寫入，資料凍結等 host 讀出；arm 訊號（或 host 經 ER2 特殊通道，見 §3.3）回到 ARMED 並清 trigger 狀態。arm 不清 mem 內容（BRAM 不 reset），只清指標與計數。
- start_ptr = trig_ptr - pre_len（環形運算），host 由 start_ptr 起依序讀 pre_len + 1 + POST_LEN 筆即得完整視窗；或由硬體 read pointer 直接從 start_ptr 起跑（§3.2），host 不必算環形位址。

### 2.3 Metadata 跨 domain

trig_ptr / start_ptr / capture_len / triggered / frozen 在 FROZEN 當下 snapshot，之後不再變動，host 讀取時已穩定；只需 triggered/frozen 旗標用 2-flop 同步到 JTCK domain，其餘多位元值在凍結後讀取即安全（同 fcapz 的 snapshot + toggle 做法，但因凍結後靜止，可簡化為「旗標同步後才讀值」）。sample_count 維持現有行為（飽和計數）供存活檢查。

## 3. 讀出介面（接現有 jtag_debug）

現況：`jtag_debug` 12 個 32-bit probe channel，ER2 寫通道選擇（bit7 enable + 7-bit index；0x7F 開 auto-rotate），ER1 讀選定通道，probe 先 2-flop 同步進 JTCK domain。已知板上 ER2 通道選擇不穩定、最重要資料放 ch0（repo AGENTS.md）。

### 3.1 通道配置（新增 2 個 channel，12 → 14）

- **ILA_STATUS**：{frozen, triggered, capture_len, trig_offset} 打包一字。host 先讀它確認凍結與長度。
- **ILA_DATA**：BRAM Port B 的 read_data（已在 JTCK domain，不經 probe_sync 的 2-flop——需在 jtag_debug 內為此通道開旁路，或把 ILA 讀埠邏輯放進 jtag_debug 旁邊共用 jtck/jce1 訊號，見 §3.2）。

### 3.2 讀指標推進（方案 C，Phase 1 建議）

- read_ptr 在 JTCK domain；當 ER1 capture 發生且選定通道 = ILA_DATA 時，read_ptr 自動 +1（下次讀下一筆）。BRAM 同步讀有一拍延遲：capture 當下 er1_dr 載入的是「上一拍位址」的資料，設計上讓 read_ptr 提前一筆（rewind 時預載第一筆），host 連續讀 capture_len 次即依序拿到全部樣本。
- rewind 時機：host 讀 ILA_STATUS 通道時把 read_ptr 重置回 start_ptr。這讓「讀 status → 連續讀 data」成為固定流程，讀一半中斷也能重來。
- 需要 jtag_debug 匯出兩個訊號給 ILA：`er1_capture_pulse` 與目前選定通道（或直接匯出 `ila_data_capture` / `ila_status_capture` 兩個 pulse）。這是唯一要動 jtag_debug 的地方，不改 ER1/ER2 協定。
- 注意 auto-rotate 模式：讀 ILA 資料時必須用手動選通道（ER2 寫 index），auto-rotate 會在每次 ER1 讀取後換通道，與 auto-increment 衝突。host 流程固定先寫通道、再連續讀。
- 讀出速度估計：512 筆 × 每筆一次 ER1 scan（含 TAP 狀態機 overhead 約 50 TCK），TCK 1 MHz 時約 26 ms，足夠。

### 3.3 Arm / 重新武裝

Phase 1 可先不做 host arm：FROZEN 後由設計內部條件自動 re-arm（例如 underrun 消失且經過 N 個 subframe），或 arm 接現有 reset。Phase 2 若需要 host 控制，ER2 已有特殊值慣例（0x7F = auto-rotate），可加 0x7E = ILA arm，jtag_debug 匯出 arm pulse 跨回 sample domain（toggle 同步）。

### 3.4 Phase 2 選項：ER1 長 scan burst

把 ILA_DATA 通道的 ER1 DR 拉長為 capture_len×32 bit 一次 shift 完，BRAM 位址每 32 個 shift 遞增。省 TAP overhead、host 一次拿完，但 ER1 長度變成通道相依，jtag_debug 的 er1_dr/JTDO1 要加 mux，host 也要支援長 scan。Phase 1 先用 §3.2，速度不夠再做。

## 4. 參數建議（spdif_tx 實例）

- DATA_W=32：現有 sf_data_tx 28 bit 放低位，高 4 bit 塞旗標（underrun、sample_valid、FIFO empty、channel L/R），一筆樣本自帶上下文。
- DEPTH=512：32×512 = 16 Kb，約 1 顆 DP16KD（18 Kb）。i5 共 56 顆，LiteX 方案估計用 15–25 顆，餘裕足夠。DEPTH 必須是 2 的冪（環形指標自然溢位）。
- 取樣率：每 subframe 一筆，44.1 kHz stereo = 88.2k 筆/秒，512 筆 ≈ 5.8 ms 視窗；48 kHz 時 ≈ 5.3 ms。
- POST_LEN=128（trigger 後保留約 1.45 ms），pre 視窗約 384 筆。pre_count 門檻設 POST_LEN 即可（保證 trigger 前至少有等量歷史），或要求存滿 DEPTH 才接受 trigger（視窗最完整、但開機後 5.8 ms 內的事件抓不到）。
- trigger 維持 underrun；之後可擴充為值比較（mask/value）觸發，介面預留。

## 5. 驗證計畫（依 repo AGENTS.md 流程）

1. **sim**：新 tb 覆蓋 ARMED 滾動覆寫、trigger 後 POST 倒數凍結、環形 start_ptr 計算、讀指標 auto-increment 與 rewind、BRAM 同步讀延遲對齊。既有 tb_datapath_ila / tb_spdif_tx_ila 視介面變化更新。
2. **synth**：yosys `synth_ecp5` log 確認 mem 推論為 DP16KD（不是 FF/LUT RAM），記錄 LUT/FF/BRAM 用量與現況對照。
3. **build**：`make -B build`，log 查 clock global network、Max frequency / critical path（ILA 不得進音訊 critical path；Port A 寫入是 sample_valid 門控的單一寫埠，風險低）、IOLOGIC 不受影響。
4. **SRAM 上板**：host 腳本讀 ILA_STATUS + 連續讀 ILA_DATA，人工製造 underrun（拔 I2S 輸入）驗證凍結視窗內容與 trigger 位置；與示波器/JTAG 既有 probe 交叉確認。
5. 每步留指令與 log 關鍵行，寫明還原方式（參數 DEPTH 回 4 / 停用新通道）。

## 6. 風險與未決事項

- **ER2 通道選擇不穩定**（已知問題）：讀 512 筆期間通道若跳掉，資料會混入其他 probe。ch0 已被 spdif_debug 的狀態字佔用（`{8'hA5, mismatch, unlock, ...}`，本身就用 A5 magic 自我識別），不能挪用。緩解：ILA_DATA 樣本高位旗標加固定 magic nibble，host 驗證每筆、發現混入就重讀；status 字同樣帶 magic。
- **probe_sync 旁路**：ILA_DATA 不經 2-flop 同步，需確保 jtag_debug 修改不影響其他通道時序。
- **trigger 太早**：pre_count 門檻策略（§4）待定。
- **多實例**：之後 I2S 輸入側、FIFO 側若各放一顆 ILA，通道數與讀指標邏輯要參數化；Phase 1 先單實例。
- 本方案不引入 fpgacapZero 程式碼；若日後直接引用其檔案，需保留 Apache-2.0 聲明。

## 7. 邊界 test case 與效能分析（2026-12-14，尚未實作）

Ho 決定先停在原型、之後再整合；以下為當日討論的分析紀錄，RTL 未因此更動。待 Ho 決定是否先做第 1 項 guard + 計數器縮寬並補 TB，或維持只留文件。

### 尚未覆蓋的邊界（依風險排序）

1. **參數非法值沒有 guard**：DEPTH 非 2 的冪時 wr_ptr 會寫到 mem 範圍外（行為未定義）；POST_LEN > DEPTH 會自我覆寫視窗；PRE_MIN > DEPTH 則永遠不觸發且無聲。建議加 elaboration-time 檢查（initial $error 或 generate assert），參數錯在編譯期就爆。
2. **arm 與 trigger 同 cycle**：arm 優先、trigger 被吃掉；level trigger 下一 cycle 會再評估，但 pre_count 已歸零。行為合理但未測、未文件化。
3. **POST / FROZEN 期間再 trigger**：目前忽略（正確），但未測。
4. **capture_en 在 POST 期間拉低**：凍結無限延後至 en 回來；屬設計語意選擇，未測。
5. **未凍結就 rewind / 讀取**：start_ptr 為上次擷取殘值，讀到即時被覆寫的 mem；Port A/B 同位址 read-during-write 結果未定義。靠 host 先讀 status 確認 frozen 的紀律，硬體未擋。
6. **讀超過 capture_len**：無 rd_done 旗標，advance 繼續繞 buffer 讀舊資料；目前防線是 magic nibble 驗證。
7. **CDC 多位元 status**：capture_len / trig_offset 在 trigger 接受當下改變，POST 期間讀 status 可能撕裂；frozen 後才保證穩定。整合時 status channel 打包需注意。
8. **reset 同步、rd domain 無 reset**：clk 停了 reset 不生效；frozen_rd / triggered_rd 同步器無初始值（sim 頭兩個 rd_clk 為 X，硬體 FF init 0 無礙）。
9. **trigger_snapshot 在 sample_valid=0 時**：latch 當下 data 輸入（可能是垃圾值）；應改為只在 valid 時更新或文件註明。

### 目前效能

- **資源**（32×512、POST_LEN=128，yosys synth_ecp5）：177 LUT4（24K 的 0.7%）、252 FF、143 CCU2C、1× DP16KD（56 顆的 1.8%）。CCU2C 偏多因 pre_count / post_left / capture_len 為 32-bit 計數器，縮到 PTR_W+1=10 bit 應可砍掉大半，為目前最明顯優化點。
- **擷取**：最高 1 sample/clk；每 subframe 一筆 = 88.2k 筆/秒，512 筆視窗 ≈ 5.8 ms（pre 4.35 ms + post 1.45 ms）；每 clk 取樣則視窗僅 91 µs。
- **Trigger 延遲**：同 cycle 接受、post 倒數立即開始，無額外延遲。
- **讀出瓶頸**：512 筆 × 每筆一次 ER1 scan（約 37 TCK），TCK 6 MHz 理論 3.2 ms，但 dirtyJtag 每 scan 一次 USB 傳輸 + Python overhead，實際估計 0.1–0.5 秒（未實測，整合後量）。Phase 2 ER1 長 scan burst 一次拉完 16 Kbit，理論 2.7 ms。
- **時序**：未跑 P&R，Fmax 未知；邏輯淺、core_clk 5.64 MHz，餘裕預期大。相對長路徑為 trigger 接受拍的 pre_len mux + 32-bit 加法，計數器縮寬可一併改善。
