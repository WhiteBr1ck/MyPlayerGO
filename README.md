<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/logo-dark.png" />
    <img src="assets/brand/logo-light.png" width="72" height="72" alt="MyPlayerGO Logo" />
  </picture>
  <h1>MyPlayerGO</h1>
  <p><strong>开箱即用的桌面播放器与海报墙媒体库，基于 MyGO 和 mpv 搭建。</strong></p>
  <p>本地 / SMB / WebDAV / NFS / SFTP / FTP / Jellyfin / Emby / Plex<br />双层杜比、蓝光菜单、HDR 映射、实时亮度分析、多源刮削、离线下载、IPTV 直播、云同步、AI 接口</p>

  <p>
    <a href="https://github.com/WhiteBr1ck/MyPlayerGO/releases"><img src="https://img.shields.io/github/v/release/WhiteBr1ck/MyPlayerGO?label=Release&color=2563eb" height="20" alt="Release" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/github/license/WhiteBr1ck/MyPlayerGO?label=License&color=16a34a" height="20" alt="GPL-3.0 License" /></a>
    <img src="https://img.shields.io/badge/Core-mpv%20%2B%20libplacebo-0f172a" height="20" alt="mpv + libplacebo" />
    <a href="https://github.com/WhiteBr1ck/MyPlayerGO/issues/28"><img src="https://img.shields.io/badge/Platform-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20iOS-475569" height="20" alt="Windows | macOS | Linux | iOS" /></a>
    <a href="https://t.me/myplayergo"><img src="https://img.shields.io/badge/Telegram-%40myplayergo-26A5E4?logo=telegram&logoColor=white" height="20" alt="Telegram 交流群" /></a>
    <a href="https://awesomemygo.dev/apps/myplayergo"><img src="https://awesomemygo.dev/badge.svg" height="20" alt="Listed on Awesome MyGo" /></a>
    <a href="https://afdian.com/a/whitebr1ck"><img src="https://img.shields.io/badge/%E7%88%B1%E5%8F%91%E7%94%B5-%E8%B5%9E%E5%8A%A9%E6%94%AF%E6%8C%81-946ce6" height="20" alt="爱发电赞助支持" /></a>
  </p>

  <p><strong><a href="https://myplayergo.whitebr1ck.com">官网</a></strong> | <strong><a href="https://myplayergo.whitebr1ck.com/docs/install">使用文档</a></strong> | <strong><a href="https://myplayergo.whitebr1ck.com/#download">下载</a></strong></p>
  <p><strong>简体中文</strong> | <a href="README.en.md">English</a></p>
  <p>
    <a href="#主要功能">主要功能</a> |
    <a href="#界面预览">界面预览</a> |
    <a href="#视觉与交互">视觉与交互</a> |
    <a href="#扩展插件持续更新中">扩展插件</a> |
    <a href="#ai-接入默认关闭">AI 接入</a> |
    <a href="#安装与更新">安装与更新</a> |
    <a href="#使用文档">使用文档</a> |
    <a href="#更新日志">更新日志</a>
  </p>
</div>

<p align="center">
  <img src="docs/images/hero-main.png" alt="MyPlayerGO 主界面" width="100%" />
</p>

---

## 主要功能

- **播放能力**
  - **视频格式**：支持 MKV、MP4、M4V、MOV、TS、M2TS、AVI、WebM、FLV、WMV 等主流封装格式。
  - **蓝光原盘**：本地、所有网络共享（SMB、WebDAV、NFS、SFTP、FTP）及媒体服务器（Jellyfin、Emby、Plex）上的 BDMV 目录与 ISO 镜像均支持直接播放正片或打开完整交互菜单（HDMV 与 BD-J，需安装蓝光菜单扩展），完整处理多段无缝分支「肉酱盘」，选片后自动切回直放保留增强层。
  - **HDR 与杜比视界**：支持 HDR10、HDR10+、HLG 与 Dolby Vision（Profile 4 / 5 / 7 / 8，双层 Profile 7 的 FEL / MEL）；Windows 与 macOS 屏幕均可原生输出 HDR，Linux 需要 KDE Plasma 6 或 GNOME 48 以上的 Wayland 桌面并开启 HDR。
  - **音频格式**：支持 FLAC、ALAC、WAV、AIFF、APE、WavPack、DSD（DSF / DFF）等无损与 Hi-Res 音频，以及 MP3、AAC、Opus、Ogg、WMA。
