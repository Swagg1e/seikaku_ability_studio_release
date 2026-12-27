<p align="center">
  <img src="plugins/seikaku-studio/studio/assets/Studio.png" width="68" alt="Seikaku Studio 图标">
</p>

<h1 align="center">Seikaku Studio &amp; Ability Studio</h1>

<p align="center">macOS 15+　·　ChatGPT客户端　·　简体中文</p>

<p align="center">
  <a href="https://github.com/Swagg1e/seikaku_ability_studio_release">GitHub 仓库</a>　·
  <a href="docs/README.md">使用手册</a>　·
  <a href="演示/使用说明.md">演示说明</a>　·
  <a href="docs/更新记录.md">更新记录</a>
</p>

![性格与能力练习。在同一个应用里切换两种模式。](docs/assets/home/01-cover.png)

在 Mac 上练习网测。性格练习和能力练习共用一个应用，可以随时切换。

## 第一次安装

打开ChatGPT客户端，点击ChatGPT图标切换为Codex模式，然后发送下面的指令。

```text
请帮我把 Seikaku Studio 发布版安装到这台 Mac 上。
https://github.com/Swagg1e/seikaku_ability_studio_release.git
请按 docs/安装与更新.md 完成本机签名和插件安装，检查后打开应用。
```

## 开始练习

1. 在ChatGPT中新建对话，说明想练习哪家企业的网测，以及要做性格测试、能力测试，还是两者都做。
2. 在浏览器中单独打开练习页。回到 Studio，点击「选择窗口…」，在弹出的列表中选中练习窗口。
3. 点击「开始练习」，按 <kbd>⌥S</kbd> 截图。

> 练习前可在「截图快捷键」中选择 <kbd>⌥S</kbd>、<kbd>⌥⇧S</kbd> 或 <kbd>⌃⌥S</kbd>。如果习惯用其他组合键，可以请 ChatGPT 修改源代码，重新编译并安装。

**Seikaku Studio · 性格练习**

```text
我想用 Seikaku Studio 练习性格题。先和我确认模拟画像，再启动。
```

![对照画像，查看选择依据。浮窗分别标出有明确依据、根据画像推测和由本人确认的题目。](docs/assets/home/03-profile.png)

**Ability Studio · 能力练习**

```text
启动 Ability Studio，我要练习能力题，模型选自动。
```

- **已有答案或显示「算式核对」**　点顶栏的「Astra 验算」，直接对照两次结果。分数题分开显示分子和分母，多选题列出全部应选项。
- **还在等答案**　自动模式下，普通读图等待满 10 秒可点「Astra 重试」。重试沿用原图，下一题恢复原设置。[查看重试和验算的区别](docs/使用手册.md#结果复核)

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

```text
请从下面的仓库更新这台 Mac 上的 Seikaku Studio 发布版。
https://github.com/Swagg1e/seikaku_ability_studio_release.git
保留本机签名和设置，更新后帮我核对版本。
```

---

本项目旨在辅助自主练习。如考虑在正式测试中使用，请先确认测试规则，认真评估相关风险。

在线分析题目会消耗您付费订阅的 ChatGPT Plan 中的 Codex 额度。请提前查看剩余额度，估算本次用量，以免练习中途受限。
