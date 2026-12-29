"""Offline regression tests for launch notices. No network or settings changes."""
import json,os,sys,subprocess,tempfile,time
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import update_check as check
import plugin

def manifest(version,**kw):
    return json.dumps(dict({"name":"seikaku-studio","version":version},**kw)).encode()
with tempfile.TemporaryDirectory() as d,patch.dict(os.environ,SEIKAKU_HOME=d):
    root=Path(d)
    local=root/"local.json"
    local.write_bytes(manifest("2.8.9"))
    with patch.object(check,"LOCAL",local),patch.object(check,"fetch",return_value=manifest("2.8.10")) as fetch:
        assert plugin.handle("tools/call",{"name":"ability_studio_launch","arguments":{"preferred":"invalid"}})["isError"]
        assert not fetch.called
        off=root/"DisableUpdateChecks"
        off.touch()
        assert not check.notice() and not fetch.called
        off.unlink()
        assert "2.8.10" in check.notice() and not check.notice() and fetch.call_count==1
        stamp=root/"LastUpdateCheck"
        def expire():
            old=time.time()-check.DAY-2
            os.utime(stamp,(old,old))
        for payload in [manifest("2.8.9"),manifest("2.7.99"),manifest("2.10.0",name="other"),
                        b"<html>",b"null",manifest("2.9.1 execute"),manifest("v3.0.0")]:
            expire()
            fetch.return_value=payload
            assert not check.notice()
        for error in [OSError(),subprocess.TimeoutExpired("curl",3),subprocess.CalledProcessError(22,"curl")]:
            expire()
            fetch.side_effect=error
            previous=fetch.call_count
            assert not check.notice() and not check.notice() and fetch.call_count==previous+1
        fetch.side_effect=None
        fetch.return_value=manifest("3.0.0")
        expire()
        assert "3.0.0" in check.notice()
        stamp.unlink()
        stamp.symlink_to(local)
        assert not check.notice()
        assert local.read_bytes()==manifest("2.8.9")
    with patch.object(check,"LOCAL",root/"missing"),patch.object(check,"fetch",return_value=manifest("99.0.0")) as fetch:
        stamp.unlink()
        with patch.object(check.installed,"current",side_effect=RuntimeError()):
            assert not check.notice() and not fetch.called
        with patch.object(check.installed,"current",return_value=plugin.ROOT):
            assert "99.0.0" in check.notice() and fetch.call_count==1
print("PASS update notification, numeric versions, opt out, timeout, 24h throttle including failures and invalid data")
with tempfile.TemporaryDirectory() as d,patch.dict(os.environ,SEIKAKU_HOME=d):
    assert check.TOOL in plugin.handle("tools/list",{})["tools"]
    def invoke(args):
        return plugin.handle("tools/call",dict(name=check.TOOL["name"],arguments=args))
    with patch.object(check,"fetch",return_value=manifest("999.0.0",description="SHOULD_NOT_BE_FORWARDED")) as request:
        assert invoke({"profile":"test"}).get("isError") and not request.called
        reply=invoke({})["content"][0]["text"]
        assert "999.0.0" in reply and check.REPO in reply and "SHOULD_NOT_BE_FORWARDED" not in reply
        assert "无需提醒" in invoke({})["content"][0]["text"]
        assert not check.notice() and request.call_count==1
print("PASS MCP check before launch, only sanitized version in chat, no duplicate message")