- **网络协议**：支持本地文件夹、SMB、WebDAV、NFS（内置 NFSv3 客户端，Windows 家庭版免配置）、SFTP（支持密钥登录）、FTP / FTPS，以及 Jellyfin、Emby 与 Plex 媒体服务器（支持多版本切换与记录进度）。
- **网盘**：安装网盘扩展后，可直接登录夸克、115、百度、阿里云盘、天翼、123 与 UC 网盘，像网络共享一样浏览、刮削和播放；「更多网盘」还支持 OneDrive、移动云盘、迅雷等。登录信息只保存在本机，不参与云同步。
- **海报墙媒体库与刮削**：支持 TMDB、Bangumi、TVmaze、iTunes 与本地 NFO 自动刮削海报与简介（罗马音番剧也可直匹 TMDB），可手动修正、锁定或取消匹配，TMDB 与 Bangumi 支持镜像地址；全局搜索支持拼音、繁简、错字容错、年份、`SxxExx` 与 TMDB 在线检索。
- **增强功能**：专业的 HDR 色调映射；支持实时查看 HDR 画面亮度统计（最亮 / 最暗点直接标注尼特值）、CIE 1976 色域分布、亮度示波器、亮度伪色图与色域伪色图；按需开启 Anime4K、SDR 转 HDR、NVIDIA RTX 超分 / RTX HDR、NVIDIA AI 插帧、XeSS 插帧。
- **字幕支持**：支持 ASS、SSA、SRT、VTT、PGS（SUP）、SUB+IDX 内封与外挂字幕，SMB / WebDAV / NFS / SFTP / FTP 共享上的同名字幕也会自动加载；支持双字幕、样式调节、水平垂直缩放、图形字幕位置保护及 HDR 字幕压暗；可加载本地字体文件夹 `.ttf / .otf / .ttc / .otc` 匹配 ASS 字体，无需安装到系统；可在详情页或播放器里在线查找字幕（迅雷字幕、射手网(伪)、OpenSubtitles）；字幕时间不准时可一键自动对轴，没有字幕时可以听对白实时生成（需安装扩展）。
- **图片**：文件夹里的图片直接在播放器里打开，支持 JPEG、PNG、WebP、HEIC、AVIF 等格式与 HDR 图片，可缩放、旋转、前后翻看。
- **音乐与歌词**：唱片和封面两种界面，歌词逐行滚动，读取同名 .lrc 和歌曲标签，没有时可从 LRCLIB 查找；喜欢的歌曲可点红心，在收藏页连续播放。
- **弹幕**：填写自己的弹幕服务器（兼容 danmu_api）后自动匹配，影片旁边的同名弹幕文件（XML / ASS）会自动加载，也可手动选择，支持样式、显示区域、屏蔽词与延迟调节。
- **播放列表**：打开一个文件，就能看到同文件夹里的其他视频、这一季的剧集或同一张专辑的歌曲，点一下即可切换；支持上一个 / 下一个快捷键、自动播放下一个（默认关闭）、插队播放，音乐还支持随机与循环。
- **音量均衡**：对白更清楚，音效不突然变大，有标准和强两档，音乐不受影响。
- **A-B 循环与定时关闭**：循环播放选定片段；到点或播完后自动关闭播放器。
- **自定义快捷键**：播放器的每个操作都能改按键，支持滚轮、鼠标中键和侧键。
- **断点续播与已看标记**：自动记住每部影片看到的位置，下次接着播放；看完的影片和剧集在海报与列表上显示已看标记，也可手动标记，并与 Jellyfin、Emby、Plex 的播放进度同步。
- **片头片尾跳过**：依据媒体服务器标记与章节信息自动识别剧集片头、前情提要、片尾与下集预告，支持一键跳过、自动跳过或播完自动下一集。
- **离线下载**：支持从 SMB、WebDAV、NFS、SFTP、FTP 与 Jellyfin、Emby、Plex 下载原文件、同名外挂字幕及整个文件夹（含蓝光原盘），支持断点续传、限速与并发控制；播已下载影片时自动使用本地文件并保留原条目进度，可选播时暂停下载及看完自动删除。
- **电视直播（IPTV）**：支持远程或本地 M3U / M3U8 直播源与 XMLTV 电子节目单（EPG），提供分组浏览、收藏、最近观看、正在播出与下个节目预告、自定义 User-Agent 与定时刷新。
- **账号与云同步**：支持本机多账户切换与跨设备云同步，可将同步文件存在任意 SMB、WebDAV、SFTP、NFS 或 FTP 服务器文件夹中，在 Windows、macOS、Linux 与 iOS 多台设备间自动同步观看记录、收藏、媒体服务器与软件设置。
- **AI 接入**：开启后复制提示词发给 Claude Code、Codex、Cursor 等工具，即可让 AI 搜片、播放、切音轨字幕、刮削片库或查记录。
- **网络代理**：可跟随系统代理，也可单独设置 HTTP 或 SOCKS5 代理，家里的设备始终直连。
- **独立播放器模式**：不建片库也能直接当作本地独立播放器使用。关联视频或音频文件后双击、拖放即可直接拉起独立播放窗口，不弹出媒体库主界面，还支持同时多开多个播放窗口。
- **开箱即用**：内置 mpv、libplacebo 与 MediaInfo，装好即可播放 4K HDR、双层杜比与蓝光原盘，不用自己折腾配置文件和脚本；首次启动自带引导向导，专业扩展在应用内按需一键下载。

