"""Local MCP entry point. Starts either a confirmed persona or an image-only ability exercise."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT=Path(__file__).resolve().parent
sys.path.insert(0,str(ROOT))
import installed
import update_check
from engine import CLI, MODELS, RULES, TYPES, checked_profile

TOOL=dict(name="seikaku_studio_launch",
          description="只有用户在会话中确认七项完整画像和强度并要求启动后，才可按确认稿打开练习浮窗。打开时不采集。",
          inputSchema=dict(type="object",additionalProperties=False,required=["company","profile","portrait","confirmed","intensity"],
                           properties=dict(company=dict(type="string",minLength=1,maxLength=80),
                                           simulationType=dict(type="string",enum=TYPES,description="可选，仅在用户确认使用该模拟类型补充弱倾向时传入。"),
                                           profile=dict(type="string",minLength=1,maxLength=1600),
                                           confirmed=dict(type="boolean",enum=[True],description="用户已明确确认最终画像及本次启动。"),
                                           portrait=dict(type="object",required=list(RULES),additionalProperties=False,
                                                         properties={k:dict(type="string",minLength=1,maxLength=280) for k in RULES}),
                                           preferred=dict(type="string",enum=list(MODELS),
                                                          description="练习模型，默认 terra，可指定 sol 或 astra。均用低推理。"),
                                           intensity=dict(type="string",enum=["gentle","natural","vivid"],
                                                          description="温和、自然或鲜明。请使用会话确认的强度。"))))

ABILITY_TOOL=dict(name="ability_studio_launch",
    description="启动 Ability Studio，通用级入口，适用于各类别获准的网测模拟练习，自动识别题型。启动时不读取文件、网页或画像。由用户选择窗口并触发截图。",
    inputSchema=dict(type="object",additionalProperties=False,
                     properties=dict(preferred=dict(type="string",enum=["auto",*MODELS],
                         description="auto 首答优先 Terra，按需由 Sol 复核。等待满 10 秒后，普通读图可手动用 Astra 重试，GAB 用 Sol。可指定固定模型。"))))

def launch_ability(args):
    if not isinstance(args,dict) or set(args)-{"preferred"} or args.get("preferred","auto") not in ("auto",*MODELS):
        raise ValueError("能力练习仅接受模型选项")
    return open_app(dict(ability=True,company="",profile="",preferred=args.get("preferred","auto"),confirmed=True))

def launch(context):
    if not isinstance(context,dict) or context.get("intensity","natural") not in ("gentle","natural","vivid"):
        raise ValueError("无效的选项强度")
    if context.get("preferred","terra") not in tuple(MODELS):
        raise ValueError("无效的优先模型")
    if (context.get("confirmed") is not True or not {"portrait","intensity"} <= context.keys()):
        raise ValueError("请先在会话中讨论并明确确认七项画像与强度")
    checked_profile({k:v for k,v in context.items() if k not in ("intensity","preferred","confirmed")})
    return open_app(context)

def open_app(context):
    studio=installed.current(ROOT,CLI)
    try:
        app=subprocess.check_output(["/bin/zsh",str(studio/"start.command"),"--path"],cwd=studio,
                                    timeout=100,text=True).strip()
    except FileNotFoundError:
        raise RuntimeError(installed.RECONNECT) from None
    # LaunchServices routes an empty marker to the running app or starts it once.
    # The handoff is temporary. The app separately manages the latest settings for each mode.
    with tempfile.TemporaryDirectory(prefix="seikaku-launch-") as wd:
        src=Path(wd)/"profile"
        ack=Path(wd)/"ready"
        marker=Path(wd)/"activate.seikakulaunch"
        src.touch(mode=0o600)
        src.write_text(json.dumps(context,ensure_ascii=False))
        marker.touch(mode=0o600)
        args=["/usr/bin/open","-a",app,str(marker)]
        subprocess.run(args,cwd=studio,check=True,timeout=10)
        start=time.monotonic()
        while time.monotonic()-start<15:
            if ack.exists():
                response=json.loads(ack.read_bytes())
                if response.get("error"):raise ValueError(response["error"])
                if response.get("context")!=context:raise ValueError("应用收到的切换设置不一致")
                break
            time.sleep(.15)
        else: raise TimeoutError("没有收到 Mac 浮窗的启动确认")
        src.unlink()
        if context.get("ability"):
            message="Ability Studio 能力练习已打开，模型设置已核对。"
        else:
            message="Seikaku Studio 性格练习已打开，企业名、模拟画像和启动设置逐字一致。"
        if response.get("screenAccess")=="setup":
            message+=("正在显示首次权限引导。请告知用户，如需快速绑定或从列表选择应用窗口，"
                      "请点「前往授权」，在「隐私与安全 → 录屏与系统录音」中开启 Seikaku Studio，"
                      "再按提示重启。也可选「仅用系统选窗」。")
        return message+"本次操作未触发截图。"+update_check.notice(studio)


def handle(method, params):
    if method=="initialize":
        return dict(protocolVersion=params.get("protocolVersion","2024-11-05"),capabilities={"tools":{}},
                    serverInfo=dict(name="seikaku-studio",version="2.11.5"))
    if method=="ping": return {}
    if method=="tools/list": return dict(tools=[TOOL,ABILITY_TOOL,update_check.TOOL])
    if method=="tools/call" and params.get("name")==update_check.TOOL["name"]:
        return update_check.status(params.get("arguments",{}))
    handlers={TOOL["name"]:launch,ABILITY_TOOL["name"]:launch_ability}
    if method=="tools/call" and params.get("name") in handlers:
        try: return dict(content=[dict(type="text",text=handlers[params["name"]](params.get("arguments",{})))])
        except Exception as e: return dict(isError=True,content=[dict(type="text",text=str(e)[:200])])
    raise KeyError(method)


def serve():
    for line in sys.stdin:
        msg={}
        try:
            msg=json.loads(line)
            if "id" not in msg: continue
            reply=dict(result=handle(msg["method"],msg.get("params") or {}))
        except KeyError: reply=dict(error=dict(code=-32601,message="Unknown method"))
        except Exception: reply=dict(error=dict(code=-32600,message="Invalid request"))
        print(json.dumps(dict(jsonrpc="2.0",id=msg.get("id"),**reply),ensure_ascii=False),flush=True)


if __name__=="__main__":
    serve()
