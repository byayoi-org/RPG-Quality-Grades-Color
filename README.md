# RPG Quality Grades (Color)

See item quality at a glance in Dwarf Fortress. Ordinary items are white, masterworks are red, and artifacts cycle through a rainbow. The mod keeps the game's quality marks intact and never changes item data.

**作者 夜葵** · 由[月之神社同人社区](https://byayoi.org/)开发维护 · [MIT](LICENSE)

[Steam 创意工坊](https://steamcommunity.com/sharedfiles/filedetails/?id=3823329819) · [AnvilWeave](https://github.com/byayoi-org/AnvilWeave) · [DFHack](https://github.com/DFHack/dfhack)

## 物品名称着色

在支持读取文字的界面中，用颜色区分七档品质。保留原有符号，已有世界可以直接使用。

| 品质 | 默认颜色 |
| --- | --- |
| 普通 · Ordinary | 白 |
| 精制 · Well-crafted | 绿 |
| 优质 · Finely-crafted | 蓝 |
| 精良 · Superior | 紫 |
| 卓越 · Exceptional | 金黄 |
| 大师 · Masterful | 红 |
| 神器 · Artifact | 彩虹循环，关闭动画后为青色 |

## 安装与更新

需要与游戏匹配的 DFHack。建议同时安装 [AnvilWeave](https://steamcommunity.com/sharedfiles/filedetails/?id=3855339161)，在要塞中可通过 AW 的功能开关控制名称着色和神器动画。仅安装 DFHack 也可使用命令。

从源码构建时，在项目根目录运行 PowerShell 7 命令 `pwsh -File ./Build-Workshop.ps1`。将生成的 `dist/portable/quality_colors-1.1.3.zip` 解压到游戏的 `mods` 目录，确认存在 `mods/quality_colors/info.txt`。也可以在游戏关闭时执行 `./Install.ps1 -GamePath <游戏目录>` 全新安装，已有目录不会被覆盖。重启 DFHack 并载入世界。无需创建新世界。

只保留一种安装方式。若用过旧版手动安装器，先退出游戏，用原安装目录中的卸载器恢复旧文件。使用本仓库版本时，避免让旧工坊副本同时加载。保留原来的 `dfhack-config/quality-colors.json` 即可沿用个人设置。卸载手动安装的新版时，退出游戏并移走对应模组目录。

## 常用命令

| DFHack 命令 | 用途 |
| --- | --- |
| `quality-colors status` | 查看 AW 接入、索引与着色状态 |
| `quality-colors preview` | 预览七档颜色 |
| `quality-colors inspect` | 查询选中物品或单位随身物品的品质 |
| `quality-colors enable` / `disable` | 开启或关闭着色 |
| `quality-colors blink off` / `blink on` | 关闭或开启神器动画 |
| `quality-colors blink period 2400` | 设置一个动画周期的毫秒数 |
| `quality-colors set 3 B77CFF` | 修改第三档静态颜色 |
| `quality-colors refresh` | 重建物品名称索引 |

## 兼容范围

模组使用 DFHack 的公开屏幕和物品接口，按可用能力运行。包内无原生 DLL、游戏地址表或游戏版本白名单。AW API 1 客户端以 `quality_colors` 登记，协作模组可使用 `ui.item_quality` 资源协调绘制。AW 缺席时保留独立模式。游戏更新后，仍需要适配该游戏的 DFHack。

**DFCN 中文库存**需要支持 [库存配色接口](https://github.com/byayoi-org/dfcn/pull/13) 的汉化版本并开启汉化扩展。展开分组后，具体物品名按本体品质着色，神器跟随动画设置。分类、分组标题和搜索文字保留原色。旧版 DFCN 的库存文字可能保持原色，贸易站、物品详情和箱内名称仍走原有的染色路径。

其他界面只在完整文字与当前图层一致时更新前景色。自定义 RGB 会映射到游戏的 16 色调色板，相近颜色可能显示相同。图形文字、被截断或无法识别的名称、创建模板可能保留原色。可用 `quality-colors inspect` 核实已选物品的品质。开局选址和物资选择页不参与染色。

## English quick start

Use a compatible DFHack installation. AnvilWeave API 1 is optional and adds fortress controls and cooperation with other renderers. Run `pwsh -File ./Build-Workshop.ps1` from the repository root and extract the resulting zip under the game's `mods` folder. Keep only one installation. Restart, load a world, and run `quality-colors preview` or `quality-colors status`.

With [DFCN Stocks palette support](https://github.com/byayoi-org/dfcn/pull/13) and translation extensions enabled, expand a Stocks group to see each item's quality color. Artifacts follow the animation setting. Categories, group headings and search text keep their original colors. Older DFCN builds may leave Stocks names unchanged.

Trade depots, containers and item titles still use DFHack's screen buffers. Only foreground colors change. Custom RGB colors are approximated on the game palette. Unreadable or ambiguous names may retain their original colors. Use `quality-colors inspect` to check a selected item or unit inventory.

## Tests

Run these checks from the project root with Lua 5.3 and PowerShell 7 installed.

```sh
lua tests/test-core.lua
lua tests/test-portable.lua
lua tests/test-aw.lua
pwsh -File ./tests/Test-PortableBuild.ps1
```
