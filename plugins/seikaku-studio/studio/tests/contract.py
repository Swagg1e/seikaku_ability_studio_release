"""Offline verification for the public MCP and image-only pipeline."""
import json
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from plugin import handle,TOOL
from engine import unpack_tiles,attach_basis
fixture=json.loads((Path(__file__).parent/"fixture.json").read_text())
assert TOOL["name"]=="seikaku_studio_launch"
for params in (dict(fixture,confirmed=False),dict(fixture,mode="whole"),dict(fixture,portrait={}),dict(fixture,url="file:///"),dict(fixture,image="img")):
    answer=handle("tools/call",dict(name=TOOL["name"],arguments=params))
    assert answer.get("isError")
print("PASS unconfirmed, old mode, missing portrait, URL and attached screenshots denied at launch")
row=dict(id="8",texts=["a","b","c","d"],yes="B",no="A",basis="取舍顺序",reason="模拟",derived=True)
for values in ([],[row,row],[row,dict(row,id="3")],[dict(row,texts=["a","b","c"])],[dict(row,id="?")]):
    try:
        unpack_tiles(len(values) or 1,dict(items=values))
    except ValueError:pass
    else:raise AssertionError("invalid result accepted")
for bad in (dict(row,no="B"),dict(row,basis=""),dict(row,yes="X"),dict(row,reason="")):
    response={"items":[bad]}
    checked=attach_basis(unpack_tiles(1,response),response)
    assert checked[0]["review"] and not checked[0]["choice"] and not checked[0]["least"]
print("PASS invalid tile count, repeated or unordered ID, missing option, same YES/NO and missing evidence")