---

## 界面预览

<table>
  <tr>
    <th width="50%">片库首页（深色）</th>
    <th width="50%">外观主题、强调色与分层设置（浅色）</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-home-dark.png" alt="片库首页深色主题" width="100%" />
      <p>统一浏览本地、SMB、WebDAV、NFS、SFTP、FTP 及 Jellyfin / Emby / Plex 片源，自由切换 3 种首页风格，随时按拼音全局搜索。</p>
    </td>
    <td>
      <img src="docs/images/card-settings-light.png" alt="浅色主题与设置页" width="100%" />
      <p>支持浅色、深色、跟随系统及自定义强调色；12 个设置分组支持跨组搜索与按组恢复默认。</p>
    </td>
  </tr>
  <tr>
    <th>窗口化播放与独立控制栏</th>
    <th>详情页、多源刮削与 MediaInfo</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-player-windowed.png" alt="窗口化播放界面" width="100%" />
      <p>窗口化播放时上下栏完全让出画面，不遮挡视频与字幕；支持进度条帧预览、网速显示、章节跳转与截图。</p>
    </td>
    <td>
      <img src="docs/images/card-detail-mediainfo.png" alt="影片详情与 MediaInfo" width="100%" />
      <p>自动获取海报、演职员与剧集简介，点一下即可用内置 MediaInfo 查看完整编码、杜比视界与音轨规格。</p>
    </td>
  </tr>
  <tr>
    <th>画面与 HDR 调校、画质增强</th>
    <th>HDR 实时分析叠层（扩展插件）</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-hdr-enhance.png" alt="HDR 调校与画质增强面板" width="100%" />
      <p>直接切换 4 种 HDR 映射观感、开启实时分屏对比，或调用 Anime4K、SDR 转 HDR、RTX 超分。</p>
    </td>
    <td>
      <img src="docs/images/card-hdr-analysis.png" alt="HDR 实时分析" width="100%" />
      <p>播放时实时叠加亮度卡片（极值点直接标注尼特）、CIE 1976 色域分布图、亮度示波器、亮度伪色图与色域伪色图。</p>
    </td>
  </tr>
  <tr>
    <th>电视直播（M3U + XMLTV EPG）</th>
    <th>离线下载与多协议云同步</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-iptv.png" alt="电视直播界面" width="100%" />
      <p>支持 M3U 直播源与 EPG 节目单，按分组切换频道、收藏常用台，并查看正在播出与下个节目预告。</p>
    </td>
    <td>
      <img src="docs/images/card-downloads-sync.png" alt="离线下载与账户同步" width="100%" />
      <p>远端影片与蓝光目录一键下载到本地离线观看；多设备通过你自己的 SMB / WebDAV / SFTP / NFS / FTP 同步记录与设置。</p>
    </td>
  </tr>
  <tr>
    <th colspan="2">全协议蓝光交互菜单（HDMV / BD-J 扩展）</th>
  </tr>
  <tr>
    <td colspan="2">
      <img src="docs/images/card-bluray-menu.png" alt="蓝光交互菜单预览" width="100%" />
      <p>本地、SMB、WebDAV、NFS、SFTP、FTP 与媒体服务器上的 BDMV / ISO 均支持打开完整蓝光交互菜单，支持键盘方向键与鼠标直接点选正片、章节、音轨、字幕与花絮，也可一键切回「直接播放正片」保留杜比视界增强层。</p>
    </td>
  </tr>
