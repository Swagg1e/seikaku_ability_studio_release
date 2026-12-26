"""Offline checks for high reasoning, model attribution and request isolation."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import engine,ability
s=object.__new__(engine.Session)
s.catalog=[dict(model=engine.BASELINE,inputModalities=["image"],supportedReasoningEfforts=[dict(reasoningEffort="low")])]
s.thread="prior"
try:s.verify("image")
except ValueError:pass
else:raise AssertionError("silent downgrade")
s.catalog[0]["supportedReasoningEfforts"].append(dict(reasoningEffort="high"))
item=dict(id="1",options=["5","6","7"],formula="x+2=8",unit="",reason="",complete=True,pick=1,kind="eq")
def ask(profile,instructions,schema,payload,png):
    assert s.effort=="high" and s.preferred==engine.BASELINE and s.thread is None
    assert png=="image" and profile is None and set(payload)=={"task"}
    s.model=s.preferred
    s.turn=1
    s.thread="new"
    return dict(items=[item])
s.ask=ask
for _ in range(2):
    row=s.verify("image")["items"][0]
    assert row["modelChoice"]=="① 5" and row["choice"]=="② 6"
    assert s.effort=="low" and s.thread is None
assert "modelChoice" not in ability.process(dict(items=[item]))[0]
def fail(*args):raise ValueError("bad")
s.ask=fail
try:s.verify("image")
except ValueError:pass
else:raise AssertionError("error hidden")
assert s.effort=="low" and s.thread is None
print("PASS review uses high Astra in fresh threads, no silent downgrade, preserves raw and local picks, restores normal effort on failures")
