<p align="center">
  <img src="plugins/seikaku-studio/studio/assets/Studio.png" width="68" alt="Seikaku Studio 图标">
</p>

<h1 align="center">Seikaku Studio &amp; Ability Studio</h1>

<p align="center">macOS 15+　·　ChatGPT 客户端　·　简体中文</p>

<p align="center">
  <a href="https://github.com/Swagg1e/seikaku_ability_studio_release">GitHub 仓库</a>　·
  <a href="docs/README.md">使用手册</a>　·
  <a href="docs/更新记录.md">更新记录</a>
</p>

![性格与能力练习。在同一个应用里切换两种模式。](docs/assets/home/01-cover.png)

在 Mac 上练习网测。性格练习和能力练习共用一个应用，可以随时切换。

![当前版本](docs/assets/version.svg)　[快速开始](#开始练习) · [屏幕居中](#屏幕居中) · [自定义快捷键](docs/使用手册.md#自定义快捷键)

## 第一次安装

打开 ChatGPT 客户端，点击 ChatGPT 图标切换到 Codex 模式，发送下面的指令。

```text
请帮我把 Seikaku Studio 发布版安装到这台 Mac 上。
https://github.com/Swagg1e/seikaku_ability_studio_release.git
请按 docs/安装与更新.md 完成本机签名和插件安装，检查后打开应用。
```

## 开始练习

1. 在 Codex 模式下新建对话，用下方指令启动性格练习或能力练习。
2. 点「快速开始」，切到练习窗口，按 <kbd>⌥⇧B</kbd> 或点「绑定当前窗口」。也可以点「选择窗口…」，手动选好后点「开始练习」。
3. 绑定时不会截图。检查画面后按 <kbd>⌥S</kbd> 截图并分析。长文、宽表或多个小问可用[多图截图](#多图截图)。

快速绑定需要[录屏权限](docs/安装与更新.md#窗口授权)。仅使用系统选择器时，请点「手动选窗…」。绑定虚拟机窗口后，截图会包含整个窗口，截图前请确认画面中没有无关信息。

> 本页列出默认快捷键。按 <kbd>⌥⇧−</kbd> 或 <kbd>⌥⇧+</kbd> 可[切换练习](docs/使用手册.md#切换与结束)。在「偏好设置 → [快捷键](docs/使用手册.md#自定义快捷键)」中可以改键或恢复默认。

**Seikaku Studio · 性格练习**

```text
我想用 Seikaku Studio 练习性格题。先和我确认模拟画像，再启动。
```

![对照画像，查看选择依据。浮窗分别标出有明确依据、根据画像推测和由本人确认的题目。](docs/assets/home/03-profile.png)

**Ability Studio · 能力练习**

```text
启动 Ability Studio，我要练习能力题，模型选自动。
```

### 屏幕居中

打开「偏好设置 → 浮窗设置」，在「显示位置」中选第三项 **屏幕居中**。选窗提示、分析计时和答案都显示在屏幕中央。点击文字时，鼠标操作会落到下方的练习窗口。

![左侧为居中分析计时和取消按钮，右侧为按 ⌥⇧P 展开的验算、截图和补图按钮。](docs/assets/center.png)

- 按 <kbd>⌥⇧O</kbd> 隐藏或重新显示答案，按 <kbd>⌥⇧P</kbd> 显示或收起下方按钮。
- 想让背景完全透明，可将[玻璃强度](docs/使用手册.md#屏幕居中)调到 0%，保留文字和描边。字号、字色和不透明度可单独调整。

### 多题结果

能力练习的短答案每行最多 5 题，每页最多 15 题。长答案可能提前分页。出现页码后按 <kbd>⌥⇧←</kbd> 或 <kbd>⌥⇧→</kbd> [翻页](docs/使用手册.md#多题顶栏)。翻页不会重新截图或分析。

### 多图截图

**能力练习里，每张都按 <kbd>⌥⇧S</kbd> 暂存，最后按一次 <kbd>⌥S</kbd> 一起发送。** 暂存区有图时，发送只用已存图片，不会再截当前屏幕。

| 想做什么 | 默认按键 |
| --- | --- |
| 一屏能看完，直接分析 | 暂存区为空时按 <kbd>Option + S</kbd> |
| 保存当前画面，继续看下一屏 | 每张按一次 <kbd>Option + Shift + S</kbd>，每组最多 4 张 |
| 确认发送 | 核对浮窗中的暂存张数，按 <kbd>Option + S</kbd> 或点「发送」 |
| 误触想取消 | 按 <kbd>Option + Esc</kbd>。未发送时清空暂存，分析中停止等待，验算中保留首答 |

**例如，一篇文章有三个小问。** 打开第（1）问，按一次 <kbd>⌥⇧S</kbd>。点击练习页的第（2）问，等设问和选项刷新后再按一次 <kbd>⌥⇧S</kbd>。切到第（3）问，仍然按 <kbd>⌥⇧S</kbd>。看到「暂存 3/4」后按 <kbd>⌥S</kbd>。Studio 只发送这三张图，按题号显示结果。下一题可以直接用 <kbd>⌥S</kbd>。

**长文和宽表也一样。** 先截正文开头及选项，再滚到结尾截设问。宽表可以先截左侧行名，再横向滚动截右侧数据。两张都用 <kbd>⌥⇧S</kbd>，截齐后再按 <kbd>⌥S</kbd>。如果已经发了单张，点「补图」取回原图，再加上缺少的部分。

![按 ⌥⇧S 暂存第 16 题的三个小问，按 ⌥S 一起发送并按小问查看结果。](docs/assets/multi-capture.png)

[查看分屏、补图、删除和取消的完整示例](docs/使用手册.md#多图截图)

### 重试与验算

- **已有答案或显示「算式核对」**　按 <kbd>⌥⇧A</kbd> 或点「Astra 验算」，用原题图独立验算并对照两次结果。验算会额外消耗订阅额度。
- **还在等答案**　自动模式下，普通读图等待满 10 秒可点「Astra 重试」。重试沿用原图或整组图片，下一题恢复原设置。[查看重试和验算的区别](docs/使用手册.md#结果复核)

![在顶栏点「Astra 验算」。12 个球中有 8 个红球，首答和验算都显示分子 2、分母 3。](docs/assets/home/05-verify.png)

<details>
<summary>更多示例与离线练习</summary>

![按 ⌥S 查看这一题，翻页后再按一次快捷键。](docs/assets/home/02-capture.png)

![图表题，按步骤核对。三月销量从二月的 100 件增至 120 件，增长率为 20%。](docs/assets/home/04-chart.png)

![浮窗可以贴合屏幕上沿，也可以独立显示练习结果。](docs/assets/home/06-layout.png)

在本机打开 [Practice.html](Practice.html)，可离线练习 24 道原创题。

</details>

*以上为模拟界面。题目、选项和计时均为演示数据。*

## 以后怎么更新

结束练习，按 **⌘Q** 退出 Studio，再发送下面的指令。

```text
请从下面的仓库更新这台 Mac 上的 Seikaku Studio 发布版。
https://github.com/Swagg1e/seikaku_ability_studio_release.git
保留本机签名和设置，更新后帮我核对版本、插件连接和启动路径。
```

更新后可在原对话中启动练习。建议新建对话加载最新插件说明。如果原对话提示无法启动，请按[更新后的排查步骤](docs/常见问题.md#安装与权限)操作。

---

本项目旨在辅助自主练习。如考虑在正式测试中使用，请先确认测试规则，认真评估相关风险。

在线分析会消耗订阅额度，复核、重试和验算会额外消耗额度。练习前请查看剩余额度，估算本次用量，以免练习中途受限。
