# agy-devteam 轉換與架構設計說明

本文件說明如何將原始 OpenCode V2 的 `devteam` 專案完整轉換為 **Google Antigravity App**（Antigravity 2.0 / CLI）原生可用的多 Agent 團隊 Plugin（`agy-devteam`）。

## 核心架構對照

| 面向 | 原 OpenCode V2 (`devteam`) | Google Antigravity (`agy-devteam`) |
|---|---|---|
| 封裝形式 | 散落於 `.opencode/agents/devteam/*.md` + `opencode.json` | 標準 Antigravity Plugin 套件（`plugins/agy-devteam/`） |
| 全域路徑 | `~/.config/opencode/agents/devteam/` | `~/.gemini/config/plugins/agy-devteam/` |
| 專案路徑 | `<repo>/.opencode/agents/devteam/` | `<repo>/.agents/plugins/agy-devteam/`（或 `.agents/plugins.json` 指向） |
| 角色識別名稱 | `devteam/<role>`（巢狀目錄） | `devteam-<role>`（扁平檔名，避開內建名稱衝突） |
| 觸發與調度 | 設定 `default_agent` 或 `/agents` 切換 | 切換 `devteam-lead`、執行 `/devteam` Skill，或直接選用任一 `devteam-*` |
| 派工工具 | OpenCode subagent action | 原生 `invoke_subagent` + `send_message` + 非同步喚醒 |

## 設計決策說明

### 1. 為何採用 Plugin 套件結構（`plugins/agy-devteam/`）

Antigravity 將 **Agents**、**Skills**、**Rules** 與圖示資產整合成單一 Plugin 單元：
- 使用者可在 Antigravity App 的 **Skills & Customizations** 一鍵啟用或停用整組團隊，不會污染使用者自行建立的其他設定。
- `plugin.json` 僅使用 Antigravity 官方支援的頂層欄位（`name`, `displayName`, `version`, `description`, `logo`, `suggestedPrompts`），避免未知欄位被靜默忽略。
- `rules/AGENTS.md` 不含 YAML frontmatter（符合 Antigravity plugin rules 規範）且維持精簡，節省 rules token 預算。

### 2. 為何將角色命名為 `devteam-<role>`

Antigravity 內建子代理名稱包含 `self`、`research`、`browser` 等，且部分社群套件使用 `review-agent`。加上 `devteam-` 前綴（例如 `devteam-researcher`、`devteam-reviewer`）可確保永不與內建或第三方代理撞名，同時保留原版一致的成員辨識度。

### 3. Frontmatter 與工具權限轉換

- **捨棄 OpenCode V2 欄位**：移除 `mode`、`color`、`permissions`（及舊版 `permission`、`temperature`、`top_p`、`prompt`、`disable`、`maxSteps`），並維持不寫死 `model` 的設計，讓子代理繼承當前會話所選的模型。
- **採用 Antigravity 對稱執行旗標**：
  - `devteam-lead`：`mainAgent: true`、`subagent: false`（單一使用者窗口主控）。
  - 其餘 9 個角色：`mainAgent: true`、`subagent: true`（既可被 `devteam-lead` / `/devteam` 背景派工，也可由使用者直接切換點名對話）。
- **原生 `tools` 白名單取代舊版工具與細粒度規則**：
  - 改用 Antigravity 2.0 原生工具名：`read_file`、`edit_file`、`write_file`、`run_command`、`manage_task`、`search_web`、`invoke_subagent`、`send_message`、`manage_subagents`、`ask_question`、`update_focus`、`update_steps`。
  - 唯讀角色（`devteam-researcher`、`devteam-reviewer`、`devteam-security`）完全排除寫入、shell 與派工工具，在平台層強制唯讀。
  - 無 shell 角色（`devteam-planner`、`devteam-docs-writer`）排除 `run_command` 與 `manage_task`。
  - 因 `tools` 白名單不支援目錄 glob 過濾，原本 `planner`（僅 `docs/plans/`）、`tester`（僅測試路徑）、`docs-writer`（僅 Markdown／docs 且排除 plugin 目錄）的路徑規範改由 system prompt 明確約束，並與原版 `USAGE.md` 一樣在文件中誠實區分「機制強制」與「提示詞約定」。

### 4. 為何額外提供 `/devteam` Skill

Antigravity 不建議透過手改 `config.json` 強制取代使用者全域預設 Agent。透過提供 `skills/devteam/SKILL.md`，使用者即使停留在預設主 Agent 也能隨時輸入 `/devteam` 啟動完整的 `devteam-*` 團隊流程；而偏好專屬主控的使用者，依然可以從 Agent 選擇器切換至 `devteam-lead`。

### 5. 為何刻意不加入 `hooks.json`

雖然 Antigravity 支援 `hooks.json` 的 `PreToolUse` 事件，但刻意不以 hook 模擬路徑白名單的原因有三：
1. `PreToolUse` payload 包含對話與工具參數，但無法穩健區分當前執行的是哪一個 `devteam-*` 自訂子代理（全域 hook 會同時影響非 devteam 的一般對話）。
2. Antigravity 在 Windows 使用 `cmd /c`、在 Unix 使用 `sh -c` 執行 hook 指令，跨平台路徑／引號腳本容易成為維護負擔。
3. Antigravity App 已內建 **Terminal Sandbox**、網路策略與指令審查機制，搭配角色 `tools` 白名單與 `devteam-release` 的確認門檻已能妥善控管高風險操作。
