"""HandFeatures 扩展字段单元测试
"""
from dataclasses import dataclass
import unittest
import numpy as np
import cv2

from gesture.features import HandFeatures as OriginalHandFeatures
from gesture.mediapipe_backend import (
    PreprocessResult,
    HandFeatures,
    preprocess_frame,
    classify_landmarks,
    MediaPipeHandBackend
)


class TestMediaPipeBackend(unittest.TestCase):

    def test_features_backward_compatibility(self):
        # 验证 features.py 的 HandFeatures 包含新字段且默认值正确
        hf = OriginalHandFeatures()
        self.assertIsNone(hf.landmarks)
        self.assertEqual(hf.extended_fingers, 0)

        # 验证 mediapipe_backend 的 HandFeatures 包含新字段且默认值正确
        mhf = HandFeatures()
        self.assertIsNone(mhf.landmarks)
        self.assertEqual(mhf.extended_fingers, 0)

    def test_preprocess_frame(self):
        img = np.full((100, 100, 3), 40, dtype=np.uint8)
        cv2.circle(img, (50, 50), 30, (80, 80, 80), -1)

        res = preprocess_frame(img, {"clahe_clip": 2.0, "clahe_grid": 8, "blur_kernel": 3})
        self.assertIsInstance(res, PreprocessResult)
        self.assertEqual(res.enhanced.shape, img.shape)
        self.assertEqual(res.diff.shape, (100, 100))
        self.assertEqual(res.thresh.shape, (100, 100))
        self.assertEqual(res.morph.shape, (100, 100))
        self.assertEqual(res.enhanced.dtype, np.uint8)
        self.assertEqual(res.diff.dtype, np.uint8)
        self.assertEqual(res.thresh.dtype, np.uint8)
        self.assertEqual(res.morph.dtype, np.uint8)

    def test_classify_landmarks_palm_and_fist(self):
        # 构造合成张掌 21 点 (指尖远离掌心)
        points_palm = []
        points_palm.append((50.0, 100.0))
        for i in range(1, 5):
            points_palm.append((40.0 + i * 2, 90.0 - i * 5))
        points_palm.extend([(45.0, 75.0), (45.0, 60.0), (45.0, 40.0), (45.0, 10.0)])
        points_palm.extend([(50.0, 75.0), (50.0, 55.0), (50.0, 35.0), (50.0, 5.0)])
        points_palm.extend([(55.0, 75.0), (55.0, 58.0), (55.0, 38.0), (55.0, 12.0)])
        points_palm.extend([(60.0, 78.0), (60.0, 62.0), (60.0, 42.0), (60.0, 20.0)])

        res_palm = classify_landmarks(points_palm, (100, 100), {})
        self.assertEqual(res_palm.gesture, "palm")

        # 构造合成紧拳 21 点 (指尖紧贴掌心，使 d_tip_palm 很小)
        points_fist = []
        points_fist.append((50.0, 100.0))
        for i in range(1, 5):
            points_fist.append((50.0, 90.0))
        px, py = 50.0, 80.0 # 约定的掌心附近
        for _ in range(4):
            points_fist.extend([
                (px, py + 2.0),
                (px, py + 1.0),
                (px, py + 0.5),
                (px, py)
            ])

        res_fist = classify_landmarks(points_fist, (100, 100), {"fist_max_ratio": 1.5})
        self.assertEqual(res_fist.gesture, "fist")

    def test_scale_invariance(self):
        pts = [(50.0 + i * 2, 50.0 + (i % 5) * 5) for i in range(21)]
        res1 = classify_landmarks(pts, (200, 200), {})

        pts_half = [(pt[0] * 0.5, pt[1] * 0.5) for pt in pts]
        res_half = classify_landmarks(pts_half, (200, 200), {})

        pts_double = [(pt[0] * 2.0, pt[1] * 2.0) for pt in pts]
        res_double = classify_landmarks(pts_double, (200, 200), {})

        self.assertAlmostEqual(res1.open_ratio, res_half.open_ratio, places=3)
        self.assertAlmostEqual(res1.open_ratio, res_double.open_ratio, places=3)
        self.assertEqual(res1.gesture, res_half.gesture)
        self.assertEqual(res1.gesture, res_double.gesture)

    def test_mediapipe_backend_lifecycle(self):
        try:
            backend = MediaPipeHandBackend({})
        except Exception as e:
            self.skipTest(f"MediaPipe model file not found or failed to load: {e}")
            return

        blank_frame = np.zeros((240, 320, 3), dtype=np.uint8)
        pre1, feat1 = backend.process(blank_frame, t_ms=100)
        pre2, feat2 = backend.process(blank_frame, t_ms=200)

        self.assertIsInstance(pre1, PreprocessResult)
        self.assertIsInstance(feat1, HandFeatures)
        self.assertIsInstance(pre2, PreprocessResult)
        self.assertIsInstance(feat2, HandFeatures)

        backend.close()


if __name__ == "__main__":
    unittest.main()
