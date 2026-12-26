"""Run the actual add-on in a disposable, factory-startup Blender GUI process."""
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
BINARY = os.environ.get("KURBEL_CHECK_BINARY", str(ROOT / ".build/debug/creator-bridge"))
BLENDER = "/Applications/Blender.app/Contents/MacOS/Blender"


def check(folder):
    sock = folder / "live.sock"
    env = dict(os.environ, KURBEL_BLENDER_SOCKET=str(sock), BLENDER_USER_CONFIG=str(folder / "config"),
               BLENDER_USER_SCRIPTS=str(folder / "scripts"), BLENDER_USER_DATAFILES=str(folder / "data"),
               TMPDIR=str(folder))
    entry = folder / "start.py"
    entry.write_text(f"""import bpy, runpy
bpy.context.preferences.view.show_splash = False
addon = runpy.run_path({str(ROOT / 'integrations/blender/kurbel_blender_addon.py')!r})
addon['register']()
second = runpy.run_path({str(ROOT / 'integrations/blender/kurbel_blender_addon.py')!r})
try:
    second['register']()
except RuntimeError as exc:
    if 'already connected' not in str(exc): raise
else:
    raise RuntimeError('Second session displaced original')
second['unregister']()
""")

    def call(tool, reject=None, **args):
        if tool == "preview":
            requests = [
                {"id":1, "method":"initialize", "params":{"protocolVersion":"2025-06-18"}},
                {"id":2, "method":"tools/call", "params":{"name":"blender_preview","arguments":args}},
            ]
            lines = "".join(json.dumps(dict(r, jsonrpc="2.0")) + "\n" for r in requests)
            output = subprocess.check_output([BINARY, "serve"], env=env, input=lines, text=True, timeout=125)
            result = next(reply["result"] for reply in map(json.loads, output.splitlines()) if reply.get("id") == 2)
            assert not result.get("isError"), result
            image = folder / "preview.jpg"
            image.write_bytes(base64.b64decode(result["content"][0]["data"]))
            assert image.read_bytes()[:2] == b"\xff\xd8"
            info = subprocess.check_output(["sips", "-g", "pixelWidth", "-g", "pixelHeight", image], text=True)
            assert "pixelWidth: 256" in info and "pixelHeight: 144" in info, info
            return
        result = subprocess.run([BINARY, "call", "--local", "blender_" + tool, json.dumps(args)],
                                env=env, capture_output=True, text=True, timeout=55)
        if reject:
            if not result.returncode or reject not in result.stderr:
                raise RuntimeError(f"Expected {reject}, got {result}")
            return
        if result.returncode:
            raise RuntimeError(result.stderr)
        return json.loads(result.stdout)

    with subprocess.Popen([BLENDER, "--factory-startup", "--disable-autoexec", "--window-geometry",
                           "30", "50", "740", "500", "--python-exit-code", "5", "--python", str(entry)],
                          env=env, cwd=folder) as proc:
        try:
            deadline = time.monotonic() + 45
            while not sock.is_socket():
                if proc.poll() is not None or time.monotonic() > deadline:
                    raise RuntimeError("Isolated Blender failed to start")
                time.sleep(.1)
            assert sock.stat().st_mode & 0o777 == 0o600
            assert call("status")["live_addon_connected"]
            steps = [
                {"do":"add", "type":"sphere", "name":"KurbelBall"},
                {"do":"set", "object":"KurbelBall", "properties":{"location":[1,2,3]}},
                {"do":"material", "object":"KurbelBall", "name":"TestBlue", "properties":{"color":[0,0,1]}},
                {"do":"camera", "object":"Camera", "properties":{"lens_mm":45}},
                {"do":"light", "object":"Light", "properties":{"energy":800}},
                {"do":"delete", "object":"Cube"},
            ]
            call("edit", "Ask before", live=True, steps=steps)
            assert "Cube" in [o["name"] for o in call("inspect")["objects"]]
            result = call("edit", live=True, user_document=True, steps=steps)
            assert len(result["applied"]) == len(steps)
            assert call("inspect", object="KurbelBall")["location"] == [1,2,3]
            scene = call("inspect")
            assert "TestBlue" in scene["materials"] and "Cube" not in [o["name"] for o in scene["objects"]]
            call("preview", size=256, samples=4)
            assert call("inspect")["resolution"] == scene["resolution"]
            out = folder / "proof.glb"
            call("export", output=str(out))
            assert out.read_bytes()[:4] == b"glTF"
            call("export", "already exists", output=str(out))
            print("PASS isolated Blender session, duplicate listener, consent, six edits, inspection, 256x144 preview, GLB export and overwrite refusal")
        finally:
            if proc.poll() is None:
                proc.terminate()
                try: proc.wait(6)
                except subprocess.TimeoutExpired: proc.kill()


if __name__ == "__main__":
    if not __debug__: raise SystemExit("Run without -O for verification.")
    with tempfile.TemporaryDirectory(dir="/private/tmp") as root:
        check(Path(root))
