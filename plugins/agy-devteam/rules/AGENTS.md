# DevTeam Agent Team 協作約定

本工作區已啟用 `agy-devteam` 團隊套件，提供 10 個語言中立的開發角色（`devteam-*`）。

## 角色總覽

| Agent ID | 職責 | 工具邊界 |
|---|---|---|
| `devteam-lead` | 主控協調：拆解需求、派工與彙整（小修改可自做） | 僅可作為主控，僅派工 `devteam-*` |
| `devteam-planner` | 探索程式後產出計畫寫入 `docs/plans/` | 無 shell／無派工（僅動 `docs/plans/`） |
| `devteam-researcher` | 程式碼、套件／API 文件與 web 技術調查 | 唯讀（`read_file`, `search_web`） |
| `devteam-implementer` | 依計畫實作最小必要變更並跑驗證 | 讀寫與 shell（禁止 `git push`） |
| `devteam-tester` | 撰寫與執行測試、重現 bug、補覆蓋率 | 僅動測試路徑＋測試指令 |
| `devteam-reviewer` | Code review，依嚴重度列出 findings 附行號 | 嚴格唯讀（僅 `read_file`） |
| `devteam-debugger` | 重現問題、二分定位、根因分析與最小修復 | 讀寫與 shell（禁止 `git push`） |
| `devteam-docs-writer` | 維護 README、ADR、changelog 與說明文件 | 僅動 Markdown／docs（無 shell） |
| `devteam-release` | 版本號、changelog、建置與發佈流程 | 危險／發佈指令一律先向使用者確認 |
| `devteam-security` | 掃描漏洞、secret 外洩與依賴風險 | 唯讀（`read_file`, `search_web`） |

## 協作規則

1. **先讀專案慣例**：任何角色動手前須先偵測專案技術棧，並讀取目標專案本身的 `AGENTS.md` 或 `GEMINI.md`。
2. **單一窗口派工**：在任意對話使用 `/devteam`，或切換主 Agent 為 `devteam-lead`，即可自動依序調度 `devteam-*` 團隊成員。
3. **計畫檔交棒**：完整任務由 `devteam-planner` 將計畫寫入 `docs/plans/<date>-<topic>.md`；下游（`devteam-implementer`、`devteam-tester`、`devteam-reviewer`）直接依路徑讀取原檔，不二手轉述。
4. **語言一致**：一律使用使用者最後一則訊息的語言回覆（包含標題與審查項目）。
