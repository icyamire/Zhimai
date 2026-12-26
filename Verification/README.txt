运行 sh Verification/check.sh 即可编译验证。软件和节点两个仓库应放在同一父文件夹下，名称为 Zhimai 和 Zhimai-Nodes。
如放在其他路径，可通过环境变量 ZHIMAI_GRAPH 指定 Library/Graph.md 文件。设置 ZHIMAI_KIT 为双仓父文件夹的绝对路径可覆盖首次发布测试。
检查使用初始公开图谱作为基准，含 115 项核心检查、7 个导出 Swift 程序和 GitHub 流程模拟。若节点库已经产生修改，请对照初始版数据验证基准用例。测试不触发在线登录或发布，不包含真实密钥。
