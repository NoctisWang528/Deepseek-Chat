# iPhone 与 iPad

iOS / iPadOS 17.0 起可用。应用将上游 React 聊天界面及其分支、流式回复、IndexedDB 和历史归档代码打进安装包，Swift 外壳使用 WKWebView。iPad 宽窗口显示侧栏，窄窗口使用抽屉。发送新消息需要在「设置 → 数据管理」填入自己的 DeepSeek API Key。历史浏览、导入和导出可以离线使用。

## 聊天记录

在「设置 → 数据管理」点「上传」，从系统文件选择器打开 DeepSeek 导出的 v3 ZIP。可以在确认覆盖之前取消。应用先校验归档，成功后一次性替换本机历史。点「下载」导出，选择“文件”中的保存位置。

归档包含消息树、当前分支、思考内容及本机保存的图片原件。输入框中的「智能搜索」允许 DeepSeek 按需联网搜索，回复中的引用角标可打开来源网页。关闭搜索时仍可在消息中粘贴链接，请 DeepSeek 阅读。API Key 和设置独立保存在应用的 WebKit 数据区。非图片附件只导出元数据。支持的片段与 ZIP32 格式详见[上游归档说明](../src/services/chat/history/README.md)。

## 编译与签名

在安装了完整 Xcode（含 iOS SDK）的 Mac 上，准备 Node.js 24 和 pnpm 10，然后在终端执行：

```sh
git clone --branch ios https://github.com/NoctisWang528/Deepseek-Chat.git
cd Deepseek-Chat
pnpm install --frozen-lockfile
pnpm build:ipa
```

产物为 `artifacts/DeepseekChat.ipa`，可交给自己的 iOS 签名工具安装。安装前给应用匹配自己的证书、Bundle ID 和描述文件。更新安装时沿用同一签名团队与 Bundle ID，以继续访问已有聊天记录。

若通过 Xcode 直接安装，先运行 `pnpm build:ios-web`，再打开 `ios/DeepseekChat.xcodeproj`。在 DeepseekChat target 的 **Signing & Capabilities** 中选自己的 Team 和可用的 Bundle Identifier，选中设备并运行。Xcode 工程已随仓库提交。只在系统默认指向 Command Line Tools 时，通过 `DEVELOPER_DIR` 指定完整 Xcode，例如：

```sh
DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer pnpm build:ipa
```

构建脚本自动删除临时 DerivedData 和 IPA 打包目录。生成的 `ios/Web` 可留作后续 Xcode 编译，也可以在编译结束后删除，下一次运行 `pnpm build:ios-web` 会重新生成。
