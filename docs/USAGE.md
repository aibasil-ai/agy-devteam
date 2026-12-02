# agy-devteam 使用說明

安裝完成後（見 [README](../README.md)），這份文件說明如何在 Google Antigravity App 日常使用 `agy-devteam`：啟用確認、三種使用模式、各角色 prompt 範例、派工與計畫交棒流程、權限模型與維護方式。

## 開始之前（啟用確認）

1. 安裝到全域（`~/.gemini/config/plugins/agy-devteam`）或目標專案（`<repo>/.agents/plugins/agy-devteam`）後，開啟 Google Antigravity App。
2. 點選左側邊欄的 **Skills & Customizations**。
3. 確認清單中的 **DevTeam Agent Team**（`agy-devteam`）為啟用狀態；點開可檢視其包含的 10 個 `devteam-*` agents、`/devteam` skill 與 `AGENTS.md` 規則。

## 三種使用模式

### 模式一：主 Agent 切換為 `devteam-lead`（單一窗口）

在聊天視窗的 Agent 選擇器（或 `/agents`、CLI 的 `agy --agent devteam-lead`）選用 `devteam-lead`。你只需要說明目標與驗收條件：

```text
你：我要做一個匯出 CSV 的功能，欄位格式照既有的 export module，做完要有測試與審查。

devteam-lead：
  1. invoke_subagent -> devteam-planner（產出 docs/plans/2026-12-02-csv-export.md）
  2. invoke_subagent -> devteam-implementer（依計畫檔實作並跑驗證）
  3. invoke_subagent -> devteam-tester（依計畫驗收標準補測試並執行測試）
  4. invoke_subagent -> devteam-reviewer（對照 diff 與計畫檔進行唯讀審查）
  5. 彙整：異動檔案、測試結果、review findings 與下一步
```

特點：
- **乾淨上下文**：每個子代理在獨立背景對話執行，不會讓主對話上下文膨脹。
- **依任務裁剪**：小修改可由 `devteam-lead` 直接處理或跳過 `devteam-planner`；除錯派 `devteam-debugger`、文件派 `devteam-docs-writer`、安全檢查派 `devteam-security`、發版派 `devteam-release`。
- **韌性接手**：若你只安裝了部分角色，缺少的角色會由 `devteam-lead` 自行接手並明確告知（若是自行代為審查，報告會註明 `not independently reviewed`）。
- **可控停頓**：想先看計畫再動工，只需在需求註明「先出計畫給我確認再派工」。

### 模式二：在任何對話使用 `/devteam` Skill

不想切換主 Agent 時，在預設對話直接輸入 `/devteam`：

```text
/devteam 針對 API rate limiter 進行除錯並補上回歸測試
```

目前主 Agent 會透過漸進式揭露自動載入 `skills/devteam/SKILL.md`，依照相同的流程、派工門檻（Dispatch Gates）與計畫檔交棒原則調度 `devteam-*` 子代理。

### 模式三：直接點名或切換特定角色

你可以直接將主對話切換成任一 `devteam-*` 角色（所有非 lead 角色皆設定 `mainAgent: true` 與 `subagent: true`），例如：
- 先切換到 `devteam-planner` 討論架構並產出 `docs/plans/` 計畫檔；
- 或直接請 `devteam-reviewer` / `devteam-security` 針對目前修改做檢查。
- 切換到唯讀角色時，其 `tools` 白名單依然強制生效，無法改檔或執行指令。

## 各角色用法與範例 Prompt

| Agent ID | 什麼時候直接點名或指定 | 範例 Prompt |
|---|---|---|
| `devteam-lead` | 要開團、統籌多階段開發與彙整 | 「把這三個需求整理成實作計畫並協調完成實作、測試與審查」 |
| `devteam-planner` | 想先看完整計畫再動工 | 「針對支援多租戶寫一份實作計畫到 `docs/plans/`」 |
| `devteam-researcher` | 調查程式結構或外部文件（唯讀） | 「這個專案的錯誤處理集中在哪？附上 `file:line` 出處」 |
| `devteam-implementer` | 計畫已明確，直接寫碼驗證 | 「讀取 `docs/plans/2026-12-02-export.md` 的任務 1 並實作驗證」 |
| `devteam-tester` | 補測試或寫失敗測試重現 bug | 「為 `src/export/` 補測試，並先寫一個能重現目前中文亂碼的失敗測試」 |
| `devteam-reviewer` | 改完想做獨立 code review（唯讀） | 「請審查目前修改的這幾個檔案並依嚴重度列出 findings」 |
| `devteam-debugger` | 有 bug 需要找根因與最小修法 | 「匯出 CSV 時中文變亂碼，請重現、定位根因並提出最小修復」 |
| `devteam-docs-writer` | 文件落後於程式行為（無 shell） | 「依實際實作更新 README 與 CHANGELOG」 |
| `devteam-release` | 準備發版、升版號與建置 | 「準備升版到 0.2.0 並整理 changelog（任何發佈或 push 前先問我）」 |
| `devteam-security` | 上線前漏洞與密鑰掃描（唯讀） | 「掃描 hardcode secret、危險設定與依賴風險」 |

## 派工與計畫交棒實際發生什麼