</table>

---

## 视觉与交互

<table>
  <tr>
    <th width="50%">渐进式模糊</th>
    <th width="50%">实时片上毛玻璃</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/visual-progressive-blur.png" alt="顶栏与弹窗渐进式模糊" width="100%" />
      <p>列表滚过顶栏时，顶部区域会由清晰平滑过渡到模糊，没有生硬的分割线；打开弹窗时，背景从四周向中心逐渐虚化，让视觉重心自然落在弹窗上。</p>
    </td>
    <td>
      <img src="docs/images/visual-island-glass.png" alt="播放器实时毛玻璃" width="100%" />
      <p>全屏播放时的控制条、设置面板和统计卡片都带有实时毛玻璃效果，能直接透出下方流动的视频画面并随面板柔和淡入淡出，在亮画面下也清晰可读，可在设置中一键关闭。</p>
    </td>
  </tr>
  <tr>
    <th>观影票根与票夹（可关闭）</th>
    <th>独立动画与悬浮交互</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/visual-ticket-wallet.webp" alt="观影票根与票夹展开动效" width="100%" />
      <p>认真看完一部电影或剧集后会自动生成纪念票根，从海报提取配色，印上片名 Logo、观影来源、画质音轨与二维码，支持打分、写一句短评或导出图片。票根按月叠放在「票夹」里，悬停时前后票根会微弹让开，点击弹出完整票根与短评卡片。</p>
    </td>
    <td>
      <img src="docs/images/visual-motion.webp" alt="滑动提示与胶囊动效" width="100%" />
      <p>动画与透明质感独立于系统设置，即使在关闭了系统动效的电脑上也能保持流畅。悬停按钮显示名称与快捷键，移向相邻按钮时提示框会直接平滑滑过去切换，不会反复闪出；侧栏与标签页高亮也会随指针连续滑动。</p>
    </td>
  </tr>
</table>

---

## 扩展插件（持续更新中）

| 扩展 | 分类 | 体积 | 说明 |
| --- | --- | --- | --- |
| 蓝光菜单 | 交互 | ~45 MB | 启用 BDMV / ISO 完整蓝光交互菜单（含 libbluray BD-J 与运行时） |
| 画面增强 | 画质 | ~0.3 MB | 解锁 Anime4K、SDR 转 HDR、HDR 转 SDR 精调以及 NVIDIA RTX / Intel 超分 |
| HDR 分析 | 专业 | ~0.2 MB | 播放时实时查看亮度统计（极值点直接标注尼特）、CIE 1976 色域分布、亮度示波器、亮度伪色图与色域伪色图 |
| 网盘 | 交互 | ~60 MB | 登录夸克、115、百度、阿里、天翼、123、UC 等网盘直接播放（内含官方 OpenList，仅在本机运行） |
| 字幕自动对轴 | 交互 | ~11 MB | 根据对白自动校正文本字幕的时间，支持本地与网络影片（使用 LAPSE） |
| 实时生成字幕 | 交互 | ~200 MB | 听对白生成字幕，支持普通话、粤语、英语、日语、韩语，在本机识别（使用 SenseVoice）；配合字幕翻译可同时翻译 |
| 字幕翻译 | 交互 | ~1 KB | 把文本字幕翻译成其他语言，可双语显示；支持微软翻译或自己的 AI 接口 |
| NVIDIA AI 插帧 | 画质 | ~8 MB | 用 RTX 40 / 50 系显卡补帧，仅 Windows；另需同意 NVIDIA 的协议后从 NVIDIA 下载约 179 MB 组件 |
| XeSS 插帧 | 画质 | ~22 MB | 把帧率补到 2 倍，多数显卡可用，仅 Windows；显卡或内存不够时自动关闭（使用 Intel XeSS） |

