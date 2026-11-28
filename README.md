# 方程练习室：iPad App

本地项目统一位于 `E:\P\ios\ipad-native`，新版安装包位于 `dist/shared-paper-1.5/EquationPractice-unsigned.ipa`，源码压缩包位于 `E:\P\ios\ipad-native-source.zip`。旧目录副本和旧压缩包保存在项目内的 `backups/`。

这是独立的 iPadOS 17+ 工程，使用 SwiftUI 界面和 Apple PencilKit 原生手写组件。题目、表格、配图和解析使用内置 WebKit 排版；手写操作不经过网页 canvas。81 道题、16 类和加密答案都内置在应用中，安装后无需服务器或网络。

功能包括：默认全屏做题、直接在题目文字/表格/配图上批注、题目切换、原生画笔/橡皮擦/撤销重做、多页批注纸、本机笔迹保存和复制题目文字。工具统一直接显示在最左侧，包括细/中/粗画笔、清空、方格、触控/Pencil 模式、完成标记和批注纸翻页，不再藏在工具菜单中。画笔和橡皮擦保留图标，其余部分工具附简短标注；底部上一题、下一题使用更大的文字按钮。“重置视图”可还原默认大小和左上角位置；横竖屏旋转也会自动复位，保留全部笔迹。

题目和答案位于同一张原生批注纸上。纸张左右不再使用分隔线，答案仍在右侧固定位置，输入密码后显示；显示、隐藏不改变面板尺寸、纸张坐标、当前缩放和位置。右侧方格和笔迹始终显示、始终可写；密码只控制答案文字和图片的显示。答案文字位于笔迹上方，避免被涂写盖住；配图保持可直接批注，透明空白处仍然显示底稿。切换题目后重新隐藏答案。全纸共用一套画笔、橡皮擦、撤销重做和翻页工具；清空本页会清除这一页所有笔迹，包含右侧底稿，确认框会明确提示。

题目、图片、方格和笔迹处于同一坐标系，双指移动/缩放以及旋转屏幕时保持对齐；单指、电容笔或 Apple Pencil 用于书写。缩放和移动结束后会同步原生可书写范围、重置已取消的书写手势，方便继续书写。普通电容笔使用“电容笔 / 手指”；Apple Pencil 可切到“仅 Pencil”。普通电容笔在系统中等同手指，无法提供 Apple Pencil 同等的防手掌误触。

## 没有 Mac：GitHub Actions 编译

本项目已上传到私有仓库：https://github.com/ming200825/equation-practice-ipad 。

1. 创建独立 GitHub 仓库，将本目录的**全部内容**上传到仓库根目录，包括隐藏的 `.github` 文件夹。根目录应直接看到 `EquationPractice.xcodeproj`、`EquationPractice` 和 `.github`。
2. 打开仓库的 **Actions → Build iPad IPA → Run workflow**。首次使用时按 GitHub 提示启用 Actions。
3. 编译成功后，打开该次运行，在 **Artifacts** 下载 `EquationPractice-unsigned-IPA`。
4. 解压下载的 ZIP，得到 `EquationPractice-unsigned.ipa`。

工作流使用 GitHub 的 `macos-latest` 运行器和 Xcode，生成供自用侧载的**未签名 IPA**。编译不需要上传 Apple ID、密码或签名证书。Actions 用量受账户配额和仓库设置约束。

## Windows 安装到自己的 iPad

