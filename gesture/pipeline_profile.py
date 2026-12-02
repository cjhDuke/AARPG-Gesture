"""可选的低开销分段计时；不保存帧或逐帧日志。"""
import math
import time


class PipelineProfile:
    def __init__(self):
        self.samples = {}
        self.started = time.perf_counter()
        self.frames = 0
        self.last_frame = None
        self.conditions = set()

    def add(self, name, seconds):
        self.samples.setdefault(name, []).append(seconds * 1000.0)

    def frame(self, now):
        self.frames += 1
        if self.last_frame is not None:
            self.add("可用帧间隔", now - self.last_frame)
        self.last_frame = now

    def report(self, ended):
        elapsed = max(ended - self.started, 1e-9)
        print("性能基线（启用计时；无逐帧/图像输出）")
        print("帧数 %d；墙钟吞吐 %.2f 帧/秒" % (self.frames, self.frames / elapsed))
        for stage, roi, frame_size in sorted(self.conditions):
            print(f"阶段 {stage}，ROI {roi}，帧尺寸 {frame_size}")
        for name, values in self.samples.items():
            values.sort()
            count = len(values)
            print("%s：n=%d，P50/P95 %.3f/%.3f ms" % (
                name, count, values[math.ceil(.50 * count) - 1], values[math.ceil(.95 * count) - 1]))
