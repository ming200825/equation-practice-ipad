# 方程练习室：iPad App

这是独立的 iPadOS 17+ 工程，使用 SwiftUI 界面和 Apple PencilKit 原生手写组件。题目、表格、配图和解析使用内置 WebKit 排版；手写操作不经过网页 canvas。81 道题、16 类和加密答案都内置在应用中，安装后无需服务器或网络。

功能包括：题目切换、原生画笔/橡皮擦/撤销重做、多页答题纸、本机笔迹保存、复制题目文字、右侧密码解析。普通电容笔使用“电容笔 / 手指”；Apple Pencil 可切到“仅 Pencil”。普通电容笔在系统中等同手指，无法提供 Apple Pencil 同等的防手掌误触。画布可用双指移动、缩放。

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

答案密码沿用用户设置。`Resources/questions.json` 中只包含加密解析，采用 PBKDF2-HMAC-SHA256 和 AES-256-GCM，密文不含明文密码。题目文字和配图可直接读取。笔迹保存为 PencilKit drawing 文件，位于应用私有目录；网页已有笔迹不会自动转成原生 PencilKit 笔迹。

## 验证范围

已通过 GitHub Actions 的 Xcode 真机构建、题库校验和 IPA 打包：[成功构建记录](https://github.com/ming200825/equation-practice-ipad/actions/runs/45833257299)。本机开发环境仍为 Windows，尚未完成 iPad 真机安装与电容笔测试。产物为未签名 IPA，需要签名后安装。
