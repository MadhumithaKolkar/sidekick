"""Launch the supervised test on an unlocked phone. Never send automatically."""
import getpass
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

if len(sys.argv) not in (2,3) or (len(sys.argv)==3 and sys.argv[2] not in ("--stage", "--alert-check")):
    sys.exit("Usage: python3 Dashboard/showcase.py DEVICE_ID [--stage | --alert-check]")
mode = sys.argv[2] if len(sys.argv)==3 else "--showcase"
if mode == "--stage":
    print("Rear camera will take one photo. Aim at a blank surface before continuing.")
device = sys.argv[1]
root = Path(__file__).resolve().parents[1]
bundle = "in.sidekick.voicehack"
base = ["xcrun", "devicectl", "device"]

def copy(source, name):
    subprocess.run(base + ["copy", "to", "--device", device, "--domain-type",
                   "appDataContainer", "--domain-identifier", bundle, "--source",
                   str(source), "--destination", "Documents/" + name],
                   stdout=subprocess.DEVNULL, check=True)

if mode == "--stage":
    subprocess.run(["bash", "Dashboard/live-fixtures.sh", device], cwd=root, check=True)
if mode == "--showcase":
    subprocess.run(["bash", "Dashboard/conversation.sh"], cwd=root, check=True)
shutil.copytree(root / "Dashboard" / "CallerAudio", root / "build" / "Conversation", dirs_exist_ok=True)
copy(root / "build" / "Conversation", "Conversation")
number = getpass.getpass("Your own Indian mobile number including +91 (hidden) ").strip()
if not re.fullmatch(r"\+91[6-9][0-9]{9}", number):
    sys.exit("Invalid number. No launch.")
with tempfile.NamedTemporaryFile() as file:
    file.write(number.encode())
    file.flush()
    copy(file.name, "demo-recipient.txt")
subprocess.run(base + ["process", "launch", "--device", device, "--terminate-existing",
                bundle, mode], check=True)
