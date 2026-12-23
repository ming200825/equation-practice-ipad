# 方程练习室：iPad App + Go 题库

本地项目：`E:\P\ios\ipad-native`。公开仓库：https://github.com/ming200825/equation-practice-ipad 。当前版本为 1.9.1（构建 15），直接连接 `m.tronenergy.uk` 的题库接口；保留 1.9 的分页题库目录、后端分类标签和逐题离线缓存。源码导出包为 `E:\P\ios\ipad-native-source.zip`。默认安装包为 `dist/EquationPractice-unsigned.ipa`，各版本安装包、截图和验证报告保存在 Git 忽略的 `dist/` 下。

## 分类选题

点击左侧“题库”或纸张底部题号，打开分类页，按知识点、类型或原卷选题。知识点和应用题模型可组合筛选，例如“工程问题 + 分式方程”；可搜索题干、题号和分类，筛选已完成或未完成。分类卡显示该分类的题数及完成数，一题可关联多个知识点和模型，仍使用同一个题号与笔迹。

点击“开始练习”按题号顺序练习，也可随机排列。上一题和下一题只在选定范围内切换，底部显示本组进度；退出再打开会恢复当前题和练习顺序。更换分类后原题笔迹继续保留，答案显隐和原有纸面工具照常使用。

当前分类覆盖线上 529 题、6 份主原卷。1.9 使用 Go API 返回的多知识点、多模型及原卷标签；`tools/build_library_metadata.py` 生成的随包 181 题标签仅作离线后备。后续新增分类、题目和解析直接由接口提供，启动同步或点击“更新题库”获取，无需重新安装 App。年级和难度尚未逐题核定，不显示推测评级。已收录有理数计算题及一元一次不等式（组）应用基础篇，后续按用户要求优先录入初一应用题，具体范围见 `tools/import-priority.json`。各批审校与导入记录见 [MATHEMATICS_IMPORT.md](MATHEMATICS_IMPORT.md)，分类设计见 [QUESTION_LIBRARY_DESIGN.md](QUESTION_LIBRARY_DESIGN.md)。

## 做题与手写

iPadOS 17+，SwiftUI 界面与 Apple PencilKit 原生手写。WebKit 只排版题目、表格、配图及解析，手写不经过网页 canvas。单指、电容笔或 Apple Pencil 书写，双指移动和缩放。普通电容笔选择“触控”；它在系统中等同手指，防手掌误触能力与 Apple Pencil 有差别。

默认全屏，同一张纸显示题目和右侧隐藏答案，可以在文字、表格和图片上直接批注。右侧方格和笔迹始终可写、可见，答案显隐不改变纸张大小或笔迹位置。答案文字位于笔迹上层，答案配图可以批注。左右不使用分隔线。

工具放在左侧：画笔、橡皮擦、颜色、粗细、撤销、重做、重置视图、清空、方格、输入模式、复制题目、更新题库、全屏、完成标记及批注纸翻页。上一题、题目选择、下一题和答案按钮悬浮在纸张底部，空隙可书写，没有单独底栏。清空和输入密码均使用锚定按钮的 Popover。切题重新隐藏答案；旋转屏幕后复位视图，保留笔迹。纸张与可写范围随缩放、拖动扩展。

## 题库与服务器

Go 后端位于 [server](server/README.md)。2026-12-23 迁移到新的 AMD64 服务器和 `m.tronenergy.uk`，题库使用独立 PostgreSQL 数据库与 `equation_practice` schema，专用数据库账号的配置保存在公开仓库外。服务通过独立 systemd 服务运行，开机自动启动。

- 健康检查：https://m.tronenergy.uk/equation-practice/healthz
- 旧版 181 题快照：https://m.tronenergy.uk/equation-practice/api/v1/questions
- 单题：`GET /equation-practice/api/v1/questions/{id}`
- 分页文字目录：`GET /equation-practice/api/v2/catalog?limit=100&after=0&through=0`

旧域名的 `/equation-practice/` 路径通过 HTTPS 代理到新域名，已安装的 App 可继续使用，无需为本次服务器迁移重新安装。以后编译的 App 默认直接连接新域名。迁移保留全部 529 道题的题号、题面、加密答案、分类和来源关联，已有笔迹仍对应原题。

App 启动时同步线上题库，也可以在左侧点击“更新题库”。成功后缓存到本机；离线优先读取缓存，首次离线使用随包的 81 题快照。更新以稳定题号保留当前题目及已有笔迹。此前收录的分式方程应用题编号 82–181 对应原卷第 1–100 题，已按内容归类：89 题并入原有的调配、利润、行程、工程、方案选择类型，另 11 题分为“采购与单价”和“人均数量”。题面、表格、图片和完整解析按 PDF 排版保存。1.7 / 1.8 可继续联网获取这 181 题；1.9 新增计算题的加载方式见下文。导入记录见 [QUESTION_CATALOG.md](QUESTION_CATALOG.md)。原始 Word、PDF 文档不提交；原题库数学字符审校见 [MATH_AUDIT.md](MATH_AUDIT.md)。

