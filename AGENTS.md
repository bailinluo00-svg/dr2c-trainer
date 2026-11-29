# AGENTS.md（dr2c-cheat 仓库）

写入前先读 `..\agent.md` §4。**你不默认属于任何一条线**：开工前确认走哪条线，并在回复首行声明：

`[线] … | [会话] … | [交付] … | [禁止] … | [验收] …`

- **开发线 `dr2c-dev`**：只改 `hack\hack.df`、`tools\*.ps1`、`.bat`；禁止装 Mod、启动游戏、提交发版。
- **测试线 `dr2c-test`**：只测与出报告；禁止改本仓库任何文件（报告写到 `..\_workspace\docs`）。
- **发布线 `dr2c-release`**：只做 git / tag / Release；禁止改功能代码、实测。
- **文档线 `dr2c-doc`**：只改 README、CHANGELOG、`docs\*.png`；禁止动 `.df` / `.ps1` / `.bat`。
- **调研线 `dr2c-research`**：只读；禁止写任何文件。

**越界即停，改完交回对应线。** 白名单、交接单、命令化验收见 `..\agent.md` §4.6；白名单外改动直接退回。

完整规则：`..\agent.md`（§0 范式 + §4 五条线硬边界）。
