import cv2
import numpy as np
import os
import sys

if len(sys.argv) < 2:
    sys.exit(f"Usage: {sys.argv[0]} <video.mp4> [out_dir]")
vid_path = sys.argv[1]
out_dir = sys.argv[2] if len(sys.argv) > 2 else "m3a_frames"
os.makedirs(out_dir, exist_ok=True)

cap = cv2.VideoCapture(vid_path)
fps = cap.get(cv2.CAP_PROP_FPS)
nframes = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
print(f"Video: {w}x{h} @ {fps:.3f} fps, {nframes} frames ({nframes/max(fps,1):.2f}s)")

frames = []
prev_small = None
idx = 0
while True:
    ok, frame = cap.read()
    if not ok:
        break
    t = idx / max(fps, 1.0)
    gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
    small = cv2.resize(gray, (160, 90))
    diff = float(np.mean(np.abs(small.astype(np.float32) - prev_small.astype(np.float32)))) if prev_small is not None else 0.0
    prev_small = small
    sharp = float(cv2.Laplacian(gray, cv2.CV_64F).var())
    mean_b, mean_g, mean_r = [float(frame[:, :, c].mean()) for c in range(3)]
    # Dark red background detection: R >> G,B
    red_px = int(np.sum((frame[:, :, 2] > 80) & (frame[:, :, 0] < 40) & (frame[:, :, 1] < 40)))
    frames.append((idx, t, sharp, diff, mean_r, mean_g, mean_b, red_px, frame))
    idx += 1
cap.release()

# Print key timeline transitions (every large frame diff or red onset)
print("Timeline events (diff > 3.5 or red_px jump):")
last_red = 0
for idx, t, sharp, diff, mr, mg, mb, rp, _ in frames:
    if diff > 3.5 or (rp > 50000 and last_red <= 50000) or (rp <= 50000 and last_red > 50000):
        print(f"  idx={idx:4d} t={t:6.2f}s diff={diff:5.2f} sharp={sharp:6.1f} RGB=({mr:5.1f},{mg:5.1f},{mb:5.1f}) red_px={rp}")
    last_red = rp

# Save sharpest frame in pre-panic loader phase (just before red_px > 50000) and panic phase (red_px > 50000)
red_frames = [f for f in frames if f[7] > 50000]
if red_frames:
    t_panic = red_frames[0][1]
    print(f"First panic frame: idx={red_frames[0][0]} t={t_panic:.2f}s")
    pre_frames = [f for f in frames if (t_panic - 4.0) <= f[1] < t_panic and f[7] < 10000]
else:
    t_panic = 9999.0
    pre_frames = [f for f in frames if f[1] > 1.0]

def save_crop(tag, frame):
    gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
    _, thresh = cv2.threshold(gray, 35, 255, cv2.THRESH_BINARY)
    ys, xs = np.where(thresh > 0)
    if len(xs) > 100:
        x0, x1 = max(0, int(xs.min()) - 20), min(frame.shape[1], int(xs.max()) + 20)
        y0, y1 = max(0, int(ys.min()) - 20), min(frame.shape[0], int(ys.max()) + 20)
    else:
        x0, x1, y0, y1 = 0, frame.shape[1], 0, frame.shape[0]
    crop = frame[y0:y1, x0:x1]
    cv2.imwrite(os.path.join(out_dir, f"{tag}_crop.png"), crop)
    up = cv2.resize(crop, (crop.shape[1]*2, crop.shape[0]*2), interpolation=cv2.INTER_CUBIC)
    cv2.imwrite(os.path.join(out_dir, f"{tag}_top_zoom.png"), up[:int(up.shape[0]*0.65), :])
    print(f"Saved {tag}: bbox=({x0},{y0})-({x1},{y1}) crop={crop.shape}")

if pre_frames:
    # Save earliest loader frame, mid loader, and last pre-panic sharpest frame
    save_crop("pre_last", max(pre_frames[-min(len(pre_frames), 15):], key=lambda f: f[2])[8])
    early = [f for f in frames if 1.0 <= f[1] < t_panic]
    if early:
        # Also sample every ~2 seconds before panic
        seen_sec = set()
        for f in early:
            s = int(f[1] // 2)
            if s not in seen_sec and f[3] < 2.0:
                seen_sec.add(s)
                save_crop(f"t{int(f[1]):03d}s", f[8])

if red_frames:
    best_red = max(red_frames, key=lambda f: f[2])
    print(f"Best panic frame: idx={best_red[0]} t={best_red[1]:.2f}s sharp={best_red[2]:.1f}")
    save_crop("panic_best", best_red[8])
