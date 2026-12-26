"""Local arithmetic and launch contracts; no external requests."""
from fractions import Fraction
from pathlib import Path
import sys
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import ability as a,engine,plugin

for val,expected in [('5+3+8=□÷2',32),('0.3*x=0.7*0.5',Fraction(7,6)),
                     ('-3*x=9',-3),('150*x%=37.5',25),('3/(x-4)=2',Fraction(11,2)),
                     ('7=x+3',4),('x=7-5/2',Fraction(9,2)),('0.1+0.2=x',Fraction(3,10)),
                     ('2(4+x)=10',1),('1/2=5-x',Fraction(9,2)),('55=3*□+8*□',5),
                     ('x/2+3=2*x-1',Fraction(8,3)),('x+x/5=6',5)]:
    assert a.solve(val,True)==expected,val
for bad in ['x/0=1','x*0=0','0/x=0','x=x','x=2**3','x=2;pass','x=p()','x='+'1'*300,'x=10=2','x=5//2',
            'x*x=4','x+x=2*x','x/x=1','x-x=1']:
    try:a.solve(bad,True)
    except (ValueError,ArithmeticError):pass
    else:raise AssertionError(bad)
assert a.number("19.8（千円）","千円")==Fraction(99,5)
assert a.number("2,970枚","枚")==2970
assert a.number("45％","")==Fraction(9,20)
assert a.number("2 ： 1","")==2 and a.number("3∶5","")==Fraction(3,5)
print("PASS bounded rational math, fractions, percentages, inverses, zero division, unsupported input, units")
def sample(**kw):
    item=dict(id="4",kind="eq",formula="x/3=4",unit="",options=["8","12","20"],pick=1,reason="",complete=True)
    item.update(kw)
    return dict(items=[item])
for o in [dict(),dict(pick=0)]:
    assert a.process(sample(**o))[0]["choice"]=="② 12"
for o in [dict(complete=False),dict(formula="x+1=100"),dict(options=["12","12.0","15"]),
          dict(kind="calc",formula="10"),dict(kind="rule",formula="12"),dict(kind="text",formula="",pick=0)]:
    assert a.process(sample(**o))[0]['review'],o
assert a.process(sample(kind="calc",formula="11.5",pick=2))[0]['choice']=="② 12"
assert a.process(sample(kind="text",formula="",reason="依据",pick=3))[0]["choice"]=="③ 20"
assert a.process({"items":[]})==[]
print("PASS correct wrong arithmetic pick, incomplete, duplicates, tie, disagree, nearest, text and empty")
blank=dict(kind="blank",formula="(2*2+3*4)/6",options=["2.67"],unit="人",places=2,reason="加权平均",pick=0)
combo=dict(kind="combo",formula="4*5=21;7>3;12/4=3",options=["アだけ","イだけ","ウだけ","アとイ","アとウ","イとウ"],pick=6,reason="比较")
sheet=dict(items=[sample(**blank)["items"][0],sample(id="5",**combo)["items"][0]])
rows=a.process(sheet,True)
assert [r["choice"] for r in rows]==["2.67人","F"]==[r["modelChoice"] for r in rows]
assert "ア ×" in rows[1]["reason"] and "イ ✓" in rows[1]["reason"]
assert a.check_combination("2=3;4>=1;1<=4",list(reversed(combo["options"])))[0]==1
for update in [dict(places=1),dict(complete=False),dict(formula="16/0"),dict(options=["2.66"]),dict(formula="2.67")]:
    assert a.process(sample(**dict(blank,**update)))[0]["review"]
for update in [dict(pick=5),dict(complete=False),dict(formula="1=1;2>=3;4<3"),dict(formula="1=1;2>0")]:
    assert a.process(sample(**dict(combo,**update)))[0]["review"]
assert a.rounded(Fraction(-125,100),1)==Fraction(-13,10)
assert a.rounded(Fraction(5,2),0)==3
print("PASS mixed sheet, exact half-up, inconsistent result, reordered or missing evidence")
for args in [dict(profile="x"),dict(confirmed=True),dict(url="private"),dict(png="raw"),dict(preferred="other")]:
    assert plugin.handle("tools/call",dict(name='ability_studio_launch',arguments=args))["isError"]
with patch.object(plugin,'open_app',side_effect=lambda x:x):
    ctx=plugin.launch_ability({})
    assert ctx['ability'] and ctx['preferred']=='auto' and not ctx['company'] and not ctx['profile'] and 'portrait' not in ctx
assert {t['name'] for t in plugin.handle("tools/list",{})['tools']}=={
    "seikaku_studio_launch","ability_studio_launch","seikaku_studio_check_update"}
s=object.__new__(engine.Session)
s.catalog=[dict(model=k,inputModalities=['image'],supportedReasoningEfforts=[dict(reasoningEffort='low')]) for k in engine.MODELS.values()]
s.preferred=None
def fake(png):
    s.model=s.preferred;s.turn=1
    return sample(complete=s.model!=engine.MODELS['terra'])
s.ability_turn=fake
auto=s.analyze_ability('image','auto')
assert auto["model"]==engine.MODELS["sol"] and auto["attempts"]==2 and not auto["items"][0]["review"]
assert s.analyze_ability('image','terra')["items"][0]["review"]
assert s.analyze_ability('image','astra')["attempts"]==1
def different_spacing(png):
    s.model=s.preferred
    first=s.model==engine.MODELS["terra"]
    return sample(kind="rule",unit="千円",formula="2*6",pick=0 if first else 2,
                  options=["8（千円）","12（千円）" if first else "12 (千円)"])
s.ability_turn=different_spacing
assert s.analyze_ability("image","auto")["items"][0]["choice"]=="② 12 (千円)"
assert a.option_key("1 2")!=a.option_key("12")
print("PASS separate launch tools, no persona in ability mode, auto Terra to Sol retry, fixed models")
