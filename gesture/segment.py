"""步骤 2-6：预处理、背景建模、前景与肤色分割、去噪、连通域定位。

分割 = "与背景不同" 且 "颜色在宽松肤色范围内"：
- 只用肤色：米色墙面、木纹这类静止的近肤色背景会混进来，手上的高光和阴影又会漏掉。
- 只用背景差分：袖子、身体的晃动都会算作前景。
两者取交集后，静止的近肤色背景被差分去掉，会动的非肤色物体被肤色范围去掉。

背景鬼影自愈：背景采集时手若还在框里，背景模型里会留下"鬼影手"，手回到那里就差分不出来，
而慢速更新只作用于非前景像素，鬼影永远不消失。所以对"是前景、但当前不是肤色、
且离所有肤色前景都很远"的像素用较快速度更新背景（它们不会进入手掩膜，更新是安全的）。

标定：采集若干帧取中值作背景模型，取中值时剔除（膨胀后的）肤色样本：
手只是路过某个像素，那里的背景仍取自非肤色样本。
"""
from dataclasses import dataclass

import cv2
import numpy as np

from hand_select import HandSelector


@dataclass
class SegResult:
    diff: np.ndarray       # 与背景的差异图（未标定时为 Cr 通道），灰度
    thresh: np.ndarray     # 前景 ∩ 肤色 的二值图
    morph: np.ndarray      # 形态学处理后的二值图
    mask: np.ndarray       # 选中的手的连通域掩膜（无手则全 0）
    has_hand: bool
    area: int              # 选中连通域面积


def _ellipse(k):
    k = max(1, int(k)) | 1  # 保证奇数
    return cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k))