题库接口公开返回题目及加密答案，密码在 App 内通过 PBKDF2-HMAC-SHA256 和 AES-256-GCM 解密。接口不接收答案密码。此设计用于练习时限制查看，不是严格的内容访问控制。

1.9 使用分页目录获取全部题目的文字和后端标签，打开某题时再下载其题面及加密解析，已下载题目可离线练习。ID 182–281 是有理数加减运算基础练 100 题；ID 282–379 是提升练去重后的 98 题，均归入“有理数 / 有理数加减运算”。ID 380–479 是混合运算基础练 100 题，归入“有理数 / 有理数混合运算”。ID 480–529 是不等式（组）应用基础篇 50 题，按实际内容并入行程、利润、方案选择等类型，并新增公式应用、程序与流程两类。升级会把旧版已缓存的题目迁移成逐题缓存，保留原题号与笔迹。旧版全量接口固定返回既有 181 题，避免超过 16 MiB 上限；1.7 / 1.8 需要一次性升级到 1.9，已经安装 1.9 的用户继续通过接口同步新增资料。

真实数据库配置、密码、Apple 私钥与证书都不进入仓库或构建产物，详见 [SECURITY.md](SECURITY.md)。`.env.example` 只包含占位符。不要直接压缩或上传整个工作目录；源码导出只包含 Git 跟踪文件。

## 没有 Mac：GitHub Actions 编译

1. 打开公开仓库的 **Actions → Build iPad IPA → Run workflow**。
2. 设备编译任务成功后，在 Artifacts 下载 `EquationPractice-unsigned-IPA`。
3. 解压得到 `EquationPractice-unsigned.ipa`。

工作流使用 GitHub macOS 运行器和 Xcode，生成未签名 IPA，不需要 Apple ID 或签名证书。独立的 `worksheet-check` 检查模拟器书写、答案、Popover、缩放、旋转和保存；测试密码从仓库 Secret 传入。`Check Go question API` 工作流负责 Go 测试、静态检查和 Linux ARM64 编译，不使用线上数据库凭据。

1.8 分类版已通过[完整模拟器回归](https://github.com/ming200825/equation-practice-ipad/actions/runs/47632097876)：原有纸面书写与答案功能、在线 181 题缓存、分类选题、工程模型与分式方程组合筛选、组内前后切题、切题及重启后保留原题笔迹、原卷入口、无搜索结果和横竖屏布局。构建还会重新生成分类标签并检查资源一致。

返回题库时不重载当前批注纸的修正，另通过[1.8 最终分类回归和设备编译](https://github.com/ming200825/equation-practice-ipad/actions/runs/47633298632)：检查从分类页返回后题面可见，第二张纸及其笔迹继续保留。

1.9 已通过[完整模拟器回归](https://github.com/ming200825/equation-practice-ipad/actions/runs/47638530118)和[最终设备编译、逐题缓存及断网恢复验证](https://github.com/ming200825/equation-practice-ipad/actions/runs/47639925199)。覆盖原有纸面、分类和解析功能，以及新增计算题下载、密码显示解析、切题保留笔迹、模拟断网重启后恢复题目与本组进度。当前默认 IPA 为后一次构建的 1.9（14）；断网故障注入只编译进 Debug 测试版本。

1.7 的设备编译和完整模拟器回归已经通过：[成功验证](https://github.com/ming200825/equation-practice-ipad/actions/runs/46408384681)。验证包括：在线同步前后保留 4 笔笔迹及隐藏答案状态；线上题库缓存与审校快照完全一致；底部浮动按钮空隙书写；缩小后扩展区域书写；切题和加纸后的右侧书写；密码和清空气泡；答案显隐及配图批注；双指缩放后继续写；横竖屏复位和重启后保存笔迹。1.6 的完整验证记录也保留：[1.6 验证](https://github.com/ming200825/equation-practice-ipad/actions/runs/46401671325)。真实电容笔手感仍以 iPad 上的体验为准。

Go 接口已通过本地测试、`go vet` 和 ARM64 交叉编译；线上 HTTPS 返回的题库与本地审校快照逐项一致。专用数据库账号不能读写支付订单表，也没有数据库级 CREATE 权限；重复导入已验证。

## Windows 安装与数据保留

用 [Sideloadly](https://sideloadly.io/) 选中 IPA，连接并信任 iPad，在软件内使用自己的 Apple ID 签名、安装。按 iPad 提示信任开发者并开启开发者模式。免费 Apple ID 签名通常 7 天失效，需要重新签名；本工程不提供免签安装、OTA 或自动上架。

覆盖更新时保持同一个 Apple ID 和应用标识 `com.local.math.equationpractice`，不要先卸载应用。笔迹位于应用私有目录 `Application Support/EquationWorksheets/inline/q{id}-p{page}.drawing`，沿用原题号、页号和纸张坐标。1.1 的独立题目、答案纸会复制迁移到同一纸面，原文件保留；旧空白答题纸笔迹会放到题目下方。网页笔迹不会自动转成 PencilKit 笔迹。

如有 Mac，可直接用 Xcode 打开 `EquationPractice.xcodeproj`，选择自己的 Team 后连接 iPad 运行。
