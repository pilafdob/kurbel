"""Back up, replace and verify the signed Kurbel menu app. Run under the app build lock."""
import os
from pathlib import Path
import signal
import subprocess
import tempfile
import time

SOURCE = Path(__file__).resolve().parents[1] / ".build-app/Kurbel.app"
TARGET = Path.home() / "Applications/Kurbel.app"
EXEC = Path("Contents/MacOS/Kurbel")


def verify(app):
    subprocess.run(["codesign", "--verify", "--strict", "--deep", app], check=True)
    result = subprocess.run(["codesign", "-dv", app], capture_output=True, text=True, check=True)
    if "Identifier=io.github.pilafdob.kurbel" not in result.stderr.splitlines():
        raise RuntimeError("Unexpected bundle identifier")
    return next(s for s in result.stderr.splitlines() if s.startswith("TeamIdentifier="))


def running():
    rows = subprocess.check_output(["ps", "-axo", "pid=,command="], text=True).splitlines()
    return [int(pid) for row in rows if len(parts := row.strip().split(None, 1)) == 2
            for pid, cmd in [parts] if cmd == str(TARGET / EXEC)]


def stop():
    for pid in running(): os.kill(pid, signal.SIGTERM)
    for _ in range(50):
        if not running(): return
        time.sleep(.1)
    raise RuntimeError("Kurbel is still running")


def install():
    team = verify(SOURCE)
    if TARGET.is_symlink() or (TARGET.exists() and verify(TARGET) != team):
        raise RuntimeError("Unexpected installed Kurbel identity")
    subprocess.run([SOURCE / EXEC, "--check-menu"], check=True, timeout=15)
    TARGET.parent.mkdir(exist_ok=True)
    backups = Path.home() / "Library/Application Support/Kurbel/Backups"
    backups.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix=time.strftime("%Y%m%d-%H%M%S-"), dir=backups))
    staged, previous = folder / "Kurbel.app", folder / "Kurbel.previous"
    subprocess.run(["ditto", SOURCE, staged], check=True)
    verify(staged)
    if TARGET.exists():
        stop()
        TARGET.rename(previous)
        print("Previous app:", previous, flush=True)
    try:
        staged.rename(TARGET)
        subprocess.run(["open", "-g", TARGET], check=True)
        for _ in range(60):
            if running(): break
            time.sleep(.2)
        else: raise RuntimeError("New Kurbel process not found")
        subprocess.run([TARGET / "Contents/Helpers/kurbel", "call", "status"],
                       stdout=subprocess.DEVNULL, check=True, timeout=20)
        print("Installed and verified:", TARGET, running())
    except BaseException:
        if TARGET.exists():
            stop()
            TARGET.rename(staged)
        if previous.exists():
            previous.rename(TARGET)
            subprocess.run(["open", "-g", TARGET], check=True)
        raise


if __name__ == "__main__":
    install()
