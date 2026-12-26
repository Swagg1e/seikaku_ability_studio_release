"""Offline personality-only validation. No screenshots, account or personal profile needed."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import engine as e

def check(code="ENTJ",**change):
    source=dict(i="11",q="受质疑时仍会继续讨论",k="R",o=list("1234"),a="1",r="模拟时重视核实理由",
                p="1",n="4",t="分歧应对",basis="判断方式",derived=False,confidence="高",typeCheck="无需",issue="")
    source.update(change)
    data={"items":[source]}
    result=e.attach_basis(e.unpack(data),data,code)[0]
    for name,original in [("rawReason","r"),("rawPick","a"),("rawConfidence","confidence"),
                          ("rawIssue","issue"),("rawBasis","basis"),("typeCheck","typeCheck")]:
        assert result[name]==source[original]
    return result

assert len({tuple(e.simulation(t)["cues"]) for t in e.TYPES})==16
for t in e.TYPES:
    assert e.simulation(t)["type"]==t
    r=check(t,basis="类型假设",typeCheck="采用")
    assert (r["evidence"],r["confidence"],r["derived"],r["basis"])==("type","低",True,t+" 类型假设")
assert check(None,basis="类型假设")["review"]
assert check(None,derived=True)["confidence"]=="中"
assert check(None,confidence="低")["confidence"]=="低"
assert check(issue="依据不足")["confidence"]=="低"
assert check(issue="依据不足",r="")["review"]
assert check(confidence="无")["confidence"]=="低"
assert check(a="")["reviewStage"]=="模型留空"
assert check(a="6")["reviewStage"]=="选项校验"
assert check(basis="")["reviewStage"]=="依据校验"
for issue in ("本人确认","标尺不清","选项不全","方向冲突"):
    r=check(issue=issue)
    assert r["issue"]==issue and r["reviewStage"]=="模型要求核对"
    assert r["review"] and not r["choice"] and not r["direction"] and not r["axis"]

# 100 combinations of scale, polarity, direction and source. These are protocol tests.
total=0
for n in (4,5,6,7,8):
    o=[str(i+1) for i in range(n)]
    for p,m in [(o[0],o[-1]),(o[-1],o[0])]:
        for pick,sign in [(p,1),(m,-1)]:
            for fields,expected in [
                ({},"高"),({"derived":True},"中"),({"basis":"类型假设"},"低"),
                ({"issue":"依据不足"},"低"),({"issue":"本人确认"},"无")]:
                r=check(o=o,p=p,n=m,a=pick,**fields)
                assert r["confidence"]==expected
                assert r["direction"]==(0 if expected=="无" else sign)
                total+=1
assert total==100
def analyze(code,paired):
    profile=dict(company="自制",profile="ENTJ",portrait={k:"模拟情境" for k in e.RULES})
    if code:profile["simulationType"]=code
    session=object.__new__(e.Session)
    session.model="test"
    session.turn=1
    def ask(profile,prompt,schema,payload,png):
        assert ("simulation" in payload)==bool(code)
        assert "无画像依据或无法判断时" not in prompt
        assert all(k in schema["properties"]["items"]["items"]["required"] for k in e.EVIDENCE)
        if code:assert payload["simulation"]==e.simulation(code)
        item=dict(id="7",texts=list("abcd"),yes="A",no="C",reason="综合取舍") if paired else dict(
            i="7",k="R",q="模拟",o=list("1234"),p="1",n="4",t="协作",a="2",r="参考主动性")
        return dict(items=[dict(item,basis="类型假设",typeCheck="采用",issue="",confidence="中",derived=True)])
    session.ask=ask
    return session.analyze(profile,"fixture",tiles=int(paired))["items"][0]
for paired in (True,False):
    assert analyze(None,paired)["review"]
    assert analyze("ENTJ",paired)["rawPick"]==("A / C" if paired else "2")
print("PASS 16 fictional types, ordinary and grouped prompts, raw decisions, 100 scale/priority cases")
