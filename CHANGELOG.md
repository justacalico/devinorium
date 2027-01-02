# Changelog
All notable changes to this project will be documented in this file. See [conventional commits](https://www.conventionalcommits.org/) for commit guidelines.

- - -
## v0.158.2 - 2027-01-02
#### Performance
- 加快会话正文的解析和渲染 - (7292eb4) - HttpAnimations

- - -

## v0.158.1 - 2027-01-02
#### Bug Fixes
- 将 Antigravity 思考档位收进独立下拉 - (44a23ef) - HttpAnimations

- - -

## v0.158.0 - 2027-01-02
#### Features
- 关于页显示应用图标并去掉检查更新 - (305a28d) - HttpAnimations
#### Bug Fixes
- keep model selector popover visible inside viewport - (eeccc10) - HttpAnimations
- 将 Antigravity 图标改为 Gemini 图标 - (cad4d46) - HttpAnimations
- 会话等待回答时侧边栏显示等待输入 - (18b7f02) - HttpAnimations

- - -

## v0.157.2 - 2027-01-02
#### Bug Fixes
- 让会话拖拽可以跨窗口放下 - (83160bd) - HttpAnimations
- 去掉网卡标志上多余的类型转换 - (af721f5) - HttpAnimations
- 线程里选择在线机器时不再显示为离线 - (568d8c0) - HttpAnimations

- - -

## v0.157.1 - 2027-01-02
#### Bug Fixes
- 将全局错误提示改为右上角通知 - (6f06414) - HttpAnimations

- - -

## v0.157.0 - 2027-01-02
#### Features
- 添加 Antigravity CLI 提供商 - (b98517f) - HttpAnimations
#### Bug Fixes
- 修复编排能力中的 opencode 模型发现 - (8ecfd33) - HttpAnimations
- 修正重复的迁移版本号 - (533bebe) - HttpAnimations

- - -

## v0.156.1 - 2027-01-01
#### Bug Fixes
- 定期刷新模型目录缓存以显示运行时新增模型 - (85025eb) - HttpAnimations
- 实时读取 opencode 模型目录，避免只显示 big-pickle - (b4fedd2) - HttpAnimations

- - -

## v0.156.0 - 2027-01-01
#### Features
- 线程时间线改为 OpenCode 风格 - (bd0248a) - HttpAnimations
- 添加思考标题与活动状态原语 - (3784748) - HttpAnimations

- - -

## v0.155.1 - 2027-01-01
#### Bug Fixes
- 给多行 if 补上花括号 - (3a6b66a) - HttpAnimations
- 配对机器使用本机名称并支持重命名 - (1ce40cd) - HttpAnimations

- - -

## v0.155.0 - 2027-01-01
#### Features
- 在下载页展示 Flatpak 安装方式 - (0326c9c) - HttpAnimations
- 添加签名 Flatpak 打包 - (ffe795a) - HttpAnimations

- - -

## v0.154.0 - 2027-01-01
#### Features
- 添加隔离工作区 - (642ca8c) - HttpAnimations
#### Bug Fixes
- 修好隔离工作区的检查 - (87f04f6) - HttpAnimations

- - -

## v0.153.1 - 2027-01-01
#### Bug Fixes
- 安装后无需重启即可使用新的 provider - (a5db06c) - HttpAnimations

- - -

## v0.153.0 - 2027-01-01
#### Features
- 用自定义错误提示替换默认 Flutter 错误 - (7f01932) - HttpAnimations
#### Bug Fixes
- 补上议题加载判断的花括号 - (6ee954f) - HttpAnimations
- 修复网页端发送图片附件失败 - (f191c0b) - HttpAnimations

- - -

## v0.152.2 - 2027-01-01
#### Bug Fixes
- 修正 Codex 把缓存重读计成令牌用量 - (c1a029c) - HttpAnimations

- - -

## v0.152.1 - 2026-12-31
#### Bug Fixes
- 克隆根目录默认设为主目录 - (39e9633) - HttpAnimations
- preserve Codex thread context on resume failure - (b72758b) - HttpAnimations

- - -

## v0.152.0 - 2026-12-31
#### Features
- 添加桌面控制能力 - (3e0d7ab) - HttpAnimations

- - -

## v0.151.0 - 2026-12-31
#### Features
- 添加服务器自动更新 - (ca69ef1) - HttpAnimations, *Devin*
#### Bug Fixes
- 修正 provider 命令测试 - (b61b4c8) - HttpAnimations, *Devin*

- - -

## v0.150.0 - 2026-12-31
#### Features
- 安装服务器时监听所有网络接口 - (6de58c3) - HttpAnimations

- - -

## v0.149.0 - 2026-12-30
#### Features
- 让子线程默认继承 provider 和模型 - (911e4b7) - HttpAnimations

- - -

## v0.148.2 - 2026-12-29
#### Bug Fixes
- 修复新版 MSVC 下的 Windows 桌面构建 - (52e4f53) - HttpAnimations

- - -

## v0.148.1 - 2026-12-29
#### Bug Fixes
- 打开线程时保留侧栏分区 - (2a2fab0) - HttpAnimations, *Devin*

- - -

## v0.148.0 - 2026-12-29
#### Features
- 支持远程更新配对机器 - (1f61c47) - HttpAnimations

- - -

## v0.147.0 - 2026-12-29
#### Features
- 将浏览器面板改为原生网页浏览器 - (034098a) - HttpAnimations, *Devin*

- - -

## v0.146.0 - 2026-12-29
#### Features
- 收藏模型保存到服务器 - (ecef6c1) - HttpAnimations
#### Bug Fixes
- 消除变更评审和合并请求的加载屏 - (01fede8) - HttpAnimations

- - -

## v0.145.2 - 2026-12-28
#### Bug Fixes
- 修复打开会话时线程列表重置 - (027ef06) - HttpAnimations

- - -

## v0.145.1 - 2026-12-28
#### Performance
- 优化 Web 冷启动和登录加载 - (32a0e4e) - HttpAnimations

- - -

## v0.145.0 - 2026-12-27
#### Features
- 自动清理过期的工作树 - (1083d1d) - HttpAnimations
#### Bug Fixes
- 修复委托结果投递丢失与状态回退 - (e0bbd32) - HttpAnimations

- - -

## v0.144.0 - 2026-12-27
#### Features
- 更换应用图标为 Terra 水晶 - (7716dcd) - HttpAnimations

- - -

## v0.143.1 - 2026-12-27
#### Bug Fixes
- 将独立服务器命令改为 devinorium-server - (858b570) - HttpAnimations

- - -

## v0.143.0 - 2026-12-26
#### Features
- 简化机器配对与远程执行 - (ace8981) - HttpAnimations
#### Bug Fixes
- 移除多余测试导入 - (1f0b6b0) - HttpAnimations
- 完善机器配对与状态显示 - (7be3865) - HttpAnimations

- - -

## v0.142.1 - 2026-12-26
#### Bug Fixes
- 修复委托完成等待竞态 - (6239658) - HttpAnimations
- 修复 Windows 文件锁编译 - (1da1df5) - HttpAnimations

- - -

## v0.142.0 - 2026-12-26
#### Features
- 重新设计提供商设置页面 - (1f171db) - HttpAnimations

- - -

## v0.141.0 - 2026-12-26
#### Features
- 配对机器使用出站连接 - (99e0099) - HttpAnimations
#### Bug Fixes
- 修复机器共享启动编译错误 - (2a2ed46) - HttpAnimations

- - -

## v0.140.1 - 2026-12-26
#### Bug Fixes
- 首条消息先持久化再准备工作区 - (87499b7) - HttpAnimations
- 修正侧栏面板命名 - (a6573ba) - HttpAnimations

- - -

## v0.140.0 - 2026-12-26
#### Features
- 调整侧栏状态筛选和分区 - (319a737) - HttpAnimations
#### Bug Fixes
- 修复委托结果投递竞态 - (99eb6ba) - HttpAnimations

- - -

## v0.139.0 - 2026-12-25
#### Features
- 显示委派线程标识 - (ea8ffd0) - HttpAnimations
- 打通端到端线程编排 - (af89408) - HttpAnimations
- 添加编排 MCP 适配器 - (82076a6) - HttpAnimations
- 添加编排服务核心 - (cea0a24) - HttpAnimations
#### Bug Fixes
- 修复后端静态检查 - (30d4a3e) - HttpAnimations
- 调整编排迁移序号 - (822fabe) - HttpAnimations

- - -

## v0.138.0 - 2026-12-25
#### Features
- 添加机器配对界面 - (8a98180) - HttpAnimations
- 添加自动机器配对 - (08026df) - HttpAnimations
#### Bug Fixes
- 避免服务端数据迁移并发冲突 - (ad8d018) - HttpAnimations
- 迁移旧服务端数据到新目录 - (535d4f4) - HttpAnimations
- 分离服务端数据目录并打印启动地址 - (e091aba) - HttpAnimations

- - -

## v0.137.0 - 2026-12-25
#### Features
- 添加置顶线程快捷键 - (b2186d3) - HttpAnimations

- - -

## v0.136.0 - 2026-12-25
#### Features
- 为桌面版添加可选 Web UI 服务器 - (1436840) - HttpAnimations

- - -

## v0.135.0 - 2026-12-25
#### Features
- 重构侧栏智能分区 - (6cf4c05) - HttpAnimations

- - -

## v0.134.0 - 2026-12-25
#### Features
- 支持拖拽引用 Issue 和合并请求 - (8acda14) - HttpAnimations
#### Bug Fixes
- 重做 Web 登录面板并修复未认证请求 - (d67f44b) - HttpAnimations

- - -

## v0.133.1 - 2026-12-25
#### Bug Fixes
- 修复 env 迁移导致的账户锁定问题 - (8ce222c) - HttpAnimations

- - -

## v0.133.0 - 2026-12-25
#### Features
- 链接显示页面标题和图标 - (ca2c7b9) - HttpAnimations
- 重构浏览器面板为交互式浏览器 - (b795027) - HttpAnimations
#### Bug Fixes
- 修复 macOS 图形界面启动时找不到 provider - (528ce0a) - HttpAnimations

- - -

## v0.132.1 - 2026-12-24
#### Bug Fixes
- 隐藏 macOS 原生窗口控制按钮 - (64af546) - HttpAnimations

- - -

## v0.132.0 - 2026-12-24
#### Features
- 无合并权限时隐藏合并按钮 - (f0532fe) - HttpAnimations

- - -

## v0.131.0 - 2026-12-24
#### Features
- 隐藏模型思考内容并显示思考状态 - (d3c2266) - HttpAnimations
- 重构终端界面命令交互 - (0b1eeb5) - HttpAnimations
#### Bug Fixes
- 修复 ACP 启动竞争问题 - (f3f031f) - HttpAnimations

- - -

## v0.130.0 - 2026-12-24
#### Features
- 重新设计着陆页 - (828c99c) - HttpAnimations
- 重做安装设置与更新流程 - (05661b5) - HttpAnimations
#### Bug Fixes
- 修复计划面板跨线程联动 - (64fb54d) - HttpAnimations

- - -

## v0.129.0 - 2026-12-23
#### Features
- 添加 GitLab Pages 着陆页 - (5b0584c) - HttpAnimations

- - -

## v0.128.0 - 2026-12-23
#### Features
- 按 T3 Code 重新设计模型选择器 - (916da14) - Zhenxi
- 添加聊天语音输入 - (05ded3c) - HttpAnimations
- 添加语音转写服务 - (bd0a755) - HttpAnimations

- - -

## v0.127.0 - 2026-12-23
#### Features
- 添加键盘优先终端界面 - (b9ab46b) - HttpAnimations
- 提取纯 Dart 客户端核心 - (f410537) - HttpAnimations
- 保留客户端退出后的运行任务 - (ad668ad) - HttpAnimations

- - -

## v0.126.0 - 2026-12-22
#### Features
- 添加用户自定义提供方实例 - (63d6a2f) - HttpAnimations
#### Bug Fixes
- 修复提供方实例 clippy 警告 - (9075cbd) - HttpAnimations

- - -

## v0.125.1 - 2026-12-22
#### Performance
- 重构会话流式渲染与命令输出 - (b63583f) - HttpAnimations

- - -

## v0.125.0 - 2026-12-21
#### Features
- 支持拖拽线程分栏与分组 - (388e09d) - HttpAnimations

- - -

## v0.124.1 - 2026-12-21
#### Bug Fixes
- 隐藏项目会话页的服务器下拉框 - (e4a7e91) - HttpAnimations

- - -

## v0.124.0 - 2026-12-21
#### Features
- 移除代理网页访问开关 - (729fdda) - HttpAnimations
- 支持关闭和重新打开议题 - (29a4447) - HttpAnimations
#### Bug Fixes
- 修复 CI 黄金图差异 - (9c4aec2) - HttpAnimations
- 兼容 CI 的 clock 版本 - (3e5e884) - HttpAnimations, *Devin*
- 隐藏关闭侧栏的阴影 - (1ae55ac) - HttpAnimations
- 修复文件面板加载指示器布局 - (6664333) - HttpAnimations

- - -

## v0.123.0 - 2026-12-20
#### Features
- 在侧边栏显示当前项目并固定工具面板 - (af17648) - HttpAnimations
- 添加流水线取消按钮 - (42451be) - HttpAnimations
#### Bug Fixes
- 空间不足时隐藏侧边栏版本号 - (bca8928) - HttpAnimations

- - -

## v0.122.0 - 2026-12-20
#### Features
- slide sidebar project and thread views - (45bf962) - HttpAnimations

- - -

## v0.121.1 - 2026-12-20
#### Bug Fixes
- hide sidebar account chip on the bundled local server - (48fcd1c) - HttpAnimations

- - -

## v0.121.0 - 2026-12-20
#### Features
- 将议题和合并请求移到独立的审查页 - (5741faf) - HttpAnimations
- 侧边栏改为项目与线程两个视图 - (fa6d1fa) - HttpAnimations

- - -

## v0.120.0 - 2026-12-20
#### Features
- 添加可拖拽的面板布局 - (36c1f1a) - HttpAnimations

- - -

## v0.119.0 - 2026-12-20
#### Features
- 内嵌 Noto Sans SC 中文字体 - (5ead164) - HttpAnimations

- - -

## v0.118.0 - 2026-12-20
#### Features
- 由服务端根据 git 仓库决定工作区模式 - (6e99810) - HttpAnimations

- - -

## v0.117.1 - 2026-12-20
#### Bug Fixes
- 合并流式 part 事件避免线程卡死 - (a1ca2ca) - HttpAnimations

- - -

## v0.117.0 - 2026-12-16
#### Features
- 将新线程默认工作区设为 worktree - (b24da82) - HttpAnimations

- - -

## v0.116.3 - 2026-12-03
#### Bug Fixes
- 使用 Gradle 初始化脚本标准后缀 - (9453d6e) - HttpAnimations
- 修复 Android CI 的 Maven Central 限流 - (351ff69) - HttpAnimations

- - -

## v0.116.2 - 2026-12-03
#### Bug Fixes
- 修复 Grok token 用量统计 - (c715436) - HttpAnimations
- 修复免费模型被 Pro 配额误判为限流 - (3cfe73f) - HttpAnimations

- - -

## v0.116.1 - 2026-11-16
#### Bug Fixes
- 修复弱网下编辑器加载卡死且无法恢复 - (5ce72cc) - HttpAnimations

- - -

## v0.116.0 - 2026-11-16
#### Features
- 前端新增代理浏览器实时预览面板 - (4cd441b) - HttpAnimations
- 新增代理浏览器实时画面通道 - (633e0ff) - HttpAnimations
#### Bug Fixes
- 修复 clippy 检查告警 - (7c65c9e) - HttpAnimations

- - -

## v0.115.7 - 2026-11-16
#### Bug Fixes
- 布尔环境变量解析统一为 truthy - (8969271) - HttpAnimations
- 插件开关写入串行化 - (b478d60) - HttpAnimations
- 跳过符号链接的技能根目录 - (d52f836) - HttpAnimations
- 更新重启前排空运行与终端会话 - (de059d8) - HttpAnimations
- 浏览器动作后复查导航目标 - (f70d85b) - HttpAnimations
- 全局语言回退跟随支持列表并移除死代码 - (95a4d5c) - HttpAnimations
- 隐藏仍在流式输出的计划标记块 - (9ed4e21) - HttpAnimations
- 日志格式化剥离截断与私有参数转义序列 - (52e5ba9) - HttpAnimations
- 链接打开失败时回退到 xdg-open - (b869aaa) - HttpAnimations
- 补全 needs answer 标签本地化并修正缩略图比例 - (4882df5) - HttpAnimations
- GitLab MR 链接解析兼容项目名含 merge_requests - (c8337b8) - HttpAnimations

- - -

## v0.115.6 - 2026-11-16
#### Bug Fixes
- 修复版本检查与服务重载等生命周期资源泄漏 - (a05c2c8) - HttpAnimations
- SSE 流按需建立连接并限制事件缓冲上限 - (713eeb5) - HttpAnimations
- 强制登出与登录流程释放资源并避免抢占切换锁 - (2c43c7c) - HttpAnimations
- Web 端不再将会话令牌持久化到本地存储 - (1923206) - HttpAnimations
- Windows .cmd 编辑器启动经 cmd.exe 传参防注入 - (7699c31) - HttpAnimations
- 编辑器路径解析改用 posix 以兼容 Windows 客户端 - (3df94b1) - HttpAnimations
- 修复 wasm 构建下远程终端 WebSocket 回退到 stub - (c174bf5) - HttpAnimations
- 差异折叠补上首尾省略标记 - (d53fcf2) - HttpAnimations
- 路径遍历检查按路径段匹配 - (d211336) - HttpAnimations
- 仓库相对路径改用 posix 拼接 - (24c3214) - HttpAnimations
- 空选项权限请求按请求去重自动拒绝 - (8d677f6) - HttpAnimations
- 新建项目与创建用户按返回值反馈结果并监听路径输入 - (f4085d3) - HttpAnimations
- 根路径输入框按服务器与存储值同步 - (2d7aea1) - HttpAnimations
- 等待端点文件发布完成再清理 - (69e81a4) - HttpAnimations
- 修复面板提供者与作业日志对话框生命周期 - (250b4c0) - HttpAnimations
- 保存并关闭编辑器按目标标签页判断 - (751e67a) - HttpAnimations
- 修复服务器切换时的异步竞态与脏编辑器保护 - (5d46919) - HttpAnimations
- 终端子进程失败时回收并报告真实退出码 - (46eea1d) - HttpAnimations
- 文件作用域阻止硬链接绕过 - (32526fe) - HttpAnimations
- 浏览器导航拦截受限目标地址 - (64a9086) - HttpAnimations
- SSH 凭据仅在主机密钥固定后发送 - (5c87e1a) - HttpAnimations
- 机器删除或改向时吊销其授权令牌 - (a173084) - HttpAnimations
- 权限和提问请求按线程隔离防止串答 - (9d6113c) - HttpAnimations
- 线程组缺失操作返回 404 并去除名称空白 - (476790f) - HttpAnimations
- 目录选择器只创建自有控制器 - (0d64907) - HttpAnimations
- 重命名对话框防止重复提交 - (62a289d) - HttpAnimations
- 审计分页合并时按 ID 去重 - (efd7e2f) - HttpAnimations
- 本地 PTY 释放时取消输出订阅 - (399abf7) - HttpAnimations
- 终端握手就绪前不标记已连接 - (7db8530) - HttpAnimations
- 预加载旧请求不覆盖同键新请求 - (53d4921) - HttpAnimations
- Web 端终端使用绝对 WebSocket 地址 - (d703067) - HttpAnimations
- 停止或切换线程时核对未完成的发送 - (fcfe5b1) - HttpAnimations

- - -

## v0.115.5 - 2026-11-16
#### Bug Fixes
- 删除线程时保留仍被引用的工作区 - (198f624) - HttpAnimations
- 推送端点限制公网地址防止内网探测 - (1d23e69) - HttpAnimations

- - -

## v0.115.4 - 2026-11-16
#### Bug Fixes
- 修复 clippy 未内联格式化参数告警 - (6db77dd) - HttpAnimations
- 终端会话数与 VNC 帧缓冲设置上限 - (032787b) - HttpAnimations
- 浏览器 MCP 输入行设置长度上限 - (6d4e609) - HttpAnimations
- WebSocket 握手纳入来源校验 - (fc5042c) - HttpAnimations
- 会话过期时间统一存储格式 - (9557303) - HttpAnimations
- 消息与用量写入使用真正的数据库事务 - (a2b394f) - HttpAnimations
- 线程运行器互斥锁中毒后恢复 - (5e09a3b) - HttpAnimations
- 终端写入移出异步线程并容忍广播滞后 - (3c1ab57) - HttpAnimations
- 共享快照不再泄露机器授权令牌 - (eb9741a) - HttpAnimations
- 公钥认证传输错误回退密码登录 - (1abc1d4) - HttpAnimations
- 卫星端日志分页与事件缓冲设置上限 - (620a9cd) - HttpAnimations
- 配对尝试表满时不再清空全部锁定 - (b344062) - HttpAnimations
- 卫星端文件写补锁、读设限并支持缺失根目录 - (721f6f6) - HttpAnimations
- 节点响应体读取设置大小上限 - (0775947) - HttpAnimations
- 节点配对拒绝公网明文并阻止 id 重绑 - (2de93d1) - HttpAnimations

- - -

## v0.115.3 - 2026-11-15
#### Bug Fixes
- 仅传 offset 的列表请求不再丢失偏移 - (0bbf62e) - HttpAnimations
- 远端终端会话绑定创建用户 - (6ad793f) - HttpAnimations
- 重新生成回复时保留消息附件 - (397c114) - HttpAnimations

- - -

## v0.115.2 - 2026-11-15
#### Bug Fixes
- 限制多部分字段的累积上限 - (1c7b5c8) - HttpAnimations
- 插件钩子写入与进程清理纳入超时 - (a02abe7) - HttpAnimations
- 失败路径也回写临时 CODEX_HOME - (3f428cd) - HttpAnimations
- 取消 ACP 会话时通知代理终止 - (f764e27) - HttpAnimations
- 远端事件流按字节分帧并设置缓冲上限 - (e3a2030) - HttpAnimations
- 配置允许来源时不再拒绝同源请求 - (0aabbee) - HttpAnimations
- 修复路径解析穿过悬空符号链接逃逸根目录 - (23ed100) - HttpAnimations
- 空仓库 status 不再因未出生的 HEAD 报错 - (aced11e) - HttpAnimations
- 克隆时不再把凭据写入仓库配置与引用日志 - (8158d5f) - HttpAnimations
- 分支切换改用 git switch 并校验基线参数 - (7697d6c) - HttpAnimations

- - -

## v0.115.1 - 2026-11-15
#### Bug Fixes
- 议题与合并请求提示信息本地化 - (7d1595f) - HttpAnimations
- 修复多处界面交互问题 - (45aed73) - HttpAnimations
- 修复终端与服务连接的若干问题 - (d8f07d3) - HttpAnimations
- 修复会话与项目列表的异步竞态并固定文件作用域 - (3bbcdde) - HttpAnimations

- - -

## v0.115.0 - 2026-11-15
#### Features
- 添加插件设置页 - (0e57d7a) - HttpAnimations
- 添加插件系统，支持技能、命令、MCP 服务器和钩子 - (9056376) - HttpAnimations

- - -

## v0.114.0 - 2026-11-09
#### Features
- add GitHub support to git host connections - (e99288c) - HttpAnimations
#### Bug Fixes
- address review issues in GitHub remote handling - (bf12a26) - HttpAnimations
- 远程服务器激活时也重启崩溃的内置服务器 - (b2af262) - HttpAnimations

- - -

## v0.113.0 - 2026-11-03
#### Features
- 会话菜单新增分享与取消分享 - (636efb9) - HttpAnimations
- 会话公开分享链接与 /shared 页面 - (e8940ab) - HttpAnimations
#### Bug Fixes
- 服务器不可达时启动不再卡在加载页 - (8de6b9b) - HttpAnimations
- 内联样式常量以满足 1.88 clippy - (b576f0a) - HttpAnimations
- 分享页转义代理名并移除未使用的查询 - (758ff9f) - HttpAnimations
- 修复 CI 上的 clippy 与 analyze 告警 - (b88a028) - HttpAnimations
- 修复审查发现的分享问题 - (165d4bb) - HttpAnimations
- 分享页消毒图片链接并保留截断消息的文本 - (d2d76fe) - HttpAnimations

- - -

## v0.112.0 - 2026-10-30
#### Features
- 设置页新增代理网页访问开关 - (c8e4c10) - HttpAnimations
- 添加服务端无头浏览器 MCP 工具 - (2163e77) - HttpAnimations
- 添加 Windows Inno Setup 安装程序 - (34ee0a6) - HttpAnimations
#### Bug Fixes
- 修复 Windows 安装程序打包路径解析 - (2580506) - HttpAnimations
- 修复浏览器工具审查发现的问题 - (4e379e2) - HttpAnimations

- - -

## v0.111.0 - 2026-10-30
#### Features
- 新增 Gemini CLI 提供商 - (a6a16c7) - HttpAnimations

- - -

## v0.110.0 - 2026-10-29
#### Features
- Git 面板新增 GitLab 远程区块 - (6f1e064) - HttpAnimations

- - -

## v0.109.1 - 2026-10-28
#### Bug Fixes
- 避免两条退出路径并发执行清理逻辑 - (fb63482) - HttpAnimations
- 修复并发停止服务器时停止标志被提前清除 - (417e34a) - HttpAnimations
- 修复桌面端关闭窗口时进程崩溃 - (c9d4538) - HttpAnimations

- - -

## v0.109.0 - 2026-10-25
#### Features
- Devin CLI 限流自动重试与倒计时 - (4101c36) - HttpAnimations
#### Bug Fixes
- 重试 tailscale 进程派生的瞬时失败 - (e42b2ff) - HttpAnimations
- 修正限流重试的溢出与状态清理边界 - (a6319d4) - HttpAnimations

- - -

## v0.108.2 - 2026-10-19
#### Bug Fixes
- 草稿节流后末尾落盘 - (6c9f64b) - HttpAnimations
- MR diff 去除多余空行并隐藏空 diff - (8388a28) - HttpAnimations
- 待发窗口期间停止按钮与重发与拖入引用的守卫 - (d2b495d) - HttpAnimations

- - -

## v0.108.1 - 2026-10-19
#### Bug Fixes
- 发送进行中禁用重复提交 - (af87d96) - HttpAnimations
- diff 尾行计数与文件筛选与编辑器控制器清理细节 - (b9701b8) - HttpAnimations
- 配对锁定期过期后重置失败计数 - (885b7b6) - HttpAnimations
- resync 消息轮询在 dispose 后停止 - (40a4506) - HttpAnimations
- MR 确认期间禁用按钮防止重复触发 - (40010e8) - HttpAnimations
- 上箭头召回绑定随输入框是否为空实时更新 - (7bccaf6) - HttpAnimations
- 思考占位改为悬浮指示器并覆盖 pending-send 窗口 - (87fd716) - HttpAnimations
- 超大 diff 兜底渲染处理相同文件并交错两侧内容 - (7cdc833) - HttpAnimations

- - -

## v0.108.0 - 2026-10-19
#### Features
- 空输入框按上箭头召回上一条提示词 - (bd69bbc) - HttpAnimations
- 发送后到首个响应前显示占位 - (84f65c4) - HttpAnimations
- 文件面板加名称过滤输入框 - (f810865) - HttpAnimations
#### Bug Fixes
- 草稿写盘改为每 400ms 最多一次 - (4cfe7e8) - HttpAnimations
- ThreadStore dispose 后停止尾部消息轮询 - (3180c9b) - HttpAnimations
- 文件编辑器关闭标签页后释放其控制器 - (349e53d) - HttpAnimations
- 合并和关闭 MR 前加确认对话框 - (74feeba) - HttpAnimations
- MR changes tab 按路径展开并限制 diff 渲染行数 - (efc2212) - HttpAnimations
- 大 diff 超出 LCS 矩阵上限时退化为粗粒度渲染 - (521dd4e) - HttpAnimations
- 数据库文件权限收紧为 0600 - (1ecbcf2) - HttpAnimations
- 卫星模式补 healthz 与优雅停机 - (aa91d82) - HttpAnimations
- send 路由文本字段加 32 MiB 上限 - (ba2c244) - HttpAnimations
- 分支名校验收紧到 git check-ref-format 规则 - (57e17c5) - HttpAnimations
- 卫星配对码校验与消费加同一把写锁 - (e4fe616) - HttpAnimations
- 定期清理过期会话和审计日志 - (44046b6) - HttpAnimations

- - -

## v0.107.1 - 2026-10-17
#### Bug Fixes
- 机器控制令牌不再过期 - (181ff0e) - HttpAnimations

- - -

## v0.107.0 - 2026-10-12
#### Features
- 为 C 系列文件添加语法高亮 - (6a2b4eb) - HttpAnimations

- - -

## v0.106.1 - 2026-10-10
#### Bug Fixes
- 服务器停止时将中断运行的线程标记为失败 - (3a6bba2) - HttpAnimations

- - -

## v0.106.0 - 2026-10-10
#### Features
- 通知默认开启时提示请求浏览器权限 - (5a54798) - HttpAnimations
- 默认开启线程运行通知 - (ccd9632) - HttpAnimations
#### Bug Fixes
- 修复长时间运行的线程被误报为失败的问题 - (2f6ca5d) - HttpAnimations
- 点击允许后刷新通知权限提示状态 - (d7f97c2) - HttpAnimations

- - -

## v0.105.0 - 2026-10-09
#### Features
- 按住 Shift 点击关闭终端或标签页时跳过确认对话框 - (e99d1d1) - HttpAnimations

- - -

## v0.104.1 - 2026-10-08
#### Bug Fixes
- 修复深色模式下侧边栏与系统栏区域残留纯黑的问题 - (dc7e4a7) - HttpAnimations

- - -

## v0.104.0 - 2026-10-08
#### Features
- 添加多窗口设置以跳过桌面端单实例检查 - (b4c6c82) - HttpAnimations

- - -

## v0.103.0 - 2026-10-08
#### Features
- 合并请求变更页内联显示二进制图片 - (7fad364) - HttpAnimations
#### Bug Fixes
- 修复 API 代理误拒文件名中包含连续点号的合法路径 - (d1f8adb) - HttpAnimations

- - -

## v0.102.0 - 2026-10-08
#### Features
- Shift+点击终端按钮在新标签页打开终端 - (a88bbf4) - HttpAnimations

- - -

## v0.101.0 - 2026-10-07
#### Features
- 会话页新增在编辑器中打开按钮 - (f7a671a) - HttpAnimations

- - -

## v0.100.0 - 2026-10-07
#### Features
- 侧边栏分组筛选新增未分组选项并设为默认 - (3c5999b) - HttpAnimations
#### Bug Fixes
- 将新建标签页按钮移入终端面板标题栏 - (8ffa795) - HttpAnimations
- 终端会话固定落在生成时所属的标签页 - (b648f05) - HttpAnimations

- - -

## v0.99.1 - 2026-10-05
#### Bug Fixes
- 修正节点配对码输入框的格式提示 - (5432d9b) - HttpAnimations
- 附件选择中的异步错误未被 catch 捕获 - (a1a691d) - HttpAnimations

- - -

## v0.99.0 - 2026-10-05
#### Features
- 卫星模式改为配对式无状态执行节点 - (afee22d) - HttpAnimations
#### Bug Fixes
- 为 Linux 桌面包补齐启动器项、图标与依赖声明 - (b3dfb18) - HttpAnimations
- 修 clippy 警告 - (f9f18d6) - HttpAnimations

- - -

## v0.98.0 - 2026-10-04
#### Features
- 终端默认使用用户的登录 shell - (85d8c00) - HttpAnimations

- - -

## v0.97.0 - 2026-10-04
#### Features
- 克隆导入的项目自动加入当前选中分组 - (7be719a) - HttpAnimations

- - -

## v0.96.0 - 2026-10-02
#### Features
- 支持通过 .mcpb 包安装 MCP 服务器 - (0233a61) - HttpAnimations

- - -

## v0.95.0 - 2026-10-02
#### Features
- 添加 MCP 服务器配置和 / 技能调用 - (b984dad) - HttpAnimations

- - -

## v0.94.3 - 2026-10-01
#### Bug Fixes
- 修复文件查看器内容居中，新增文件默认显示内容页 - (3748ce0) - HttpAnimations

- - -

## v0.94.2 - 2026-10-01
#### Bug Fixes
- 修复分支工具栏溢出遮挡 token 用量 - (da1d0a7) - HttpAnimations

- - -

## v0.94.1 - 2026-09-30
#### Bug Fixes
- 机器控制令牌在运行期间自动续期 - (8ad2fdf) - HttpAnimations

- - -

## v0.94.0 - 2026-09-30
#### Features
- 编辑器支持 Java 语法高亮 - (d11334c) - HttpAnimations
#### Bug Fixes
- 修复 RPM 安装时捆绑插件库依赖冲突 - (a3ba01e) - HttpAnimations

- - -

## v0.93.0 - 2026-09-30
#### Features
- 终端标签页支持右键或长按重命名 - (9c7a347) - HttpAnimations

- - -

## v0.92.0 - 2026-09-29
#### Features
- 移除消息发送的 64K 字符上限 - (27a5f96) - HttpAnimations

- - -

## v0.91.0 - 2026-09-27
#### Features
- 打开线程时清除完成标记 - (a0cb831) - HttpAnimations

- - -

## v0.90.0 - 2026-09-27
#### Features
- 添加 SSH 机器支持 - (5557161) - HttpAnimations
#### Bug Fixes
- 固定 pageant 版本兼容 Windows 工具链 - (a6c169b) - HttpAnimations
- 锁定 aes 版本兼容 CI 工具链 - (c93a25d) - HttpAnimations
- 固定 russh 版本兼容旧版 rustc - (b55af9c) - HttpAnimations

- - -

## v0.89.0 - 2026-09-25
#### Features
- 侧边栏支持按线程状态筛选 - (cf32da9) - HttpAnimations

- - -

## v0.88.0 - 2026-09-25
#### Features
- 打开 Git 面板时默认展开提交历史 - (2b49b4b) - HttpAnimations

- - -

## v0.87.0 - 2026-09-24
#### Features
- 在文件查看器和编辑器中内联预览图片 - (95274c6) - HttpAnimations

- - -

## v0.86.0 - 2026-09-23
#### Features
- 显示线程实际 token 用量并移除上下文估算拦截 - (f37ba6b) - HttpAnimations

- - -

## v0.85.0 - 2026-09-22
#### Features
- 发布 Linux ARM64 服务器二进制 - (2003d6e) - HttpAnimations
- 添加 Docker 镜像 compose 部署与发布流水线并完善部署文档 - (d0e330d) - HttpAnimations
- 添加密码修改与管理员重置并吊销会话 - (036b1d2) - HttpAnimations
#### Bug Fixes
- 修复 CI 的 rustfmt clippy 与 analyze 告警 - (26a7ba7) - HttpAnimations
- 补齐审查遗漏的边界处理 - (b5b5d3a) - HttpAnimations
- 修复审查发现的杂项问题 - (ee404e5) - HttpAnimations
- 账户更新先应用密码变更再切换禁用状态 - (4820478) - HttpAnimations
- 缓存节点令牌避免每次请求查询数据库 - (31e152d) - HttpAnimations
- bootstrap 密码不满足策略时拒绝创建 - (4c9c40f) - HttpAnimations
- 仅将 401 视为未认证并让代理在 403 时回退共享凭证 - (1438cf0) - HttpAnimations
- 取消的运行也记录 token 用量 - (daaa5ee) - HttpAnimations
- 加固文件删除与上传错误处理 - (ecbd508) - HttpAnimations
- 可执行目录不可写时不再提供自更新 - (6b890cb) - HttpAnimations
- 提高 GitHub 运行监视超时并按推送时间过滤过期运行 - (ff33852) - HttpAnimations
- 重写 commit-msg 钩子兼容 BSD sed 与特殊字符 - (cc89d31) - HttpAnimations
- 发布构建缺少签名配置时不再回退 debug 签名 - (76474d3) - HttpAnimations
- DEVINORIUM_MAX_BODY_BYTES 现在也约束 multipart 字段上限 - (a85a475) - HttpAnimations
- 放宽 file_picker desktop_drop pasteboard 的版本约束 - (9b1d8a7) - HttpAnimations
- 用户可见文案改为本地化字符串 - (bc1f4e6) - HttpAnimations
- 全局错误按子系统隔离并清洗原始错误响应 - (0f9adfc) - HttpAnimations
- 终端重连计数仅稳定连接后重置并缓存断线输入 - (d2c3769) - HttpAnimations
- 预加载失效后不再写入过期结果 - (75b97da) - HttpAnimations
- 会话中 401 统一清理令牌并跳转登录 - (50af971) - HttpAnimations
- 终端输出跨帧解码多字节字符 - (d6cbdba) - HttpAnimations
- 流式失败后恢复发送内容时保留正在输入的草稿 - (77ccaf6) - HttpAnimations
- 中继返回 403 时也按未认证处理 - (00c6678) - HttpAnimations
- 切换服务器后丢弃迟到的旧请求写入 - (3803cb3) - HttpAnimations
- 合并连续文本和思考分片防止 parts 无界增长 - (ccba85c) - HttpAnimations
- 轮次结束后清理暂存附件目录 - (a092ba1) - HttpAnimations
- 会话持久化后再记录用量并补充失败告警 - (0aebfb7) - HttpAnimations
- 关闭时排空运行并回收 PTY 会话 - (aa95e72) - HttpAnimations
- codex 模型缓存加 TTL 并为 model/list 加超时 - (ee578f9) - HttpAnimations
- 线程权限通过临时 XDG 配置注入 devin acp - (5311892) - HttpAnimations
- codex 中断请求使用最新的 rollout 线程 id - (ae92f11) - HttpAnimations
- acp session/load 检查能力并在失败时回退新会话 - (48c03f0) - HttpAnimations
- codex 审批请求 id 加方法命名空间并为空 id 生成 uuid - (58354a1) - HttpAnimations
- 响应权限和提问前先校验归属再移除挂起请求 - (e29fc62) - HttpAnimations
- SSE 客户端滞后时补发状态快照 - (7f05d52) - HttpAnimations
- 请求超时后清理挂起的响应通道 - (2576689) - HttpAnimations
- 限制 codex rpc 通道与单行缓冲上限 - (738068a) - HttpAnimations
- app-server 退出时终止整个进程组 - (03c9457) - HttpAnimations
- 回合结束后中止取消监听避免泄漏进程 - (7b8563a) - HttpAnimations
- 阻止编码路径穿越并修复删除符号链接误删目标 - (ac37171) - HttpAnimations
- 认证失败统一计入共享限流器 - (264fd28) - HttpAnimations
- 会话令牌改为哈希存储 - (5fc441e) - HttpAnimations
- 机器列表与控制引用仅限所有者 - (3ef92bc) - HttpAnimations
- TOTP 换绑不再降级且禁用需验证身份 - (7d9e9be) - HttpAnimations
- 联邦节点改用每节点令牌 - (d46925b) - HttpAnimations
- git 连接仅限所有者且克隆不落盘令牌 - (0dd8482) - HttpAnimations
- provider 命令配置仅限所有者 - (81a9637) - HttpAnimations
- 限制非所有者文件与项目路径范围 - (823a750) - HttpAnimations
- provider 健康检查仅所有者可用 - (7b01941) - HttpAnimations

- - -

## v0.84.0 - 2026-09-21
#### Features
- 侧边栏节点切换器与设置节点列表 - (73107af) - HttpAnimations
- 联邦节点客户端与选择状态 - (efc6f57) - HttpAnimations
- 添加卫星节点联邦后端 - (5d00f3b) - HttpAnimations
#### Bug Fixes
- 联邦测试补齐主干新增字段 - (6c8ef91) - HttpAnimations
- 强制兜底失效节点并改进健康检查探针 - (f405d84) - HttpAnimations
- 沙箱化联邦代理响应并剥离缓存头 - (cfe2818) - HttpAnimations
- 节点失效时回退绑定并收紧账号操作范围 - (3ed2420) - HttpAnimations
- 代理剥离敏感头并支持 wss 上游 - (406cd73) - HttpAnimations
- 草稿键在无节点时保持旧格式 - (f335693) - HttpAnimations
- 非所有者不再轮询节点列表 - (d71baa3) - HttpAnimations

- - -

## v0.83.0 - 2026-09-21
#### Features
- 添加上下文长度用量统计与输出令牌上限 - (1fd1903) - HttpAnimations
#### Bug Fixes
- 迁移编号改为 0037 避免与主干冲突 - (f301664) - HttpAnimations

- - -

## v0.82.0 - 2026-09-21
#### Features
- 通知设置与测试推送界面 - (2d8a162) - HttpAnimations
- 全部会话的运行通知与推送订阅同步 - (1d784a6) - HttpAnimations
- 重写通知服务并接入 Web Push 与本地通知 - (6348b9b) - HttpAnimations
- 添加通知与推送文案本地化 - (87ea18c) - HttpAnimations
- 添加推送订阅 API 并在生命周期事件上分发推送 - (fdf356b) - HttpAnimations
- 添加 Web Push 订阅存储与推送服务 - (6e65111) - HttpAnimations
#### Bug Fixes
- 切换或移除服务器时注销推送订阅 - (f08f258) - HttpAnimations
- 修复通知去漏报与桌面通知脚本注入 - (55c1cca) - HttpAnimations
- 服务器变更后按 VAPID 密钥重新订阅推送 - (e551aa2) - HttpAnimations
- 注意力事件去重不再漏报且推送发送不阻塞事件泵 - (1380338) - HttpAnimations
- 推送订阅接口强制 HTTPS 并限制每用户数量 - (b8ba500) - HttpAnimations

- - -

## v0.81.0 - 2026-09-20
#### Features
- 项目侧栏显示真实应用图标 - (0a413a0) - HttpAnimations

- - -

## v0.80.1 - 2026-09-19
#### Bug Fixes
- 无活跃线程时切换到编辑器不再自动打开文件面板 - (e525be8) - HttpAnimations

- - -

## v0.80.0 - 2026-09-17
#### Features
- 添加 Machines 远程机器控制 - (a7526a6) - HttpAnimations
#### Bug Fixes
- 附件改为横向滚动避免挤掉输入框 - (1983722) - HttpAnimations
- 修复 clippy 告警 - (020de5e) - HttpAnimations

- - -

## v0.79.1 - 2026-09-16
#### Bug Fixes
- 添加项目对话框的输入框不再自动聚焦 - (d07197a) - HttpAnimations

- - -

## v0.79.0 - 2026-09-16
#### Features
- 添加服务端更新检查与一键更新 - (624f8a5) - HttpAnimations

- - -

## v0.78.0 - 2026-09-15
#### Features
- 支持配置新建项目目录并一键创建项目 - (1880f35) - HttpAnimations
#### Bug Fixes
- 打开侧边栏时收起手机软键盘 - (1f897aa) - HttpAnimations

- - -

## v0.77.2 - 2026-09-14
#### Bug Fixes
- 修复线程加载时输入框闪烁的问题 - (8c679aa) - HttpAnimations

- - -

## v0.77.1 - 2026-09-14
#### Bug Fixes
- 修复 iOS PWA 界面不随应用主题切换深色模式 - (9a02fa7) - HttpAnimations
- 思考块改为工具行样式并默认折叠 - (edd5139) - HttpAnimations

- - -

## v0.77.0 - 2026-09-14
#### Features
- 全局推送线程运行状态 - (d89f54b) - HttpAnimations
#### Bug Fixes
- 测试里清空新建用户的默认 provider 命令 - (de41a74) - HttpAnimations

- - -

## v0.76.0 - 2026-09-14
#### Features
- 记住每个线程未发送的草稿 - (ea72f2d) - HttpAnimations

- - -

## v0.75.0 - 2026-09-14
#### Features
- 桌面端支持 Ctrl/Cmd 加减号缩放界面 - (3a13a47) - HttpAnimations

- - -

## v0.74.0 - 2026-09-13
#### Features
- 终端面板改为全局共享，切换视图不再丢失会话 - (e870019) - HttpAnimations
#### Bug Fixes
- 设置侧边栏主题标签过长时溢出 - (ad856b1) - HttpAnimations
- https 服务器的终端改用 wss 连接 - (949e044) - HttpAnimations
- 终端打开到线程的项目或 worktree 目录 - (a287279) - HttpAnimations
- 终端面板移到主区域常驻并隐藏内嵌云端入口 - (fa10661) - HttpAnimations
- 等待终端清理完成并补充断开后守卫 - (aaba3b3) - HttpAnimations
- 修复终端清理的服务器归属与竞态问题 - (9e58af4) - HttpAnimations

- - -

## v0.73.1 - 2026-09-13
#### Bug Fixes
- 修复 AUR 打包的依赖缺失与发布流程问题 - (bdea4d6) - HttpAnimations

- - -

## v0.73.0 - 2026-09-13
#### Features
- 添加 AUR 自动发布 - (c369ae0) - HttpAnimations
- 消息列表显示登录用户名并用提供商图标作头像 - (4bf16d1) - HttpAnimations

- - -

## v0.72.1 - 2026-09-13
#### Bug Fixes
- 避免菜单关闭回调中注册多余的焦点依赖 - (2487ccf) - HttpAnimations
- 修复点击菜单操作后项目保持高亮的问题 - (2eb6095) - HttpAnimations

- - -

## v0.72.0 - 2026-09-13
#### Features
- 添加项目分组前端模型、状态与侧边栏筛选界面 - (017cb68) - HttpAnimations
- 添加项目分组后端迁移、数据库与 API - (f7b0907) - HttpAnimations

- - -

## v0.71.0 - 2026-09-13
#### Features
- 添加工作树根目录设置页面、状态与 API 客户端 - (aec7fe6) - HttpAnimations
- 添加工作树根目录后端迁移、数据库字段与 API - (a8ed98d) - HttpAnimations

- - -

## v0.70.0 - 2026-09-12
#### Features
- Tailscale 卡片添加 HTTPS 端口设置并接入持久化接口 - (b84431e) - HttpAnimations
- Tailscale serve 设置持久化到数据库并支持自定义端口 - (135f99d) - HttpAnimations
- 添加设置页 Tailscale 卡片 - (45706e8) - HttpAnimations
- 添加 Tailscale 前端模型与状态 - (e952d99) - HttpAnimations
- 添加 Tailscale 配置项与接口 - (69b3922) - HttpAnimations
- 添加 Tailscale CLI 封装模块 - (019737b) - HttpAnimations
#### Bug Fixes
- 切换服务器后刷新 Tailscale 卡片 - (904ac7e) - HttpAnimations
- 按 tailscaled 实际映射管理 serve 端口 - (27546b6) - HttpAnimations
- 更新会话清理测试使用 send/stream 接口 - (278f771) - HttpAnimations
- 修复 tailscale 端点检查的 clippy 警告 - (f3595f5) - HttpAnimations

- - -

## v0.69.0 - 2026-09-12
#### Features
- 工作树下拉菜单支持删除工作树 - (b20a246) - HttpAnimations
- --dev 监听所有接口，新增 --local 仅监听本机 - (2d49be9) - HttpAnimations

- - -

## v0.68.0 - 2026-09-12
#### Features
- 消息支持复制、时间戳、日期分隔与重新生成/编辑重发 - (4be7887) - HttpAnimations

- - -

## v0.67.0 - 2026-09-12
#### Features
- 添加 --dev 免登录开发模式 - (82f32c8) - HttpAnimations
- git 面板支持内联 diff、丢弃更改和提交历史 - (5502182) - HttpAnimations
#### Bug Fixes
- 修复请求已删除 /send 接口的测试 - (1df2100) - HttpAnimations

- - -

## v0.66.0 - 2026-09-12
#### Features
- 统一新建项目和克隆仓库为单个添加项目按钮 - (5f61b10) - HttpAnimations

- - -

## v0.65.0 - 2026-09-12
#### Features
- 消息附件支持图片缩略图 - (c3a7266) - HttpAnimations
- 添加审计日志查看接口和设置页面 - (63a0383) - HttpAnimations
#### Bug Fixes
- 修复空 worktree 清扫测试仍调用已删除的发送接口 - (8c72399) - HttpAnimations
- 修复对话框按 Esc 无法关闭的问题 - (6b2b784) - HttpAnimations

- - -

## v0.64.1 - 2026-09-12
#### Bug Fixes
- 删除线程时清理托管 worktree 和分支 - (d06a445) - HttpAnimations
- 修复限流器 IP 桶不淘汰导致的内存增长 - (cbc3877) - HttpAnimations

- - -

## v0.64.0 - 2026-09-12
#### Features
- 设置页新增默认权限级别 - (349e2d1) - HttpAnimations
- 语言设置新增跟随系统选项并设为默认 - (d22b514) - HttpAnimations
- 添加 iOS 主屏幕 PWA 支持 - (de666cf) - HttpAnimations
#### Bug Fixes
- 修复设置页语言下拉框测试的歧义查找 - (effaa28) - HttpAnimations

- - -

## v0.63.0 - 2026-09-12
#### Features
- 支持拖拽会话到输入框作为上下文引用 - (a835f7c) - HttpAnimations
#### Bug Fixes
- 修复窄屏侧栏拖拽线程到输入框失效的问题 - (64e2cee) - HttpAnimations

- - -

## v0.62.0 - 2026-09-11
#### Features
- 侧边栏新增 Git 面板，支持暂存、提交、拉取与推送 - (58229a5) - HttpAnimations
- 前端添加 Grok Code 图标和默认命令 - (ae3d702) - HttpAnimations
- grok 版本检查改用 update --check - (f041cb2) - HttpAnimations
- ACP 会话配置支持 reasoning_effort 选项 - (50199ff) - HttpAnimations
- 从 grok initialize 元数据获取模型和推理档位 - (62e5573) - HttpAnimations
- 注册 Grok Code provider 并接入 grok agent stdio - (3782361) - HttpAnimations
#### Bug Fixes
- 修复 Git 面板把缺少接口的旧后端误报为非仓库 - (b8abc6f) - HttpAnimations
- 编辑器模式无活跃线程时 Git 面板显示提示而不是项目变更 - (1bc93cf) - HttpAnimations

- - -

## v0.61.0 - 2026-09-11
#### Features
- 计划面板默认折叠 - (bdb1f98) - HttpAnimations

- - -

## v0.60.0 - 2026-09-11
#### Features
- 统一应用内消息提示样式 - (b176187) - HttpAnimations

- - -

## v0.59.0 - 2026-09-11
#### Features
- 为 Linux 构建添加 RPM 安装包 - (13ac7cc) - HttpAnimations

- - -

## v0.58.1 - 2026-09-11
#### Bug Fixes
- 编辑器文件操作跟随线程 worktree 工作目录 - (ff8e80b) - HttpAnimations

- - -

## v0.58.0 - 2026-09-11
#### Features
- 本地服务器支持多实例共享并在断线时自愈 - (8e04c43) - HttpAnimations
- 界面区分内置本地服务器并隐藏无关操作 - (e64a73b) - HttpAnimations
- 桌面端启动时拉起内置本地服务器 - (3c8b070) - HttpAnimations
- 服务器支持本地模式固定令牌认证 - (74f808f) - HttpAnimations
#### Bug Fixes
- 回环检测接受方括号 IPv6 且空令牌不跳过 .env - (3845ada) - HttpAnimations
- 本地档案失败路径保持重连检查并统一销毁防护 - (085f69c) - HttpAnimations
- 端点不变时保留 API 实例且删除晋升原子化 - (fdc4a4b) - HttpAnimations
- 健康检查只在认证失效时重启本地服务器 - (bd3b54d) - HttpAnimations
- 本地服务器的启动中止不消耗重试预算且端点文件校验权限 - (b8105dc) - HttpAnimations
- 移除未使用的主档案查询 - (196014e) - HttpAnimations
- 本地档案加载失败时保持重连检查并防止销毁后回调 - (1b2ccbd) - HttpAnimations
- 序列化服务器档案写入并关闭被替换的客户端 - (e36833e) - HttpAnimations
- Windows 锁只锁独立字节且解锁先于关句柄 - (d58cac1) - HttpAnimations
- 本地模式下不再加载 .env 文件 - (2b5e168) - HttpAnimations
- IPv6 回环地址的绑定地址补方括号 - (b08f692) - HttpAnimations
- local 账号改用哨兵密码且仅恢复自身 owner 标记 - (f2d77c4) - HttpAnimations
- 会话认证先尝试 Bearer 再回退 Cookie - (6768625) - HttpAnimations
- 修复停止与启动竞争时的本地服务器泄漏 - (f4cf0df) - HttpAnimations
- 本地档案在切换与启动失败时自动恢复 - (10a7637) - HttpAnimations
- 本地档案令牌不落盘并隐藏 local 账号行 - (b59c9d8) - HttpAnimations
- 收紧本地服务器进程与令牌文件的管理 - (2cd9714) - HttpAnimations
- local 账户已存在时恢复 owner 标记 - (237cbaa) - HttpAnimations
- 本地模式绑定非回环地址时拒绝启动 - (b5513ef) - HttpAnimations
- Bearer 认证头优先于会话 Cookie - (6037098) - HttpAnimations
- 单实例锁支持 Windows 平台 - (df0fcc4) - HttpAnimations
#### Reverts
- 恢复误删的主档案查询 - (8e3cdcd) - HttpAnimations

- - -

## v0.57.0 - 2026-09-11
#### Features
- 编辑器模式下自动打开 AI 修改的文件 - (c5fdbec) - HttpAnimations

- - -

## v0.56.1 - 2026-09-10
#### Bug Fixes
- 设置页按每个 provider 显示各自版本 - (1ec4095) - HttpAnimations

- - -

## v0.56.0 - 2026-09-10
#### Features
- 支持从文件面板拖拽文件/文件夹到输入框作为引用 - (5ad600b) - HttpAnimations
- 启动时探测 Provider 可用性并置灰缺失的 CLI - (2748b28) - HttpAnimations

- - -

## v0.55.0 - 2026-09-10
#### Features
- 在模型选择器中显示价格并为免费模型添加礼物图标 - (87bd91b) - HttpAnimations
- 助手回复时自动链接项目远程对应的 GitLab 合并请求 - (1fa2edf) - HttpAnimations
- 为侧边栏线程添加合并请求徽章和链接菜单 - (09fa0e2) - HttpAnimations
- 添加开发合并请求启动提示对话框 - (7149efa) - HttpAnimations
#### Bug Fixes
- 隐藏 .git 与 .devinorium-attachments 目录 - (3ea2d1f) - HttpAnimations
- 补充中文本地化缺失的合并请求文案 - (90471ce) - HttpAnimations
- 自动链接合并请求后前端实时刷新 - (82943df) - HttpAnimations
- 修复开发合并请求提示重复显示 URL - (03a1dfe) - HttpAnimations
- 移除开发合并请求对话框中的硬编码来源说明 - (b8fa652) - HttpAnimations
- 修复 ACP 版本检测因可执行文件忙导致的测试不稳定 - (7db23e5) - HttpAnimations
#### Performance
- 优化活跃长线程打开与流式更新性能 - (b0a6f33) - HttpAnimations

- - -

## v0.54.0 - 2026-09-10
#### Features
- 添加简体中文语言支持 - (c974025) - HttpAnimations
#### Bug Fixes
- 修正打开线程时计时未包含首屏消息加载时间 - (d20ffff) - HttpAnimations

- - -

## v0.53.1 - 2026-09-10
#### Bug Fixes
- 修复附件添加后不立即显示的问题 - (a668a41) - HttpAnimations

- - -

## v0.53.0 - 2026-09-10
#### Features
- 更新关于页描述文案 - (cefadb6) - HttpAnimations

- - -

## v0.52.1 - 2026-09-10
#### Bug Fixes
- 修复侧边栏线程工作树状态同步 - (833a40b) - HttpAnimations

- - -

## v0.52.0 - 2026-09-10
#### Features
- 将提供者图标移到线程标题左侧 - (b0af930) - HttpAnimations
- 在侧边栏线程标题下方显示工作区名称 - (6c25169) - HttpAnimations

- - -

## v0.51.0 - 2026-09-10
#### Features
- 添加网页版登录提示 - (fc5428d) - HttpAnimations

- - -

## v0.50.1 - 2026-09-10
#### Bug Fixes
- 修复线程内容周期性闪烁问题 - (470d12a) - HttpAnimations

- - -

## v0.50.0 - 2026-09-09
#### Features
- 检测并关联代理运行中创建的工作区 - (028f8e3) - HttpAnimations
- 底部工作区指示器跟随实际工作区更新 - (914f080) - HttpAnimations
#### Bug Fixes
- 修复 clippy 检查与格式化问题 - (34d52fd) - HttpAnimations

- - -

## v0.49.0 - 2026-09-09
#### Features
- 将侧边栏线程的删除按钮移入三点菜单 - (6978ada) - HttpAnimations

- - -

## v0.48.0 - 2026-09-09
#### Features
- 为会话持久化并展示关联的 GitLab 合并请求 - (9c0903e) - HttpAnimations
#### Bug Fixes
- 会话列表显示关联合并请求的编号 - (1a4cc2e) - HttpAnimations

- - -

## v0.47.0 - 2026-09-09
#### Features
- 添加线程环境模式并自动创建工作树 - (ad86a06) - HttpAnimations

- - -

## v0.46.0 - 2026-09-09
#### Features
- 在侧边栏线程标题显示提供商图标 - (069a18e) - HttpAnimations
#### Bug Fixes
- 修复 provider_icons 语义测试中的 await 警告 - (f18cf76) - HttpAnimations

- - -

## v0.45.0 - 2026-09-09
#### Features
- 为模型选择器和设置页使用供应商官方图标 - (d80ec23) - HttpAnimations

- - -

## v0.44.0 - 2026-09-09
#### Features
- 合并模型选择器并按 provider 元数据提供推理档位 - (d72f982) - HttpAnimations
#### Bug Fixes
- 延迟模型选择弹窗的目录加载，避免 build 阶段触发通知 - (22cc7f5) - HttpAnimations
- 模型选择器按 provider 缓存模型列表，避免切 provider 时重复请求 - (45cae63) - HttpAnimations

- - -

## v0.43.0 - 2026-09-09
#### Features
- 新增 Codex CLI 提供商，通过 codex app-server JSON-RPC 驱动 - (72b3615) - HttpAnimations

- - -

## v0.42.0 - 2026-09-08
#### Features
- 跟踪提供商和模型的 token 用量并新增用量页面 - (2e53e25) - HttpAnimations

- - -

## v0.41.4 - 2026-09-08
#### Bug Fixes
- 修复 iOS 云终端退格键无响应 - (36a49cd) - 珍惜

- - -

## v0.41.3 - 2026-09-08
#### Bug Fixes
- iOS 附件支持从相册或相机选择 - (a69c0c7) - HttpAnimations

- - -

## v0.41.2 - 2026-09-08
#### Bug Fixes
- 补齐剩余界面字符串的本地化 - (3e2ae0d) - HttpAnimations

- - -

## v0.41.1 - 2026-09-07
#### Bug Fixes
- 统一语义颜色到主题系统 - (3a8b1a0) - HttpAnimations

- - -

## v0.41.0 - 2026-09-07
#### Features
- 恢复合并后自动发布版本 - (4ba396a) - HttpAnimations
#### Bug Fixes
- 修复自动发布取标签冲突与 Openlyst 触发 - (1988405) - HttpAnimations

- - -

## v0.40.2 - 2026-09-06
#### Bug Fixes
- 为 GitHub Actions 获取标签 - (3c4d214) - HttpAnimations
- 移除 GitHub Actions 工作流中重复的 with 块 - (e0c1f28) - HttpAnimations
- 为 GitHub Actions 检出步骤启用完整历史 - (9e1381e) - HttpAnimations

- - -

## v0.40.1 - 2026-09-06
#### Bug Fixes
- 捕获桌面通知命令缺失时的异常 - (7f1477c) - HttpAnimations
- 发送消息后即时同步会话标题 - (e320248) - HttpAnimations

- - -

## v0.40.0 - 2026-09-06
#### Features
- 在自动运行模式下为提示框添加红色渐变边框 - (c08857f) - HttpAnimations
#### Bug Fixes
- 增加服务器下拉框与代理/编辑器标签按钮的间距 - (85e95fe) - 珍惜/Zhenxi
- 小屏下默认关闭编辑器 agents 面板 - (48c9a94) - HttpAnimations
- 修复合并请求标题栏分支名过长导致的溢出问题 - (9b44e1f) - HttpAnimations
- 修复消息结束后输入框在移动端自动聚焦的问题 - (a45a833) - HttpAnimations
- 修复移动端 composer 下拉控件堆叠问题 - (3699a8d) - HttpAnimations

- - -

## v0.39.0 - 2026-09-05
#### Features
- 合并请求变更页显示增删行数 - (583c1ad) - HttpAnimations
- 实现桌面端文件附件（拖放、粘贴、文件选择） - (733954c) - HttpAnimations
#### Bug Fixes
- 根布局添加 SafeArea 避免 Android 状态栏遮挡内容 - (3579cc1) - HttpAnimations
- 修复前端休眠后连接恢复 - (ad493fe) - HttpAnimations
- 修复模型选择器打开时搜索框自动聚焦弹出键盘的问题 - (f7ecee2) - HttpAnimations
- 终端支持 Ctrl+Shift+C/V 复制粘贴 - (f7afd4b) - HttpAnimations
#### Performance
- 全面优化前端加载与渲染性能 - (118eb3e) - HttpAnimations

- - -

## v0.38.0 - 2026-09-05
#### Features
- 切换模式时自动同步侧边栏文件标签 - (799f188) - HttpAnimations
- 编辑器添加语法高亮 - (7f848a2) - HttpAnimations
- 添加 Lystcode 编辑器模式 - (4c33750) - HttpAnimations
- 添加文件写入接口与校验 - (ae22fca) - HttpAnimations
#### Bug Fixes
- 编辑器无活跃线程时不显示文件列表 - (6c37f29) - HttpAnimations
- 文件树中键单击在新标签页打开文件 - (37b30b8) - HttpAnimations
- 编辑器标签页支持中键关闭 - (0af1356) - HttpAnimations
- 编辑器默认不展开终端 - (31a6035) - HttpAnimations
- 移除文件面板关闭按钮并统一侧边栏样式 - (dcf639e) - HttpAnimations
- 文件面板合并进统一侧边栏 - (f5a5fef) - HttpAnimations
- 终端移动到编辑器内容区底部 - (dfe6b57) - HttpAnimations
- 编辑器终端移到文件面板一侧 - (f003d8c) - HttpAnimations
- 修复右侧面板拖拽方向与预期相反 - (2292242) - HttpAnimations
- 让面板拖拽分隔条更明显、更易命中 - (3aadb9d) - HttpAnimations
- 增宽编辑器右侧面板和主界面文件面板的最大宽度 - (44fbdb0) - HttpAnimations
- 编辑器新打开的文件使用预览标签页 - (d73c370) - HttpAnimations
- 编辑器窄屏浮动切换按钮在面板打开时显示关闭图标 - (182b033) - HttpAnimations
- 文件树随线程/项目切换更新，无项目时显示空状态 - (4891a9e) - HttpAnimations
- 主界面侧边栏和文件面板支持拖拽调整宽度 - (fba69af) - HttpAnimations
- 编辑器左右面板支持拖拽调整宽度 - (7943c5b) - HttpAnimations

- - -

## v0.37.0 - 2026-09-04
#### Features
- 在设置中显示提供程序版本并提示可用更新 - (9e55a86) - HttpAnimations

- - -

## v0.36.0 - 2026-09-04
#### Features
- 设置 Flutter 全平台应用图标 - (3e00894) - HttpAnimations

- - -

## v0.35.0 - 2026-09-04
#### Features
- 添加侧边栏搜索 Ctrl+H 快捷键并补充测试 - (b9d11ed) - HttpAnimations

- - -

## v0.34.0 - 2026-09-04
#### Features
- 把服务器版本号从侧边栏标题移到设置页 - (706c023) - HttpAnimations
- 在设置中添加“关于”页面 - (ce42b9d) - HttpAnimations
#### Bug Fixes
- 关于页面改成图标列表，支持链接改为 work items - (ca73d83) - HttpAnimations
- 修复关于页面的版本加载、链接打开反馈和无障碍问题 - (4137831) - HttpAnimations

- - -

## v0.33.0 - 2026-09-03
#### Features
- 主题选择器改为下拉菜单 - (28821fe) - HttpAnimations

- - -

## v0.32.1 - 2026-09-03
#### Bug Fixes
- 服务器列表 URL 过长时省略显示 - (7884688) - HttpAnimations

- - -

## v0.32.0 - 2026-09-03
#### Features
- 前端拉取并显示服务器版本 - (dcdbfca) - HttpAnimations
- 添加后端服务器版本接口 - (0162fc4) - HttpAnimations

- - -

## v0.31.1 - 2026-09-03
#### Bug Fixes
- 修复深色模式偏灰问题 - (ceb38af) - HttpAnimations

- - -

## v0.31.0 - 2026-09-03
#### Features
- 将文件面板改为展开的文件夹树 - (c07e548) - HttpAnimations
- 添加文件查看器和 Git diff 支持 - (3057bc6) - HttpAnimations

- - -

## v0.30.1 - 2026-09-03
#### Bug Fixes
- 替换示例应用 ID 为 gitlab.openlyst.devinorium - (b3a3048) - HttpAnimations

- - -

## v0.30.0 - 2026-09-02
#### Features
- 添加 Rust 主题 CSS 解析器用于后端校验 - (2e1b4f1) - HttpAnimations
- 添加主题提供者 - (37b6913) - HttpAnimations
- 添加亮色、暗色和 OLED 内置主题 - (84dd883) - HttpAnimations
- 添加 CSS 颜色主题解析器 - (aa20e47) - HttpAnimations
- 添加主题数据模型 - (44400a6) - HttpAnimations
#### Bug Fixes
- 内联 theme 解析器 format 参数 - (35c1092) - HttpAnimations
- 使用 strip_prefix 修复 clippy manual_strip 警告 - (eb56e09) - HttpAnimations
- 修复主题选择器文字换行 - (87c17a5) - HttpAnimations
- 修复解析器行号、元数据错误、分号处理及 UI 布局 - (0f25dbd) - HttpAnimations
- 修正解析器行号、元数据提取和 UI 文案 - (cfec87b) - HttpAnimations
- 完善自定义主题选择器、空名称回退和无效主题回退 - (ae347d5) - HttpAnimations
- 统一 Dart 和 Rust 主题解析器的注释、at-rule 与空属性名处理 - (ffa3d5e) - HttpAnimations
- 让未知内置主题 ID 默认回退到亮色模式 - (9415307) - HttpAnimations
- 让主题解析器拒绝 :root 之外的 at-rules 和选择器 - (1bbf032) - HttpAnimations

- - -

## v0.29.0 - 2026-09-02
#### Features
- 添加 GitLab CI/CD 任务实时日志 - (82acd59) - HttpAnimations

- - -

## v0.28.2 - 2026-09-02
#### Bug Fixes
- 补充各平台网络访问权限 - (5f6bf8f) - HttpAnimations

- - -

## v0.28.1 - 2026-09-02
#### Bug Fixes
- 修复服务器设置中的 URL 验证、国际化文案和删除确认 - (bfa1ad6) - HttpAnimations

- - -

## v0.28.0 - 2026-09-02
#### Features
- 在侧边栏添加快速服务器切换器 - (7287d9a) - HttpAnimations

- - -

## v0.27.0 - 2026-09-02
#### Features
- 添加取消自动合并按钮 - (6bbbdb1) - HttpAnimations

- - -

## v0.26.0 - 2026-09-01
#### Features
- 在文件面板中显示 Git 状态 - (5e22677) - 珍惜

- - -

## v0.25.0 - 2026-09-01
#### Features
- 在设置页添加服务器管理 UI - (8ba920b) - HttpAnimations
- 重构 AppState 和认证状态以支持多服务器 - (59cd134) - HttpAnimations
- 添加多服务器状态管理 - (b9cba32) - HttpAnimations
- 添加服务器配置、注册表和迁移 - (5d8429d) - HttpAnimations

- - -

## v0.24.0 - 2026-08-31
#### Features
- 发布前端二进制到 GitLab releases - (52cc985) - HttpAnimations

- - -

## v0.23.0 - 2026-08-31
#### Features
- 线程失败时通过 kDebugMode 守护的日志输出调试信息 - (5a3ae66) - HttpAnimations

- - -

## v0.22.0 - 2026-08-31
#### Features
- 合并请求操作按钮改为紧凑 macOS 风格 - (bae5476) - HttpAnimations
- 前端实现乐观消息发送与回显 - (31ee222) - HttpAnimations
- 后端添加 client_message_id 支持并保证唯一性 - (92d98cf) - HttpAnimations
- 添加可展开的流水线任务视图 - (56a4dee) - HttpAnimations
- 添加 GitLab 流水线任务后端接口 - (7e107f1) - HttpAnimations
- 将桌面窗口控制按钮从顶栏移到侧边栏 - (72bfed3) - HttpAnimations
- 实现 /ask 前缀切换 composer 为 ask 模式并剥离前缀发送 - (cde3ce3) - HttpAnimations
- 版本号使用胶囊样式显示 - (e032635) - HttpAnimations
- 在侧边栏标题旁显示版本号 - (620c63a) - HttpAnimations
#### Bug Fixes
- 设置侧边栏新增克隆根条目以对齐管理主题索引 - (7b1f050) - HttpAnimations
- 顶栏状态药丸与标题同行显示 - (71bad27) - HttpAnimations
- 将标题栏文本左对齐并截断过长内容 - (5e55745) - HttpAnimations
- 修复展开其他项目时同时重新展开活跃线程项目的问题 - (132a15c) - HttpAnimations
- 修复顶栏按钮被拖拽区域覆盖导致无法点击的问题 - (ec0412f) - HttpAnimations
- 侧边栏标题左对齐 - (debae54) - HttpAnimations

- - -

## v0.21.0 - 2026-08-30
#### Features
- 切换分支后自动获取远程状态以显示拉取提示 - (423126a) - HttpAnimations

- - -

## v0.20.0 - 2026-08-30
#### Features
- 添加项目线程“显示更多”折叠按钮 - (7e1de3e) - HttpAnimations
#### Bug Fixes
- 会话创建时立即持久化 devin_session_id 并等待回调完成 - (6be9bc9) - HttpAnimations
- 在模型失败时持久化部分回复以保留上下文 - (7b0b78f) - HttpAnimations

- - -

## v0.19.0 - 2026-08-29
#### Features
- 实现消息滚动分块加载和卸载 - (a37563d) - HttpAnimations
- 实现 Flutter 消息分页、折叠和流式 UI - (d82877c) - HttpAnimations
- 实现消息 turns 分页、size budget 和流式加载后端 - (1e142e8) - HttpAnimations
#### Bug Fixes
- 修复线程顶部滚动锁定并优化分页加载 - (8875d49) - HttpAnimations

- - -

## v0.18.0 - 2026-08-29
#### Features
- 添加线程打开耗时调试日志 - (b7ec85d) - HttpAnimations

- - -

## v0.17.0 - 2026-08-28
#### Features
- 重新设计侧边栏为紧凑美观的 t3code 风格 - (d9433ca) - HttpAnimations
- 分支和工作树创建改为对话框提示 - (60a11ea) - HttpAnimations
- 将分支工具栏改为 t3code 紧凑菜单风格 - (b19eb32) - HttpAnimations
- 在聊天编辑器下方添加分支和工作树工具栏 - (7722d15) - HttpAnimations

- - -

## v0.16.0 - 2026-08-27
#### Features
- 添加服务器端 git clone 功能 - (67adeb2) - HttpAnimations
- 关闭非空终端和标签页时添加确认对话框 - (f0a33fa) - HttpAnimations
- 终端标签页作为工作区，支持添加多个终端窗口 - (80c6d64) - HttpAnimations
- 终端支持浏览器式标签页 - (c436a20) - HttpAnimations
- 终端按线程隔离并保持会话存活 - (8fe87e5) - HttpAnimations
- 将终端改为底部可调整面板并移除状态文字 - (009dd8b) - HttpAnimations
- 添加前端本地和远程终端 UI 与 WebSocket 连接 - (4b72a31) - HttpAnimations
- 添加后端远程终端管理器与 WebSocket 路由 - (6a31a12) - HttpAnimations
#### Bug Fixes
- 居中对齐终端会话卡片的关闭按钮 - (d8bd437) - HttpAnimations
- 移除终端面板的关闭全部按钮 - (41ce879) - HttpAnimations
- 移除终端工具栏的状态点 - (ce86bfc) - HttpAnimations
- 将本地 PTY 恢复为规范模式以修复输入回显 - (6a10ce0) - HttpAnimations
- 移除终端管理器中的冗余闭包 - (aec41de) - HttpAnimations

- - -

## v0.15.0 - 2026-08-27
#### Features
- 将 AskRequestPanel 改为分步问答向导 - (409d5b7) - HttpAnimations

- - -

## v0.14.0 - 2026-08-26
#### Features
- 持久化计划覆盖层折叠与隐藏状态 - (a4e46f2) - HttpAnimations
- 删除线程时添加滑出并收起动画 - (ec79bb7) - HttpAnimations
- 重新设计计划为顶部可折叠覆盖层 - (ec647ce) - HttpAnimations
- 实现 Flutter 计划模型、状态和侧边栏 UI - (189b802) - HttpAnimations
- 将计划检测接入线程运行、SSE 和 API 端点 - (162d8a9) - HttpAnimations
- 添加后端计划解析器、数据库模型和持久化 - (1a804e1) - HttpAnimations
- 关联 MR 徽标点击打开内置合并请求面板 - (6ea53e9) - HttpAnimations
- 线程页应用栏展示关联合并请求徽标 - (5658395) - HttpAnimations
- 前端添加 MergeRequestLink 模型与关联 MR 状态加载 - (624ad24) - HttpAnimations
- 添加按分支查询关联合并请求的 API 路由与测试 - (59fe527) - HttpAnimations
- 添加 GitService::remote_url 与 GitLab 远程地址解析 - (fb25e20) - HttpAnimations
- 添加可复用的文件夹选择器并接入克隆根设置 - (8cf7f9b) - HttpAnimations
- 添加 clone root 前端页面、状态与 API 客户端 - (95a3fe2) - HttpAnimations
- 添加 clone root 后端迁移、数据库字段与 API - (2b94e38) - HttpAnimations
- 在应用内渲染 GitLab 议题链接 - (b0c83c0) - HttpAnimations
- 为助手消息添加模型名称标签 - (28d284f) - HttpAnimations
- 在 GitLab 合并请求视图中添加关闭、重新打开、合并和流水线成功后合并操作 - (b75b81e) - HttpAnimations
- 在 MR 查看器中添加流水线标签页并修复静态分析警告 - (3eab45e) - HttpAnimations
- 在 MR 查看器中显示 GitLab 流水线状态 - (2499687) - HttpAnimations
- 优化 Git 设置页面并添加 GitHub/GitLab 图标 - (5d8bb44) - HttpAnimations
- 添加 GitLab 合并请求查看面板 - (3e98d7a) - HttpAnimations
- 在账户区域显示连接状态图标 - (70f03bd) - HttpAnimations
- 实现前端分块懒加载和文件分页 - (6a273e2) - HttpAnimations
- 实现后端分页支持和批量运行状态接口 - (a24d460) - HttpAnimations
- 为置顶项目与线程添加左侧视觉标识 - (092a414) - HttpAnimations
- 添加项目和线程置顶功能 - (f114ac5) - HttpAnimations
- 使用 Flutter 自定义桌面标题栏替换原生 GTK 标题栏 - (bf56925) - HttpAnimations
- 添加 Markdown 代码块语法高亮、语言标签和复制按钮 - (847b4e6) - HttpAnimations
- 添加项目类型检测和图标显示 - (82697df) - HttpAnimations
- 线程完成时发送通知和提示音 - (2234894) - HttpAnimations
- 创建新线程时自动清理空线程 - (4556d8b) - HttpAnimations
- 文件管理器显示文件类型图标和颜色 - (13ec3e4) - HttpAnimations
- 添加侧边栏连接状态指示器 - (bea61b8) - HttpAnimations
- 添加删除项目 UI - (f77afa4) - HttpAnimations
- 加载线程时显示加载指示器 - (1916950) - HttpAnimations
- 在输入框上方显示运行计时器 - (20bee8e) - HttpAnimations
- 命令执行工具改为 t3code 风格终端卡片 - (08d6186) - HttpAnimations
- 命令执行工具调用渲染在思考块外部 - (78b5200) - HttpAnimations
- 文件编辑改为 t3code 风格的内联差异卡片 - (38266f9) - HttpAnimations
- 文件编辑工具调用渲染在思考块外部 - (8493ef1) - HttpAnimations
- 前端添加 EditFileTool 组件渲染文件编辑差异 - (304f8eb) - HttpAnimations
- 后端保留 ACP Diff 内容并在 ToolCallEvent 添加 diffs 字段 - (937d5fd) - HttpAnimations
- ask 单选支持 Other 自由输入选项 - (48aa547) - HttpAnimations
- ask 请求现在显示在聊天输入区 - (5aa5cb9) - HttpAnimations
- 在 Flutter 中添加 ask 模型、流事件处理与对话框 - (4cfb01c) - HttpAnimations
- 添加 ask 请求回调、响应端点与重连状态保持 - (b8cc40c) - HttpAnimations
- 在 RunState 与 AppState 中持久化 ask 请求状态 - (47f561e) - HttpAnimations
- ACP 初始化时宣告 elicitation 能力并处理 elicitation/create - (c6c6513) - HttpAnimations
- 添加 ask 请求类型与 ACP 转换 - (e38b151) - HttpAnimations
- 实现项目和线程重命名前端界面 - (4d16802) - HttpAnimations
- 添加项目重命名后端接口 - (3282782) - HttpAnimations
- 支持在获取会话详情时附带消息列表 - (e3ac78c) - HttpAnimations
- 为 getThread 添加 includeMessages 参数 - (13e4cc1) - HttpAnimations
- 客户端工厂接入请求预加载包装器 - (d46e5cf) - HttpAnimations
- 添加 API 请求缓存包装器 - (7c05bae) - HttpAnimations
- 添加请求预加载与缓存工具 - (2c1bad9) - HttpAnimations
- 分支选择弹窗默认分支置顶并与其他分支分隔 - (382e3ff) - HttpAnimations
- 在分支列表中添加拉取按钮 - (17cf38f) - HttpAnimations
- 添加前端状态管理分支拉取 - (3b6ccd3) - HttpAnimations
- 添加前端分支拉取 API 封装 - (68eab54) - HttpAnimations
- 添加分支拉取 API 端点 - (1fe5be2) - HttpAnimations
- 添加后端分支拉取服务 - (8f444b8) - HttpAnimations
- 为线程卡片添加统一背景 - (2ae28c7) - HttpAnimations
- 重新设计侧边栏为更圆润现代的样式 - (11002c9) - HttpAnimations
- 登录页服务器 URL 拆分为协议下拉框和地址输入框 - (b3c7aaa) - HttpAnimations
- 移除配对文件登录，支持直接 URL、用户名密码登录 - (50b4854) - HttpAnimations
- 添加停止运行模型的功能 - (07698e0) - HttpAnimations
- 前端从运行快照恢复流式状态并在线程列表显示运行中 - (6879da1) - HttpAnimations
- 在线程运行状态中累积流式输出并生成快照 - (98b5704) - HttpAnimations
- 在作曲器中粘贴文件路径时直接添加附件 - (d759191) - HttpAnimations
- 在输入框按 Shift+Tab 循环切换作曲器模式 - (996c036) - HttpAnimations
- 实现 composer 模式选择与后端透传 - (edc24a6) - HttpAnimations
- 让消息列表和输入框占满整个窗口宽度 - (25be53b) - HttpAnimations
- Shift+点击删除线程时跳过确认对话框 - (334a2be) - HttpAnimations
- 让消息里的链接可点击并在外部浏览器打开 - (6529acd) - HttpAnimations
- 实现消息有序 parts 渲染，保留思考、文本和工具调用流顺序 - (60f3763) - HttpAnimations
- 在 Git 分支对话框中显示领先/落后计数并添加拉取/推送按钮 - (9c8fede) - HttpAnimations
- 项目列表返回 is_repo 和 branch，侧边栏直接展示 - (98fcbaf) - HttpAnimations
- 添加 Git API 集成测试与工作目录校验 - (02781f5) - HttpAnimations
- 集成 Git 连接与修正测试编译 - (7e7fc66) - HttpAnimations
- 线程页显示当前分支 - (c31790e) - HttpAnimations
- 侧边栏显示 Git 分支与工作树入口 - (5675c6b) - HttpAnimations
- 添加分支与工作树管理弹窗 - (e9016c6) - HttpAnimations
- 前端添加 Git 模型与 API - (8c0a15a) - HttpAnimations
- 添加项目 Git API 路由 - (7b536d0) - HttpAnimations
- 添加 GitService 与仓库检测 - (cf3e6d1) - HttpAnimations
- 为 threads 表添加 branch 和 worktree_path 字段 - (2397ef9) - HttpAnimations
#### Bug Fixes
- 修复单实例锁并发测试在 CI 上的竞态失败 - (1ccd39f) - HttpAnimations
- 修复大线程分页测试在慢 CI 上超时失败 - (96bd06e) - HttpAnimations
- 删除线程动画向左滑动并加快 - (90bba19) - HttpAnimations
- 修复计划 XML 泄漏并调整计划面板样式 - (5644d86) - HttpAnimations
- 计划解析器 panic 不再崩溃后端 - (e282fc5) - HttpAnimations
- 修复 PlanParser trim_buffer 多字节 UTF-8 字符边界 panic - (4967390) - HttpAnimations
- 移除 dialogs.dart 中未使用的 models 导入 - (ec3a9fa) - HttpAnimations
- 克隆根路径保存前进行规范化并阻止路径穿越 - (8cf4e78) - HttpAnimations
- 修复 glab 命令偶发的 Text file busy 错误 - (9492890) - HttpAnimations
- 合并超时时轮询 GitLab 状态而不是直接报错 - (a29e835) - HttpAnimations
- 合并操作使用更长超时并显示 Working... 状态 - (3bb135a) - HttpAnimations
- 修复发送消息时用户消息不显示且线程闪烁的问题 - (a639ae0) - HttpAnimations
- 修复线程打开和发送消息时滚动位置不在底部的问题 - (5025833) - HttpAnimations
- 使用 MarkdownBody 渲染合并请求评论 - (e9a81fe) - HttpAnimations
- 修复桌面端合并请求面板使用错误 API 客户端的问题 - (d1ef47e) - HttpAnimations
- 使 Git 分支对话框即时打开并异步加载内容 - (907e42a) - HttpAnimations
- 修复 Git 面板分支不同步和性能问题 - (9f96cb4) - HttpAnimations
- 限制项目列表并行 git 检测数量 - (6b5ea44) - HttpAnimations
- 将置顶菜单图标颜色改为主题色 - (32e0209) - HttpAnimations
- 移除项目和线程的独立置顶按钮，仅保留三点菜单入口 - (8a92678) - HttpAnimations
- 修复窗口缩放清除输入框状态的问题 - (2f9db7a) - HttpAnimations
- 移除代码块内水平滚动，改用长行换行以避免滚动冲突 - (09ef3f7) - HttpAnimations
- 使用自定义水平滚动组件避免与列表滚动冲突 - (b95e0c8) - HttpAnimations
- 在代码块中禁用文本选择以修复列表滚动 - (3feeee1) - HttpAnimations
- 修复代码块阻止页面垂直滚动的问题 - (30dc01d) - HttpAnimations
- 复制按钮改为内联状态切换而非 SnackBar - (39ebcac) - HttpAnimations
- 修复通知因 reducer 提前修改 phase 而不触发 - (87cb6ac) - HttpAnimations
- 添加通知流程调试日志 - (aa85a30) - HttpAnimations
- 修复通知只触发一次的竞态条件 - (51c3be9) - HttpAnimations
- 通知系统支持桌面平台并修复后台线程通知 - (e3c45a5) - HttpAnimations
- 修复窄屏下文件管理器无法打开的问题 - (053cdbe) - HttpAnimations
- 移除用户可见的 _frontend 名称 - (69c2567) - HttpAnimations
- 停止后保留部分输出直到持久化完成 - (8be0636) - HttpAnimations
- 停止时保存 session ID 以保留 AI 上下文 - (9c1e185) - HttpAnimations
- 停止聊天时保留进行中的思考块 - (5e2da31) - HttpAnimations
- 回车键发送消息时不再插入换行 - (d837649) - HttpAnimations
- 计时器稍微右移 - (50d3ece) - HttpAnimations
- 计时器与输入框对齐 - (f599a7a) - HttpAnimations
- 计时器左对齐而非居中 - (7f5f7aa) - HttpAnimations
- 命令为空时回退显示标题 - (0d7c10a) - HttpAnimations
- 移除 ask 面板 TextField 的 autofocus，使用 post-frame 请求焦点避免渲染崩溃 - (16009d9) - HttpAnimations
- ask 面板的数字输入校验更严格，补充测试 - (7c98c77) - HttpAnimations
- 在 send 非流式循环中处理 ask_request 并修复 ask 边界情况 - (6c50f44) - HttpAnimations
- 更新 provider 测试中的 SendOptions 初始化 - (cf36c8d) - HttpAnimations
- remove redundant project expand/collapse chevron - (5d8900e) - HttpAnimations
- 三点菜单按钮提示改为 Options - (d37652f) - HttpAnimations
- 修复 flutter analyze 警告 - (083e851) - HttpAnimations
- TTL 为零时不缓存，仅合并进行中的请求 - (79abbd1) - HttpAnimations
- 点击项目时不再清除当前会话 - (32ba634) - HttpAnimations
- 去除默认分支检测中的换行符并补充测试 - (7d7f217) - HttpAnimations
- 重复项目名或路径返回 409 - (c98e6ba) - HttpAnimations
- 修复线程外键和设备唯一索引迁移 - (47893e6) - HttpAnimations
- 生成中停止按钮使用红色背景 - (186a173) - HttpAnimations
- 过滤远程符号引用如 origin/HEAD - (9b2b527) - HttpAnimations
- 分支列表去除本地与远程重复项 - (191f2a2) - HttpAnimations
- 在构建 Flutter web 前清理缓存并重新获取依赖 - (baa76cc) - HttpAnimations
- 修复测试中 feature 分支起点 - (8332dc1) - HttpAnimations
- 移除项目内嵌的线程滚动，统一由侧边栏整体滚动 - (6d86513) - HttpAnimations
- 仅项目头部可触发拖拽排序 - (74945ae) - HttpAnimations
- 仅高亮当前线程，不再高亮整个项目 - (9fc8b32) - HttpAnimations
- 登录页恢复已保存 URL 时正确更新协议下拉框 - (8f35400) - HttpAnimations
- 启动时检查数据库锁定并获取单例锁防止多实例并发 - (c65400e) - HttpAnimations
- 原生客户端发送 Origin 头以通过 CSRF 校验 - (58a43a8) - HttpAnimations
- 修复 bypass 模式仍弹出权限请求的问题 - (fb34b28) - HttpAnimations
- 修复工具调用输出预览截断中文时的 panic - (e3ed257) - HttpAnimations
- 修复持久化运行中的事件丢失与状态同步问题 - (bd6e9c9) - HttpAnimations
- 修复作曲器模式徽章文字对比度 - (1c30dbf) - HttpAnimations
- 使用 ACP session/set_mode 设置 plan/ask/code 模式 - (4032787) - HttpAnimations
- 为 Devin ACP 的 plan/ask 模式添加 prompt 前缀 - (65468cd) - HttpAnimations
- 修复前端分析警告和测试配置 - (8699d76) - HttpAnimations
- 发送消息后自动重新聚焦输入框 - (0c2bd0e) - HttpAnimations
- web 和 Linux 下链接打不开 - (17ab3a7) - HttpAnimations
- 合并连续的 thinking 片段避免碎成多行 - (ff4c4ea) - HttpAnimations
- thinking 块内按流顺序交错显示文本和 tool call - (5442ec4) - HttpAnimations
- 把 tool call 收进 thinking 块内 - (a5b2c7a) - HttpAnimations
- 将分段的 thinking 内容合并为一个思考块 - (39d4fc2) - HttpAnimations
- 修复分支列表中长分支名溢出 - (385fd1f) - HttpAnimations
- 将分支显示移到副标题，优先显示项目名称 - (524f6ec) - HttpAnimations
- 侧边栏分支文本限制宽度，防止 ListTile 溢出 - (01cedba) - HttpAnimations
- 使用分支或 worktree 时不自动关闭对话框 - (a061d2f) - HttpAnimations
- 分支对话框关闭按钮改为 Close - (3038384) - HttpAnimations
- 分支图标区分本地和远程 - (84c5c2b) - HttpAnimations
- 当前分支从活动线程获取并禁用当前分支按钮 - (8dfc9bb) - HttpAnimations
- 远程分支 checkout 添加 track 并刷新分支列表 - (f3f50fc) - HttpAnimations
- 使用分支时自动创建新线程并设置上下文 - (df9b615) - HttpAnimations
- 修复分支列表解析并改成分支选择下拉框 - (d90386e) - HttpAnimations
- 防止 Git 分支弹窗在窄屏上溢出 - (81cc53c) - HttpAnimations
- 修复 Git 连接的 API 契约并补充测试 - (2123bf0) - HttpAnimations
- 改进 Git 连接解析与测试 - (bacdb4e) - HttpAnimations
- 修复安全检查与工作树主检测 - (c78fbbb) - HttpAnimations
#### Performance
- 只显示变更行和上下文而非整个文件 - (0da2456) - HttpAnimations
- 优化文件编辑差异渲染性能 - (3ceae3c) - HttpAnimations
- 在 index.html 预加载 Flutter 与业务脚本 - (111497a) - HttpAnimations
- 设置页并行预加载所有数据 - (488e139) - HttpAnimations
- 并行加载模型、项目、会话与分组 - (d128e4f) - HttpAnimations
- 并行加载会话详情与运行状态 - (47cc258) - HttpAnimations
- 为展开的项目线程列表添加独立滚动 - (277326b) - HttpAnimations
- 优化大线程的加载与前端渲染 - (d20bf7b) - HttpAnimations

- - -

## v0.13.0 - 2026-08-15
#### Features
- 添加侧边栏项目拖拽排序 - (be58f7d) - HttpAnimations
#### Bug Fixes
- 整个项目卡片支持点击拖动 - (6495da5) - HttpAnimations

- - -

## v0.12.0 - 2026-08-15
#### Features
- 选择当前文件夹时自动填充项目名称 - (6f1d0fe) - HttpAnimations
#### Bug Fixes
- 加载时侧边栏项目默认折叠 - (e191dbe) - HttpAnimations

- - -

## v0.11.2 - 2026-08-15
#### Bug Fixes
- 修复 README 配置表格格式 - (5e1ab3d) - HttpAnimations

- - -

## v0.11.1 - 2026-08-14
#### Bug Fixes
- 移除 dialogs_test 中未使用的导入 - (1056e88) - HttpAnimations
- 修复从主目录添加项目时提示 invalid project path 的问题 - (d23c394) - HttpAnimations

- - -

## v0.11.0 - 2026-08-14
#### Features
- 美化读文件工具卡片 - (c2f0c9d) - HttpAnimations

- - -

## v0.10.0 - 2026-08-14
#### Features
- 前端支持重连后台 run 并订阅事件 - (7e9d636) - HttpAnimations
- 在后台运行线程并添加状态端点 - (b15baa5) - HttpAnimations
- wire thread runner into app state - (76789ba) - HttpAnimations
- add background thread runner - (07d3e40) - HttpAnimations
#### Bug Fixes
- resume 时不重复刷新列表，保留运行中 composer - (ab0a9c1) - HttpAnimations
- 恢复未发送输入并在 resume 时刷新消息 - (8a3448b) - HttpAnimations
- 修复线程互斥、权限校验和同步 send 超时 - (dca7324) - HttpAnimations

- - -

## v0.9.1 - 2026-08-14
#### Bug Fixes
- readme.md - (d0a136b) - HttpAnimations
- 修复 release 任务在 main 分支上的竞态失败 - (1902885) - HttpAnimations

- - -

## v0.9.0 - 2026-08-14
#### Features
- 添加多阶段容器镜像 - (821e1c5) - HttpAnimations

- - -

## v0.8.1 - 2026-08-14
#### Bug Fixes
- 当项目工作目录不可写时正确传递附件 - (171489e) - HttpAnimations

- - -

## v0.8.0 - 2026-08-14
#### Features
- 前端文案全部迁移到 AppLocalizations（仅支持英文） - (b6f66cc) - HttpAnimations
- 在个性化设置中添加语言选项 - (7657449) - HttpAnimations

- - -

## v0.7.1 - 2026-08-14
#### Bug Fixes
- 取消 SSE 时不再关闭 native 客户端的共享 http client - (09a3e84) - HttpAnimations

- - -

## v0.7.0 - 2026-08-14
#### Features
- 前端根据运行状态和消息内容计算线程标签 - (759a78f) - HttpAnimations
- 前端展示线程标签 - (49417fe) - HttpAnimations
- 后端根据消息和权限请求计算线程标签 - (00903eb) - HttpAnimations
#### Bug Fixes
- 防止 ThreadTag 在线程列表项中溢出 - (fc23354) - HttpAnimations
#### Reverts
- 移除后端线程标签计算 - (86da340) - HttpAnimations

- - -

## v0.6.0 - 2026-08-13
#### Features
- 从 flutter_markdown 迁移到 flutter_markdown_plus - (7281409) - HttpAnimations
- 在无线程或发送时禁用模型和权限选择器 - (b14d407) - HttpAnimations
- 将创建用户表单提取到弹窗，管理页显示全宽按钮 - (386383b) - HttpAnimations
- 为 owner 账户显示禁用的 Active 开关以保持列对齐 - (966fd9a) - HttpAnimations
- 在管理页面用户列表添加列标题 - (8680dd4) - HttpAnimations
- 重构设置页为侧边栏主题导航并添加 Owner 徽章 - (23642c1) - HttpAnimations
- 添加主题模式设置并持久化到 SharedPreferences - (5ff0840) - HttpAnimations
- 在事务内限制设备数量，验证配对文件大小，并支持从客户端读取服务器地址 - (72f7dde) - HttpAnimations
- 为设备会话添加 device_id，避免在列表中暴露完整 token，并加强配对安全校验 - (1b43478) - HttpAnimations
- 实现 Flutter 原生客户端、配对流程与设备管理 - (de3a8b2) - HttpAnimations
- 添加跨平台配对所需的后端认证、设备管理与 CORS 支持 - (12a9e2a) - HttpAnimations
#### Bug Fixes
- 反转管理页面用户 Active 开关含义 - (8dd8261) - HttpAnimations
- 管理页面用户行的 2FA 状态与 Active 开关列对齐 - (b5688f5) - HttpAnimations
- 为侧边栏 ListTile 包裹 Material 避免 DecoratedBox 隐藏背景 - (e3522f7) - HttpAnimations
- 将配对设置界面的文案统一为英文 - (6aef2a7) - HttpAnimations
- 完善 Linux 下配对文件选择器的回退与测试 - (45a7729) - HttpAnimations
- 在 Linux 无 XDG Portal 时优雅降级配对文件选择，并提供手动路径输入 - (d85ded9) - HttpAnimations

- - -

## v0.5.0 - 2026-08-13
#### Features
- 从侧边栏用户菜单移除 Accounts 入口 - (451c57f) - HttpAnimations
- 在前端设置页添加账号管理 - (39dde6f) - HttpAnimations
- 替换邀请码为 owner 账户管理 - (850bc96) - HttpAnimations

- - -

## v0.4.0 - 2026-08-13
#### Features
- 添加 provider 命令配置与测试按钮 - (8ad429a) - HttpAnimations
- 添加 AI provider 设置支持 - (ffe1982) - HttpAnimations
#### Bug Fixes
- 规范化 Provider 命令输入 - (d70d850) - HttpAnimations
- 修复 Provider 测试超时与前端状态管理 - (3d0c853) - HttpAnimations

- - -

## v0.3.0 - 2026-08-12
#### Features
- 添加 misc 提交类型与 commit-msg hook - (a4bd4cb) - HttpAnimations
#### Bug Fixes
- 修复移动端设置页无法打开侧边栏 - (1a3ff0c) - HttpAnimations

- - -

## v0.2.0 - 2026-08-12
#### Features
- 添加 GitLab 自动发布流水线 - (29309a3) - HttpAnimations
#### Bug Fixes
- 修复 GitLab CI 发布阶段的 glab 登录检查 - (25de6ba) - HttpAnimations

- - -

Changelog generated by [cocogitto](https://github.com/cocogitto/cocogitto).