"""Disposable MediaProbe instance. Only the project's generated WAV and APK."""
import json, os, pathlib, subprocess, time, uuid, wave
root = pathlib.Path(__file__).resolve().parent.parent
apk = root / ".build/media/MediaProbe.apk"
instance = "pn-" + uuid.uuid4().hex[:24]
args = ["android", "--no-metrics", "apksim", "--"]
env = dict(os.environ, ANDROID_CLI_APKSIM="1")
def control(*command):
    return subprocess.run(args+["ctl",instance,*command],env=env,capture_output=True,timeout=8,text=True).stdout
def nodes(tree):
    if isinstance(tree,dict):
        yield tree
        for item in tree.values():
            yield from nodes(item)
    if isinstance(tree,list):
        for item in tree:
            yield from nodes(item)
def tree():
    return list(nodes(json.loads(control("dump-views"))))
def press(label):
    item = next(item for item in tree() if item.get("text")==label)
    x,y,w,h = item["bounds"]
    control("input","tap",str((x+w)//2),str((y+h)//2))
    time.sleep(2)
    print(label,next(item["text"] for item in tree() if item.get("class")=="android.widget.TextView"),flush=True)
restricted = ["--deny-permissions=CAMERA,RECORD_AUDIO,ACCESS_FINE_LOCATION,ACCESS_COARSE_LOCATION,BLUETOOTH_CONNECT,BLUETOOTH_SCAN,READ_CONTACTS"] if os.environ.get("PN_STANDARD")=="1" else ["--deny-permissions"]
with (root/".build/alarms-engine.log").open("w") as log:
    job = subprocess.Popen(args+[str(apk),"--instance",instance,"--profile","phone","--window","--fixed-size",*restricted,"--audio","null"],env=env,stdout=log,stderr=log)
    try:
        for _ in range(50):
            if job.poll() is not None:
                raise RuntimeError("Media probe exited")
            if control("ping").strip()=="pong":
                break
            time.sleep(.25)
        time.sleep(1)
        folder=pathlib.Path.home()/".apksim/run"/instance/"sdcard/Alarms"
        assert folder.resolve()==folder and folder.parent.is_dir()
        folder.mkdir(exist_ok=True)
        with (folder/"PN-test.wav").open("xb") as out, wave.open(out,"wb") as f:
            f.setparams((1,2,8000,0,"NONE",""))
            f.writeframes(bytes(16000))
        press("Alarms")
        press("Index")
        press("Alarms")
    finally:
        try:
            control("quit")
            job.wait(timeout=6)
        finally:
            if job.poll() is None:
                job.terminate()
                job.wait(timeout=5)
