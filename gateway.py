# Gateway CAN com defesa ativa:
#   - blacklist de IDs (bloqueia DoS com ID 0x000)
#   - whitelist opcional de IDs permitidos
#   - rate limiting por ID (protege contra flooding de IDs legítimos)
#
# Lê de um barramento de entrada e reencaminha para um barramento de saída
# apenas as mensagens que passam nas políticas.
#
# Uso típico (com vcan2 criado previamente):
#   sudo ip link add dev vcan2 type vcan && sudo ip link set up vcan2
#   python gateway.py --in vcan0 --out vcan2 --max-rate 50

import argparse
import time
import can

VCAN_CHANNEL = "vcan0"
CAN_INTERFACE = "socketcan"


class CanGateway:
    def __init__(self, in_bus, out_bus,
                 allowed_ids=None,
                 blocked_ids=(0x000,),
                 max_rate_per_id=50.0,
                 window=1.0):
        self.in_bus = in_bus
        self.out_bus = out_bus
        self.allowed_ids = set(allowed_ids) if allowed_ids else None
        self.blocked_ids = set(blocked_ids)
        self.max_rate_per_id = max_rate_per_id
        self.window = window
        self._history = {}
        self.stats = {"forwarded": 0, "blocked_id": 0, "rate_limited": 0}

    def _rate_exceeded(self, arb_id, now):
        hist = self._history.setdefault(arb_id, [])
        cutoff = now - self.window
        while hist and hist[0] < cutoff:
            hist.pop(0)
        if len(hist) >= self.max_rate_per_id * self.window:
            return True
        hist.append(now)
        return False

    def process(self, msg, now):
        arb_id = msg.arbitration_id

        if arb_id in self.blocked_ids:
            self.stats["blocked_id"] += 1
            return False, "blocked_id"

        if self.allowed_ids is not None and arb_id not in self.allowed_ids:
            self.stats["blocked_id"] += 1
            return False, "not_in_whitelist"

        if self._rate_exceeded(arb_id, now):
            self.stats["rate_limited"] += 1
            return False, "rate_limited"

        self.out_bus.send(msg)
        self.stats["forwarded"] += 1
        return True, "forwarded"

    def print_stats(self):
        print(f"Gateway stats: {self.stats}")


def main():
    parser = argparse.ArgumentParser(description="CAN Gateway (active defense)")
    parser.add_argument("--in", dest="in_channel", default=VCAN_CHANNEL,
                        help=f"Input CAN interface (default: {VCAN_CHANNEL})")
    parser.add_argument("--out", dest="out_channel", default="vcan2",
                        help="Output CAN interface (default: vcan2)")
    parser.add_argument("--max-rate", type=float, default=50.0,
                        help="Max msg/s per CAN ID (default: 50)")
    parser.add_argument("--whitelist", type=str, default=None,
                        help="Comma-separated allowed CAN IDs in hex (e.g. 0x611,0x612). "
                             "If omitted, only the blacklist is used.")
    parser.add_argument("--blocked", type=str, default="0x000",
                        help="Comma-separated blocked CAN IDs in hex (default: 0x000)")
    parser.add_argument("--window", type=float, default=1.0,
                        help="Rate limiting window in seconds (default: 1.0)")

    args = parser.parse_args()

    whitelist = None
    if args.whitelist:
        whitelist = [int(x, 16) for x in args.whitelist.split(",")]

    blocked = [int(x, 16) for x in args.blocked.split(",")]

    in_bus = can.interface.Bus(channel=args.in_channel, interface=CAN_INTERFACE)
    out_bus = can.interface.Bus(channel=args.out_channel, interface=CAN_INTERFACE)

    gateway = CanGateway(
        in_bus, out_bus,
        allowed_ids=whitelist,
        blocked_ids=blocked,
        max_rate_per_id=args.max_rate,
        window=args.window,
    )

    print(f"Gateway ENABLED: {args.in_channel} -> {args.out_channel}")
    print(f"  blocked IDs   : {[hex(i) for i in blocked]}")
    print(f"  whitelist     : {[hex(i) for i in whitelist] if whitelist else 'None'}")
    print(f"  max rate/ID   : {args.max_rate} msg/s (window={args.window}s)")
    print("Press Ctrl+C to stop.\n")

    try:
        while True:
            msg = in_bus.recv(timeout=0)
            if msg is None:
                continue
            gateway.process(msg, time.monotonic())
    except KeyboardInterrupt:
        print("\nStopped by user.")
        gateway.print_stats()
    except Exception as e:
        print(f"An error occurred: {e}")
        gateway.print_stats()


if __name__ == "__main__":
    main()

