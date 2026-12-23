# 安全政策 / Security Policy

## 报告安全漏洞

如果你在 MyPlayerGO 中发现了安全漏洞（例如本地权限越权、AI 接口认证绕过、凭证泄露、更新校验问题或恶意媒体文件触发的安全风险），请**不要**直接在公开 Issue 或交流群中披露细节。

请通过以下方式私下联系维护者：

- 使用本仓库的 [GitHub Security Advisories（私密漏洞报告）](https://github.com/WhiteBr1ck/MyPlayerGO/security/advisories/new) 提交报告。

请在报告中尽量说明：
- 受影响的软件版本与平台
- 漏洞复现步骤或概念验证（PoC）
- 潜在影响范围与可能的修复建议

## 用户安全提醒

- MyPlayerGO 的配置目录（Windows `%APPDATA%\MyPlayerGO`、macOS `~/Library/Application Support/MyPlayerGO/` 或便携版 `data/`）包含你的媒体服务器、NAS 或网盘登录信息，**请勿将用过的数据目录或便携版整个文件夹直接分享给他人**。
- 提交 Issue 或截图时，请遮盖你的服务器域名、内网/公网地址、API Key 与密码。
- 请仅从 [GitHub Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases) 官方页面下载安装包。
