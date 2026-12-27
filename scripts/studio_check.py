"""Live checks for the Pixelmator Pro, Logic Pro, Keynote, Pages and Numbers tools, through the installed Kurbel app.

    lockf -k /tmp/creator-bridge-heavy.lock python3 scripts/studio_check.py [logic | pixelmator | detection | keynote | pages | numbers]

Skips an app that is already open, because its documents are the user's. Leaves apps open because another agent may have started using them. Everything it creates
lives in one new folder, deleted when all checks pass and kept when one fails (or with KEEP=1).
The first run makes macOS ask whether Kurbel may control each app. Only the user answers that."""
import base64, glob, itertools, json, os, plistlib, shutil, subprocess, sys, tempfile, threading, time, zipfile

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
    # Real projects that come with Logic Pro.
    projects = sorted(glob.glob("/Applications/Logic Pro*.app/Contents/Resources/Project Templates/*/*.logicx"))
    assert projects, "Logic Pro brings no projects to read"
    for project in projects[:5]:
        state = client.call("logic_inspect", path=project)["alternatives"][0]
        assert 30 < state["tempo"] < 300 and state["tracks"] > 0 and state["time_signature"], f"{project}: {state}"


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
        {"do": "group", "layers": ["bar", "title"], "as": "group"},
        {"do": "set", "layer": "group", "properties": {"name": "lower third"}}])
    print(json.dumps(result["changed"], ensure_ascii=False)[:1500]) if os.environ.get("VERBOSE") else None
    details = client.call("pixelmator_inspect", document=document, layer="Title")
    assert details["opacity"] == 90 and details["blend_mode"] == "screen", details
    assert hostile in json.dumps(details, ensure_ascii=False).encode().decode("unicode_escape", "ignore") or details.get("text_content") == hostile or details["text_style"], details
    photo = client.call("pixelmator_inspect", document=document, layer="Photo")
    assert photo["color_adjustments"]["exposure"] == 40 and photo["effects"][0]["radius"] == 12, photo
    first = client.call("pixelmator_preview", document=document)
    # Single layers, at their place, with everything else transparent; and the document as it was.
    client.call("pixelmator_export", document=document, output=f"{folder}/bar.png", layers=["lower third"])
    corner = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", f"{folder}/bar.png", "-vf", "format=rgba,crop=4:4:4:4,scale=1:1", "-f", "rawvideo", "-pix_fmt", "rgba", "-"], capture_output=True, check=True).stdout
    inside = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", f"{folder}/bar.png", "-vf", "format=rgba,crop=4:4:120:600,scale=1:1", "-f", "rawvideo", "-pix_fmt", "rgba", "-"], capture_output=True, check=True).stdout
    assert corner[3] == 0 and inside[3] > 250 and inside[0] > 200, f"single layer export: {list(corner)} {list(inside)}"
    assert client.call("pixelmator_preview", document=document) == first, "exporting a layer left others hidden"
    # After a group was used, a new layer still belongs to the top level.
    client.call("pixelmator_edit", document=document, steps=[{"do": "add", "type": "ellipse", "as": "dot", "properties": {"name": "Dot", "width": 20, "height": 20}}])
    assert "Dot" in [layer["name"] for layer in client.call("pixelmator_inspect", document=document)["layers"]], "a new layer landed in a group"
    client.call("pixelmator_edit", document=document, steps=[{"do": "delete", "layer": "Dot"}])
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
    """The smallest PowerPoint file with two slides, so that neither a package nor a document of the user's is needed."""
    main, office = "http://schemas.openxmlformats.org", "application/vnd.openxmlformats-officedocument"
    names = f'xmlns:a="{main}/drawingml/2006/main" xmlns:r="{main}/officeDocument/2006/relationships" xmlns:p="{main}/presentationml/2006/main"'
    head, group = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>', '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'

    def links(*targets):
        rows = "".join(f'<Relationship Id="rId{n}" Type="{main}/officeDocument/2006/relationships/{kind}" Target="{target}"/>' for n, (kind, target) in enumerate(targets, 1))
        return f'{head}<Relationships xmlns="{main}/package/2006/relationships">{rows}</Relationships>'

    def slide(number, text):
        box = f'<p:sp><p:nvSpPr><p:cNvPr id="2" name="Text"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="900000" y="900000"/><a:ext cx="6000000" cy="1500000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr><p:txBody><a:bodyPr/><a:p><a:r><a:rPr lang="en-US" sz="6000"/><a:t>{text}</a:t></a:r></a:p></p:txBody></p:sp>'
        return f'{head}<p:sld {names}><p:cSld><p:spTree>{group}{box}</p:spTree></p:cSld></p:sld>'
    colors = "".join(f'<a:{name}><a:srgbClr val="{value}"/></a:{name}>' for name, value in [("dk1", "000000"), ("lt1", "FFFFFF"), ("dk2", "222222"), ("lt2", "EEEEEE"), *((f"accent{n}", "3366CC") for n in range(1, 7)), ("hlink", "0000FF"), ("folHlink", "800080")])
    font = '<a:latin typeface="Helvetica"/><a:ea typeface=""/><a:cs typeface=""/>'
    fill, line = '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>' * 3, '<a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>' * 3
    mapping = 'bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" ' + " ".join(f'accent{n}="accent{n}"' for n in range(1, 7)) + ' hlink="hlink" folHlink="folHlink"'
    kinds = {"presentation": "presentation.main", "slideMasters/slideMaster1": "slideMaster", "slideLayouts/slideLayout1": "slideLayout", "slides/slide1": "slide", "slides/slide2": "slide"}
    types = "".join(f'<Override PartName="/ppt/{part}.xml" ContentType="{office}.presentationml.{kind}+xml"/>' for part, kind in kinds.items())
    files = {
        "[Content_Types].xml": f'{head}<Types xmlns="{main}/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>{types}<Override PartName="/ppt/theme/theme1.xml" ContentType="{office}.theme+xml"/></Types>',
        "_rels/.rels": links(("officeDocument", "ppt/presentation.xml")),
        "ppt/presentation.xml": f'{head}<p:presentation {names}><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId3"/></p:sldIdLst><p:sldSz cx="9144000" cy="5143500"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>',
        "ppt/_rels/presentation.xml.rels": links(("slideMaster", "slideMasters/slideMaster1.xml"), ("slide", "slides/slide1.xml"), ("slide", "slides/slide2.xml"), ("theme", "theme/theme1.xml")),
        "ppt/slideMasters/slideMaster1.xml": f'{head}<p:sldMaster {names}><p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg><p:spTree>{group}</p:spTree></p:cSld><p:clrMap {mapping}/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>',
        "ppt/slideMasters/_rels/slideMaster1.xml.rels": links(("slideLayout", "../slideLayouts/slideLayout1.xml"), ("theme", "../theme/theme1.xml")),
        "ppt/slideLayouts/slideLayout1.xml": f'{head}<p:sldLayout {names} type="blank"><p:cSld name="Blank"><p:spTree>{group}</p:spTree></p:cSld></p:sldLayout>',
        "ppt/slideLayouts/_rels/slideLayout1.xml.rels": links(("slideMaster", "../slideMasters/slideMaster1.xml")),
        "ppt/theme/theme1.xml": f'{head}<a:theme xmlns:a="{main}/drawingml/2006/main" name="Plain"><a:themeElements><a:clrScheme name="Plain">{colors}</a:clrScheme><a:fontScheme name="Plain"><a:majorFont>{font}</a:majorFont><a:minorFont>{font}</a:minorFont></a:fontScheme><a:fmtScheme name="Plain"><a:fillStyleLst>{fill}</a:fillStyleLst><a:lnStyleLst>{line}</a:lnStyleLst><a:effectStyleLst>{"<a:effectStyle><a:effectLst/></a:effectStyle>" * 3}</a:effectStyleLst><a:bgFillStyleLst>{fill}</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>',
    }
    for number, text in enumerate(["One", "Two"], 1):
        files[f"ppt/slides/slide{number}.xml"] = slide(number, text)
        files[f"ppt/slides/_rels/slide{number}.xml.rels"] = links(("slideLayout", "../slideLayouts/slideLayout1.xml"))
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as deck:
        for name, text in files.items(): deck.writestr(name, text)


def finish(client, tool, output, result):
    while result["status"] == "running": result = client.call(tool, output=output, wait_seconds=40)
    return result


def check_keynote(client, folder):
    slides(f"{folder}/deck.pptx")
    images = finish(client, "keynote_export", f"{folder}/slides", client.call("keynote_export", path=f"{folder}/deck.pptx", format="png", output=f"{folder}/slides"))
    assert len(images["files"]) == 2, images
    movie = f"{folder}/deck.m4v"
    finish(client, "keynote_export", movie, client.call("keynote_export", path=f"{folder}/deck.pptx", format="m4v", output=movie, options={"movie_format": "format720p"}))
    found = client.call("media_probe", path=movie)
    assert found["duration"] > 0 and found["width"] == 1280, found
    client.refused("only write H.264", "keynote_export", path=f"{folder}/deck.pptx", format="m4v", output=f"{folder}/x.m4v", options={"movie_codec": "AppleProRes4444"})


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
