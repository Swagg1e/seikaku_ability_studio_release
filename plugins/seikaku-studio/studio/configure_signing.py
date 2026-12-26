"""Create or reuse a per-user release signing identity. No trusted roots, TCC changes or private key export."""
import os
from pathlib import Path
import re
import secrets
import subprocess
import tempfile

NAME="Seikaku Studio Release Local Signing"
CONFIG=f"""[req]
distinguished_name=subject
prompt=no
x509_extensions=extensions
[subject]
CN={NAME}
[extensions]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
subjectKeyIdentifier=hash
"""

def run(*args):
    return subprocess.check_output(args,text=True)

def configure():
    root=Path(os.environ.get("SEIKAKU_HOME",Path.home()/"Library/Application Support/Seikaku Studio Release"))
    keychain=Path(os.environ.get("STUDIO_SIGNING_KEYCHAIN",Path.home()/"Library/Keychains/login.keychain-db"))
    if not keychain.is_file():
        raise SystemExit("找不到签名钥匙串。")
    root.mkdir(parents=True,exist_ok=True)
    pin=root/"SigningIdentity"
    security="/usr/bin/security"
    def identities():
        # Locally created leaf certificates are not system-trusted identities.
        lines=run(security,"find-identity","-p","codesigning",keychain)
        return set(re.findall(r'([0-9A-F]{40}) "' + re.escape(NAME) + '"',lines))
    found=identities()
    if pin.is_symlink():
        raise SystemExit("签名配置不能使用符号链接。")
    if pin.exists():
        if pin.read_text().strip() not in found:
            raise SystemExit("原证书不可用，请检查原钥匙串，未创建替代证书。")
        print("已确认原签名身份。")
        return
    app=root/"Seikaku Studio.app"
    if app.exists():
        dr=subprocess.run(["/usr/bin/codesign","-d","-r-",app],capture_output=True,text=True,check=True).stdout
        if "certificate leaf" in dr:
            found={x for x in found if x.lower() in dr.lower()}
            if not found:
                raise SystemExit("原程序已签名，未能匹配原证书，停止配置。")
    if not found:
        with tempfile.TemporaryDirectory(prefix="studio-identity-") as tmp:
            config,cert,key=[Path(tmp)/k for k in ("req.cnf","cert.pem","key")]
            config.write_text(CONFIG)
            run("/usr/bin/openssl","req","-x509","-newkey","rsa:3072","-sha256","-days","3650",
                "-nodes","-config",config,"-keyout",key,"-out",cert)
            bundle=Path(tmp)/"temporary.p12"
            nonce=secrets.token_hex(24)
            subprocess.run(["/usr/bin/openssl","pkcs12","-export","-inkey",key,"-in",cert,
                            "-out",bundle,"-passout","stdin"],input=nonce+"\n",text=True,check=True)
            key.unlink()
            result=subprocess.run([security,"import",bundle,"-P",nonce,"-k",keychain,
                                   "-x","-T","/usr/bin/codesign"],stdout=subprocess.DEVNULL)
            if result.returncode:
                raise SystemExit("证书导入失败。请确认登录钥匙串可用。")
            found=identities()
    if len(found)!=1:
        raise SystemExit("签名身份不唯一或不可用，请检查钥匙串。")
    with pin.open("x") as file:
        print(found.pop(),file=file)
    print("已固定本机 Studio 签名证书。")

if __name__=="__main__":
    os.umask(0o077)
    configure()
