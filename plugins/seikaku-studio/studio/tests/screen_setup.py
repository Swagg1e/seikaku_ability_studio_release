"""Launch and restart an isolated instance, with simulated OS permission states."""
from pathlib import Path
from unittest.mock import patch
import json,os,plistlib,shutil,subprocess,sys,tempfile,time
os.environ.pop("SDKROOT",None)
src=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(src))
import plugin

with tempfile.TemporaryDirectory(prefix="studio-setup-") as wd:
    root=Path(wd)
    app=root/"Screen Setup Test.app"
    contents=app/"Contents"
    exe=contents/"MacOS"/"StudioSetupTest"
    exe.parent.mkdir(parents=True)
    assets=contents/"Resources"
    assets.mkdir()
    shutil.copy(src/"assets/AppIcon.icns",assets)
    info=plistlib.loads((src/"Info.plist").read_bytes())
    info.update(CFBundleExecutable=exe.name,CFBundleName=app.stem,
                CFBundleIdentifier="local.studio.setup."+root.name.replace("_","-"))
    (contents/"Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run(["swiftc","-D","SETUP_TEST","-swift-version","5",*sorted(src.glob("*.swift")),
                    src/"tests/ScreenSetupTests.swift","-o",exe],check=True)
    subprocess.run(["codesign","--force","--sign","-",app],check=True)
    with patch.object(plugin.subprocess,"check_output",return_value=str(app)):
        for msg in (plugin.launch_ability({}),plugin.launch(json.loads((src/"tests/fixture.json").read_text()))):
            assert "前往授权" in msg and "仅用系统选窗" in msg
            assert "快速绑定或从列表选择应用窗口" in msg and "本次操作未触发截图" in msg
    print("PASS permission reminder in both handoffs; test uses simulated permission results",flush=True)
    result=root/"result"
    for _ in range(100):
        if result.exists():break
        time.sleep(.1)
    if os.getenv("SEIKAKU_SETUP_PREVIEW"):
        for p in root.glob("*.png"):
            shutil.copy(p,Path(os.environ["SEIKAKU_SETUP_PREVIEW"])/p.name)
    assert result.exists(), sorted(p.name for p in root.iterdir())
    assert "pid "+(root/"granted").read_text()+"," not in result.read_text()
    print("PASS system picker preference, access revoked, manual recheck and restart failure")
    print(result.read_text())
