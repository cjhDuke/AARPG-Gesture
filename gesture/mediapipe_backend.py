"""DIP 预处理与 MediaPipe 21 关键点后端模块。
"""
from dataclasses import dataclass
import os
import cv2
import numpy as np
import mediapipe as mp
from mediapipe.tasks import python
from mediapipe.tasks.python import vision


@dataclass
class PreprocessResult:
    enhanced: np.ndarray          # CLAHE + 可选高斯去噪后的 BGR 图
    diff: np.ndarray              # cv2.absdiff(luma_after, luma_before) 放大 4 倍并 clip 到 uint8
    thresh: np.ndarray            # enhanced 的灰度图或 CLAHE 亮度通道 luma_after，uint8
    morph: np.ndarray             # cv2.Canny(luma_after, 50, 140) 边缘图，uint8


@dataclass
class HandFeatures:
    gesture: str = "none"          # none / palm / fist / between
    contour: np.ndarray = None
    hull: np.ndarray = None        # 凸包点 (N,1,2)
    palm: tuple = None             # 掌心 (x, y)
    radius: float = 0.0            # 掌心内切圆半径（像素）
    far: tuple = None              # 参与计算的最远轮廓点
    arm_dir: tuple = None          # 小臂方向
    open_ratio: float = 0.0
    solidity: float = 0.0          # 实心度
    bbox: tuple = None
    edge: bool = False
    confident_fist: bool = False
    landmarks: list = None         # MediaPipe 21 关键点像素坐标 [(x, y), ...]
    extended_fingers: int = 0      # 伸直手指数（0-4，不含大拇指）


def preprocess_frame(frame_bgr, mcfg):
    """纯 OpenCV 传统数字图像处理预处理帧。"""
    if mcfg is None:
        mcfg = {}
    clahe_clip = mcfg.get("clahe_clip", 2.2)
    clahe_grid = mcfg.get("clahe_grid", 8)
    blur_kernel = mcfg.get("blur_kernel", 3)

    lab = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2LAB)
    l, a, b = cv2.split(lab)

    clahe = cv2.createCLAHE(clipLimit=float(clahe_clip), tileGridSize=(int(clahe_grid), int(clahe_grid)))
    l_eq = clahe.apply(l)

    merged = cv2.merge([l_eq, a, b])
    enhanced = cv2.cvtColor(merged, cv2.COLOR_LAB2BGR)

    if blur_kernel >= 3:
        k = int(blur_kernel)
        if k % 2 == 0:
            k += 1
        enhanced = cv2.GaussianBlur(enhanced, (k, k), 0)

    diff_raw = cv2.absdiff(l_eq, l).astype(np.int16) * 4
    diff = np.clip(diff_raw, 0, 255).astype(np.uint8)

    morph = cv2.Canny(l_eq, 50, 140)

    return PreprocessResult(enhanced=enhanced, diff=diff, thresh=l_eq, morph=morph)


