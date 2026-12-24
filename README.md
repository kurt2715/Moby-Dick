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

自动检查覆盖 SQL 性能、Mac 编译、事务、授权回调、数据层基准和过期任务隔离。缺少端到端及真机报告，未配置正式发布任务。待标定空闲 CPU 和帧率采样细则。禁止将 SQL 耗时代替端到端时间。

## Google 同步测试

服务端需在同一标准 Google Cloud 项目中部署为仅本人可执行的 Apps Script API。客户端以 Google 账号授权，申请电子表格和脚本外部请求权限。请勿提交真实配置或个人台账。

- Mac 从应用支持目录 MobyDick/google.json 读取 deploymentId 和桌面 OAuth 的 installed 对象。刷新凭据存入钥匙串。使用 --test-dir 指定独立合成库时禁用登录。
- Android 注册与安装包包名和签名指纹一致的 OAuth 客户端。在设置中点击「登录 Google」并选择账号。构建时从 Mac 应用支持目录的 MobyDick/Migration/google-service.json 仅读取 deploymentId，作为服务地址的一部分打包。没有配置文件时构建离线版，也可指定 WHALE_OFFLINE_ONLY=1。部署 ID 无法替代授权，安装包不含 OAuth 客户端密钥、账号凭据或模型密钥。个人安装包默认关闭调试。仅在 WHALE_OFFLINE_ONLY=1 时启用调试，供隔离环境导入合成数据。
- 首次迁移从 Mac 发起。确认待上传数归零并核对云端内容后，再启用另一设备。旧网页和新库没有持续双向同步。

## 额外回归

执行 bash mac/tests/transactions.sh 检查事务冲突、OAuth 回调与封面续传。执行 bash mac/tests/bench.sh 检查万册数据层性能。先完成 Android 构建，再执行 bash android/tests/run.sh 检查扫码与 API 格式。tests/emulator.py 仅适用于已导入万册合成数据的 WhaleTest 模拟器，会反复停止并启动测试应用。


## Mac 万册界面验收

详见 [Mac 验收方法](mac/tests/README.md)。在真实 Mac 上执行以下命令。界面验收使用独立的优化测试程序，结果与其可执行文件指纹绑定。门禁检查缺失指标、冷启动与操作样本数、耗时、内存、滚动更新率和体积。空闲 CPU 和常驻进程另行检查。仅供开发回归，不替代双端正式构建验收。

```sh
bash mac/tests/ui.sh
python3 tests/mac_gate.py
```