def _ellipse_dilation_kernels(k):
    ellipse = _ellipse(k)
    size = ellipse.shape[0]
    if size < 17:
        return (ellipse,)

    # 每次行宽增加时，取覆盖该行与对称行之间的最大居中矩形。
    # 这些矩形的并集等于原椭圆，矩形膨胀可走 OpenCV 的可分离运算。
    kernels = []
    previous_width = 0
    for row, width in enumerate(np.count_nonzero(ellipse[:size // 2 + 1], axis=1)):
        if width > previous_width:
            kernels.append(cv2.getStructuringElement(cv2.MORPH_RECT, (int(width), size - 2 * row)))
            previous_width = width
    return tuple(kernels)


def _dilate(mask, kernels):
    dilated = cv2.dilate(mask, kernels[0])
    if len(kernels) > 1:
        scratch = np.empty_like(dilated)
        for kernel in kernels[1:]:
            cv2.dilate(mask, kernel, dst=scratch)
            cv2.max(dilated, scratch, dst=dilated)
    return dilated


class Segmenter:
    def __init__(self, cfg):
        self.seg = cfg["segment"]
        self.bgc = cfg["background"]
        self.skin = cfg["skin_range"]
        self.bg = None          # 背景模型：float32 的 YCrCb 图，None 表示未标定
        self._collect = None    # 正在采集背景时：已收到的帧列表
        self._skins = []        # 与 _collect 对应的每帧肤色掩膜
        self.k_open = _ellipse(self.seg["open_kernel"])
        self.k_close = _ellipse(self.seg["close_kernel"])
        self.k_guard = _ellipse_dilation_kernels(self.bgc["update_guard_kernel"])
        self.ghost_alpha = float(self.bgc.get("ghost_alpha", 0.1))   # 0 = 关闭鬼影自愈
        self.k_ghost = _ellipse_dilation_kernels(self.bgc.get("ghost_guard_kernel", 51))
        self.selector = HandSelector(cfg)
        self._background_terms = None

    @property
    def calibrated(self):
        return self.bg is not None

    @property
    def calibrating(self):
        return self._collect is not None

    # ---- 标定：采集背景 ----
    def calibrate(self):
        """开始采集背景：接下来的若干帧取中值作为背景模型，期间手要移出操作框。"""
        self._collect = []
        self._skins = []
        self.bg = None
        self.selector.reset()

    def _finish_collect(self):
        """采满帧：剔除肤色样本后取中值作为背景模型。"""
        frames = np.stack(self._collect)                         # (N,H,W,3) uint8
        skins = np.stack(self._skins)                            # (N,H,W) bool
        k = _ellipse(self.bgc.get("calib_skin_dilate", 15))
        dil = np.stack([cv2.dilate(m.astype(np.uint8), k) > 0 for m in skins])
        n = (~dil).sum(axis=0)                                   # 每个像素的非肤色样本数
        # 肤色样本换成 255 排到最后，再在前 n 个里取中位数
        srt = np.sort(np.where(dil[..., None], np.uint8(255), frames), axis=0)
        last = len(frames) - 1
        lo = np.broadcast_to(np.clip((n - 1) // 2, 0, last)[None, ..., None], (1,) + srt.shape[1:])
        hi = np.broadcast_to(np.clip(n // 2, 0, last)[None, ..., None], (1,) + srt.shape[1:])
        a = np.take_along_axis(srt, lo, axis=0)[0].astype(np.float32)
        b = np.take_along_axis(srt, hi, axis=0)[0].astype(np.float32)
        med = (a + b) * 0.5
        few = n < int(self.bgc.get("calib_min_samples", 3))      # 非肤色样本太少：退回全部样本的中值
        if few.any():
            med[few] = np.median(frames, axis=0).astype(np.float32)[few]

        self.bg = med
        self._collect = None
        self._skins = []

    def set_background(self, bg):
        """直接载入已有的背景模型（回放录像时用）。"""
        self.bg = bg.astype(np.float32)
        self._collect = None
        self._skins = []
        self.selector.reset()

    def reset_tracking(self):
        """换操作框等场合：清空手的跟踪状态。"""
        self.selector.reset()

    # ---- 各步骤 ----
    def _preprocess(self, bgr):
        """步骤 2：高斯滤波 + 转 YCrCb。"""
        k = int(self.seg["blur_kernel"]) | 1
        return cv2.cvtColor(cv2.GaussianBlur(bgr, (k, k), 0), cv2.COLOR_BGR2YCrCb)

    def _foreground(self, ycc):
        """步骤 3：背景差分。色度（Cr、Cb）差异大，或亮度差异很大，判为前景。

        色度阈值低、亮度阈值高：自动曝光会让整幅画面的亮度一起漂，色度则稳定得多。
        """
        d = cv2.absdiff(ycc.astype(np.float32), self.bg)
        chroma = cv2.magnitude(d[:, :, 1], d[:, :, 2])
        fg = (chroma > self.bgc["chroma_threshold"]) | (d[:, :, 0] > self.bgc["luma_threshold"])
        vis = np.clip(chroma * 8.0, 0, 255).astype(np.uint8)
        return fg, vis

    def _skin(self, ycc):
        """步骤 4：宽松的固定肤色范围（只用来排除袖子、衣服这类明显不是皮肤的前景）。"""
        lo = (0, self.skin["cr"][0], self.skin["cb"][0])
        hi = (255, self.skin["cr"][1], self.skin["cb"][1])
        return cv2.inRange(ycc, lo, hi) > 0

    def _morphology(self, binary):
        """步骤 5：开运算去噪点，闭运算填孔洞。"""
        out = cv2.morphologyEx(binary, cv2.MORPH_OPEN, self.k_open)
        return cv2.morphologyEx(out, cv2.MORPH_CLOSE, self.k_close)

    def _heal_ghost(self, ycc, fg, skin, near_src):
        """鬼影自愈：前景 且 非肤色 且 远离肤色前景的像素，用较快速度更新背景。"""
        if self.ghost_alpha <= 0:
            return
        ghost = fg & ~skin
        if not ghost.any():
            return
        ghost &= _dilate(near_src, self.k_ghost) == 0
        if ghost.any():
            a = self.ghost_alpha
            self.bg[ghost] = self.bg[ghost] * (1.0 - a) + ycc[ghost].astype(np.float32) * a

    def _update_background(self, ycc, fg):
        """只在判为背景的像素上缓慢更新，跟上光照和曝光的漂移，又不会把停住的手或袖子吸收进背景。"""
        upd = _dilate(fg.astype(np.uint8), self.k_guard) == 0
        a = self.bgc["update_alpha"]
        if self._background_terms is None or self._background_terms[0].shape != ycc.shape:
            self._background_terms = (np.empty_like(self.bg), np.empty_like(self.bg))
        old_term, new_term = self._background_terms
        # 分别算两项再相加，保留原先 float32 的舍入顺序。
        np.multiply(self.bg, 1.0 - a, out=old_term)
        np.multiply(ycc, a, dtype=np.float32, out=new_term)
        np.add(old_term, new_term, out=self.bg, where=upd[..., None])

    def process(self, roi_bgr):
        ycc = self._preprocess(roi_bgr)
        empty = np.zeros(ycc.shape[:2], np.uint8)
        if self._collect is not None:
            self._collect.append(ycc)
            self._skins.append(self._skin(ycc))
            if len(self._collect) >= int(self.bgc["frames"]):
                self._finish_collect()
            return SegResult(ycc[:, :, 1], empty, empty, empty, False, 0)
        if self.bg is None or self.bg.shape != ycc.shape:
            self.bg = None  # 操作框尺寸变了：旧背景作废，需要重新标定
            return SegResult(ycc[:, :, 1], empty, empty, empty, False, 0)

        fg, vis = self._foreground(ycc)
        skin = self._skin(ycc)
        th = (fg & skin).astype(np.uint8) * 255
        morph = self._morphology(th)
        # 步骤 6：连通域分析 + 有状态选手（跟踪上一帧的手，排除晃动的脸）
        mask, area = self.selector.select(morph, self.seg["min_area_ratio"] * morph.size)
        self._update_background(ycc, fg)
        self._heal_ghost(ycc, fg, skin, cv2.bitwise_or(morph, mask))
        return SegResult(vis, th, morph, mask, bool(mask.any()), area)
