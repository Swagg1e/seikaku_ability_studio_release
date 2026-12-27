"""Offline checks. Text for each visible reading task stays in a fresh thread."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import ability as a, engine

page=dict(number="8",format="gab",passage="日曜日に限り、施設の利用には予約が必要となる。"*6,
          statement="全ての曜日で予約が必要だ。",options=["正しい","間違い","導けない"])
def visual(kind="gab",n=3,idx=2,**kwargs):
    record=dict(id="8",kind=kind,formula="",unit="",options=list("ABCD")[:n],pick=idx,
                reason="预约只限周日",complete=True)
    record.update(kwargs)
    return dict(items=[record])

for kind in ["gab","images","main"]:
    p=dict(page,format=kind)
    if kind=="main":
        p.update(statement="",options=list("甲乙丙丁"))
    rule,schema,body=a.reading_request(p)
    assert set(body)==({"本文","選択肢"} if kind=="main" else {"本文","選択肢","設問"})
    assert list(body["選択肢"])==list("ABCD"[:len(p["options"])])
    for label in body["選択肢"]:
        row=a.reading_result(p,dict(pick=label,reason="示例"))[0]
        assert not row["review"] and row["choice"]==label and row["topic"]==a.READING[kind][0]
        assert row["stem"]==page["passage"].split("。")[0]+"。"
    for label in ["Z","?","",None,1]:
        assert a.reading_result(p,dict(pick=label,reason="待确认"))[0]["review"]
    answer=a.process(visual(kind,len(p["options"])),True)[0]
    assert answer["modelChoice"]==answer["choice"]=="B"
assert a.reading_result(page,dict(pick="D",reason="示例"))[0]["review"]
assert a.process(visual(n=4))[0]["review"]
assert a.process(visual("main",n=3))[0]["review"]
assert a.process(visual(complete=False))[0]["choice"]==""
assert a.process(visual("text"))[0]["choice"]=="② B"
assert a.first_sentence("「確かに。」という声がした。次は何か。")=="「確かに。」という声がした。"
assert a.first_sentence("見える？まだです。")=="見える？"
assert a.process(visual("gab",stem="最初の文です。二つ目。"))[0]["stem"]=="最初の文です。"
word=a.process(visual("word",stem="不要"))[0]
assert "stem" not in word and word["topic"]=="词汇" and word["choice"]=="② B"
for bad in [dict(passage=""),dict(options=["A","A","B"]),dict(statement=""),
            dict(number="test"),dict(history={}),dict(format="other"),dict(profile="ignored")]:
    try:a.reading_request(dict(page,**bad))
    except ValueError:pass
    else:raise AssertionError("invalid OCR page")
print("PASS three verbal formats, rule isolation, letter mapping, incomplete OCR and generic fallback")

s=object.__new__(engine.Session)
s.catalog=[dict(model=k,inputModalities=["image"],supportedReasoningEfforts=[dict(reasoningEffort="low"),dict(reasoningEffort="high")])
           for k in engine.MODELS.values()]
s.thread="old"
s.preferred=None
calls=[]
def ask(profile,instruction,schema,body,image):
    assert s.thread is None and profile is None
    s.thread="completed"
    s.turn=1
    s.model=s.preferred
    calls.append((s.model,image))
    if image:
        assert image=="fixture" and set(body)=={"task"}
        return visual()
    assert body["本文"]==page["passage"] and body["設問"]==page["statement"]
    assert "png" not in body
    return dict(pick="?",reason="文字不清")
s.ask=ask
result=s.analyze_ability("fixture","auto",page)
assert calls==[(engine.MODELS["terra"],None),(engine.MODELS["sol"],"fixture")]
assert result["attempts"]==2 and result["items"][0]["choice"]=="B"
assert s.analyze_ability("fixture","terra",page)["items"][0]["review"]
assert s.analyze_ability("fixture","auto",dict(page,passage=""))["items"][0]["choice"]=="B"
assert calls[-1]==(engine.MODELS["terra"],"fixture")
assert s.verify("fixture")["items"][0]["modelChoice"]=="B"
assert calls[-1]==(engine.BASELINE,"fixture")
print("PASS OCR text only, Sol image retry only when needed, fixed model respected, Astra independent image")

# Successful replies isolate first requests from explicit, slow manual retries.
def answer(profile,instruction,schema,body,image):
    assert s.thread is None and profile is None
    s.thread="finished"
    s.model=s.preferred
    calls.append((s.model,image))
    return visual() if image else dict(pick="B",reason="示例")
s.ask=answer
def check_route(expected,reading=page,preferred="auto",retry=True,image=None):
    calls.clear()
    result=s.analyze_ability("fixture",preferred,reading,manual_retry=retry)
    assert calls==[(engine.MODELS[expected],image)]
    assert result["attempts"]==1 and result["model"]==engine.MODELS[expected]
check_route("terra",retry=False)
check_route("sol")
check_route("terra",retry=False)
check_route("terra",dict(page,format="images"))
check_route("terra",dict(page,format="main",statement="",options=list("甲乙丙丁")))
check_route("terra",dict(page,passage=""),image="fixture")
check_route("astra",None,image="fixture")
check_route("terra",None,retry=False,image="fixture")
for name in engine.MODELS:
    check_route(name,preferred=name)
s.catalog=[m for m in s.catalog if m["model"]!=engine.MODELS["sol"]]
try:check_route("sol")
except ValueError:assert not calls
else:raise AssertionError("GAB retry silently changed")
s.catalog=[m for m in s.catalog if m["model"]!=engine.BASELINE]
try:check_route("astra",None,image="fixture")
except ValueError:assert not calls
else:raise AssertionError("Astra retry silently changed")
try:check_route("sol",preferred="sol")
except ValueError:assert not calls
else:raise AssertionError("fixed Sol silently changed")
print("PASS GAB auto retry prioritizes Sol, next page resets, invalid OCR, other types, fixed models and unavailable Sol")