> 扩展均在 **设置 › 扩展插件** 中按需一键下载；已安装的扩展有新版本时支持后台自动更新（正在播放时会等播完再替换），也可在设置中关闭。下载不了时，可用浏览器下载压缩包，再选「从文件安装」。

第三方插件也从「从文件安装」添加：着色器、HDR 预设和主题配色，制作方法见[插件开发文档](docs/plugins.md)。

---

## 没什么用的功能（但很帅）

<p align="center">
  <img src="docs/images/card-turntable.webp" alt="黑胶唱片机音乐舞台预览" width="100%" />
</p>

<p align="center">
  <img src="docs/images/card-hdr-splash.webp" alt="HDR 开场格式徽标预览" width="100%" />
</p>

- **黑胶唱片机音乐**：播放音乐时自动切到黑胶唱机界面。唱片匀速旋转、中心贴着专辑封面，播放时唱臂自动落针、暂停时抬起归位，一旁显示歌手、专辑与无损 / Hi-Res 音频规格。
- **HDR 开场格式徽标**：播放 HDR 影片时，右上角会短暂滑出对应的格式徽标（Dolby Vision / HDR10+ / HDR10 / HLG），窗口与全屏切换时也能自然衔接，可在设置中关闭。

---

## AI 接入（默认关闭）

在 **设置 › AI 接入** 打开开关，点击「复制提示词」发给 Claude Code、Codex、Cursor 或任意脚本工具，就能直接让 AI 帮你搜片、播放、切音轨字幕、刮削片库、看直播或查票根统计，不需要额外安装插件或配置 MCP。

接口只在本机运行，默认不暴露任何服务器密码与密钥，支持只读模式；清空记录、重置设置、全库重新刮削这类敏感操作必须在软件主窗口手动确认后才会执行。完整接口说明见 [AI 接入说明](docs/agent-api.md)。

---

## 各版本区别

资料库、网络共享、媒体服务器、刮削、字幕、弹幕、下载和云同步各平台都有，下面只列不同的地方。

| | Windows | macOS | Linux | iOS |
| --- | --- | --- | --- | --- |
| 安装包 | 安装版、便携版 | dmg（Apple 芯片、Intel） | deb、AppImage | 未签名 IPA，需自行签名 |
| 系统要求 | 64 位 Windows 10 及以上 | macOS 14 及以上 | glibc 2.35 及以上，x86-64 | iOS 26 及以上，iPhone 与 iPad |
| 更新 | 安装版自动更新，便携版只提示 | 自动更新 | AppImage 自动更新，deb 只提示 | 手动下载安装新版 |
| HDR 输出 | 支持 | 支持 | 需 KDE Plasma 6 或 GNOME 48 以上的 Wayland 桌面 | 支持 |
| 杜比视界 | Profile 4 / 5 / 7 / 8，FEL 双层合成 | 同 Windows | 同 Windows | Profile 5 / 7 / 8，FEL 按 8.1 播放 |
| 可调色调映射 | 支持 | 支持 | 支持 | 由系统处理 |
| Anime4K | 支持 | 支持 | 支持 | – |
| HDR 分析 | 支持 | 支持 | 支持 | – |
| 第三方插件 | 支持 | 支持 | 支持 | – |
| RTX 超分 / RTX HDR、Intel 超分 | 支持 | – | – | – |
| NVIDIA AI 插帧 | RTX 40 / 50 系 | – | – | – |
| XeSS 插帧 | 2 倍，多数显卡 | – | – | – |
| 通用插帧 | 约 2 倍或 4 倍 | 到屏幕刷新率 | 到屏幕刷新率 | – |
| 音频直通 | AC3、E-AC3、DTS、DTS-HD、TrueHD | AC3、E-AC3、DTS | AC3、E-AC3、DTS、DTS-HD、TrueHD | –，E-AC3 全景声由系统输出 |
| 蓝光菜单 | 支持 | 支持 | 支持 | – |
| 网盘 | 支持 | 支持 | 支持 | – |
| 字幕自动对轴 | 支持 | 支持 | 支持 | – |
| 实时生成字幕 | 支持 | 支持 | 支持 | – |
| 图片查看 | 支持，含 JPEG XR | 支持 | 支持 | 支持 |
| 剧照 | 支持 | 支持 | 支持 | 支持 |
| 悬停预览 | 支持 | 支持 | 支持 | – |
| 窗口置顶 | 支持 | 支持 | – | – |
| 界面语言 | 简体、繁体中文，英文 | 同 Windows | 同 Windows | 同 Windows |
| 音量均衡、A-B 循环 | 支持 | 支持 | 支持 | – |
| 自定义快捷键 | 支持 | 支持 | 支持 | – |
| AI 接入 | 支持 | 支持 | 支持 | – |
| 抽片（随机抽一部影片） | – | – | – | 首页下拉 |

