"""Launch the supervised test on an unlocked phone. Never send automatically."""
import getpass
import re
import subprocess
import sys
import tempfile
from pathlib import Path

if len(sys.argv) != 2:
    sys.exit("Usage: python3 Dashboard/showcase.py DEVICE_ID")
device = sys.argv[1]
root = Path(__file__).resolve().parents[1]
bundle = "in.sidekick.voicehack"
base = ["xcrun", "devicectl", "device"]

def copy(source, name):
    subprocess.run(base + ["copy", "to", "--device", device, "--domain-type",
                   "appDataContainer", "--domain-identifier", bundle, "--source",
                   str(source), "--destination", "Documents/" + name],
                   stdout=subprocess.DEVNULL, check=True)

subprocess.run(["bash", "Dashboard/conversation.sh"], cwd=root, check=True)
copy(root / "build" / "Conversation", "Conversation")
number = getpass.getpass("Your own Indian mobile number including +91 (hidden) ").strip()
if not re.fullmatch(r"\+91[6-9][0-9]{9}", number):
    sys.exit("Invalid number. No launch.")
with tempfile.NamedTemporaryFile() as file:
    file.write(number.encode())
    file.flush()
    copy(file.name, "demo-recipient.txt")
subprocess.run(base + ["process", "launch", "--device", device, "--terminate-existing",
                bundle, "--showcase"], check=True)
