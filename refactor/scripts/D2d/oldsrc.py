"""D2d: read a file as it was at the start of the node (the old modules are deleted later)."""
import os, subprocess
BASE = "f5a98e0ae"
def read(path):
    if os.path.exists(path):
        return open(path).read()
    return subprocess.run(["git", "show", f"{BASE}:{path}"], capture_output=True, text=True, check=True).stdout
