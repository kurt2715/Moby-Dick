# 白鲸 · Moby Dick

白鲸是一款面向 macOS 和 Android 的个人藏书管理应用。按书名、作者或 ISBN 搜索，就能看到手头还有几册、曾经拥有过哪些书，以及它们的去向。

![Mac 上的藏书封面墙](docs/screenshots/library-mac.png)

## 管理藏书

- **离线查书**　书目保存在本机，断网也能查询、编辑和入库。不同 ISBN 分开管理，同一 ISBN 可以记录多册。
- **快速入库**　用 Android 手机连续扫描 ISBN，或在两端输入书号、识别封面和版权页。核对后入库，也可以先放进想买清单。
- **记录流转**　记录买入、受赠、卖出、赠出、遗失和丢弃，自动计算现存数量。
- **整理阅读**　在封面墙与列表之间切换，按阅读状态、库存和入库时间筛选或排序。

| Android 藏书 | 图书详情 | 设置 |
| :---: | :---: | :---: |
| ![封面墙](docs/screenshots/wall-android.png) | ![现存数量与流转记录](docs/screenshots/detail-android.png) | ![账号与同步设置](docs/screenshots/settings-android.png) |

## 跨设备使用

配置个人 Google 同步服务后，Mac 和 Android 可以同步书库。联网时可从豆瓣补全图书资料和封面，也可以用 Gemini 提问，例如「我有哪些还没读过的短篇小说集？」。AI 提议的修改需要确认后才会保存。

[前往 GitHub Releases 下载](https://github.com/kurt2715/Moby-Dick/releases) · [配置个人服务](docs/development.md#个人服务配置)

公开安装包不含个人书库、Google 账号或服务密钥。截图使用示例书目。