1. 安装 [Sideloadly](https://sideloadly.io/)，并按其要求安装 Windows 上的 Apple 设备驱动。
2. 用 USB 连接 iPad，在 iPad 上点“信任这台电脑”。
3. 将 IPA 拖入 Sideloadly，在该软件中使用自己的 Apple ID 签名、安装。
4. 按 iPad 提示信任开发者；如果系统要求，开启“设置 → 隐私与安全性 → 开发者模式”。

免费 Apple ID 的侧载签名通常 7 天失效，需要刷新签名，重新签名时保持相同 Apple ID 和应用标识以保留数据。不要卸载应用再更新，否则本地笔迹可能丢失。付费开发者可另配 Ad Hoc 签名或 TestFlight；当前工作流只提供未签名产物，不提供 OTA、商店发布或直接安装链接。

## 有 Mac

打开 `EquationPractice.xcodeproj`，在 Signing & Capabilities 中选择自己的 Team，连接 iPad 后运行。也可使用同一工作流在云端编译。

## 数据与密码

答案密码沿用用户设置。`Resources/questions.json` 中只包含加密解析，采用 PBKDF2-HMAC-SHA256 和 AES-256-GCM，密文不含明文密码。题目文字和配图可直接读取。笔迹保存为 PencilKit drawing 文件，位于应用私有目录；网页已有笔迹不会自动转成原生 PencilKit 笔迹。1.2 版将 1.1 的题目纸和答案纸笔迹按原排版等比例复制到同一张纸的左侧和右侧，原文件保留。新笔迹位于 `EquationWorksheets/inline`；旧原生版本的独立空白答题纸也会迁移到题目下方。1.3、1.4、1.5 沿用 1.2 的同纸笔迹文件和坐标，已有底稿原位保留。升级时继续使用相同 Apple ID、应用标识，不要先卸载。

1.5 调整切换题目后的纸张输入：每题、每页重新创建原生书写视图，完整覆盖工具栏和底部导航以外的纸张，读取原有笔迹；旧视图的延迟回调不再影响新题。笔迹文件继续使用原坐标，已有笔迹原位保留。清空确认改为从左侧清空按钮弹出的 Popover，输入密码改为从底部查看答案按钮弹出的 Popover，均可取消，不改变纸张尺寸。

## 验证范围

1.5（构建 10）已成功完成 iOS 设备目标编译和 IPA 打包：[构建记录](https://github.com/ming200825/equation-practice-ipad/actions/runs/46138352877)。该安装包的 App 源码和工程配置与当前版本一致，已核对 IPA 完整性、版本号和应用标识。

同一份 App 源码的模拟器检查已验证密码气泡（取消、错误密码、正确密码）、清空气泡取消后保留 10 笔、答案显示/隐藏、缩放后书写、横竖屏自动复位：[交互检查记录](https://github.com/ming200825/equation-practice-ipad/actions/runs/46139343836)。切题后的测试曾从系统顶部边缘下划，呼出了控制中心并拦截后续笔画；测试已改为避开系统手势边缘、逐笔截图检查右侧区域。修正后的最终回归因 GitHub 账户付款或 Actions 消费限额被阻止启动：[待重跑记录](https://github.com/ming200825/equation-practice-ipad/actions/runs/46141678464)。因此尚不能宣称第 2、3 题和新增纸张的完整回归通过。处理 GitHub Billing & plans 后，重新运行该记录即可继续验证。

以下是上一版完整验证的结果：

1.4（构建 9）已通过 GitHub Actions 的 Xcode 真机构建、题库校验、IPA 打包和 iPad 模拟器 UI 检查：[成功构建与验证](https://github.com/ming200825/equation-practice-ipad/actions/runs/46135639689)。新增检查覆盖：侧栏的清空、粗细、方格、输入模式、完成标记和加纸可直接点击；上下题按钮尺寸增大；横屏转竖屏、竖屏放大后再转回横屏，均自动恢复 100% 默认缩放和纸张左上角；旋转后全部笔迹保留；清空使用自定义确认框，取消后笔迹保留。左右答题区域已去掉分隔线。

原有答案密码、右侧底稿始终可写/可见、答案文字上层显示、答案配图批注、缩放后继续书写、切题及重启保存也通过检查。保存文件确认第 1 题共 10 笔（题目区域 6 笔、右侧 4 笔），第 81 题的配图批注也已保存。截图随模拟器验证产物提供。

此前安装包继续保留在各自版本的 `dist/` 子目录。本机为 Windows，真实电容笔手感仍需覆盖更新到 iPad 后确认。产物为未签名 IPA，需要用原 Apple ID 和原应用标识签名后覆盖安装，避免卸载丢失本地笔迹。
