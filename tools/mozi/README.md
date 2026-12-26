# 奶芋墨鱼像素资源

应用直接读取仓库中的 [mozi.bin](../../entry/src/main/resources/rawfile/mozi.bin)。安装或运行墨聊无需 Python。修改原画时，在工程根目录用 Python 3.10 以上、Pillow 和 Node.js 24 以上执行以下命令。本次使用 Pillow 12.1.1。

```sh
python tools/mozi/build.py
python tools/mozi/build.py --check
node --no-warnings --test tests/rails.test.mjs tests/squid.test.mjs
python tests/preview-mozi.py
```

预览脚本调用应用的 ArkTS 渲染器输出最终像素。中文标签使用微软雅黑、苹方或 Noto Sans CJK。字体与 Pillow 版本可能影响文档图片。

| 文件 | 用途 |
| --- | --- |
| [art.py](art.py) | 56 × 56 画布、基础调色板、身体、眼睛、鳍、触手和两段小剧场 |
| [rails.py](rails.py) | 抓墙、顶边、信封、任务道具、笔记本浏览器和人物合成 |
| [attachments.py](attachments.py) | 导入、照片、扫描、阅读、翻页、查找、代码编辑器、统计、整理、授权和阅读结果 |
| [poses.py](poses.py) | 逐帧动作与辅助图层 |
| [scenes.py](scenes.py) | 7 段小剧场 |
| [build.py](build.py) | 读取应用中的动作 ID 和帧数，检查、去重并编码 |

## 查电脑

先在笔记本自身的坐标里画倾斜屏幕、转轴和键盘。支撑触手在底座下面，打字的两只触手压在按键上，头部最后绘制，确保眼睛和腮红露出来。贴左墙时整幅画顺时针转 90°，贴右墙由渲染器水平镜像。顶边单独画抓握和托住底座的触手。未读信封和忙碌水滴在屏幕坐标中合成。预览调用相同的渲染路径，不触发任何工具调用。

## 附件动作

[工作台预览](../../docs/mozi-files.gif)使用合成的照片、代码和纸张图案。墨鱼每个动作提供站立、侧墙、顶边三组 12 帧原画，右侧由侧墙画面镜像得到。阅读结果的图章在触手之后绘制，贴墙时保持竖直。螃蟹的 12 组附件动作在 [PetSprites.ets](../../entry/src/main/ets/core/pet/PetSprites.ets) 中绘制。两只桌宠均沿用独立的信封像素命中区域。

## 图集格式

文件开头是四字节标识 `MZ32`，之后是小端 16 位的调色板长度、片段数和去重帧数。每项颜色使用 RGB 三字节，索引 0 表示透明。调色板索引 1～8 固定用于身体，仅 3～6 参与情绪渐变。

每段以两个单字节记录名称长度和帧数，后接 ASCII 名称和小端 16 位帧编号。片段目录后保存小端 32 位帧偏移表，最后一项指向数据末尾。偏移相对像素数据区起点。每帧按行存放「重复次数、颜色索引」字节对，解码后恰好 3136 个像素。

[SquidAtlas.ets](../../entry/src/main/ets/core/pet/SquidAtlas.ets) 只缓存最近用过的 32 帧。合成器把帧复制到最终画布再镜像或叠加，不修改缓存。信封点击范围来自最终可见的信封像素。

修改原画后将源文件、图集与更新的预览一起提交。请勿将调试签名、安装包或真机聊天截图加入仓库。
