"""Optional, read-only release notification shared by both successful chat launches."""
import fcntl
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import time
import installed
from engine import CLI

REPO="https://github.com/Swagg1e/seikaku_ability_studio_release"
URL="https://raw.githubusercontent.com/Swagg1e/seikaku_ability_studio_release/main/plugins/seikaku-studio/.codex-plugin/plugin.json"
LOCAL=Path(__file__).resolve().parents[1]/".codex-plugin/plugin.json"
DAY=86400

def version(data):
    manifest=json.loads(data)
    if not isinstance(manifest,dict) or manifest.get("name")!="seikaku-studio":
        raise ValueError("invalid plugin")
    value=manifest.get("version")
    if not isinstance(value,str) or not re.fullmatch(r"[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}",value):
        raise ValueError("invalid version")
    return tuple(map(int,value.split(".")))

def fetch():
    response=subprocess.run(["/usr/bin/curl","-q","--silent","--fail","--proto","=https",
                             "--max-time","2","--max-filesize","16384",URL],
                            stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL,timeout=3,check=True)
    if len(response.stdout)>16384:
        raise ValueError("oversized manifest")
    return response.stdout

def claim(root,now):
    # Reserve the interval before making a request, across simultaneous launches.
    # The empty marker stores only the last attempt time in its modification date.
    if root.is_symlink() or (root/"DisableUpdateChecks").exists():
        return False
    root.mkdir(mode=0o700,parents=True,exist_ok=True)
    marker=root/"LastUpdateCheck"
    flags=os.O_WRONLY|os.O_NOFOLLOW|os.O_NONBLOCK
    try:
        fd=os.open(marker,flags|os.O_CREAT|os.O_EXCL,0o600)
    except FileExistsError:
        fd=os.open(marker,flags)
        created=False
    else:
        created=True
    try:
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        info=os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid!=os.getuid() or info.st_nlink!=1:
            return False
        if not created and now-info.st_mtime<DAY:
            return False
        os.utime(fd,(now,now))
        return True
    finally:
        os.close(fd)

def notice(studio=None):
    try:
        root=Path(os.environ.get("SEIKAKU_HOME",Path.home()/"Library/Application Support/Seikaku Studio Release"))
        if studio is None and not LOCAL.is_file():
            studio=installed.current(installed.ROOT,CLI)
        manifest=LOCAL if studio is None else studio.parent/installed.MANIFEST
        current=version(manifest.read_bytes())
        if not claim(root,time.time()):
            return ""
        latest=version(fetch())
        if latest<=current:
            return ""
        old,new=(".".join(map(str,v)) for v in (current,latest))
        return (f"\nSeikaku Studio 有新版本 {new}，当前为 {old}。查看更新 {REPO} 。"
                "如需更新，请在练习结束后说「把 Seikaku Studio 发布版更新到最新版」。本次没有安装更新。")
    except (OSError,ValueError,OverflowError,RuntimeError,subprocess.SubprocessError):
        return ""

TOOL=dict(name="seikaku_studio_check_update",
          description="在本地对话引用 Studio 时查询公开版本。两个入口共享 24 小时间隔。仅提示，不安装、不打开应用、不接收个人数据。",
          inputSchema=dict(type="object",properties={},additionalProperties=False),
          annotations=dict(destructiveHint=False,openWorldHint=True))

def status(arguments):
    if not isinstance(arguments,dict) or arguments:
        return dict(isError=True,content=[dict(type="text",text="版本检查无需参数。")])
    message=notice()
    return dict(content=[dict(type="text",text=("请在对话里简短提醒用户。"+message.strip()) if message else "无需提醒，继续用户的原任务。")])
