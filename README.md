# 白鲸 · Moby Dick

个人藏书原生测试版，尚未通过正式发布验收。Mac 使用 SwiftUI，Android 使用 Kotlin 和原生 View。两端均使用 SQLite 持久化。首次启动默认是空库，退出不会清空。性能测试仅使用单独的合成库。

本地检索可离线使用。联网补全、识别与同步需要配置独立服务。书目和流转记录保存在本机，未配置服务期间两端编辑不会自动互通。不同 ISBN 分开管理。离线扫描未知 ISBN 后可在待确认中补录，已有记录无需重复入库。AI 修改需预览确认。

## 本地验证

在项目根目录执行。Mac 需要 Xcode 和 Python 3。

```sh
python3 tests/search.py
bash mac/build.sh
swiftc mac/Latest.swift tests/Race.swift -o build/race && build/race
open build/白鲸.app
bash android/build.sh
```

Android 使用项目内 .tools/jdk/Contents/Home (JDK 17)、.tools/gradle-8.11.1/lib 中的 Kotlin 2.0.20 以及 .tools/sdk 中的 Android 35 和 build-tools 35.0.0。路径见 env.sh。仅生成本地测试密钥和 build/Whale-lab.apk，勿用于正式签名。

## 迭代验收与发布限制

每次迭代都需验证以下指标。以一万册、正式优化构建、真实设备为准。耗时按毫秒列出，先按 P95 测量。

|项目|Mac|Android|
|---|---:|---:|
|冷启动|1000|1500|
|热启动|300|500|
|本地搜索|50|80|
|新增及修改|30|50|
|详情及分类切换|100|150|
|扫码后处理|不适用|100|
|滚动帧率|60 FPS|60 FPS|
|空闲 CPU|接近零|接近零|
|安装包 MB|50|40|
|空闲内存 MB|150|120|
|常规内存 MB|250|200|
|后台常驻服务|无|无|

自动检查仅覆盖 SQL 性能、Mac 编译和过期任务隔离。缺少端到端及真机报告，未配置正式发布任务。待标定空闲 CPU 和帧率采样细则。禁止将 SQL 耗时代替端到端时间。
