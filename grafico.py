import threading
import time
import can
import matplotlib.pyplot as plt
from collections import defaultdict

STOP = threading.Event()
WINDOW = 0.1

class Collector:
    def __init__(self, channel, name):
        self.channel = channel
        self.name = name
        self.bus = can.interface.Bus(channel=channel, interface="socketcan")
        self.frames = []
        self.lock = threading.Lock()
        self.thread = threading.Thread(target=self._run, daemon=True)

    def start(self):
        self.thread.start()

    def _run(self):
        while not STOP.is_set():
            msg = self.bus.recv(timeout=0.1)
            if msg is not None:
                with self.lock:
                    self.frames.append((time.monotonic(), msg.arbitration_id))

    def snapshot(self):
        with self.lock:
            return list(self.frames)

    def stop(self):
        self.bus.shutdown()


def compute_rate(frames, arb_id=None, bin_size=WINDOW):
    if not frames:
        return [], []
    t0 = frames[0][0]
    bins = defaultdict(int)
    for ts, aid in frames:
        if arb_id is not None and aid != arb_id:
            continue
        bins[int((ts - t0) / bin_size)] += 1
        
    xs = sorted(bins)
    xs_seconds = [b * bin_size for b in xs]
    ys = [bins[b] / bin_size for b in xs]
    return xs_seconds, ys


def main(target_id_hex: str = "604", duration: float = 15.0):
    target_id = int(target_id_hex, 16)

    c1 = Collector("vcan1", "atacante")
    c0 = Collector("vcan0", "carro")
    c1.start(); c0.start()

    plt.ion()
    fig, axes = plt.subplots(2, 1, figsize=(11, 7), sharex=True)
    (ln1,) = axes[0].plot([], [], color="red",  label="vcan1 (atacante)")
    (ln0,) = axes[0].plot([], [], color="green", label="vcan0 (carro)")
    axes[0].axhline(50, color="gray", linestyle="--", linewidth=0.8, label="limite 50 msg/s")
    axes[0].set_ylabel("msg/s")
    axes[0].set_title(f"Taxa do ID 0x{target_id:03X}")
    axes[0].legend(loc="upper right")
    axes[0].grid(alpha=0.3)

    (lt1,) = axes[1].plot([], [], color="red",  label="vcan1 (total)")
    (lt0,) = axes[1].plot([], [], color="green", label="vcan0 (total)")
    axes[1].set_xlabel("Tempo (s)")
    axes[1].set_ylabel("msg/s")
    axes[1].set_title("Taxa total")
    axes[1].legend(loc="upper right")
    axes[1].grid(alpha=0.3)

    t_start = time.monotonic()
    try:
        while time.monotonic() - t_start < duration:
            x1, y1 = compute_rate(c1.snapshot(), arb_id=target_id)
            x0, y0 = compute_rate(c0.snapshot(), arb_id=target_id)
            ln1.set_data(x1, y1); ln0.set_data(x0, y0)

            xt1, yt1 = compute_rate(c1.snapshot(), arb_id=None)
            xt0, yt0 = compute_rate(c0.snapshot(), arb_id=None)
            lt1.set_data(xt1, yt1); lt0.set_data(xt0, yt0)

            for ax in axes:
                ax.relim(); ax.autoscale_view()
            fig.canvas.draw()
            fig.canvas.flush_events()
            time.sleep(0.3)
    finally:
        STOP.set()
        c1.stop(); c0.stop()
        plt.ioff()
        plt.savefig("live_can_comparison.png", dpi=150)
        print("Gráfico final guardado em live_can_comparison.png")


if __name__ == "__main__":
    import sys
    target = sys.argv[1] if len(sys.argv) > 1 else "604"
    dur = float(sys.argv[2]) if len(sys.argv) > 2 else 15.0
    main(target, dur)
