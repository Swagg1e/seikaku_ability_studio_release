"""Resolve the installed Studio without guessing among cached versions."""
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
MANIFEST = ".codex-plugin/plugin.json"
CACHE_PATH = Path("plugins/cache/seikaku-local/seikaku-studio")
# A chat's plugin process need not inherit the terminal's CODEX_HOME.
HOME = Path(os.environ.get("CODEX_HOME", Path.home()/".codex")).resolve()
if ROOT.parent.parent.parts[-len(CACHE_PATH.parts):] == CACHE_PATH.parts:
    HOME = ROOT.parent.parent.parents[len(CACHE_PATH.parts)-1]
CACHE = HOME/CACHE_PATH
APP_ID = plistlib.loads((ROOT/"Info.plist").read_bytes())["CFBundleIdentifier"]
RECONNECT = "插件已更新，请新建对话后重新启动。如仍无法启动，请在原安装目录重新安装插件。"
VERSION = r"[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}"
INVALID = (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError, plistlib.InvalidFileException)


def require(condition):
    if not condition:
        raise ValueError(RECONNECT)


def registered(cli):
    # The process's original cwd may already have been removed by plugin add.
    reply = subprocess.run([cli, "plugin", "list", "--marketplace", "seikaku-local", "--json"],
                           cwd=HOME, env=dict(os.environ, CODEX_HOME=str(HOME)),
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=15, check=True)
    records = json.loads(reply.stdout)["installed"]
    entry, = [r for r in records if r["pluginId"] == "seikaku-studio@seikaku-local"]
    version = entry["version"]
    require(entry["enabled"] is True and entry["installed"] is True and re.fullmatch(VERSION, version))
    folder = CACHE/version
    require(folder.resolve(strict=True) == folder and folder.stat().st_uid == os.getuid())
    studio = folder/"studio"
    require(not studio.is_symlink() and studio.is_dir())
    manifest = json.loads((folder/MANIFEST).read_bytes())
    info = plistlib.loads((studio/"Info.plist").read_bytes())
    require(manifest["name"] == "seikaku-studio" and manifest["version"] == version)
    require(info["CFBundleIdentifier"] == APP_ID and info["CFBundleShortVersionString"] == version)
    source = Path(entry["source"]["path"])
    require(source.is_absolute() and entry["source"]["source"] == "local")
    for name in ("start.command", "Info.plist", "plugin.py", "installed.py"):
        path = studio/name
        require(not path.is_symlink() and path.is_file() and path.read_bytes() == (source/"studio"/name).read_bytes())
    return studio


def current(root, cli):
    # A source checkout or an intact installed copy needs no CLI lookup.
    if not root.is_symlink() and (root/"start.command").is_file() and (root.parent/MANIFEST).is_file():
        return root
    try:
        require(root.parent.parent == CACHE and root.name == "studio")
        return registered(cli)
    except INVALID:
        raise RuntimeError(RECONNECT) from None


def legacy_sessions():
    # Only pre-2.11.5 processes require their original working directory.
    # Inspect cwd for this account's Python processes, never arguments or data.
    result = subprocess.run(["/usr/sbin/lsof","-nP","-w","-a","-u",str(os.getuid()),"-c","Python","-d","cwd","-F0n"],
                            stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=8)
    pattern = re.compile(b"n"+re.escape(os.fsencode(CACHE))+b"/("+VERSION.encode()+rb")/studio(?: \(deleted\))?")
    versions = set()
    for line in result.stdout.split(b"\0"):
        match = pattern.fullmatch(line)
        if match and tuple(map(int,match[1].split(b"."))) < (2,11,5):
            versions.add(match[1].decode())
    return versions


def bridge(version, studio):
    # No second manifest, no copying old code and no replacement of real folders.
    require(re.fullmatch(VERSION, version))
    folder = CACHE/version
    if folder == studio.parent:
        return
    folder.mkdir(mode=0o700,exist_ok=True)
    require(not folder.is_symlink() and folder.stat().st_uid == os.getuid() and not (folder/MANIFEST).exists())
    link = folder/"studio"
    target = os.path.relpath(studio,folder)
    if link.is_symlink():
        if os.readlink(link) == target:
            return
        require(re.fullmatch(r"\.\./[0-9]+\.[0-9]+\.[0-9]+/studio",os.readlink(link)) and not link.exists())
        link.unlink()
    require(not link.exists())
    link.symlink_to(target,target_is_directory=True)
    require(link.resolve(strict=True) == studio)


def verify_install(cli, app):
    studio = registered(cli)
    require((studio/"Info.plist").read_bytes() == (app/"Contents/Info.plist").read_bytes())
    require((ROOT.parent/MANIFEST).read_bytes() == (studio.parent/MANIFEST).read_bytes())
    # Exercise the installed entry point and handshake, without opening the UI.
    msg = b'{"id":1,"method":"initialize"}\n{"id":2,"method":"tools/list"}\n'
    result = subprocess.run(["/usr/bin/python3","-IB","plugin.py"],cwd=studio,input=msg,
                            stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=15,check=True)
    init, listing = (json.loads(line)["result"] for line in result.stdout.splitlines())
    require(init["serverInfo"]["version"] == studio.parent.name)
    require({"seikaku_studio_launch","ability_studio_launch"} <= {t["name"] for t in listing["tools"]})
    path = subprocess.check_output(["/bin/zsh",str(studio/"start.command"),"--path"],cwd=studio,timeout=120,text=True)
    require(Path(path.strip()).samefile(app))
    print("已核对应用版本、插件连接和启动路径。")
    try:
        versions = legacy_sessions()
    except (OSError, subprocess.SubprocessError):
        print("旧对话可能需要重新连接，请新建对话后启动。",file=sys.stderr)
        return
    for version in sorted(versions):
        try:
            bridge(version,studio)
            print("已恢复旧对话的启动路径。")
        except (OSError, ValueError):
            print("旧对话可能需要重新连接，请新建对话后启动。",file=sys.stderr)


if __name__ == "__main__":
    try:
        verify_install(sys.argv[1],Path(sys.argv[2]))
    except INVALID:
        sys.exit("无法核对已安装的插件和应用，请检查原安装目录并重新安装。")
