# 知脉 · Zhimai

面向 iPad 的 SwiftUI 知识图谱。把课程、论文、例题和计算按层展开，沿用同一份 Markdown 与逻辑程序。

- [节点与示例仓库](https://github.com/icyamire/Zhimai-Nodes)
- [文本和逻辑手册](Guide.md)
- [贡献与审核](CONTRIBUTING.md)
- [隐私与令牌](SECURITY.md)
- [GNU AGPL v3.0](LICENSE)

## 在 iPad 运行

本仓库包含 Swift Playground 应用项目 **Zhimai.swiftpm**。使用 iPadOS 18 或更高版本。下载并解压软件仓库，在“文件”里轻点项目包，用苹果 Swift Playground 打开后按 ▶。无需安装其他依赖。已有图谱建议先导出本地备份。

首次启动可以新建自己的节点，或在侧栏的 **GitHub · 同步与贡献** 中读取上游公开图谱，无需登录。离线时可导入节点仓库的 **Library/Graph.md**。本机知识库和历史独立存放，安装软件更新不会自动把本机资料发送到 GitHub。

## 登录与分叉

1. 选择“登录 GitHub 并准备两个仓库”。按界面显示的代码在 GitHub 的设备授权页确认，再回到应用。令牌仅保留在本次运行的内存里。
2. 程序为其他账号分别创建或复用 **Zhimai** 与 **Zhimai-Nodes** 的公开 Fork。若有无关的同名仓库，写入会停止。项目维护者直接操作两个上游仓库。
3. 点击“节点”里的“推送全库”，查看文件后确认，当前图谱会写入自己的节点仓库默认分支。**公开仓库的 Fork 也是公开的**。提交会留在 Git 历史中。若需要私密备份，请使用本地导出。
4. 在“软件”中选择本机 Swift 文件、已保存的工程包，或直接读取远端文件编辑。可以推到自己软件仓库的默认分支，也可以选择向上游提 PR。
5. 无需先上传个人全库。使用“仅当前节点及下层”可以独立贡献选区。程序以最新上游提交为父提交，在自己的仓库创建新分支并向对应上游提 PR。两个仓库各自审核。

## 首次配置官方登录

若配置文件中没有公开 Client ID，维护者在 [GitHub OAuth Apps](https://github.com/settings/applications/new) 创建应用，名称可用 Zhimai iPad，主页填 https://github.com/icyamire/Zhimai ，回调地址可填 https://github.com/icyamire/Zhimai 。启用 **Device Flow**。应用实际使用设备代码流程，不监听回调地址。

只填公开 Client ID。可以在第一次运行时填写，也可以写入 **GitHubConfig.swift** 的 `clientID`。发布包的首次发布入口会在上传的软件配置中填入本次使用的 Client ID。**不要生成或提交 Client Secret。** 若未给发行版预置 Client ID，运行时需要手动配置一次。授权范围为 `public_repo`，可写入当前账号有权限的公开仓库。

如使用维护者首次发布包，在登录后打开 **账号 → 选择发布目录**，选中同时包含 **Zhimai** 与 **Zhimai-Nodes** 的上一级目录。核对文件，确认创建两个公开仓库。初始化只使用所选发布文件，不会读取个人知识库。

## 验证和许可证

将两个仓库并排存放后，运行 `sh Verification/check.sh`。可用环境变量 `ZHIMAI_GRAPH` 指定节点仓库的 Graph.md。用 `ZHIMAI_KIT` 指定两仓上级目录即可附加测试首次发布。测试用内存模拟 GitHub 响应，不会调用在线写入接口。

本项目 3.0 按 **AGPL-3.0-only** 发行。旧版随附 MIT 声明保留在 [NOTICE](NOTICE)。公开提交前请核对授权和个人信息。
