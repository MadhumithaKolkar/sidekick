"""Mirror only Sidekick trace files from a paired device into the dashboard folder."""
import subprocess
import sys
import time
from pathlib import Path
from tempfile import TemporaryDirectory

target = Path(__file__).resolve().parents[1] / "build" / "PhoneTraces"
target.mkdir(parents=True, exist_ok=True)
if len(sys.argv) != 2:
    sys.exit("Usage: python3 Dashboard/phone.py DEVICE_ID")
while True:
    with TemporaryDirectory(dir=target.parent) as folder:
        dest = Path(folder) / "events"
        try:
            subprocess.run(["xcrun", "devicectl", "device", "copy", "from",
                            "--device", sys.argv[1], "--domain-type", "appDataContainer",
                            "--domain-identifier", "in.sidekick.voicehack",
                            "--source", "Library/Application Support/SidekickTraces",
                            "--destination", str(dest)], check=True, timeout=12,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for trace in dest.glob("*.jsonl"):
                if len(trace.stem) == 36 and not trace.is_symlink():
                    trace.replace(target / trace.name)
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
            print("Phone unavailable. Showing last synchronized events.", flush=True)
            time.sleep(5)
    time.sleep(2)
