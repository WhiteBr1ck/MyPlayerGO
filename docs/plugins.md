# 插件开发

MyPlayerGO 的插件是一个 zip，里面只有数据：

- **着色器**：mpv 用户着色器（`.glsl`、`.hook`），在播放器的「画质增强 › 插件」里逐个开关。
- **HDR 预设**：一组 HDR 映射参数，出现在「画面与 HDR › 映射预设」。
- **主题**：界面的强调色和背景色，出现在 设置 › 外观 › 主题配色。

插件不能带程序或脚本，也不能联网。一个插件可以同时有这三种，至少要有一种。需要 MyPlayerGO 0.2.2 或更新的版本。

## 从示例开始

[`plugins/samples`](plugins/samples) 里有三个可以直接改的插件，都是 MIT 许可：

| 文件夹 | 内容 |
| --- | --- |
| [`film-grain`](plugins/samples/film-grain) | 着色器：胶片颗粒，强度和颗粒大小在文件开头 |
| [`dark-room`](plugins/samples/dark-room) | HDR 预设：关灯看片 |
| [`moss`](plugins/samples/moss) | 主题：苔绿，含浅色和深色 |

1. 复制一个文件夹，把 `plugin.json` 里的 `id` 改成自己的。
2. 改内容，打包成 zip（见[打包](#打包)）。
3. 在 设置 › 扩展插件 › 从文件安装 里选这个 zip，确认后安装。
4. 再改就重新打包、重新安装：同一个 `id` 会替换旧版本，开关保持不变。正在播放时也可以替换，马上生效。

## 文件夹

```
my-plugin/
  plugin.json          必需
  shaders/grain.glsl   plugin.json 里写到的着色器
  LICENSE              可选
  README.md            可选
```

`plugin.json` 放在 zip 的最外层，或唯一的一个文件夹里。

## plugin.json

```json
{
  "schema": 1,
  "id": "yourname.my-plugin",
  "version": "1.0",
  "name": {"zh-CN": "我的插件", "en-US": "My plugin"},
  "author": "你的名字",
  "license": "MIT",
  "shaders": [
    {"id": "grain", "name": "胶片颗粒", "files": ["shaders/grain.glsl"], "for": "all"}
  ]
}
```

| 字段 | 类型 | 必需 | 说明 |
| --- | --- | --- | --- |
| `schema` | 数字 | 是 | 固定为 `1` |
| `id` | 文字 | 是 | `作者.名称`，只用小写字母、数字和 `-`，最多 64 个字符。发布后不要改 |
| `version` | 文字 | 是 | 字母、数字和 `.` `+` `-`，最多 32 个字符 |
| `name` | 文本 | 是 | 最多 40 个字符 |
| `description` | 文本 | | 最多 300 个字符 |
| `author` | 文字 | | 最多 40 个字符 |
| `license` | 文字 | | 最多 40 个字符，如 `MIT` |
| `homepage` | 文字 | | `https://` 开头的网址 |
| `minApp` | 文字 | | 需要的 MyPlayerGO 版本，如 `0.2.2` |
| `shaders` | 列表 | | 见[着色器](#着色器) |
| `hdrPresets` | 列表 | | 见[HDR 预设](#hdr-预设) |
| `themes` | 列表 | | 见[主题](#主题) |

「文本」可以是一段文字，也可以按语言分开写：`{"zh-CN": "…", "zh-TW": "…", "en-US": "…"}`。没有当前语言时，依次用另一种中文、英文、任意一种。

每个着色器、预设和主题都要有自己的 `id`（小写字母、数字和 `-`，同一列表里不能重复）和 `name`（文本，最多 40 个字符）。每个列表最多 32 项。不认识的字段会被忽略。

### 着色器

| 字段 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `description` | 文本 | | 显示在开关下面，说清它做什么 |
| `files` | 列表 | 必需 | 着色器文件，按顺序加载，最多 16 个。路径从 `plugin.json` 所在的文件夹算起，用 `/`，区分大小写 |
| `for` | 文字 | `all` | 用于哪些影片：`all` 全部，`sdr` 只用于 SDR，`hdr` 只用于 HDR（HDR10、HLG、杜比视界） |

- 文件是 UTF-8 文本，写法见 mpv 手册的 [`--glsl-shaders`](https://mpv.io/manual/master/#options-glsl-shader)，至少要有一个 `//!HOOK`。
- 播放器用 `gpu-next`（libplacebo）：Windows 上是 Direct3D 11，macOS 和 Linux 上是 Vulkan。
- 顺序是 Anime4K、插件的着色器、MyPlayerGO 自己的着色器。
- 安装后开关是关着的，由用户在播放器里打开。看图片时不使用。

**出错时。** 编译不过的着色器会自动关闭，播放器显示是哪个插件的哪个着色器，影片继续播放。它会一直关着，直到用户再次打开，或安装了新版本后再打开。想看具体错误，用 mpv 直接试：`mpv --vo=gpu-next --glsl-shaders=grain.glsl 影片.mkv`。

### HDR 预设

| 字段 | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `curve` | 文字 | 必需 | 映射曲线：`bt.2390`、`bt.2446a`、`spline`、`st2094-40`、`st2094-10`、`hable`、`mobius`、`reinhard`、`clip` |
| `contrastRecovery` | 数字 | `0` | 高光细节恢复，0 到 1 |
| `targetPeak` | 整数 | `0` | 显示器峰值（nits），100 到 10000；`0` 跟随显示器。只在 HDR 输出时有效 |
| `computePeak` | 是否 | `true` | 逐场景测量影片的峰值 |
| `gamut` | 文字 | `perceptual` | 色域映射：`perceptual`、`relative`、`clip` |

### 主题

`light` 和 `dark` 至少写一个，各自可以有下面的颜色，都是 `#rrggbb`。没写的颜色用 MyPlayerGO 自己的。

| 字段 | 用在哪里 |
| --- | --- |
| `accent` | 按钮、选中状态、进度条和播放器 |
| `window` | 窗口和侧栏 |
| `canvas` | 页面 |
| `raised` | 卡片和弹窗 |
| `sunken` | 凹下去的区域和输入框 |

文字颜色不能改，所以背景要让文字看得清：与主要文字的对比度至少 7，与次要文字至少 4.5，否则不能安装，提示里会写出测得的数值。

| | 主要文字 | 次要文字 |
| --- | --- | --- |
| 浅色 | `#16181d` | `#555b67` |
| 深色 | `#eeeff2` | `#a3a8b3` |

用户另选的强调色优先于主题的。

## 限制

| | |
| --- | --- |
| zip | 最大 16 MB |
| 解压后 | 最大 32 MB，200 个文件，单个文件 4 MB |
| 文件类型 | `plugin.json`、`.glsl`、`.hook`、`.md`、`.txt`、`.png`、`.jpg`、`.webp`、`LICENSE` |
| 文件名 | 不能有 `\ : * ? " < > \|`、以 `.` 开头的名字、`..`、链接、Windows 保留名（如 `con`、`nul`），也不能有只差大小写的两个名字 |

有一项不符合，整个插件都不会安装，提示里会写明是哪个文件或字段。

## 打包

在插件文件夹里运行：

Windows（PowerShell）：

```powershell
Compress-Archive -Path * -DestinationPath ..\my-plugin.zip -Force
```

macOS：

```sh
rm -f ../my-plugin.zip; zip -rX ../my-plugin.zip . -x '.*' '*/.*'
```

Linux：

```sh
rm -f ../my-plugin.zip; zip -r ../my-plugin.zip . -x '.*' '*/.*'
```

macOS 的「访达 › 压缩」会加进 `__MACOSX` 和 `.DS_Store`，这样的 zip 不能安装，请用上面的命令。
