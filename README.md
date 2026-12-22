# 白鲸 · Moby Dick

首轮原生搜索实验，禁止正式发布。两端启动时使用同一套 SQLite 脚本构造 10,000 条内存记录，仅显示前 80 条。关闭即清空，不读写个人台账。示例别名为手工数据，未实现通用拼音及简繁转换。

输入“三体”“如何阅读一本书”“去年京东买的未读书”“关于孤独的书”分别验证精确匹配、疑问式书名、组合条件、智能增强候选。当前只标记增强请求，没有发送网络请求。路由仅覆盖少量规则，尚未测量语义准确率。SwiftUI 与 Kotlin 原生 View 先共用 SQL，暂未引入 KMP 或 Compose。此实验表不用于正式迁移。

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
