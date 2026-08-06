#!/usr/bin/env python3
"""检测长图内部的重复块：扫描非相邻位置的长段近似相同区域。

用法: python3 scripts/check_duplicate_blocks.py <长图.png> [窗口高] [容差]
退出码: 0 = 未发现重复块, 1 = 发现重复块
"""
import sys

from PIL import Image
import numpy as np


def main() -> int:
    path = sys.argv[1]
    win = int(sys.argv[2]) if len(sys.argv) > 2 else 120
    tol = float(sys.argv[3]) if len(sys.argv) > 3 else 6.0

    img = np.asarray(Image.open(path).convert("L"), dtype=np.float32)
    # 去掉窗口左右边缘列（镜像窗口边框在任意黑色背景上造成假重复）
    img = img[:, 8:-8]
    h, w = img.shape
    print(f"输入: {path} {w}x{h}, 窗口 {win}px, 容差 {tol}")

    if h < 2 * win:
        print("图像过短，无法检测")
        return 0

    # 行均值指纹：每行一个标量，粗筛候选重复段
    row_sig = img.mean(axis=1)
    n = h - win + 1
    # 对每个起点 i，找 j > i + win 使窗口序列近似相等
    # 向量化：stride 1 太贵，改为步进采样 + 局部确认
    hits = []
    step = 8
    sig = row_sig[:h]
    for i in range(0, n, step):
        seg = sig[i:i + win]
        # 与所有 j > i+win 的窗口比较（用滑窗均值近似）
        for j in range(i + win, n, step):
            if np.abs(seg - sig[j:j + win]).mean() < 0.5:
                # 跳过近黑均匀带（深色模式卡片底色相同，非内容重复）
                if (img[i:i + win] < 20).mean() > 0.9:
                    continue
                # 精细确认：整窗像素级比较
                diff = np.abs(img[i:i + win] - img[j:j + win]).mean()
                if diff < tol:
                    hits.append((i, j, diff))
    if hits:
        # 合并相邻命中为区间
        print(f"发现 {len(hits)} 处重复命中（采样点）:")
        for i, j, d in hits[:20]:
            print(f"  y={i} 与 y={j} 重复 (间距 {j - i}px, 均差 {d:.2f})")
        return 1
    print("未发现重复块")
    return 0


if __name__ == "__main__":
    sys.exit(main())
