# 知脉 · Zhimai

面向 iPad 的 SwiftUI 知识图谱。把课程、论文、例题和计算按层展开，沿用同一份 Markdown 与逻辑程序。

- [节点与示例仓库](https://github.com/icyamire/Zhimai-Nodes)
- [文本和逻辑手册](Guide.md)
- [贡献与审核](CONTRIBUTING.md)
- [隐私与令牌](SECURITY.md)
- [GNU AGPL v3.0](LICENSE)

## 在 iPad 运行

本仓库包含 Swift Playground 应用项目 **Zhimai.swiftpm**。使用 iPadOS 18 或更高版本。下载并解压软件仓库，在“文件”里轻点项目包，用苹果 Swift Playground 打开后按 ▶。无需安装其他依赖。已有图谱建议先导出本地备份。

首次启动可以新建自己的节点，或在侧栏的 **GitHub · 同步与贡献** 中读取上游公开图谱，无需登录。匿名 API 访问受限时会尝试直接读取上游 main 分支的公开 Markdown，仍需在本机确认导入。离线时可导入节点仓库的 **Library/Graph.md**。本机知识库和历史独立存放，安装软件更新不会自动把本机资料发送到 GitHub。

## 登录与分叉

1. 选择“登录 GitHub 并准备两个仓库”。按界面显示的代码在 GitHub 的设备授权页确认，再回到应用。令牌仅保留在本次运行的内存里。
2. 程序为其他账号分别创建或复用 **Zhimai** 与 **Zhimai-Nodes** 的公开 Fork。若有无关的同名仓库，写入会停止。项目维护者直接操作两个上游仓库。
3. 点击“节点”里的“推送全库”，查看文件后确认，当前图谱会写入自己的节点仓库默认分支。**公开仓库的 Fork 也是公开的**。提交会留在 Git 历史中。若需要私密备份，请使用本地导出。
4. 在“软件”中选择本机 Swift 文件、已保存的工程包，或直接读取远端文件编辑。可以推到自己软件仓库的默认分支，也可以选择向上游提 PR。
5. 无需先上传个人全库。使用“仅当前节点及下层”可以独立贡献选区。程序以最新上游提交为父提交，在自己的仓库创建新分支并向对应上游提 PR。两个仓库各自审核。

## GitHub 授权

本仓库已配置 **Zhimai iPad by icyamire** 的公开 Client ID，普通用户直接点登录即可。请在 [GitHub 设备授权页](https://github.com/login/device) 核对应用名称，输入自己刚在知脉发起登录时看到的代码。请勿使用他人提供的设备代码。

本程序申请 `public_repo`，可读写账号有权访问的公开仓库。知脉的推送界面只面向这里的两个项目及你的对应 Fork。登录会创建或复用公开 Fork，推送本地笔记或源码需另行确认。令牌到期后请退出并重新授权。需要撤销时可在 [GitHub 应用设置](https://github.com/settings/applications) 中管理。

如要独立部署到新的上游，修改 **GitHubConfig.swift** 中的维护者账号、数字 ID 和仓库名称，并同步替换仓库链接与贡献说明。用新维护者账号[注册 OAuth App](https://github.com/settings/applications/new)，填写项目主页，开启 **Device Flow**，将公开 Client ID 写入 `clientID`。请勿在代码或仓库中保存 Client Secret、访问令牌或刷新令牌。

## 验证和许可证

将两个仓库并排存放后，运行 `sh Verification/check.sh`。可用环境变量 `ZHIMAI_GRAPH` 指定节点仓库的 Graph.md。用 `ZHIMAI_KIT` 指定两仓上级目录即可附加测试首次发布。测试用内存模拟 GitHub 响应，不会调用在线写入接口。

本项目 3.0 按 **AGPL-3.0-only** 发行。旧版随附 MIT 声明保留在 [NOTICE](NOTICE)。公开提交前请核对授权和个人信息。
