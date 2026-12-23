# 参与贡献 / Contributing to MyPlayerGO

感谢你对 MyPlayerGO 的关注与贡献！无论是反馈问题、完善文档、提交代码还是开发扩展插件，都非常欢迎。

## 项目理念

在动手写大改动前，请先了解几个基本原则：

1. **主程序保持轻量与克制**：通用播放体验、片库与核心协议放进主程序；重依赖或偏特定场景的功能（例如蓝光菜单、网盘、画质增强、字幕自动对轴等）优先做成**按需下载的扩展插件**，不默认塞进主安装包。
2. **大改动先讨论**：如果你准备新增较大功能或重构核心模块，建议先在 [GitHub Discussions](https://github.com/WhiteBr1ck/MyPlayerGO/discussions) 开帖沟通设计方案，避免方向不一致导致返工。
3. **跨平台思维**：后端业务逻辑尽量写在共用的 Go 层（`internal/`），平台差异集中在最小范围的平台文件里，便于 Windows、macOS、Linux 与移动端复用。

## 技术栈概览

- **后端与桌面壳**：Go（基于 MyGO）、mpv / libplacebo、MediaInfo
- **前端界面**：React + TypeScript + Vite（`frontend/`）

## 提交流程

1. Fork 本仓库并基于 `main` 创建功能分支（如 `feat/...` 或 `fix/...`）。
2. 保持每个 PR 聚焦在一件明确的事情上，尽量避免顺手格式化无关文件。
3. 提交前在本地跑一遍相关测试与构建：
   - 后端：`go test ./...`
   - 前端：在 `frontend/` 目录下检查 TypeScript 与生产构建
4. 按 PR 模板填写改动说明、关联 Issue 以及你实际测试过的系统平台。

## 开源协议

本项目采用 **GPL-3.0-or-later** 协议。向本仓库提交的代码将默认遵循相同协议发布；如引入第三方代码或二进制依赖，请确保其许可证与 GPL-3.0 兼容，并在 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 中如实注明。