1. **計畫落盤**：`devteam-planner` 將完整計畫（脈絡、編號任務、範圍／風險／驗收標準、待確認問題）寫入 `docs/plans/<日期>-<主題>.md`，只回傳路徑與摘要。
2. **一手交棒**：主控派工 `devteam-implementer`、`devteam-tester`、`devteam-reviewer` 時只傳遞計畫檔路徑，下游各自用 `read_file` 讀原檔，避免轉述失真。
3. **唯讀角色上下文**：由於 `devteam-reviewer`、`devteam-security`、`devteam-researcher` 沒有 `run_command`（無法自行跑 `git diff`），主控（`devteam-lead` 或 `/devteam`）在派工前會先蒐集異動檔案清單與 `git diff` 摘要一併附上。
4. **平行唯讀檢查**：上線前總檢查可同時派發 `devteam-reviewer` 與 `devteam-security` 在背景平行執行，兩份報告彙整後再交給你。
5. **強制門檻（Dispatch Gates）**：
   - 有納入 planner 卻無可讀計畫檔 → 停止派發 implementer 並先回報。
   - tester 回報測試失敗 → 不得宣告完成。
   - reviewer 要求修改（`request changes`）→ 退回修復或明確回報。

## 權限模型（機制強制與提示詞約定）

| 角色 | 讀取／搜尋 | 改檔（`edit_file` / `write_file`） | 執行指令（`run_command`） | 派工（`invoke_subagent`） |
|---|---|---|---|---|
| `devteam-lead` | ✓（含 `search_web`） | ✓ | ✓（提示詞禁止未確認 `git push`） | ✓（提示詞限 `devteam-*`） |
| `devteam-planner` | ✓（含 `search_web`） | ✓（提示詞限 `docs/plans/`） | ✗ | ✗ |
| `devteam-researcher` | ✓（含 `search_web`） | ✗ | ✗ | ✗ |
| `devteam-implementer` | ✓（含 `search_web`） | ✓ | ✓（提示詞禁止 `git push`） | ✗ |
| `devteam-tester` | ✓ | ✓（提示詞限測試路徑） | ✓（提示詞禁止 `git push`） | ✗ |
| `devteam-reviewer` | ✓（僅 `read_file`） | ✗ | ✗ | ✗ |
| `devteam-debugger` | ✓（含 `search_web`） | ✓ | ✓（提示詞禁止 `git push`） | ✗ |
| `devteam-docs-writer` | ✓（僅 `read_file`） | ✓（提示詞限 Markdown／docs） | ✗ | ✗ |
| `devteam-release` | ✓ | ✓ | ✓（危險／發佈指令先確認） | ✗ |
| `devteam-security` | ✓（含 `search_web`） | ✗ | ✗ | ✗ |

安全與限制說明：
- **機制強制**：`tools` 白名單由 Antigravity 平台強制執行——唯讀角色沒有 `edit_file` / `write_file` / `run_command` / `invoke_subagent`；無 shell 角色沒有 `run_command`；非 lead 角色沒有派工工具。同時建議在 Antigravity App **Settings** 開啟 **Terminal Sandbox** 並對專案設定適當的命令審查原則（`request-review` 或 `proceed-in-sandbox`）。
- **提示詞約定與範圍例外**：Antigravity 的 `tools` 清單目前不支援針對單一路徑 glob 限制 `edit_file` / `write_file`，因此 `devteam-planner`（僅 `docs/plans/`）、`devteam-tester`（僅測試路徑）與 `devteam-docs-writer`（僅文件且排除 plugin 目錄）的路徑限制屬於提示詞約定；此外持有 `run_command` 的角色理論上也可透過 shell 寫檔，請配合 `devteam-reviewer` 審查與 Terminal Sandbox 把關。

## 專案客製

- **專案慣例優先**：每個角色動手前都會先讀目標專案本身的 `AGENTS.md` 或 `GEMINI.md`。請把特定語言的建置指令、測試命令、程式碼風格與發佈規範寫在各專案的 `AGENTS.md` / `GEMINI.md`，不需修改本團隊角色檔。
- **專案層覆蓋**：若某專案需要微調特定角色提示詞或工具權限，可將插件安裝至該專案的 `.agents/plugins/agy-devteam/`（專案層設定優先於全域 `~/.gemini/config/plugins/`）後調整該專案副本。

## 維護與測試

- **補裝／升級**：更新 `agy-devteam` 後重跑 `install.ps1`（或 `install.sh`）；內容相同的檔案會自動略過，內容有異動的檔案會於互動模式逐檔詢問是否覆蓋（非互動模式預設保留既有修改，可加 `-Force` / `--force` 強制覆蓋）。
- **部分增減角色**：
  - 補裝特定角色：`.\scripts\install.ps1 -Project C:\path\to\repo -Roles security,docs-writer`
  - 僅移除特定角色：`.\scripts\install.ps1 -Project C:\path\to\repo -Uninstall -Roles reviewer`
- **安全解除安裝**：安裝器會維護 `.agy-devteam-manifest.sha256`（記錄 SHA-256）；執行 `--uninstall` / `-Uninstall` 時，未修改的檔案會自動移除，自行修改過或手動新增的檔案在非互動模式會安全保留並列出原因。
- **執行測試套件**：
  - 靜態驗證：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\tests\plugin-check.ps1`
  - 安裝器回歸測試：`powershell -NoProfile -ExecutionPolicy Bypass -File scripts\tests\install-regression.ps1`
