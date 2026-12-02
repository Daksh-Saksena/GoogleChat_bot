import os
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent
command = os.environ.get("NODE_EXECUTABLE", "node")
raise SystemExit(
    subprocess.call(
        [command, "-r", "coffeescript/register", str(root / "src" / "coffee" / "main.coffee")],
        cwd=root,
    )
)