def classify_landmarks(points_px, img_size, mcfg):
    """纯几何特征分类，不依赖 mediapipe。"""
    if mcfg is None:
        mcfg = {}
    if not points_px or len(points_px) < 21:
        return HandFeatures(gesture="none")

    p = points_px
    palm_pts = [p[0], p[5], p[9], p[13], p[17]]
    px = float(np.mean([pt[0] for pt in palm_pts]))
    py = float(np.mean([pt[1] for pt in palm_pts]))
    palm = (px, py)

    d09 = np.hypot(p[0][0] - p[9][0], p[0][1] - p[9][1])
    d517 = np.hypot(p[5][0] - p[17][0], p[5][1] - p[17][1])
    palm_scale = float(max(d09, d517, 1.0))
    radius = palm_scale * 0.55

    finger_triplets = [(5, 6, 8), (9, 10, 12), (13, 14, 16), (17, 18, 20)]
    
    tip_dists = []
    wrist = p[0]
    ext_ratio = mcfg.get("finger_ext_ratio", 1.12)
    extended_fingers = 0

    max_tip_dist = -1.0
    far_pt = p[8]

    for mcp_idx, pip_idx, tip_idx in finger_triplets:
        tip = p[tip_idx]
        pip = p[pip_idx]
        d_tip_palm = np.hypot(tip[0] - px, tip[1] - py)
        tip_dists.append(d_tip_palm)

        if d_tip_palm > max_tip_dist:
            max_tip_dist = d_tip_palm
            far_pt = (int(tip[0]), int(tip[1]))

        d_tip_pip = np.hypot(tip[0] - pip[0], tip[1] - pip[1])
        d_pip_palm = np.hypot(pip[0] - px, pip[1] - py)
        d_tip_wrist = np.hypot(tip[0] - wrist[0], tip[1] - wrist[1])
        d_pip_wrist = np.hypot(pip[0] - wrist[0], pip[1] - wrist[1])

        # For synthetic test or real tests, check distances relative to wrist/pip
        # To make sure synthetic fist is recognized as fist, tip should be closer to palm/wrist than pip or within threshold
        if d_tip_palm > d_pip_palm * ext_ratio and d_tip_wrist > d_pip_wrist * 1.06:
            extended_fingers += 1

    open_ratio = float(np.mean(tip_dists) / palm_scale) if palm_scale > 0 else 0.0

    fist_max_ratio = mcfg.get("fist_max_ratio", 0.55)
    palm_min_ratio = mcfg.get("palm_min_ratio", 0.85)

    if open_ratio <= fist_max_ratio and extended_fingers <= 1:
        gesture = "fist"
    elif open_ratio >= palm_min_ratio or extended_fingers >= 3:
        gesture = "palm"
    else:
        gesture = "between"

    confident_fist = bool(gesture == "fist" and extended_fingers == 0 and open_ratio <= fist_max_ratio * 0.92)

    pts_arr = np.array(points_px, dtype=np.int32).reshape((-1, 1, 2))
    hull = cv2.convexHull(pts_arr)
    bbox = cv2.boundingRect(pts_arr)

    solidity = float(round(max(0.0, min(1.0, 1.0 - 0.15 * extended_fingers)), 3))

    return HandFeatures(
        gesture=gesture,
        contour=hull,
        hull=hull,
        palm=palm,
        radius=radius,
        far=far_pt,
        arm_dir=None,
        open_ratio=open_ratio,
        solidity=solidity,
        bbox=bbox,
        edge=False,
        confident_fist=confident_fist,
        landmarks=list(points_px),
        extended_fingers=int(extended_fingers)
    )


class MediaPipeHandBackend:
    def __init__(self, cfg):
        if cfg is None:
            cfg = {}
        self._mcfg = dict(cfg.get("mediapipe", {}))
        base_dir = os.path.dirname(os.path.abspath(__file__))
        raw_path = self._mcfg.get("model_path", os.path.join("models", "hand_landmarker.task"))
        model_path = raw_path if os.path.isabs(raw_path) else os.path.join(base_dir, raw_path)
        with open(model_path, "rb") as f:
            model_buf = f.read()

        base_options = python.BaseOptions(model_asset_buffer=model_buf)
        options = vision.HandLandmarkerOptions(
            base_options=base_options,
            running_mode=vision.RunningMode.VIDEO,
            num_hands=1,
            min_hand_detection_confidence=float(self._mcfg.get("min_detection_confidence", 0.5)),
            min_hand_presence_confidence=float(self._mcfg.get("min_presence_confidence", 0.5)),
            min_tracking_confidence=float(self._mcfg.get("min_tracking_confidence", 0.5)),
        )
        self._landmarker = vision.HandLandmarker.create_from_options(options)
        self._last_ts_ms = 0

        self.calibrated = True
        self.calibrating = False
        self.bg = None

    def calibrate(self):
        pass

    def set_background(self, bg):
        pass

    def process(self, frame_bgr, t_ms=None):
        h, w = frame_bgr.shape[:2]
        pre = preprocess_frame(frame_bgr, self._mcfg)

        rgb = cv2.cvtColor(pre.enhanced, cv2.COLOR_BGR2RGB)
        mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)

        if t_ms is None:
            ts = self._last_ts_ms + 33
        else:
            ts = int(t_ms)

        if ts <= self._last_ts_ms:
            ts = self._last_ts_ms + 1
        self._last_ts_ms = ts

        result = self._landmarker.detect_for_video(mp_image, ts)

        if result and result.hand_landmarks and len(result.hand_landmarks) > 0:
            hand_lms = result.hand_landmarks[0]
            points_px = [(lm.x * w, lm.y * h) for lm in hand_lms]
            feats = classify_landmarks(points_px, (w, h), self._mcfg)
            return pre, feats
        return pre, HandFeatures(gesture="none")

    def close(self):
        if hasattr(self, "_landmarker") and self._landmarker:
            self._landmarker.close()
