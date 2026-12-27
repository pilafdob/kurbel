"""Drives the built server over MCP against the real apps. Everything it creates lives in one new folder,
which is deleted when all checks pass and kept for inspection when one fails."""
import base64, itertools, json, os, shutil, subprocess, sys, tempfile, threading, time
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from fractions import Fraction

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


class Client:
    def __init__(self):
        binary = os.environ.get("KURBEL_CHECK_BINARY", f"{ROOT}/.build/debug/creator-bridge")
        self.process = subprocess.Popen([binary, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.ids, self.waiting, self.lock = itertools.count(1), {}, threading.Lock()
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.process.stdout:
            message = json.loads(line)
            pending = self.waiting.pop(message.get("id"), None)
            if pending is None: continue
            event, box = pending
            box.append(message); event.set()

    def request(self, method, params=None):
        event, box = threading.Event(), []
        with self.lock:
            number = next(self.ids)
            self.waiting[number] = (event, box)
            self.process.stdin.write(json.dumps({"jsonrpc": "2.0", "id": number, "method": method, "params": params or {}}) + "\n")
            self.process.stdin.flush()
        assert event.wait(150), f"no reply to {method} {params}"
        return box[0]["result"]

    def raw(self, tool, **arguments):
        return self.request("tools/call", {"name": tool, "arguments": arguments})

    def call(self, tool, **arguments):
        result = self.raw(tool, **arguments)
        assert not result.get("isError"), f"{tool}: {result['content'][0]['text']}"
        return json.loads(result["content"][0]["text"])


def seconds(value):
    return float(Fraction(value.rstrip("s")))


def ffmpeg(*arguments):
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", *arguments], check=True)


def check_final_cut(client, folder):
    tone = ["-f", "lavfi", "-i", "sine=440:d=6"]
    encode = ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p"]
    ffmpeg("-f", "lavfi", "-i", "testsrc2=s=1920x1080:r=30:d=6", *tone, *encode, "-shortest", "-timecode", "01:00:00:00", f"{folder}/camera & co.mov")
    ffmpeg("-f", "lavfi", "-i", "smptebars=s=1280x720:r=25:d=4", *encode, f"{folder}/pal.mp4")
    ffmpeg("-f", "lavfi", "-i", "mandelbrot=s=1600x1200", "-frames:v", "1", f"{folder}/still.png")
    ffmpeg(*tone, f"{folder}/music.wav")
    assert client.call("media_probe", path=f"{folder}/camera & co.mov")["start_timecode_seconds"] == 3600, "timecode not read"

    built = client.call("fcp_build_timeline", name="Check <1>", output=f"{folder}/cut.fcpxml", library=f"{folder}/Check.fcpbundle",
                        clips=[{"path": f"{folder}/camera & co.mov", "in": 1, "duration": 3, "volume_db": -6},
                               {"path": f"{folder}/still.png", "duration": 2}, {"path": f"{folder}/pal.mp4", "in": 1, "duration": 2}],
                        titles=[{"text": "Hello & welcome", "at": 0.5, "duration": 2, "color": "#FF8800"}, {"text": "On the still", "at": 3.5, "duration": 1}],
                        audio=[{"path": f"{folder}/music.wav", "volume_db": -18}])
    assert not built["import"]["warnings"], built["import"]

    # Two calls at once on one library must queue rather than collide.
    with ThreadPoolExecutor() as pool:
        export = pool.submit(client.call, "fcp_library_export", path=built["library"], output=f"{folder}/back.fcpxml")
        look = pool.submit(client.call, "fcp_library_inspect", path=built["library"])
        export.result(); look.result()
    spine = ET.parse(f"{folder}/back.fcpxml").getroot().find(".//spine")
    got = [(item.tag, seconds(item.get("offset")), seconds(item.get("duration"))) for item in spine]
    assert got == [("asset-clip", 0, 3), ("video", 3, 2), ("asset-clip", 5, 2)], got
    assert seconds(spine[0].get("start")) == 3601, spine[0].attrib
    titles = ["".join(run.text for run in title.iter("text-style") if run.text) for title in spine.iter("title")]
    assert titles == ["Hello & welcome", "On the still"], titles

    # A failed import must say why and must not touch the existing file.
    refused = client.raw("fcp_build_timeline", name="x", output=f"{folder}/cut.fcpxml", clips=[{"path": f"{folder}/pal.mp4"}])
    assert refused["isError"] and "never overwritten" in refused["content"][0]["text"], refused


def lines(result):
    """The lines of a timeline summary, after the report that comes with it."""
    assert not result.get("isError"), result["content"][0]["text"]
    return [json.loads(line) for line in result["content"][-1]["text"].split("\n")]


BLUR = ".../Effects.localized/Blur.localized/Gaussian.localized/Gaussian.moef"
BLUR_TRANSITION = ".../Transitions.localized/Blurs.localized/Gaussian.localized/Gaussian.motr"


def rich_timeline(client, folder, name, extra_titles=()):
    """Builds a timeline with everything the tools offer, in a library of its own. Every second of the footage has its
    own shade of gray, so a frame tells which second it is."""
    path = lambda file: f"{folder}/{name}-{file}"
    for file, base in [("one.mov", 30), ("two.mov", 220)]:
        step = 15 if base < 100 else -15
        ffmpeg("-f", "lavfi", "-i", f"color=black:s=160x90:r=30:d=12,geq=lum='{base}+{step}*floor(T)':cb=128:cr=128,scale=1280:720", "-f", "lavfi", "-i", "sine=440:d=12",
               "-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-ac", "2", "-shortest", "-timecode", "01:00:00:00", path(file))
    ffmpeg("-f", "lavfi", "-i", "sine=220:d=20", path("bed.wav"))
    template = client.raw("fcp_effects", query="lower thirds gradient edge", kind="title")["content"][0]["text"].split("\n")[0].split(" | ")[-1]
    built = client.raw("fcp_build_timeline", name=name, output=path("built.fcpxml"), library=path("Built.fcpbundle"),
        clips=[{"path": path("one.mov"), "in": 2, "duration": 4, "fade_in": 0.5, "volume_db": -3, "effects": [{"effect": "Color Adjustments", "parameters": {"Exposure": 20, "Saturation": -30}}, {"effect": BLUR, "parameters": {"Amount": 0.2}}]},
               {"path": path("two.mov"), "in": 3, "duration": 4, "speed": 2, "audio_role": "Voice.Anna", "effects": [{"effect": "Cathedral"}]},
               {"path": path("one.mov"), "in": 6, "duration": 3, "keyframes": {"scale": [{"at": 0, "value": 1}, {"at": 2, "value": 1.5, "ease": "easeOut"}], "opacity": [{"at": 2, "value": 1}, {"at": 3, "value": 0}]}}],
        titles=[{"text": ["Anna Example", "Director"], "at": 1, "duration": 2, "template_uid": template}, {"text": "The end", "at": 7, "duration": 1.5, "fade_in": 0.5}, *extra_titles],
        connected=[{"path": path("two.mov"), "at": 1, "duration": 2, "scale": 0.3, "position": [30, 25], "muted": True, "crop": {"left": 10, "right": 10}}],
        audio=[{"path": path("bed.wav"), "volume_db": -20, "fade_out": 2}], captions=[{"text": "Hello there", "at": 0.5, "duration": 1}],
        transitions=[{"after_clip": 0, "duration": 1}, {"after_clip": 1, "effect": BLUR_TRANSITION, "duration": 0.5}],
        markers=[{"at": 2, "text": "Start", "kind": "chapter"}, {"at": 5, "text": "Check this", "kind": "to-do"}])
    wanted, report = lines(built), json.loads(built["content"][0]["text"])
    assert not report["import"]["warnings"], report
    return path, wanted


def stored(client, library): return lines(client.raw("fcp_timeline_read", path=library))


def same(wanted, got):
    # Final Cut Pro drops the subrole from the clip and keeps it on the channels, and orders some fields its own way.
    def clean(rows):
        rows = sorted(rows, key=lambda row: (row.get("at", -1), row.get("lane", 0), row["duration"], row.get("kind", "")))
        # A library also lists effect values that nobody set, and the font that a template brings.
        for row in rows:
            if "effects" in row: row["effects"] = [name.split(" (")[0] for name in row["effects"]]
        return [{key: value for key, value in row.items() if key not in ("audio_role", "event", "id", "font", "size")} for row in rows]
    for ours, theirs in zip(clean(wanted), clean(got), strict=True): assert ours == theirs, f"asked for {ours}, stored {theirs}"


def shade(client, path, at, x=0.03, y=0.05):
    """The gray value at a point of a frame, given in fractions from the top left."""
    result = client.raw("preview_frames", path=path, times=[at])
    assert not result.get("isError"), result
    image = base64.b64decode(next(block for block in result["content"] if block["type"] == "image")["data"])
    return subprocess.run(["ffmpeg", "-loglevel", "error", "-i", "-", "-vf", f"crop=8:8:iw*{x}:ih*{y},scale=1:1", "-f", "rawvideo", "-pix_fmt", "gray", "-"], input=image, capture_output=True, check=True).stdout[0]


def check_building(client, folder):
    """Final Cut Pro stores what was asked for, and a draft of the stored timeline shows the right moments of the footage."""
    source = client.call("motion_templates", query="graphic text block moti", limit=1)[0]["path"]
    text = find(client.call("motion_inspect", path=source)["objects"], lambda item: item["kind"] == "Text")
    name = os.path.basename(folder)
    installed = client.call("motion_edit", path=source, install=name, edits=[{"object": text["id"], "parameter": "Properties/Transform/Position/X", "value": 12, "publish": "Shift"}])
    try:
        path, wanted = rich_timeline(client, folder, "build", [{"text": "Mine", "at": 8.6, "duration": 0.3, "template_uid": installed["uid"], "parameters": {"Shift": 55}}])
        got = stored(client, path("Built.fcpbundle"))
        same(wanted, got)
        client.call("fcp_library_export", path=path("Built.fcpbundle"), output=path("back.fcpxml"))
        with open(path("back.fcpxml")) as file: assert 'value="55 0"' in file.read(), "the published parameter did not arrive"
    finally:
        shutil.rmtree(os.path.dirname(installed["output"]))
        category = os.path.dirname(os.path.dirname(installed["output"]))
        if not os.listdir(category): os.rmdir(category)

    # Clip by clip: the draft at a moment must look like the source file at the second that the stored timeline names.
    library, story = path("Built.fcpbundle"), [row for row in got if row.get("kind") == "clip" and "lane" not in row]
    for row, at in zip(story, [0.8, 5.2, 7.2], strict=True):
        second = row["in"] + (at - row["at"]) * row.get("speed", 1)
        drawn, file = shade(client, library, at), shade(client, f"{folder}/build-{row['file'].split('-')[-1]}", second)
        assert abs(drawn - file) <= 3, f"at {at} s the draft shows gray {drawn}, the source at {second} s is {file}"
    inset = shade(client, library, 1.6, x=0.5 + 0.30 * 9 / 16, y=0.25)
    assert abs(inset - shade(client, path("two.mov"), 0.6)) <= 3, "the inset is not where it should be"


def check_editing(client, folder):
    """Edits made from a library arrive in a new library exactly as the tool reported them."""
    path, wanted = rich_timeline(client, folder, "edit")
    got = stored(client, path("Built.fcpbundle"))
    clips = [row for row in got if row.get("kind") == "clip" and "lane" not in row]
    title = next(row for row in got if row.get("text") == "The end")
    edited = client.raw("fcp_timeline_edit", path=path("Built.fcpbundle"), output=path("edited.fcpxml"), library=path("Edited.fcpbundle"), name="Second cut", edits=[
        {"do": "move", "clip": clips[2]["id"], "before": clips[0]["id"]},
        {"do": "trim", "clip": clips[1]["id"], "in": 4, "duration": 1.5},
        {"do": "change", "clip": title["id"], "text": "Fin", "color": "#FFCC00"},
        {"do": "insert", "after": clips[0]["id"], "path": path("one.mov"), "in": 1, "duration": 2, "new_id": "new"},
        {"do": "split", "at": 4, "new_id": "tail"},
        {"do": "transition", "before": "new", "effect": "Cross Dissolve", "duration": 0.5},
        {"do": "connect", "at": 6, "path": path("two.mov"), "in": 1, "duration": 1, "sound_only": True},
        {"do": "marker", "at": 1, "text": "New"},
        {"do": "compound", "clips": [clips[1]["id"]], "name": "Nested"},
    ])
    wanted = lines(edited)
    report = json.loads(edited["content"][0]["text"])
    assert not report["import"]["warnings"], report
    assert [note for note in report["notes"] if "transition" in note], report
    same(wanted, stored(client, path("Edited.fcpbundle")))

    refused = client.raw("fcp_timeline_edit", path=path("Built.fcpbundle"), output=path("no.fcpxml"), edits=[{"do": "trim", "clip": clips[0]["id"], "duration": 60}])
    assert refused["isError"] and "footage" in refused["content"][0]["text"] and not os.path.exists(path("no.fcpxml")), refused


def find(objects, test):
    for item in objects:
        if test(item): return item
        found = find(item.get("children", []), test)
        if found: return found


def frames(client, folder, name, path, at):
    result = client.raw("preview_frames", path=path, times=[at])
    assert not result.get("isError"), result
    data = base64.b64decode(result["content"][1]["data"])
    with open(f"{folder}/{name}.jpg", "wb") as file: file.write(data)
    return data


def check_motion(client, folder, query, label):
    source = client.call("motion_templates", query=query, limit=1)[0]["path"]
    title = find(client.call("motion_inspect", path=source)["objects"], lambda item: (item.get("text") or "").strip())
    assert title, f"no text in {source}"
    colors = client.call("motion_inspect", path=source, object=title["id"])["parameters"]
    assert colors, "no parameters"

    def version(name, edits):
        client.call("motion_edit", path=source, output=f"{folder}/{label}-{name}.motn", edits=edits)
        job = client.call("render", path=f"{folder}/{label}-{name}.motn", output=f"{folder}/{label} {name}.mov", **{"from": 2, "to": 4})
        assert job["status"] == "Successful", job
        length = client.call("media_probe", path=job["output"])["duration"]
        assert 1.9 < length < 2.2, f"asked for 2 s, got {length}"
        return frames(client, folder, f"{label}-{name}", job["output"], 1)

    plain = version("plain", [])
    assert plain != version("edited", [{"object": title["id"], "text": "Made by Claude"}]), "the edit did not change the picture"


def check_motion_media(client, folder):
    """A red picture fills the frame from a drop zone, leaves it on keyframes, and its copy comes back later."""
    ffmpeg("-f", "lavfi", "-i", "color=red:s=1200x900", "-frames:v", "1", f"{folder}/red.png")
    source = client.call("motion_templates", query="bumper opener stacked moti", limit=1)[0]["path"]
    zone = find(client.call("motion_inspect", path=source)["objects"], lambda item: item["name"].strip() == "Drop Zone 5")["id"]
    edits = [{"object": zone, "media": f"{folder}/red.png"}, {"object": zone, "duplicate": "Later"}]
    later = client.call("motion_edit", path=source, output=f"{folder}/zone-1.motn", edits=edits)["copies"][0]["id"]
    client.call("motion_edit", path=f"{folder}/zone-1.motn", output=f"{folder}/zone-2.motn", edits=[{"object": later, "start": 1.6, "end": 2.5},
        {"object": zone, "parameter": "Properties/Transform/Position/X", "keyframes": [{"at": 0.5, "value": 0}, {"at": 1, "value": 4000}]}])
    job = client.call("render", path=f"{folder}/zone-2.motn", output=f"{folder}/zone.mov", **{"from": 0, "to": 2})
    assert job["status"] == "Successful", job

    def red(at):
        pixel = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", f"{folder}/zone.mov", "-ss", str(at), "-frames:v", "1", "-vf", "crop=8:8,scale=1:1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
        return pixel[0] > 180 and pixel[1] < 60
    assert [red(at) for at in (0.25, 1.3, 1.8)] == [True, False, True], [red(at) for at in (0.25, 1.3, 1.8)]


def check_motion_both(client, folder):
    """Renders take turns, so these run in order."""
    check_motion(client, folder, "pulse-lower third motn", "project")
    check_motion(client, folder, "graphic text block moti", "title")
    check_motion_media(client, folder)


def check_presets(client, folder):
    """Every preset must start, keep the size of an upright project, and use its codec. Renders take turns."""
    source = f"{ROOT}/front/pictures/directions/sun/sun.motn"
    codecs = {"h264": "h264", "prores422": "apcn", "prores422hq": "apch", "prores4444": "ap4h", "proresproxy": "apco"}
    for preset, codec in codecs.items():
        job = client.call("render", path=source, output=f"{folder}/{preset}.mov", preset=preset, **{"from": 0, "to": 1})
        assert job["status"] == "Successful", (preset, job)
        found = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v", "-show_entries", "stream=codec_name,codec_tag_string,width,height", "-of", "csv=p=0", job["output"]],
                               capture_output=True, text=True).stdout.strip().split(",")
        assert codec in found[:2] and found[2:4] == ["1080", "1350"], (preset, found)


def check_convert(client, folder):
    """Converting a movie keeps its size and its sound."""
    ffmpeg("-f", "lavfi", "-i", "testsrc2=s=1920x1080:r=30:d=2", "-f", "lavfi", "-i", "sine=440:d=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-shortest", f"{folder}/sound.mov")
    for preset in ("h264", "prores422"):
        job = client.call("render", path=f"{folder}/sound.mov", output=f"{folder}/sound {preset}.mov", preset=preset)
        assert job["status"] == "Successful", (preset, job)
        info = client.call("media_probe", path=job["output"])
        assert (info["width"], info["height"]) == (1920, 1080) and info.get("audio_channels"), (preset, info)


def main():
    checks = {
        "final cut": lambda: check_final_cut(client, folder),
        "building": lambda: check_building(client, folder),
        "editing": lambda: check_editing(client, folder),
        "motion": lambda: check_motion_both(client, folder),
        "presets": lambda: (check_presets(client, folder), check_convert(client, folder)),
    }
    aliases = {"final": "final cut", "cut": "final cut", "fcp": "final cut"}
    names = {aliases.get(arg, arg) for arg in sys.argv[1:]}
    unknown = names - checks.keys()
    if unknown: sys.exit(f"Unknown checks {sorted(unknown)}. Choose {', '.join(checks)}.")
    chosen = {name: check for name, check in checks.items() if not names or name in names}
    folder = tempfile.mkdtemp(prefix="creator-bridge-check-", dir=os.path.expanduser("~/Movies"))
    client = Client()
    assert client.request("initialize", {"protocolVersion": "2025-06-18"})["serverInfo"]["name"] == "kurbel"

    def timed(item):
        started = time.time()
        try: item[1](); error = None
        except Exception as problem: error = f"{type(problem).__name__}: {problem}"
        print(f"{'FAIL' if error else 'ok  '} {item[0]} ({time.time() - started:.0f}s) {error or ''}", flush=True)
        return error

    with ThreadPoolExecutor() as pool: failed = [error for error in pool.map(timed, chosen.items()) if error]
    client.process.stdin.close()
    assert client.process.wait(10) == 0, "server did not stop cleanly"
    if failed or os.environ.get("KEEP"): print(f"kept {folder}")
    else: shutil.rmtree(folder)
    sys.exit(bool(failed))


if __name__ == "__main__":
    main()
