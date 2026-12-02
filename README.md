# agy-devteam — Google Antigravity App 跨專案開發 Agent 團隊

一套可直接安裝到 **Google Antigravity App**（Antigravity 2.0 / CLI）的跨專案軟體開發 Agent 團隊 Plugin：支援全域或單一專案安裝、任何程式語言皆可使用（角色語言中立，動手前自動偵測技術棧並讀取專案 `AGENTS.md` / `GEMINI.md`），並同時支援單一窗口派工、`/devteam` 團隊技能與直接指定角色三種使用方式。

## 團隊角色（10 個）

| Agent ID | 職責 | 機制工具邊界 |
|---|---|---|
| `devteam-lead` | 主控協調：理解需求、拆任務、派工與彙整（小修改可自做） | 僅能作為主控（`subagent: false`），具 `invoke_subagent` 僅派工 `devteam-*` |
| `devteam-planner` | 探索程式後產出實作計畫與任務拆解，寫入 `docs/plans/` | 無 shell、無派工（提示詞約定僅動 `docs/plans/`） |
| `devteam-researcher` | 技術調查：程式碼、套件／API 文件與 web 搜尋，附出處 | 嚴格唯讀（僅 `read_file`, `search_web`） |
| `devteam-implementer` | 依計畫實作最小必要變更並執行驗證 | 讀寫與 `run_command`（提示詞禁止 `git push`） |
| `devteam-tester` | 撰寫與執行測試、重現 bug、補覆蓋率 | 讀寫與 `run_command`（提示詞約定僅動測試路徑） |
| `devteam-reviewer` | Code review，依嚴重度排序 findings 並附檔案行號 | 嚴格唯讀（僅 `read_file`） |
| `devteam-debugger` | 重現問題、二分定位、根因分析並提出／實作最小修法 | 讀寫與 `run_command`（提示詞禁止 `git push`） |
| `devteam-docs-writer` | 維護 README、ADR、changelog 與說明文件 | 無 shell（僅 `read_file`, `edit_file`, `write_file`，約定僅動 Markdown／docs） |
| `devteam-release` | 版本號、changelog、建置與發佈流程 | 讀寫、`run_command` 與 `ask_question`（危險與發佈指令先確認） |
| `devteam-security` | 掃描漏洞、secret 外洩與依賴風險 | 嚴格唯讀（僅 `read_file`, `search_web`） |

> 本套件另隨附 `/devteam` Skill（`plugins/agy-devteam/skills/devteam/SKILL.md`）與團隊規則（`plugins/agy-devteam/rules/AGENTS.md`），讓你在任何對話都能直接喚起完整開發流程。

## 安裝

### 方式 A：使用安裝腳本（推薦）

套件本體位於 `plugins/agy-devteam/`，支援全域（`~/.gemini/config/plugins/agy-devteam`）或單一專案（`<repo>/.agents/plugins/agy-devteam`）安裝：

```powershell
# Windows PowerShell — 互動模式（詢問全域／專案與挑選角色）
powershell -ExecutionPolicy Bypass -File scripts\install.ps1

# 常用參數
.\scripts\install.ps1 -Global
.\scripts\install.ps1 -Project C:\path\to\your-repo
.\scripts\install.ps1 -Project C:\path\to\your-repo -Roles lead,planner,implementer,tester,reviewer
.\scripts\install.ps1 -Global -Uninstall
.\scripts\install.ps1 -Project C:\path\to\your-repo -Uninstall -Roles reviewer
```

```bash
# macOS / Linux — 互動模式（相容 macOS 預設 Bash 3.2+）
bash scripts/install.sh

# 常用參數
bash scripts/install.sh --global
bash scripts/install.sh --project /path/to/your-repo
bash scripts/install.sh --project /path/to/your-repo --roles lead,reviewer,tester
bash scripts/install.sh --global --uninstall --roles reviewer
```

安裝完成後，打開 Google Antigravity App 左側邊欄 **Skills & Customizations**，確認 **DevTeam Agent Team**（`agy-devteam`）處於啟用狀態即可生效（熱載入，無需重啟）。

### 方式 B：直接在本專案試用

本專案根目錄已包含 `.agents/plugins.json`（指向 `plugins`），在 Antigravity App 直接開啟 `agy-devteam` 資料夾即可自動探索並載入本 Plugin。

## 快速上手（三種使用模式）

1. **模式一：切換主 Agent 為 `devteam-lead`（單一窗口）**  
   在 Agent 選擇器選取 `devteam-lead`（或 CLI 執行 `agy --agent devteam-lead`），直接描述需求與驗收標準，`devteam-lead` 會依序調度 `devteam-planner` → `devteam-implementer` → `devteam-tester` → `devteam-reviewer` 並彙整回報。
2. **模式二：在任何對話輸入 `/devteam`**  
   不需切換主 Agent，直接輸入 `/devteam 實作匯出 CSV 功能並附測試與審查`，現有對話的 Agent 會載入 `devteam` Skill 並以 `invoke_subagent` 調度團隊成員。
3. **模式三：直接點名特定角色**  
   直接切換到任一 `devteam-*` 角色（如 `devteam-reviewer`、`devteam-security`、`devteam-debugger`）或在對話中要求調度特定子代理。

詳細流程、場景配方與各角色 prompt 範例請見 [`docs/USAGE.md`](docs/USAGE.md)。

## 權限模型摘要

每個角色的邊界分為兩層（詳見 [`docs/USAGE.md`](docs/USAGE.md#權限模型機制強制與提示詞約定)）：

1. **機制強制**：透過每個角色 frontmatter 的原生 `tools` 白名單限制可用工具（例如 `devteam-reviewer` 僅有 `read_file`、`devteam-planner` 與 `devteam-docs-writer` 無 `run_command` 與派工工具），並配合 Antigravity App 的 **Terminal Sandbox** 與命令授權原則控管指令執行與網路存取。
2. **提示詞約定**：Antigravity 的 `tools` 白名單目前不依目錄 glob 細分 `edit_file` / `write_file` 路徑，因此如 `devteam-planner` 僅寫 `docs/plans/`、`devteam-tester` 僅動測試路徑、`devteam-docs-writer` 僅動文件路徑與排除 plugin 設定目錄等規範，係透過 system prompt 約定並建議搭配審查／沙盒把關。

## 文件與測試

- 使用說明：[`docs/USAGE.md`](docs/USAGE.md)
- 架構轉換設計：[`docs/DESIGN.md`](docs/DESIGN.md)
- 靜態結構與 frontmatter 驗證：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts\tests\plugin-check.ps1
  ```
- 安裝／解除安裝隔離回歸測試（於暫存目錄執行，不影響本機設定）：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts\tests\install-regression.ps1
  ```
