"""Records Assets/open.png for the README: the page of `depview open`, at 2x.

vhs records terminals only, so this opens the real page in Google Chrome, without a window and
with an empty profile, chooses a package and takes a screenshot. Before running it:
  - put depview 1.5.0 or later on your PATH
  - git clone --depth 1 https://github.com/videolan/vlc-ios.git ~/Developer/vlc-ios
Then, from the depview folder: python3 Assets/tapes/open.py
"""
import atexit, base64, itertools, json, os, pathlib, shutil, subprocess, tempfile, time

CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
PROJECT = pathlib.Path.home() / "Developer/vlc-ios"
PACKAGE = "GTMSessionFetcher"
WIDTH, HEIGHT = 1640, 1000

folder = tempfile.mkdtemp()
atexit.register(shutil.rmtree, folder, ignore_errors=True)
page = pathlib.Path(folder) / "graph.html"
subprocess.run(["depview", "open", str(PROJECT), "--output", str(page)], check=True)

# Chrome reads commands from its file 3 and answers on its file 4, each ending in a zero byte.
commands_in, commands = os.pipe()
answers, answers_out = os.pipe()
chrome = subprocess.Popen(
    ["/bin/sh", "-c", f'exec "$0" "$@" 3<&{commands_in} 4>&{answers_out}', CHROME,
     "--headless=new", "--remote-debugging-pipe", f"--user-data-dir={folder}/profile",
     "--no-first-run", "--hide-scrollbars", "about:blank"],
    pass_fds=(commands_in, answers_out), stderr=subprocess.DEVNULL)
os.close(commands_in)
os.close(answers_out)
numbers, reader = itertools.count(1), os.fdopen(answers, "rb")

def ask(method, session=None, **parameters):
    number = next(numbers)
    message = {"id": number, "method": method, "params": parameters} | ({"sessionId": session} if session else {})
    os.write(commands, json.dumps(message).encode() + b"\0")
    while True:
        text = b""
        while (byte := reader.read(1)) != b"\0":
            if not byte:
                raise SystemExit("Chrome closed.")
            text += byte
        answer = json.loads(text)
        if answer.get("id") == number:
            if "error" in answer:
                raise SystemExit(f"{method}: {answer['error']}")
            return answer["result"]

try:
    target = ask("Target.createTarget", url=page.as_uri())["targetId"]
    session = ask("Target.attachToTarget", targetId=target, flatten=True)["sessionId"]
    ask("Emulation.setDeviceMetricsOverride", session, width=WIDTH, height=HEIGHT, deviceScaleFactor=2, mobile=False)
    ask("Emulation.setEmulatedMedia", session, features=[{"name": "prefers-color-scheme", "value": "dark"}])
    time.sleep(1)
    ask("Runtime.evaluate", session, expression=f"""
        const search = document.getElementById("search");
        search.value = {json.dumps(PACKAGE)};
        search.dispatchEvent(new Event("input"));
        document.querySelector("#results button").click();
        document.activeElement.blur();
        """)
    time.sleep(1)
    image = ask("Page.captureScreenshot", session, format="png")["data"]
    pathlib.Path("Assets/open.png").write_bytes(base64.b64decode(image))
finally:
    chrome.terminate()
    chrome.wait()
