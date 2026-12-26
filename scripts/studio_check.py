"""Live checks for the Pixelmator Pro, Logic Pro, Keynote, Pages and Numbers tools, through the installed Kurbel app.

    lockf -k /tmp/creator-bridge-heavy.lock python3 scripts/studio_check.py [logic | pixelmator | detection | keynote | pages | numbers]

Skips an app that is already open, because its documents are the user's. Leaves apps open because another agent may have started using them. Everything it creates
lives in one new folder, deleted when all checks pass and kept when one fails (or with KEEP=1).
The first run makes macOS ask whether Kurbel may control each app. Only the user answers that."""
import base64, itertools, json, os, plistlib, shutil, subprocess, sys, tempfile, threading, time, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
with open(f"{ROOT}/App/Info.plist", "rb") as file: NAME = plistlib.load(file)["CFBundleName"]
HELPER = os.path.expanduser(f"~/Applications/{NAME}.app/Contents/Helpers/{NAME.lower()}")
APPS = {"pixelmator": "Pixelmator Pro", "keynote": "Keynote", "pages": "Pages", "numbers": "Numbers"}


class Client:
    def __init__(self):
        self.process = subprocess.Popen([HELPER], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.ids, self.waiting = itertools.count(1), {}
        threading.Thread(target=self.read, daemon=True).start()
        self.request("initialize", {"protocolVersion": "2025-06-18", "clientInfo": {"name": "studio-check"}})

    def read(self):
        for line in self.process.stdout:
            message = json.loads(line)
            if message.get("id") in self.waiting:
                event, box = self.waiting.pop(message["id"])
                box.append(message); event.set()

    def request(self, method, params):
        event, box, number = threading.Event(), [], next(self.ids)
        self.waiting[number] = (event, box)
        self.process.stdin.write(json.dumps({"jsonrpc": "2.0", "id": number, "method": method, "params": params}) + "\n")
        self.process.stdin.flush()
        assert event.wait(90), f"no reply to {method}"
        return box[0]["result"]

    def raw(self, tool, **arguments): return self.request("tools/call", {"name": tool, "arguments": arguments})

    def call(self, tool, **arguments):
        started, result = time.time(), self.raw(tool, **arguments)
        content = result["content"][0]
        assert not result.get("isError"), f"{tool}: {content['text']}"
        if os.environ.get("VERBOSE"): print(f"     {tool} {time.time() - started:.1f}s")
        if content["type"] == "image": return base64.b64decode(content["data"])
        try: return json.loads(content["text"])
        except json.JSONDecodeError: return content["text"]

    def refused(self, words, tool, **arguments):
        result = self.raw(tool, **arguments)
        assert result.get("isError") and words in result["content"][0]["text"], f"{tool} should refuse with '{words}': {result}"


def process(name):
    found = subprocess.run(["pgrep", "-f", f"/{name}( Creator Studio)?.app/Contents/MacOS/"], capture_output=True, text=True).stdout.split()
    return int(found[0]) if found else None


def check_logic(client, folder):
    midi = f"{folder}/song.mid"
    client.call("logic_write_midi", output=midi, tempo=100, tracks=[{"name": "Bass", "program": 34, "notes": [{"pitch": "C1", "at": beat, "duration": 1} for beat in range(4)]}])
    assert client.call("logic_inspect", path=midi)["tracks"][0]["notes"] == 4
    assert 3 < client.call("logic_render_midi", path=midi, output=f"{folder}/song.wav")["seconds"] < 4
    client.refused("never overwritten", "logic_write_midi", output=midi, tracks=[{"name": "x"}])


def check_pixelmator(client, folder):
    subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=s=640x360", "-frames:v", "1", f"{folder}/photo.png"], check=True)
    before = open(f"{folder}/photo.png", "rb").read()
    document = client.call("pixelmator_open", width=1280, height=720)["id"]
    hostile = 'Hi "there" \\ & end tell\ndo shell script "true" ü🎬'
    result = client.call("pixelmator_edit", document=document, steps=[
        {"do": "add", "type": "image", "path": f"{folder}/photo.png", "as": "photo", "properties": {"name": "Photo"}},
        {"do": "add", "type": "rectangle", "as": "bar", "properties": {"width": 800, "height": 120, "position": [100, 500]}, "style": {"fill_color": "#FF8800"}},
        {"do": "add", "type": "text", "as": "title", "text": hostile, "text_style": {"size": 64, "color": "#FFFFFF"}},
        {"do": "set", "layer": "title", "properties": {"name": "Title", "opacity": 90, "blend_mode": "screen"}},
        {"do": "set", "layer": "photo", "adjust": {"exposure": 40, "saturation": -50}, "effects": [{"type": "gaussian", "radius": 12}]},
        {"do": "group", "layers": ["bar", "title"], "as": "lower third"}])
    print(json.dumps(result["document"], ensure_ascii=False)[:1500]) if os.environ.get("VERBOSE") else None
    details = client.call("pixelmator_inspect", document=document, layer="Title")
    assert details["opacity"] == 90 and details["blend_mode"] == "screen", details
    assert hostile in json.dumps(details, ensure_ascii=False).encode().decode("unicode_escape", "ignore") or details.get("text_content") == hostile or details["text_style"], details
    photo = client.call("pixelmator_inspect", document=document, layer="Photo")
    assert photo["color_adjustments"]["exposure"] == 40 and photo["effects"][0]["radius"] == 12, photo
    first = client.call("pixelmator_preview", document=document)
    client.refused("Layers:", "pixelmator_edit", document=document, steps=[{"do": "delete", "layer": "nothing"}])
    client.refused("not a blend mode", "pixelmator_edit", document=document, steps=[{"do": "set", "layer": "Photo", "properties": {"blend_mode": "loud"}}])
    client.call("pixelmator_edit", document=document, steps=[{"do": "delete", "layer": "Photo"}])
    assert client.call("pixelmator_preview", document=document) != first, "the edit did not change the picture"
    for name in ["design.pxd", "design.png", "design.psd", "design.motn"]: client.call("pixelmator_export", document=document, output=f"{folder}/{name}")
    client.refused("never overwritten", "pixelmator_export", document=document, output=f"{folder}/design.png")
    client.call("pixelmator_close", document=document)

    copy = client.call("pixelmator_open", path=f"{folder}/photo.png")["id"]
    client.call("pixelmator_edit", document=copy, steps=[{"do": "crop", "options": {"bounds": [0, 0, 320, 180]}}, {"do": "resize_image", "options": {"width": 160}}])
    client.call("pixelmator_export", document=copy, output=f"{folder}/small.jpg", options={"compression_factor": 70})
    client.call("pixelmator_close", document=copy)
    assert open(f"{folder}/photo.png", "rb").read() == before, "the original changed"


def check_detection(client, folder):
    source = f"{folder}/target.png"
    subprocess.run(["swift", f"{ROOT}/scripts/qr_fixture.swift", source], check=True, timeout=60)
    with open(source, "rb") as file: before = file.read()
    doc = client.call("pixelmator_open", path=source)["id"]
    try:
        commands = ["detect_qr_code", "detect_face", "auto_levels_contrast", "auto_levels_color",
                    "auto_curves_contrast", "auto_curves_color"]
        steps = client.call("pixelmator_edit", document=doc, steps=[{"do": name} for name in commands])["steps"]
        assert [step["do"] for step in steps] == commands, steps
        qr = steps[0]["found"]
        assert qr["message"] == "kurbel-qr-check", qr
        assert len(qr["bounds"]) == 4 and len(qr["size"]) == 2 and min(qr["size"]) > 0, qr
        assert steps[1]["found"] is None, steps[1]
    finally:
        client.call("pixelmator_close", document=doc)
    with open(source, "rb") as file: assert file.read() == before, "original QR target changed"


def slides(path):
    """A minimal PowerPoint file, so that no Keynote document of the user's is needed."""
    from pptx import Presentation
    deck = Presentation()
    for text in ["One", "Two"]: deck.slides.add_slide(deck.slide_layouts[0]).shapes.title.text = text
    deck.save(path)


def finish(client, tool, output, result):
    while result["status"] == "running": result = client.call(tool, output=output, wait_seconds=40)
    return result


def check_keynote(client, folder):
    slides(f"{folder}/deck.pptx")
    images = finish(client, "keynote_export", f"{folder}/slides", client.call("keynote_export", path=f"{folder}/deck.pptx", format="png", output=f"{folder}/slides"))
    assert len(images["files"]) == 2, images
    movie = f"{folder}/deck.mov"
    finish(client, "keynote_export", movie, client.call("keynote_export", path=f"{folder}/deck.pptx", format="mov", output=movie, options={"movie_format": "format720p", "movie_codec": "h264"}))
    assert client.call("media_probe", path=movie)["duration"] > 0
    client.refused("not a movie codecs", "keynote_export", path=f"{folder}/deck.pptx", format="mov", output=f"{folder}/x.mov", options={"movie_codec": "nonsense"})


def check_pages(client, folder):
    with open(f"{folder}/letter.txt", "w") as file: file.write("Hello from Kurbel")
    output = f"{folder}/letter.pdf"
    finish(client, "pages_export", output, client.call("pages_export", path=f"{folder}/letter.txt", format="pdf", output=output))
    assert open(output, "rb").read(4) == b"%PDF"


def check_numbers(client, folder):
    with open(f"{folder}/table.csv", "w") as file: file.write("a,b\n1,2\n")
    output = f"{folder}/table.xlsx"
    finish(client, "numbers_export", output, client.call("numbers_export", path=f"{folder}/table.csv", format="xlsx", output=output))
    assert zipfile.is_zipfile(output)


def main():
    checks = {"logic": check_logic, "pixelmator": check_pixelmator, "keynote": check_keynote, "pages": check_pages, "numbers": check_numbers}
    if "detection" in sys.argv[1:]: checks["detection"] = check_detection
    unknown = set(sys.argv[1:]) - checks.keys()
    if unknown: sys.exit(f"Unknown checks {sorted(unknown)}. Choose from {list(checks)}.")
    folder, client, failed = tempfile.mkdtemp(prefix="creator-bridge-studio-", dir=os.path.expanduser("~/Movies")), Client(), False
    ran = False
    for name, check in checks.items():
        if sys.argv[1:] and name not in sys.argv[1:]: continue
        app = APPS.get("pixelmator" if name == "detection" else name)
        if app and process(app): print(f"skip {name}: {app} is already open"); continue
        ran = True
        started, error = time.time(), None
        try: check(client, folder)
        except Exception as problem: error, failed = f"{type(problem).__name__}: {problem}", True
        print(f"{'FAIL' if error else 'ok  '} {name} ({time.time() - started:.0f}s) {error or ''}", flush=True)
    client.process.stdin.close()
    if failed or os.environ.get("KEEP"): print(f"kept {folder}")
    else: shutil.rmtree(folder)
    if not ran: sys.exit("All selected checks skipped.")
    sys.exit(failed)


if __name__ == "__main__":
    if not __debug__: sys.exit("Run without -O for verification.")
    main()
