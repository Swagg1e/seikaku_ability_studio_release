"""Validate multi-image transport and checks with a local fake app-server."""
import base64, json, sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import ability, engine

def frame(i):
    return base64.b64encode(b"\x89PNG\r\n\x1a\n"+bytes([i])).decode()
frames=list(map(frame,range(4)))
for n in range(1,5):
    assert engine.checked_images(dict(ability=True,images=frames[:n]))==frames[:n]
assert engine.checked_images(dict(png=frames[0]))==frames[0]
for bad in (dict(images=frames),dict(ability=True,images=frames,png=frames[0]),
            dict(ability=True,images=frames,reading={}),
            *(dict(ability=True,images=x) for x in (None,[],[None],["bad"],["YWJj"],[frames[0],123],
                frames[:1]*5,frames[0],["A"*(3*1024*1024+4)]*4))):
    try:engine.checked_images(bad)
    except ValueError:pass
    else:raise AssertionError("invalid group accepted")

s=object.__new__(engine.Session)
s.catalog=[dict(model=k,inputModalities=["image"],supportedReasoningEfforts=[dict(reasoningEffort=e) for e in ("low","high")])
           for k in engine.MODELS.values()]
s.thread=s.preferred=None
s.wd="/tmp"
requests=[]
incomplete=False
def request(method,**kwargs):
    if method=="thread/start":
        assert kwargs["ephemeral"] and kwargs["sandbox"]=="read-only"
        assert ability.BATCH_INSTRUCTIONS in kwargs["baseInstructions"]
        return dict(model=kwargs["model"],modelProvider="openai",thread=dict(id="test",ephemeral=True),sandbox=dict(type="readOnly"))
    assert method=="turn/start"
    parts=kwargs["input"]
    assert [p["url"].split(",")[1] for p in parts if p["type"]=="image"]==frames
    assert [p["text"] for p in parts[1::2]]==["截图 %d/4"%n for n in range(1,5)]
    assert "portrait" not in parts[0]["text"] and "history" not in parts[0]["text"]
    requests.append((s.model,kwargs["effort"]))
    return dict(turn=dict(id="turn"))
def receive():
    if not getattr(s,"ending",False):
        s.ending=True
        items=[dict(id="16",sub=str(n),kind="text",options=["yes","no"],labels=["A","B"],question="q%d"%n,
                    formula="",unit="",pick=0 if n==3 and s.model==engine.MODELS["terra"] else 1,
                    reason="test",complete=not incomplete) for n in range(1,4)]
        return dict(method="item/completed",params=dict(threadId="test",turnId="turn",item=dict(type="agentMessage",text=json.dumps(dict(items=items)))))
    s.ending=False
    return dict(method="turn/completed",params=dict(threadId="test",turn=dict(id="turn",status="completed")))
s.request=request
s.receive=receive
reply=s.analyze_ability(frames,"auto")
assert reply["attempts"]==2 and [x["id"] for x in reply["items"]]==["16(1)","16(2)","16(3)"]
assert all(not x["review"] for x in reply["items"])
s.analyze_ability(frames,"auto",manual_retry=True)
s.verify(frames)
s.analyze_ability(frames,"sol")
assert requests==[(engine.MODELS[k],effort) for k,effort in [("terra","low"),("sol","low"),("astra","low"),("astra","high"),("sol","low")]]
incomplete=True
reply=s.analyze_ability(frames,"auto")
assert reply["attempts"]==1 and all(x["issue"]=="题面不全" and not x["choice"] for x in reply["items"])
print("PASS group limits, isolated input, three tabs, ordered images in first turn, Sol, retry, verify, fixed model and missing data")
