# 《那首歌，还在。》

[横版成片](../../output/promo/lhqs-music.mp4) · [封面](../../output/promo/poster.jpg)

30 秒，1920 × 1080，30 fps，H.264，48 kHz AAC 立体声。配乐为专门创作的 96 BPM 器乐曲。片中的曲目名、艺人名、歌词和封面均为演示素材。

## 剪辑

| 时间 | 画面 |
| --- | --- |
| 0–7.5 秒 | 落日海面拉远，变成曲库中《潮汐》的封面。 |
| 7.5–12.5 秒 | 在歌曲列表中输入 chaoxi，找到《潮汐》。 |
| 12.5–20 秒 | 三行歌词依次切过标准、歌词和律动布局。 |
| 20–25 秒 | 从旋转的黑胶拉远，介绍四种布局与十二种舞台风格。 |
| 25–30 秒 | 图标、应用名和品牌文案收尾。 |

## 重新生成

在 macOS 的图形登录会话中运行，需要 Swift 6、FFmpeg（含 libx264）、uv 和系统字体。脚本会覆盖上方两个输出文件。实测环境为 macOS 15.1，Retina 2×，中文系统。系统外观、渲染比例、字体或 SwiftUI 版本变化可能影响取景。

```bash
cd Tools/Promo
uv venv --python 3.13 .venv
source .venv/bin/activate
uv pip install pillow==13.0.0 numpy==2.5.5 scipy==1.18.1 opencv-python-headless==5.1.0.95
bash render.sh
```

- `sleeves.py` 绘制封面，`score.py` 合成音乐和音效。
- `capture.sh` 将 Swift 源码复制到本地构建目录，调整副本的属性访问权限和起始页。由 `Plates.swift` 在内存数据库中构建样例，用项目的 SwiftUI 组件离屏渲染界面。无需读取个人曲库。
- `film.py` 控制镜头、文字、输入光标、唱片旋转与转场。修改剪辑后可单独运行 `python3 film.py --proof` 查看 `.build/proof.jpg`，再运行 `python3 film.py` 输出成片。
