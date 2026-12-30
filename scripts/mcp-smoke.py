"""Local JSON-RPC client for scripts/mcp-smoke.sh and its dedicated fixture directory."""
import base64, json, os, pathlib, select, subprocess, sys, time
binary, directory = map(pathlib.Path,sys.argv[1:])
def marker(name):
    for _ in range(500):
        if (directory/name).exists(): return
        assert manager.poll() is None, ("manager quit",name)
        time.sleep(.1)
    raise RuntimeError(name)
def touch(name): (directory/name).touch()
class Client:
    def __init__(self):
        self.p=subprocess.Popen([binary/"DroidSimMCP"],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
        self.n=0
        assert self.rpc("initialize",protocolVersion="2025-11-25",capabilities={},clientInfo={"name":"local-smoke","version":"1"})["serverInfo"]["version"]=="0.5.13"
        self.rpc("notifications/initialized")
        tools=self.rpc("tools/list")["tools"]
        print("tools",len(tools),flush=True)
        assert len(tools)==27
        assert all(t["inputSchema"]["additionalProperties"] is False for t in tools)
    def rpc(self,method,**params):
        self.n+=1
        msg=dict(jsonrpc="2.0",method=method,params=params)
        if not method.startswith("notifications/"): msg["id"]=self.n
        self.p.stdin.write(json.dumps(msg).encode()+b"\n")
        self.p.stdin.flush()
        if "id" not in msg:return
        assert select.select([self.p.stdout],[],[],50)[0],method
        obj=json.loads(self.p.stdout.readline())
        assert obj["id"]==self.n and "error" not in obj,obj
        return obj["result"]
    def call(self,name,deny=False,**args):
        r=self.rpc("tools/call",name=name,arguments=args)
        item=r["content"][0]
        assert bool(r.get("isError"))==deny,(name,item.get("text","")[:300])
        if item["type"]=="image":
            img=base64.b64decode(item["data"],validate=True)
            assert img.startswith(b"\x89PNG")
            return img
        return item["text"]
    def data(self,name,**args):return json.loads(self.call(name,**args))
    def ready(self,key,phase="running"):
        for _ in range(120):
            s=self.data("instance_status",app=key)
            if s["phase"]==phase:return s
            if s["phase"]=="failed": raise RuntimeError(s)
            time.sleep(.2)
        raise RuntimeError((phase,s))
    def close(self):
        if not self.p.stdin.closed:self.p.stdin.close()
        self.p.wait(timeout=10)

manager=subprocess.Popen([binary/"Manager"])
c=None
try:
    marker("pending")
    abandoned=Client()
    assert not abandoned.data("agent_connect")["approved"]
    abandoned.close()
    marker("ready0")
    print("PASS abandoned pairing rearmed",flush=True)
    c=Client()
    assert not c.data("agent_connect")["approved"]
    c.call("apps_list",deny=True)
    touch("approve0")
    marker("granted0")
    other=Client()
    started=time.monotonic()
    other.call("agent_connect",deny=True)
    assert time.monotonic()-started < 5
    other.close()
    old,=[a["app"] for a in c.data("apps_list")]
    c.call("app_inspect",app="apk2",deny=True)
    c.call("instance_launch",app=old,profile="phone",deny=True)
    c.call("device_screenshot",app=old,deny=True)
    c.call("apps_list",deny=True,path="/")
    c.call("compatibility_rate",app=old,rating="partial",text="Test",deny=True)
    touch("revoke")
    marker("revoked")
    print("PASS read-only, second client rejected, scope, invalid argument, renewal and expiry",flush=True)
    marker("ready1")
    assert not c.data("agent_connect")["approved"]
    c.call("apps_list",deny=True)
    print("PASS stale connection paired on first call with fresh consent",flush=True)
    touch("approve1")
    marker("granted1")
    granted=[a["app"] for a in c.data("apps_list")]
    assert old not in granted
    c.call("app_inspect",app=old,deny=True)
    assert len(granted)==100 and len(set(granted))==100
    assert c.data("agent_connect")["maxActive"]==2
    counter,host,negative,media,fifth=granted[:5]
    assert c.data("app_inspect",app=granted[-1])["package"]=="dev.pn.counter"
    print("PASS 100 approved targets and on-demand inspection",flush=True)
    assert "foldable" in c.data("profiles_list")
    assert c.data("dependencies_status")
    assert c.data("app_inspect",app=host)["package"]=="dev.pn.hostprobe"
    assert "<manifest" in c.call("app_manifest",app=host)
    assert len(c.data("app_permissions",app=host))==2
    assert c.data("app_libraries",app=host,page=0)==[]
    assert "<manifest" in c.data("app_manifest",app=host,page=0)["xml"]
    c.call("instance_launch",app=counter,profile="../test",deny=True)
    c.call("instance_launch",app=counter,profile="foldable")
    c.call("instance_launch",app=host,profile="phone-small")
    c.ready(counter); c.ready(host)
    assert len(c.data("instance_list"))==2
    assert "limit" in c.call("instance_launch",app=fifth,profile="phone",deny=True).lower()
    assert c.data("instance_probe",app=host)["windows"]>0
    c.call("device_tap",app=host,x=15000,y=20,deny=True)
    c.call("device_tap",app=host,x=200,y=260)
    c.call("device_text",app=host,text="PN-Тест")
    time.sleep(.6)
    view=c.call("device_view_tree",app=host)
    (directory/"host.json").write_text(view)
    json.loads(view)
    (directory/"host.png").write_bytes(c.call("device_screenshot",app=host))
    assert "PN-Тест" in view
    print("PASS text confirmed by Android view tree",flush=True)
    c.call("device_swipe",app=counter,x=100,y=500,x2=100,y2=250)
    c.call("instance_rotate",app=host)
    assert c.data("instance_resize",app=counter,width=1600)["width"]==1600
    c.call("instance_restart",app=counter)
    c.ready(counter)
    for i in range(20):
        if "PNCounter: starts=2" in c.call("logs_read",app=counter): break
        time.sleep(.3)
    else: raise RuntimeError("Counter restart missing")
    assert c.data("attempts_list",app=counter)[0]==c.call("crash_report",app=counter)
    c.call("device_back",app=host)
    c.call("instance_stop",app=counter)
    c.ready(counter,"stopped")
    c.call("compatibility_rate",app=counter,rating="works",text="Counter restarted and UI responded")
    c.call("compatibility_rate",app=counter,rating="fails",text="Overwrite",deny=True)
    c.call("instance_stop",app=host)
    c.ready(host,"stopped")
    c.call("instance_launch",app=fifth,profile="phone")
    c.ready(fifth)
    c.call("instance_restart",app=host)
    c.ready(host)
    assert "limit" in c.call("instance_restart",app=counter,deny=True).lower()
    c.call("instance_stop",app=host)
    c.ready(host,"stopped")
    c.call("instance_stop",app=fifth)
    c.ready(fifth,"stopped")
    print("PASS two active slots, fifth selected APK after stop",flush=True)
    c.call("instance_launch",app=negative,profile="phone")
    assert c.ready(negative,"failed")["issue"]=="noEntry"
    assert "noEntry" in c.call("crash_report",app=negative)
    early=c.call("logs_read",app=negative)
    assert "[launch]" in early and len(early.split("[logcat]")[0])>25
    print("PASS control, restart, logcat and negative fixture",flush=True)
    c.call("instance_launch",app=media,profile="phone-small")
    c.ready(media)
    tree=c.call("device_view_tree",app=media)
    (directory/"media.json").write_text(tree)
    (directory/"media.png").write_bytes(c.call("device_screenshot",app=media))
    def nodes(obj):
        if isinstance(obj,dict):
            if "text" in obj: yield obj
            for value in obj.values(): yield from nodes(value)
        if isinstance(obj,list):
            for value in obj: yield from nodes(value)
    def media_press(label,wait):
        tree=json.loads(c.call("device_view_tree",app=media))
        button=next(el for el in nodes(tree) if el["text"]==label)
        x,y,X,Y=button["bounds"]
        c.call("device_tap",app=media,x=(x+X)//2,y=(y+Y)//2)
        time.sleep(wait)
        after=c.data("instance_status",app=media)
        print(label,after,flush=True)
        if after["phase"]!="running":return ""
        view=c.call("device_view_tree",app=media)
        value=next(el["text"] for el in nodes(json.loads(view)) if el["class"]=="android.widget.TextView")
        print("Media result",label,value,flush=True)
        return value
    import wave
    (directory/"Alarms").mkdir()
    with wave.open(str(directory/"Alarms"/"PN-test.wav"),"wb") as wavefile:
        wavefile.setparams((1,2,8000,0,"NONE",""))
        wavefile.writeframes(bytes(16000))
    touch("media")
    marker("transferred")
    try:
        print("Alarms probe",media_press("Alarms",1),flush=True)
        assert media_press("Audio",1)=="AudioTrack written=192000"
        assert media_press("Video",1).startswith(("Video error=", "Video prepared=", "Video info=", "Video complete","Video position="))
        assert media_press("Audio",5)=="AudioTrack played=192000"
        assert media_press("WebView",2).startswith("WebView finished=")
        assert media_press("Stop",1)=="Stop"
    finally:
        print("Media state",c.data("instance_status",app=media),flush=True)
        print("Media trace",*[l[:180] for l in c.call("logs_read",app=media).splitlines() if "PNMedia" in l or "ANR in" in l],sep="\n",flush=True)
    c.call("instance_launch",app=counter,profile="phone")
    c.ready(counter)
    touch("edit")
    marker("edited")
    updated=c.data("apps_list")
    assert len(updated)==2 and counter in {a["app"] for a in updated}
    new_host=next(a["app"] for a in updated if a["package"]=="dev.pn.hostprobe")
    assert new_host not in granted
    assert c.data("instance_status",app=counter)["phase"]=="running"
    assert len(c.data("attempts_list",app=counter))==2
    c.call("instance_launch",app=host,profile="phone",deny=True)
    c.call("logs_read",app=media,deny=True)
    print("PASS atomic edits, retained instance, retired keys rejected",flush=True)
    touch("conditions")
    marker("batch")
    fresh,=[a["app"] for a in c.data("apps_list")]
    assert fresh not in granted+[new_host]
    assert c.data("batch_status")["active"]
    c.call("device_tap",app=fresh,x=5,y=5,deny=True)
    marker("completed")
    r=c.data("batch_status")
    print("Batch",r,flush=True)
    assert len(r["results"])==3 and all("UI window" in s for s in r["results"])
    assert len(c.data("attempts_list",app=fresh))==3
    assert c.data("instance_status",app=fresh)["mode"]=="software"
    c.call("logs_read",app=fresh,deny=True)
    c.call("instance_status",app=counter,deny=True)
    touch("cancel")
    marker("cancelled")
    assert not c.data("batch_status")["active"]
    print("PASS settings, UI probe, 3 runs, logs denied and batch cancellation",flush=True)
    c.call("instance_launch",app=fresh,profile="phone")
    c.ready(fresh)
    c.close()
    marker("done")
    print("PASS active disconnect cleaned grant and preserved source",flush=True)
    assert manager.wait(timeout=20)==0
    print("PASS agent end-to-end",directory)
finally:
    if c and c.p.poll() is None:c.close()
    if manager.poll() is None:
        try: manager.wait(timeout=12)
        except subprocess.TimeoutExpired:manager.terminate()