---

## 安装与更新

### Windows 安装

从[官网](https://myplayergo.whitebr1ck.com/#download)或 [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases) 下载 `MyPlayerGO-<版本>-windows-x64-setup.exe` 运行，三步即可完成安装（选项、安装、完成），默认安装到当前用户目录，无需管理员权限。安装时可选关联视频与音频文件，首次启动会有引导帮你配好外观、账户与媒体服务器。

不想安装可以下载便携版 `MyPlayerGO-<版本>-windows-x64-portable.zip`：解压到任意可写入的文件夹（不要放在 Program Files 里），打开 `MyPlayerGO.exe` 即可使用，设置与记录都保存在同一文件夹的 `data` 里。便携版只提示新版本，不会自动更新；更新时退出软件，把新的压缩包解压覆盖到原来的位置，`data` 不受影响。便携版不能与安装版同时运行。它会在开始菜单加一个图标，让系统的媒体控制认出软件名，不需要可以删除。

### macOS 安装

从[官网](https://myplayergo.whitebr1ck.com/#download)或 [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases) 下载 `MyPlayerGO-<版本>-macos-arm64.dmg`（Apple 芯片）或 `MyPlayerGO-<版本>-macos-x64.dmg`（Intel），拖入「应用程序」文件夹即可，需要 macOS 14 或更高版本。

> 安装包没有代码签名，首次打开可能被系统拦截，处理方法见[首次打开被系统拦截](https://myplayergo.whitebr1ck.com/docs/first-launch)。

### Linux 安装

从[官网](https://myplayergo.whitebr1ck.com/#download)或 [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases) 下载，适用于 64 位 Intel / AMD 处理器：

- **Ubuntu 22.04、Debian 12、Linux Mint 21 及更高版本**：下载 `MyPlayerGO-<版本>-linux-x64.deb`，用 `sudo apt install ./MyPlayerGO-<版本>-linux-x64.deb` 安装，依赖会自动装好。
- **Fedora、Arch、openSUSE Tumbleweed 等**：下载 `MyPlayerGO-<版本>-linux-x64.AppImage`，在文件属性里允许执行后双击打开。系统需装有 WebKitGTK 4.1（Fedora：`webkit2gtk4.1`，Arch：`webkit2gtk-4.1`），缺少时会有提示。

### iOS 安装

从[官网](https://myplayergo.whitebr1ck.com/#download)或 [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases) 下载 `MyPlayerGO-<版本>-ios-arm64-unsigned.ipa`，需要 iOS 26 或更高版本。安装包未签名，请用自己的 Apple ID 通过侧载工具签名安装；免费 Apple ID 签名 7 天后要重新签一次。

### 在线更新

- Windows 安装版、macOS 版与 Linux 的 AppImage 默认每 3 天自动检查更新（可在 **设置 › 关于** 调整频率或关闭），后台下载时自动校验文件完整性。
- 手动点击「检查更新」会先弹窗展示新版本号与中英双语更新内容，点击「下载并安装」后自动完成下载并重启更新。
- Linux 的 .deb 只提示新版本：点「前往下载」，下载新的 .deb 后用同样的命令安装，设置与记录不受影响。

---

## 使用文档

完整教程见 **[使用文档](https://myplayergo.whitebr1ck.com/docs/install)**。

| 想做什么 | 文档 |
| --- | --- |
| 开始使用 | [安装](https://myplayergo.whitebr1ck.com/docs/install)、[首次设置](https://myplayergo.whitebr1ck.com/docs/setup)、[界面](https://myplayergo.whitebr1ck.com/docs/interface) |
| 添加影片 | [本地文件](https://myplayergo.whitebr1ck.com/docs/local)、[NAS 与网络共享](https://myplayergo.whitebr1ck.com/docs/network)、[Jellyfin / Emby / Plex](https://myplayergo.whitebr1ck.com/docs/media-servers)、[网盘](https://myplayergo.whitebr1ck.com/docs/drives)、[电视直播](https://myplayergo.whitebr1ck.com/docs/iptv) |
| 整理片库 | [海报墙与刮削](https://myplayergo.whitebr1ck.com/docs/library)、[搜索](https://myplayergo.whitebr1ck.com/docs/search)、[播放记录](https://myplayergo.whitebr1ck.com/docs/history)、[观影票根](https://myplayergo.whitebr1ck.com/docs/tickets) |
| 播放 | [快捷键](https://myplayergo.whitebr1ck.com/docs/shortcuts)、[HDR 与杜比视界](https://myplayergo.whitebr1ck.com/docs/hdr)、[字幕](https://myplayergo.whitebr1ck.com/docs/subtitles)、[音频](https://myplayergo.whitebr1ck.com/docs/audio)、[弹幕](https://myplayergo.whitebr1ck.com/docs/danmaku)、[蓝光菜单](https://myplayergo.whitebr1ck.com/docs/bluray)、[播放列表](https://myplayergo.whitebr1ck.com/docs/playlist) |
| 扩展与同步 | [扩展插件](https://myplayergo.whitebr1ck.com/docs/extensions)、[离线下载](https://myplayergo.whitebr1ck.com/docs/downloads)、[云同步](https://myplayergo.whitebr1ck.com/docs/sync)、[AI 接入](https://myplayergo.whitebr1ck.com/docs/ai) |
| 查询 | [设置与默认值](https://myplayergo.whitebr1ck.com/docs/settings)、[数据目录](https://myplayergo.whitebr1ck.com/docs/data)、[常见问题](https://myplayergo.whitebr1ck.com/docs/faq) |

---

## 更新日志

### v0.2.2

**新功能**
- **插件** 可从文件安装第三方插件：着色器、HDR 预设、主题配色，附开发文档
- **XeSS 插帧** 新扩展，把帧率补到 2 倍，多数显卡可用；显卡或内存不够时自动关闭（Windows）
- **字幕** 记住在播放器里选的字幕，剧集整部通用，选「关闭」也会记住
- **Emby / Jellyfin** 一个服务器可填多个地址，在服务器页面切换，并显示各自的响应时间
- **音乐** 可在播放器和文件夹里给歌曲点红心，在收藏页查看和播放

**改进与修复**
- **迅雷 / PikPak** 登录需要验证时，直接弹出窗口完成
- **播放** 修复部分电脑缺少 vulkan-1.dll，打不开任何视频（Windows）
- **NVIDIA AI 插帧** 修复过曝的白色画面闪烁（扩展 1.1）
- **稳定性** 修复一处可能让窗口卡住的问题；窗口无响应时会在数据文件夹留下 hang.log，方便排查

---

## 协议与链接

- **官网与文档**：[myplayergo.whitebr1ck.com](https://myplayergo.whitebr1ck.com)
- **开源协议**：[GPL-3.0-or-later](LICENSE)
- **第三方组件**：见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)
- **常见问题与讨论**：[GitHub Discussions](https://github.com/WhiteBr1ck/MyPlayerGO/discussions)（[常见问题 FAQ](https://github.com/WhiteBr1ck/MyPlayerGO/discussions/27)）
- **问题反馈**：[GitHub Issues](https://github.com/WhiteBr1ck/MyPlayerGO/issues)（提交时请附上系统版本、软件版本与复现步骤）
- **交流群**：[Telegram 官方交流群](https://t.me/myplayergo)
- **赞助支持**：[爱发电](https://afdian.com/a/whitebr1ck)
- **友情链接**：[LINUX DO](https://linux.do/) - 新的理想型社区
