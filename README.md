# AI 额度小件

一个放在 Windows 桌面上的小窗口，一眼看出 Claude、Codex、Antigravity 的额度用了多少、多久后重置。

![左边是平时的小条，右边是展开后的卡片（图中是假数据）](screenshot.png)

*A small Windows desktop widget (Chinese UI) that shows how much of your 5-hour and weekly Claude, Codex and Antigravity quota is used.*

## 怎么看

平时是左边的小条，点一下展开成右边的卡片。

| 看到的 | 意思 |
|---|---|
| 外圈 / 内圈 | 5 小时额度 / 一周额度 |
| 中间的数字 | 两者里用得多的那个，单位 % |
| 深蓝 | 已用的额度 |
| 黄 / 红 | 已用到 70% / 90% 以上 |
| 浅蓝 | 这个周期的时间过了多少 |
| 一道浅色缺口 | 额度用得比时间快；缺口是时间的位置，后面那段是超前用掉的 |
| 整体变淡 | 读数超过半小时没更新，或这次没查到 |

例如图中 Claude 的 5 小时额度用了 62%，时间才过 40%，照这样用会提前用完。

## 安装

需要：

- Windows 10 或 11（只在 Windows 11 上试过）
- Python 3.7 以上，命令行里能运行 `python`
- 想看哪家，就先装好并登录哪家的命令行工具：`claude`、`codex`、`agy`。没装的可以在右键菜单里关掉

步骤：

1. 下载这个仓库，放到一个固定的文件夹。
2. 在该文件夹里新建快捷方式，命名为 `AI quota`，目标填下面这行，路径换成你自己的：

   ```
   conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "你的文件夹\ai_quota.ps1"
   ```

3. 双击打开。图标可以在快捷方式的属性里换成 `cat.ico`。

## 操作

- 拖动可以移动，拖右下角可以缩放，点「—」收回成小条。
- 点小猫换一只。想加自己的图，放一张透明背景的 `cat5.png` 进文件夹即可。
- 右键：刷新、选显示哪几家、开机自启（需要上面那个快捷方式）、关闭。

## 额度是怎么查的

只调用各家命令行工具自带的功能，不读取、不保存登录信息：

| | 查询方式 | 多久查一次 |
|---|---|---|
| Claude | `claude -p "/usage"` | 每 5 分钟 |
| Codex | `codex app-server` | 每 5 分钟 |
| Antigravity | `agy usage --json` | 只在你点 ↻ 时 |

这些查询不消耗额度。万一 `/usage` 被当成普通提问，小件会马上停止自动查 Claude。Antigravity 不自动查，是因为有人在官方论坛说自动轮询可能影响账号。

读数只存在本机的 `ai_quota_last.json` 里，不会上传。

## 已知限制

- 窗口只支持 Windows。`ai_quota.py` 的测试在 Linux 上也能通过，但没在 Linux 上真实查过额度。
- 各家改了输出格式后，对应的那一行会显示错误，需要更新 `ai_quota.py`。

这是个人做的小工具，与 Anthropic、OpenAI、Google 无关。改代码看[说明.md](说明.md)。小猫是为这个项目原创绘制的。

## 许可证

代码和小猫图片都用 [MIT 许可证](LICENSE)：可以随意使用、修改和分发，保留署名即可。
