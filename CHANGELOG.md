# Changelog

本專案所有值得注意的變更都會記錄在此文件。

格式依循 [Keep a Changelog](https://keepachangelog.com/zh-TW/1.1.0/)，版控力求遵循 [Semantic Versioning](https://semver.org/lang/zh-TW/)。

## [Unreleased]

## [1.0.0] - 2026-12-02

初始版本：將跨專案開發團隊工作流完整轉換為 Google Antigravity App 原生 Plugin（`agy-devteam`）。

### 新增

- **原生 Antigravity Plugin 套件架構**（`plugins/agy-devteam/`）：
  - `plugin.json` 清單（含建議啟動提示詞）與高對比透明背景 `assets/logo.svg`。
  - 專案根目錄 `.agents/plugins.json` 探索設定，可直接於 Antigravity App 開啟試用。
- **10 個專業開發角色**（`plugins/agy-devteam/agents/devteam-*.md`）：
  - `devteam-lead`（`mainAgent: true`, `subagent: false`）：單一使用者窗口主控，拆解任務並透過 `invoke_subagent` / `send_message` 協調團隊與落實派工門檻。
  - 9 個專業成員（皆為 `mainAgent: true`, `subagent: true`，可被派工亦可直接切換點名）：`devteam-planner`、`devteam-researcher`、`devteam-implementer`、`devteam-tester`、`devteam-reviewer`、`devteam-debugger`、`devteam-docs-writer`、`devteam-release`、`devteam-security`。
  - 依職責限制原生 `tools` 白名單（例如唯讀角色排除寫檔／shell／派工工具，無 shell 角色排除 `run_command`）。
- **團隊協調 Skill 與協作規則**：
  - `skills/devteam/SKILL.md`：在任何對話輸入 `/devteam` 即可啟動完整團隊派工流程與計畫檔（`docs/plans/`）交棒約定。
  - `rules/AGENTS.md`：精簡團隊角色總覽、專案 `AGENTS.md`／`GEMINI.md` 優先與使用者語言回覆規則。
- **跨平台安裝與安全解除安裝工具**：
  - `scripts/install.ps1`（Windows PowerShell 5.1+ / pwsh 7）與 `scripts/install.sh`（相容 macOS 預設 Bash 3.2+ 與 Linux Bash）。
  - 支援全域（`~/.gemini/config/plugins/agy-devteam`）與單一專案（`<repo>/.agents/plugins/agy-devteam`）安裝、`-Roles`/`--roles` 部分增減角色，並以 `.agy-devteam-manifest.sha256` 保護使用者手動修改過的檔案。
- **自動化驗證與繁體中文文件**：
  - `scripts/tests/plugin-check.ps1`（靜態結構與 frontmatter 驗證）與 `scripts/tests/install-regression.ps1`（隔離暫存目錄回歸測試）。
  - `README.md`、`docs/USAGE.md`、`docs/DESIGN.md` 與 `plugins/agy-devteam/README.md`。
