import cv2
import numpy as np
import os
import sys

if len(sys.argv) < 2:
    sys.exit(f"Usage: {sys.argv[0]} <video.mp4> [out_dir]")
vid_path = sys.argv[1]
out_dir = sys.argv[2] if len(sys.argv) > 2 else "m2a_frames"
os.makedirs(out_dir, exist_ok=True)

cap = cv2.VideoCapture(vid_path)
fps = cap.get(cv2.CAP_PROP_FPS)
nframes = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
print(f"Video: {w}x{h} @ {fps:.2f} fps, {nframes} frames ({nframes/max(fps,1):.2f}s)")

frames = []
idx = 0
while True:
    ok, frame = cap.read()
    if not ok:
        break
    t = idx / max(fps, 1.0)
    if t >= 4.0:
        gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
        sharp = cv2.Laplacian(gray, cv2.CV_64F).var()
        mean_val = gray.mean()
        frames.append((idx, t, sharp, mean_val, frame))
    idx += 1
cap.release()

# Find sharpest transition frame (around t=4.8..5.8) and sharpest final frames (t>=6.0)
mid = [f for f in frames if 4.5 <= f[1] <= 5.7 and f[3] > 2.0]
fin = [f for f in frames if f[1] >= 6.0 and f[3] > 2.0]

def save_crop(tag, frame):
    gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
    _, thresh = cv2.threshold(gray, 40, 255, cv2.THRESH_BINARY)
    ys, xs = np.where(thresh > 0)
    if len(xs) > 100:
        x0, x1 = max(0, int(xs.min()) - 20), min(frame.shape[1], int(xs.max()) + 20)
        y0, y1 = max(0, int(ys.min()) - 20), min(frame.shape[0], int(ys.max()) + 20)
    else:
        x0, x1, y0, y1 = 0, frame.shape[1], 0, frame.shape[0]
    crop = frame[y0:y1, x0:x1]
    cv2.imwrite(os.path.join(out_dir, f"{tag}_crop.png"), crop)
    # Also upscale 2x for crisp text inspection & top-half zoom
    up = cv2.resize(crop, (crop.shape[1]*2, crop.shape[0]*2), interpolation=cv2.INTER_CUBIC)
    cv2.imwrite(os.path.join(out_dir, f"{tag}_text_zoom.png"), up[:int(up.shape[0]*0.65), :])
    print(f"Saved {tag}: bbox=({x0},{y0})-({x1},{y1}) crop={crop.shape}")

if mid:
    best_mid = max(mid, key=lambda f: f[2])
    print(f"Best mid frame: idx={best_mid[0]} t={best_mid[1]:.2f}s sharp={best_mid[2]:.1f}")
    save_crop("mid", best_mid[4])
    # Also save an earlier mid frame right after 4.5s if loader text appeared briefly
    earliest = sorted(mid, key=lambda f: f[0])[0]
    save_crop("mid_early", earliest[4])

if fin:
    best_fin = max(fin, key=lambda f: f[2])
    last_fin = fin[-1]
    print(f"Best fin frame: idx={best_fin[0]} t={best_fin[1]:.2f}s sharp={best_fin[2]:.1f}")
    save_crop("final_best", best_fin[4])
    save_crop("final_last", last_fin[4])
