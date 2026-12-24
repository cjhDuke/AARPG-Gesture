# PSI HAND

[![版本 1.3.0](https://img.shields.io/badge/Version-1.3.0-A26935)](docs/releases/v1.3.0.md)
[![Godot 4.6.3](https://img.shields.io/badge/Godot-4.6.3-478CBF?logo=godotengine&logoColor=white)](project.godot)
[![OpenCV 手势识别](https://img.shields.io/badge/OpenCV-Hand%20Tracking-29776E?logo=opencv&logoColor=white)](#工作原理)
[![Windows x64](https://img.shields.io/badge/Windows-x64-395C9E)](#安装)

一款用摄像头玩的 2D 像素生存游戏。**张掌走位，握拳控镖，松手收回**。穿过地牢、草地与遗迹，在清波后挑选强化搭配打法，最后迎战三形态巫师 Boss。没有摄像头也能用键盘打完整局。

![PSI HAND v1.3.0 像素风主菜单](docs/art/release_v130_title.png)

*v1.3.0 Windows 实机截图：像素风主菜单（PSIHAND 点阵字标与背景战斗小剧场）。*

## 实机演示

| 地牢实机战斗（旋转斩与像素风 HUD） | 终关巫师大厅（三形态 Boss 战） |
| :---: | :---: |
| ![地牢实机战斗](docs/art/release_v130_combat.png) | ![终关巫师大厅 Boss 战](docs/art/release_v130_boss.png) |

## 功能特点

- **手势战斗**：角色高速跟随手掌位置走动，敌人靠近时自动释放旋转斩。握拳后角色站定，念力回旋镖实时追随手势，可飞越草地高台或绕到盾兵背后攻击，地牢与遗迹石墙会真实阻挡回旋镖。
- **四关战役**：包含地牢（3 波）、草地（3 波）、遗迹（2 波）与巫师大厅（三形态终关 Boss），首次游玩提供新手训练房引导。击败敌人可拾取补给，指定波次结束后从三种随机强化中选一项。
- **随时续玩**：支持手动存档和波次自动存档。游客可离线游玩；账号登录默认记住本机凭据（DPAPI 加密），下次启动自动静默恢复并同步云存档与个人最高击杀数。
- **线上排行榜**：先比较闯关进度，同进度再比较有效用时。游客联网即可浏览，登录并取得排名资格的新局才能提交成绩。

## 安装

从 [Releases](https://github.com/cjhDuke/AARPG-Gesture/releases) 下载 `AARPG-Gesture-win-x64-Setup.exe`，安装后从开始菜单或桌面打开 **PSI HAND**。在主菜单选择 **NEW RUN**。登录提示可用 **X** 或 **Esc** 关闭。

每次打开游戏都会后台检查更新。有新版时可选 **UPDATE & START**，游戏优先下载差分更新，安装完成后会自动重开。选 **LATER** 可继续当前版本。差分不可用时会下载整包。

从旧 ZIP 版升级时，先运行一次新版安装器。游戏会继续读取同一 Windows 用户的存档、账号数据和设置。要迁移旧操作框位置，在标题的 **SETTINGS → AUDIO → IMPORT GESTURE SETTINGS** 选择旧目录中的 `gesture/state.json`。先保管好旧目录里的录像和截图，之后可自行清理旧 ZIP 和解压目录。此后的安装版更新会清理废弃程序文件，保留安装版写入用户目录的手势状态、录像和截图。

键盘模式无需 Python。想用手势时，连接摄像头并把 Python 3.12 加入 Windows 的 `PATH`，然后在安装目录运行下列命令。安装目录默认位于 `%LOCALAPPDATA%\AARPG-Gesture\current`。

```powershell
python -m pip install -r gesture/requirements.txt
```

装好依赖后重启游戏，识别进程会自动启动。使用虚拟环境时，可从已激活环境的终端运行安装目录里的 `PSIHand.exe`。

## 操作

| 按键 | 操作 |
| --- | --- |
| **WASD** 或方向键 | 移动 |
| **Z** 或 **J** | 手动挥剑，敌人进入近战范围时也会自动挥剑 |
| 按住 **L**，配合移动键 | 站定并引导回旋镖，松开 **L** 后收回 |
| **Q** / **E** | 分别使用背包中的苹果 / 药水 |
| **Esc** | 暂停或返回 |

使用摄像头时，默认 **mediapipe** 混合模式支持全屏免标定直接伸手操作；切换到 **classic** 纯传统模式时，看到 **KEEP HAND OUT** 先把手移出操作框，等 **READY - HAND IN** 出现后再伸手。**F1** 切换摄像头预览视图（紧凑 / 完整 / 隐藏），**F2** 切换图像处理阶段预览（RAW / DIFF / MASK / MORPH），**F3** 重新采集背景，**F4** 切换操作框预设。菜单用键盘或鼠标操作。

## 工作原理

这是一个数字图像处理课程项目。识别在本机实时运行，支持**双后端切换**（可在 `gesture/config.json`、`--backend` 或调试窗口按 `m` 切换）：

- **默认混合模式（`mediapipe`，全屏免标定）**：先用传统数字图像处理对画面做 **LAB 色彩空间 CLAHE 自适应直方图均衡**与轻度高斯去噪（增强暗光/逆光对比度，并提取 Canny 边缘供可视化），再通过 MediaPipe 提取 21 个手部关键点，基于**尺度不变指尖-掌心距离比**与伸直手指数进行几何握拳/张掌分类；预览缩略图采用独立后台线程编码，不阻塞状态传输。
- **纯传统视觉模式（`classic`，零深度学习模型）**：将画面转换到 YCrCb 色彩空间，采用非肤色中值背景建模（支持动态慢更新与鬼影自愈），结合色度背景差分、肤色掩膜、形态学滤波、静态人脸过滤、距离变换求最大内切圆定位掌心，以及张开度 + 凸包实心度双特征分类。

两种模式均对掌心坐标与手势状态做平滑和防抖，再通过本机 UDP 将识别结果实时传给 Godot。可单独运行 `python gesture/main.py` 打开六格调试窗口查看各阶段实时处理画面。

光线突变、脸进入操作框或手指伸出画面时，识别可能不稳。可以切换操作框或重新采集背景，也可以切回键盘。

## 开发

从 [Kibyra 的 Free Medieval Fantasy UI Pack](https://kibyra.itch.io/free-medieval-fantasy-ui-pack) 下载 `Free_Medieval_Fantasy_UI_Pack.zip`。解压后将素材包根目录的 `icons3.png` 复制到项目的 `ui/theme/ui_icons.png`。Git 会忽略这张本地图集，已保留配套的 Godot 导入设置。

用 Godot 4.6.3 打开 [project.godot](project.godot) 后按 **F5** 运行。手势识别依赖与 Windows 包相同。账号、云存档与排行榜的本地服务运行方式见 [服务端说明](server/README.md)。

| 入口 | 职责 |
| --- | --- |
| [`gesture/`](gesture/) | Python 手势识别、摄像头与跟踪 |
| [`autoload/gesture_input.gd`](autoload/gesture_input.gd) | 接收手势数据并交给游戏 |
| [`levels/survival/`](levels/survival/) | 生存关卡、敌人波次与强化 |

## 许可

代码以 [MIT 许可](LICENSE) 发布。角色、地图、音效、字体和 UI 素材的授权见 [第三方素材与许可](THIRD_PARTY_NOTICES.md)。

## 致谢

角色、地图和部分音效来自 Michael Games 的教程素材。UI 图集来自 Kibyra，强化图标来自 Quintino Pixels。字体采用 DungeonFont、Abaddon Light 与 Fusion Pixel。完整署名见 [第三方素材与许可](THIRD_PARTY_NOTICES.md)。
