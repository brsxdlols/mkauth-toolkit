#!/usr/bin/env bash
# BRUNO FONTES - NETWORK CONSULTING
# MK AUTH CLOUD - VPSCLOUD v3.0.2
set -Eeuo pipefail
umask 077

echo "===================================================="
echo " BRUNO FONTES - NETWORK CONSULTING"
echo " MK AUTH CLOUD - INSTALADOR v3.0.2"
echo "===================================================="
[ "$(id -u)" -eq 0 ] || { echo "[ERRO] Execute como root"; exit 1; }
for f in /etc/profile /etc/mksys/mklogin.sh /opt/mk-auth/bin/mk-auth; do
  [ -f "$f" ] || { echo "[ERRO] Ausente: $f"; exit 1; }
done
for c in python3 php ip hostname date; do command -v "$c" >/dev/null || exit 1; done
[ -x /opt/mk-auth/bin/mk-auth ] || { echo "[ERRO] Menu original nao executavel"; exit 1; }
python3 - <<'PY'
from pathlib import Path
valid={"/etc/mksys/mklogin.sh","# /etc/mksys/mklogin.sh","# MKAUTH-MENU-AUTOMATICO-DESATIVADO"}
lines=Path("/etc/profile").read_text().splitlines()
if sum(line.strip() in valid for line in lines)!=1:
    raise SystemExit("[ERRO] Chamada do menu nao encontrada de forma unica")
PY
BASE=/usr/local/sbin
BIN=/usr/local/bin
IDENT=$BASE/mk-auth-identify
MONITOR=$BASE/vpscloud-system-info
CONTROL=$BASE/mk-auth-menu-control
HOSTTOOL=$BASE/mk-auth-hostname
BANNER=/etc/profile.d/99-mkauth-terminal.sh
VERSION=/etc/mksys/vpscloud-ssh-version

for spec in "mk-auth-on:$CONTROL" "mk-auth-off:$CONTROL" "mk-auth-status:$CONTROL" "mk-auth-help:$CONTROL" "mk-auth-hostname:$HOSTTOOL" "mk-auth:/opt/mk-auth/bin/mk-auth"; do
  name=$(printf '%s' "$spec" | cut -d: -f1)
  target=$(printf '%s' "$spec" | cut -d: -f2-)
  link=$BIN/$name
  if [ -e "$link" ] || [ -L "$link" ]; then
    if [ ! -L "$link" ] || [ "$(readlink "$link")" != "$target" ]; then
      echo "[ERRO] Comando ocupado: $link"
      exit 1
    fi
  fi
done
for f in "$IDENT" "$MONITOR" "$CONTROL" "$HOSTTOOL" "$BANNER"; do
  if [ -e "$f" ] && [ ! -f "$f" ]; then echo "[ERRO] Caminho ocupado: $f"; exit 1; fi
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/identify" <<'PY'
#!/usr/bin/env python3
import json,re,subprocess,sys
from pathlib import Path
def run(args,data=None,timeout=8):
    try:
        p=subprocess.run(args,input=data,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,
                         universal_newlines=True,timeout=timeout,check=False)
        return p.stdout.strip() if p.returncode==0 else ""
    except (OSError,subprocess.TimeoutExpired,UnicodeError):
        return ""
def clean(x):
    return " ".join(re.sub(r"[\x00-\x1f\x7f-\x9f]"," ",str(x)).split())[:100]
def override(key):
    try:
        p=Path("/etc/mksys/vpscloud-"+key)
        return clean(p.read_text().splitlines()[0]) if p.is_file() else ""
    except (OSError,UnicodeError,IndexError): return ""
def legacy():
    try: src=Path("/opt/mk-auth/admin/config.php").read_text(errors="replace")
    except OSError: return ""
    pat=re.compile(r"mysqli_connect\s*\(\s*(['\"])(.*?)\1\s*,\s*(['\"])(.*?)\3\s*,\s*(['\"])(.*?)\5\s*,\s*(['\"])(.*?)\7\s*\)",re.S)
    conns=[[m.group(2),m.group(4),m.group(6),m.group(8)] for m in pat.finditer(src)]
    if not conns: return ""
    php=r'''
ini_set("display_errors","0"); error_reporting(0); mysqli_report(MYSQLI_REPORT_OFF);
$conns=json_decode(stream_get_contents(STDIN),true);
if (!is_array($conns)) exit(1);
foreach ($conns as $a) {
 if (!is_array($a) || count($a)!==4) continue;
 $db=@mysqli_connect($a[0],$a[1],$a[2],$a[3]);
 if (!$db) continue;
 if (!@mysqli_set_charset($db,"utf8mb4")) @mysqli_set_charset($db,"latin1");
 $q=@mysqli_query($db,"SELECT nome FROM mkradius.sis_provedor WHERE nome IS NOT NULL AND TRIM(nome) <> '' LIMIT 2");
 if ($q) {
  $n=array();
  while ($r=mysqli_fetch_assoc($q)) $n[]=trim((string)$r["nome"]);
  mysqli_free_result($q);
  if (count($n)===1) { echo json_encode(array("nome"=>$n[0]),JSON_UNESCAPED_UNICODE); mysqli_close($db); exit(0); }
 }
 mysqli_close($db);
} exit(1);
'''
    try: return clean(json.loads(run(["php","-r",php],json.dumps(conns),10)).get("nome",""))
    except (ValueError,TypeError,AttributeError): return ""
def debian():
    if not Path("/etc/mysql/debian.cnf").is_file(): return ""
    cli=next((s for s in ("/usr/bin/mariadb","/usr/bin/mysql") if Path(s).is_file()),None)
    if not cli: return ""
    sql="SELECT nome FROM mkradius.sis_provedor WHERE nome IS NOT NULL AND TRIM(nome) <> '' LIMIT 2;"
    out=run([cli,"--defaults-file=/etc/mysql/debian.cnf","--protocol=socket","--batch",
             "--raw","--skip-column-names","-e",sql])
    names=[clean(v) for v in out.splitlines() if clean(v)]
    return names[0] if len(names)==1 else ""
def provider():
    return override("provedor-nome") or legacy() or debian() or "Nao identificado"
def version():
    if override("versao"): return override("versao")
    try: src=Path("/opt/mk-auth/include/configure.php").read_text(errors="replace")
    except OSError: return "Nao identificada"
    vals=set(re.findall(r"(?<![0-9.])([0-9]{2}\.[0-9]{2})(?![0-9.])",src))
    return next(iter(vals)) if len(vals)==1 else "Nao identificada"
def address():
    out=run(["ip","-4","route","get","1.1.1.1"])
    m=re.search(r"\bsrc\s+(\d+\.\d+\.\d+\.\d+)",out)
    if m: return m.group(1)
    for line in run(["ip","-o","-4","addr","show","scope","global"]).splitlines():
        p=line.split()
        if len(p)>3 and not p[1].startswith(("docker","veth","br-","virbr")): return p[3].split("/")[0]
    return "Nao identificado"
mode=sys.argv[1] if len(sys.argv)>1 else "all"
if mode=="provider": print(provider())
elif mode=="version": print(version())
elif mode=="ip": print(address())
else:
    print("PROVEDOR:",provider()); print("VERSAO:",version()); print("IP:",address())
PY

cat > "$TMP/monitor" <<'PY'
#!/usr/bin/env python3
import os,re,shutil,subprocess,sys,time
from pathlib import Path
CW,CC,RW,RC,DW,DC,FW,FC=80,95,80,90,80,90,5,2
colors=sys.stdout.isatty() and os.environ.get("TERM","") not in ("","dumb") and "NO_COLOR" not in os.environ
BLUE="\033[94m" if colors else ""
GREEN="\033[32m" if colors else ""
ORANGE="\033[33m" if colors else ""
RED="\033[31m" if colors else ""
RESET="\033[0m" if colors else ""
severity=0
warnings=[]
def paint(v,c): return c+str(v)+RESET
def section(title):
    print()
    print(paint(("---------------- "+title+" "+"-"*52)[:52],"" if title=="SISTEMA" else BLUE))
def gib(v): return "{:.1f} GiB".format(v/1024**3)
def unavailable(name):
    global severity
    severity=max(severity,1)
    warnings.append(name+": sem medicao")
    print(paint(name+": INDISPONIVEL",ORANGE))
def alert(label,value,warning,critical,extra=0):
    global severity
    level=max(2 if value>=critical else 1 if value>=warning else 0,extra)
    severity=max(severity,level)
    state,color=("CRITICO",RED) if level==2 else ("ATENCAO",ORANGE) if level==1 else ("SAUDAVEL",GREEN)
    print("{}: {} {}".format(label,paint("{:.1f}%".format(value),color),paint("["+state+"]",color)))
    if level: warnings.append(label+": "+state)
def cpu():
    def snapshot():
        v=[int(x) for x in Path("/proc/stat").read_text().splitlines()[0].split()[1:]]
        return v[3]+(v[4] if len(v)>4 else 0),sum(v)
    print(paint("CPU: {} processadores logicos".format(os.cpu_count() or 0),BLUE))
    try:
        i1,t1=snapshot(); time.sleep(.35); i2,t2=snapshot()
        if t2<=t1: raise ValueError("amostra invalida")
        usage=max(0,min(100,100*(1-(i2-i1)/(t2-t1))))
        alert("UTILIZACAO CPU",usage,CW,CC)
    except (OSError,ValueError,IndexError): unavailable("CPU")
def memory():
    try:
        data={}
        for line in Path("/proc/meminfo").read_text().splitlines():
            k,v=line.split(":",1); data[k]=int(v.split()[0])*1024
        total=data["MemTotal"]
        available=data.get("MemAvailable")
        if available is None: available=data.get("MemFree",0)+data.get("Cached",0)+data.get("Buffers",0)
        available=max(0,min(total,available)); used=total-available
        print(paint("MEMORIA TOTAL: "+gib(total),BLUE))
        print("EM USO: "+gib(used))
        print("DISPONIVEL: "+gib(available))
        alert("UTILIZACAO RAM",100*used/total if total else 0,RW,RC)
    except (OSError,ValueError,KeyError,IndexError): unavailable("MEMORIA RAM")
def disk():
    try:
        total,used,free=shutil.disk_usage("/")
        free_gib=free/1024**3
        extra=2 if free_gib<FC else 1 if free_gib<FW else 0
        print()
        print(paint("DISCO TOTAL (/): "+gib(total),BLUE))
        print("EM USO: "+gib(used))
        print("LIVRE: "+gib(free))
        alert("UTILIZACAO DISCO",100*used/total if total else 0,DW,DC,extra)
        if extra: print(paint("ALERTA: apenas {:.1f} GiB livres".format(free_gib),RED if extra==2 else ORANGE))
    except OSError: unavailable("DISCO")
def timezone():
    name=None; custom=False
    try:
        p=Path("/etc/mksys/vpscloud-timezone")
        if p.is_file():
            candidate=p.read_text().strip()
            if re.fullmatch(r"[A-Za-z0-9_+./-]{1,100}",candidate) and ".." not in candidate and Path("/usr/share/zoneinfo",candidate).is_file():
                name,custom=candidate,True
    except (OSError,UnicodeError): pass
    if not name:
        try:
            p=Path("/etc/timezone")
            if p.is_file(): name=p.read_text().strip()
        except (OSError,UnicodeError): pass
    if not name:
        path=os.path.realpath("/etc/localtime")
        if path.startswith("/usr/share/zoneinfo/"): name=path[len("/usr/share/zoneinfo/"):]
    env=os.environ.copy()
    if custom: env["TZ"]=name
    try:
        out=subprocess.run(["date","+%d/%m/%Y %H:%M:%S|%Z %z"],stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL,universal_newlines=True,env=env,timeout=3,check=True).stdout.strip()
        now,zone=out.split("|",1)
        print("DATA E HORA: "+now)
        print("FUSO HORARIO: {} ({})".format(name or "Sistema",zone))
        if custom: print("ORIGEM DO FUSO: VPSCLOUD")
    except (OSError,ValueError,subprocess.SubprocessError): unavailable("DATA/HORA")
def uptime():
    try:
        seconds=int(float(Path("/proc/uptime").read_text().split()[0]))
        print("UPTIME: {} dias, {} horas e {} minutos".format(seconds//86400,(seconds%86400)//3600,(seconds%3600)//60))
    except (OSError,ValueError,IndexError): unavailable("UPTIME")
def processes():
    names=set()
    for p in Path("/proc").iterdir():
        if p.name.isdigit():
            try:
                n=(p/"comm").read_text().strip().lower()
                if n: names.add(n)
            except (OSError,UnicodeError): pass
    return names
# VPSCLOUD RADIUS HEALTH v3.0.2
# Busca indícios recentes nos logs; não faz requisição RADIUS nem reinicia serviços.
def radius_health():
    import datetime
    import re
    import shutil
    import subprocess

    now = datetime.datetime.now()
    events = set()
    sources = 0
    files = (
        "/var/log/freeradius/radius.log",
        "/var/log/radius/radius.log",
        "/var/log/syslog",
        "/var/log/daemon.log"
    )

    def check_line(line):
        lower = line.lower()
        if not ("ignoring duplicate packet" in lower or "unfinished request" in lower):
            return
        timestamp = None
        match = re.search(
            r"[A-Z][a-z]{2} [A-Z][a-z]{2} +"
            r"\d{1,2} \d{2}:\d{2}:\d{2} \d{4}", line
        )
        if match:
            try:
                timestamp = datetime.datetime.strptime(match.group(), "%a %b %d %H:%M:%S %Y")
            except ValueError:
                pass
        if timestamp is None:
            match = re.search(r"[A-Z][a-z]{2} +\d{1,2} \d{2}:\d{2}:\d{2}", line)
            if match:
                try:
                    timestamp = datetime.datetime.strptime(
                        str(now.year) + " " + match.group(), "%Y %b %d %H:%M:%S"
                    )
                except ValueError:
                    pass
        if timestamp is None:
            match = re.search(r"\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}", line)
            if match:
                try:
                    timestamp = datetime.datetime.strptime(
                        match.group().replace("T", " "), "%Y-%m-%d %H:%M:%S"
                    )
                except ValueError:
                    pass
        if timestamp is None:
            return
        age = (now - timestamp).total_seconds()
        if 0 <= age <= 300:
            events.add(line.strip())

    for filename in files:
        try:
            with open(filename, "rb") as file:
                file.seek(0, 2)
                size = file.tell()
                file.seek(max(0, size - 524288))
                content = file.read().decode("utf-8", errors="replace")
            sources += 1
            for line in content.splitlines()[-2000:]:
                check_line(line)
        except OSError:
            pass

    if shutil.which("journalctl"):
        for unit in ("freeradius", "radiusd"):
            try:
                p = subprocess.run(
                    ["journalctl", "--no-pager", "-u", unit, "--since", "-5 minutes", "-o", "short-iso"],
                    stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                    universal_newlines=True, timeout=2, check=False
                )
                if p.returncode == 0:
                    sources += 1
                    for line in p.stdout.splitlines()[-1000:]:
                        check_line(line)
            except (OSError, subprocess.TimeoutExpired):
                pass
    return len(events), sources

def service(label,names,paths,running,mandatory=False):
    global severity
    if running.intersection(names):
        state,color="ONLINE",GREEN
        if label=="FREERADIUS":
            errors,sources=radius_health()
            if errors>=3:
                state,color="DEGRADADO",RED
                severity=max(severity,2)
                warnings.append("FREERADIUS: {} erros recentes de fila".format(errors))
            else:
                state,color="ATIVO - AUTH NAO TESTADA",ORANGE
                severity=max(severity,1)
                if sources==0:
                    warnings.append("FREERADIUS: logs indisponiveis")
                else:
                    warnings.append("FREERADIUS: autenticacao nao verificada")
    elif any(Path(p).exists() for p in paths):
        state,color="INATIVO",RED
        if mandatory:
            severity=max(severity,2)
            warnings.append(label+": inativo")
    else:
        state,color="NAO DETECTADO",ORANGE
        if mandatory:
            severity=max(severity,1)
            warnings.append(label+": nao detectado")
    print("{:<19} {}".format(label+":",paint("["+state+"]",color)))
def services():
    try: running=processes()
    except OSError: unavailable("PROCESSOS"); return
    service("MYSQL / MARIADB",{"mysqld","mariadbd"},["/usr/sbin/mysqld","/usr/sbin/mariadbd"],running,True)
    service("FREERADIUS",{"freeradius","radiusd"},["/usr/sbin/freeradius","/usr/sbin/radiusd"],running,True)
    service("APACHE",{"apache2","httpd"},["/usr/sbin/apache2","/usr/sbin/httpd"],running,True)
    service("DOCKER",{"dockerd"},["/usr/bin/dockerd","/usr/sbin/dockerd"],running,False)
    try:
        enabled=Path("/sys/module/apparmor/parameters/enabled").read_text().strip().upper()
        state,color=("HABILITADO",GREEN) if enabled.startswith("Y") else ("DESABILITADO",ORANGE) if enabled.startswith("N") else ("DESCONHECIDO",ORANGE)
    except OSError: state,color="NAO DETECTADO",ORANGE
    print("{:<19} {}".format("APPARMOR:",paint("["+state+"]",color)))
def summary():
    section("STATUS GERAL")
    if severity>=2: print(paint("STATUS: CRITICO - VERIFICAR SERVIDOR",RED))
    elif severity==1: print(paint("STATUS: ATENCAO - VERIFICAR ALERTAS",ORANGE))
    else: print(paint("STATUS: SAUDAVEL - SEM ALERTAS DETECTADOS",GREEN))
    for w in warnings[:5]: print(paint("ALERTA: "+w,RED if severity>=2 else ORANGE))
def main():
    section("SISTEMA"); timezone(); uptime()
    section("RECURSOS"); cpu(); print(); memory(); disk()
    section("SERVICOS"); services(); summary()
if __name__=="__main__": main()
PY

cat > "$TMP/control" <<'SH'
#!/bin/bash
set -Eeuo pipefail
PROFILE=/etc/profile
ACTION=""
if [ "$#" -gt 0 ]; then ACTION="$1"; fi
if [ -z "$ACTION" ]; then
  case "$(basename "$0")" in
    mk-auth-on) ACTION=on ;;
    mk-auth-off) ACTION=off ;;
    mk-auth-status) ACTION=status ;;
    *) ACTION=help ;;
  esac
fi
status() {
  if grep -Eq '^[[:space:]]*/etc/mksys/mklogin\.sh[[:space:]]*$' "$PROFILE"; then
    echo "MENU AUTOMATICO: ATIVADO"
  else
    echo "MENU AUTOMATICO: DESATIVADO"
  fi
}
help_text() {
cat <<'EOF'
====================================================
      BRUNO FONTES - NETWORK CONSULTING
                MK AUTH CLOUD
====================================================
mk-auth           Abrir o menu original
mk-auth-on        Ativar menu automatico no SSH
mk-auth-off       Desativar menu automatico no SSH
mk-auth-status    Consultar estado do menu
mk-auth-hostname  Sugerir hostname (exige confirmacao)
mk-auth-help      Exibir ajuda
/usr/local/sbin/vpscloud-system-info  Ver recursos
----------------------------------------------------
VPSCLOUD - BRUNO FONTES - CONSULTING NETWORK
WhatsApp: (16) 98877-8656
https://vpscloud.net.br
====================================================
EOF
}
change() {
python3 - "$PROFILE" "$1" <<'PY'
import os,shutil,sys,tempfile
from pathlib import Path
from datetime import datetime
p=Path(sys.argv[1])
mode=sys.argv[2]
active="/etc/mksys/mklogin.sh"
inactive="# MKAUTH-MENU-AUTOMATICO-DESATIVADO"
valid={active,inactive,"# /etc/mksys/mklogin.sh"}
lines=p.read_text().splitlines(keepends=True)
matches=[i for i,line in enumerate(lines) if line.strip() in valid]
if len(matches)!=1: raise SystemExit("ERRO: chamada do menu nao identificada")
i=matches[0]
target=active if mode=="on" else inactive
if lines[i].strip()==target: print("Configuracao ja aplicada:",mode); sys.exit(0)
backup=str(p)+".bak-vpscloud-"+datetime.now().strftime("%Y%m%d-%H%M%S-%f")
shutil.copy2(p,backup)
lines[i]=target+"\n"
st=p.stat()
fd,tmp=tempfile.mkstemp(dir=str(p.parent),prefix=".profile-vpscloud-")
try:
    with os.fdopen(fd,"w") as file: file.writelines(lines)
    os.chmod(tmp,st.st_mode & 0o777)
    os.chown(tmp,st.st_uid,st.st_gid)
    os.replace(tmp,p)
finally:
    if os.path.exists(tmp): os.unlink(tmp)
print("Configuracao aplicada:",mode)
print("Backup:",backup)
PY
}
case "$ACTION" in
  on|off)
    [ "$(id -u)" -eq 0 ] || { echo "Execute como root"; exit 1; }
    change "$ACTION"; bash -n "$PROFILE"; status ;;
  status) status ;;
  help) help_text ;;
  *) help_text; exit 1 ;;
esac
SH

cat > "$TMP/hostname" <<'PY'
#!/usr/bin/env python3
import os,re,shutil,socket,subprocess,sys,unicodedata
from pathlib import Path
from datetime import datetime
IDENT="/usr/local/sbin/mk-auth-identify"
def run(args):
    return subprocess.run(args,stdout=subprocess.PIPE,stderr=subprocess.PIPE,
                          universal_newlines=True,timeout=15,check=False)
def normalize(text):
    text=unicodedata.normalize("NFKD",text)
    words=re.sub(r"[^a-z0-9]+"," ","".join(c for c in text if not unicodedata.combining(c)).lower()).split()
    ignored={"telecom","telecomunicacoes","internet","provedor","provedores","fibra","optica",
             "banda","larga","ltda","me","eireli","de","da","do","das","dos","e",
             "servicos","network","networks","comunicacoes"}
    return "".join(w for w in words if w not in ignored)[:24]
def main():
    if os.geteuid()!=0: sys.exit("Execute como root")
    if not sys.stdin.isatty(): sys.exit("Execute em terminal interativo")
    r=run([IDENT,"provider"])
    provider=r.stdout.strip()
    old=socket.gethostname().split(".")[0]
    print("MK AUTH CLOUD - HOSTNAME\nProvedor:",provider,"\nAtual:",old)
    if not provider or provider=="Nao identificado": sys.exit("Provedor nao identificado")
    short=normalize(provider)
    if not short: sys.exit("Nao foi possivel sugerir hostname")
    suggested="mkauth-"+short
    print("Sugerido:",suggested,"\n1 - Usar sugerido\n2 - Digitar outro\n0 - Cancelar")
    option=input("Opcao: ").strip()
    if option=="0": return
    if option=="1": new=suggested
    elif option=="2": new=input("Novo hostname: ").strip().lower()
    else: sys.exit("Opcao invalida")
    if not re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?",new): sys.exit("Hostname invalido")
    if new==old: print("Hostname ja configurado"); return
    print("Atual:",old,"Novo:",new)
    print("Verifique DNS, certificados, backups e integracoes.")
    if input("CONFIRMAR? [s/N]: ").strip().lower()!="s": print("Cancelado"); return
    hostfile=Path("/etc/hostname")
    hostsfile=Path("/etc/hosts")
    stamp=datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    edited=None
    if hostsfile.exists():
        output=[]
        for line in hostsfile.read_text().splitlines(keepends=True):
            if line.lstrip().startswith("#"): output.append(line); continue
            mainpart,sep,comment=line.partition("#")
            parts=mainpart.split()
            if len(parts)>=2 and parts[0]=="127.0.1.1" and old in parts[1:]:
                parts=[new if p==old else p for p in parts]
                line=" ".join(parts)+(" #"+comment.rstrip("\n") if sep else "")+"\n"
            output.append(line)
        edited="".join(output)
    for f in (hostfile,hostsfile):
        if f.exists():
            backup=f.with_name(f.name+".bak-vpscloud-"+stamp)
            shutil.copy2(f,backup)
            print("Backup:",backup)
    result=run(["hostnamectl","set-hostname",new] if shutil.which("hostnamectl") else ["hostname",new])
    if result.returncode!=0: sys.exit("Falha: "+result.stderr)
    hostfile.write_text(new+"\n")
    if edited is not None: hostsfile.write_text(edited)
    print("Hostname atualizado:",new)
if __name__=="__main__":
    try: main()
    except (KeyboardInterrupt,EOFError): print("Cancelado"); sys.exit(1)
PY

cat > "$TMP/banner" <<'SH'
#!/bin/sh
# BRUNO FONTES - NETWORK CONSULTING
# MK AUTH CLOUD - VPSCLOUD v3.0.2
case "$-" in *i*) ;; *) return 0 2>/dev/null || exit 0 ;; esac
[ -t 1 ] || return 0 2>/dev/null || exit 0
[ -n "$SSH_TTY" ] || return 0 2>/dev/null || exit 0
[ "$(id -u)" -eq 0 ] || return 0 2>/dev/null || exit 0
if grep -Eq '^[[:space:]]*/etc/mksys/mklogin\.sh[[:space:]]*$' /etc/profile; then
  return 0 2>/dev/null || exit 0
fi
if [ -n "$TERM" ] && [ "$TERM" != dumb ]; then printf '\033[2J\033[H'; fi
IDENT=/usr/local/sbin/mk-auth-identify
MONITOR=/usr/local/sbin/vpscloud-system-info
PROVEDOR="$("$IDENT" provider 2>/dev/null || true)"
VERSAO="$("$IDENT" version 2>/dev/null || true)"
IP="$("$IDENT" ip 2>/dev/null || true)"
PHP_VERSAO="$(php -r 'echo PHP_VERSION;' 2>/dev/null || true)"
HOST="$(hostname 2>/dev/null || true)"
KERNEL="$(uname -r 2>/dev/null || true)"
[ -n "$PROVEDOR" ] || PROVEDOR="Nao identificado"
[ -n "$VERSAO" ] || VERSAO="Nao identificada"
[ -n "$IP" ] || IP="Nao identificado"
[ -n "$PHP_VERSAO" ] || PHP_VERSAO="Nao identificada"
printf '\n'
printf '%s\n' '===================================================='
printf '%s\n' '      BRUNO FONTES - NETWORK CONSULTING'
printf '%s\n' '                MK AUTH CLOUD'
printf '%s\n' '===================================================='
printf '%s\n' '--------------- DADOS DO PROVEDOR ------------------'
printf 'PROVEDOR: %s\n' "$PROVEDOR"
printf 'VERSAO MK-AUTH: %s\n' "$VERSAO"
printf 'VERSAO PHP: %s\n' "$PHP_VERSAO"
printf '\n'
printf '%s\n' '---------------- SERVIDOR --------------------------'
printf 'HOSTNAME: %s\n' "$HOST"
printf 'IP PRINCIPAL: %s\n' "$IP"
printf 'KERNEL LINUX: %s\n' "$KERNEL"
if [ -x "$MONITOR" ]; then "$MONITOR" 2>/dev/null || echo 'MONITORAMENTO: INDISPONIVEL'; fi
printf '\n'
printf '%s\n' '----------------------------------------------------'
printf '%s\n' 'ABRIR MENU MK-AUTH:    mk-auth'
printf '%s\n' 'CONSULTAR COMANDOS:    mk-auth-help'
printf '%s\n' '----------------------------------------------------'
printf '%s\n' 'Todos os direitos reservados.'
printf '%s\n' 'VPSCLOUD - BRUNO FONTES - CONSULTING NETWORK'
printf '%s\n' 'WhatsApp: (16) 98877-8656'
printf '%s\n' 'https://vpscloud.net.br'
printf '%s\n' '===================================================='
printf '\n'
SH

echo "===== VALIDANDO SINTAXE ====="
bash -n "$TMP/control"
sh -n "$TMP/banner"
python3 - "$TMP/identify" "$TMP/monitor" "$TMP/hostname" <<'PY'
import ast,sys
from pathlib import Path
for f in sys.argv[1:]:
    ast.parse(Path(f).read_text())
    print("[OK] ",Path(f).name)
PY
chmod 755 "$TMP/identify" "$TMP/monitor"
echo "===== TESTE PRE-INSTALACAO ====="
"$TMP/identify"
NO_COLOR=1 "$TMP/monitor"

STAMP=$(date +%Y%m%d-%H%M%S-%N)
BACKUP=/etc/mksys/vpscloud-backup-v3.0.2-$STAMP
install -d -m 700 "$BACKUP"
cp -a /etc/profile "$BACKUP/profile"
for f in "$IDENT" "$MONITOR" "$CONTROL" "$HOSTTOOL" "$BANNER" "$VERSION"; do
  if [ -f "$f" ]; then cp -a "$f" "$BACKUP/$(basename "$f")"; fi
done
echo "[OK] Backup: $BACKUP"
install -m 755 "$TMP/identify" "$IDENT"
install -m 755 "$TMP/monitor" "$MONITOR"
install -m 755 "$TMP/control" "$CONTROL"
install -m 755 "$TMP/hostname" "$HOSTTOOL"
install -m 644 "$TMP/banner" "$BANNER"
for action in on off status help; do ln -sfn "$CONTROL" "$BIN/mk-auth-$action"; done
ln -sfn "$HOSTTOOL" "$BIN/mk-auth-hostname"
if [ ! -e "$BIN/mk-auth" ] && [ ! -L "$BIN/mk-auth" ]; then
  ln -s /opt/mk-auth/bin/mk-auth "$BIN/mk-auth"
fi
"$CONTROL" off
bash -n /etc/profile
echo "===== VALIDACAO FINAL ====="
"$IDENT"
NO_COLOR=1 "$MONITOR" >/dev/null
for c in mk-auth mk-auth-help mk-auth-on mk-auth-off mk-auth-status mk-auth-hostname; do
  command -v "$c" >/dev/null || { echo "[ERRO] Comando ausente: $c"; exit 1; }
done
P="$("$IDENT" provider)"
V="$("$IDENT" version)"
I="$("$IDENT" ip)"
if [ -z "$P" ] || [ "$P" = "Nao identificado" ] || [ -z "$V" ] || [ "$V" = "Nao identificada" ] || [ -z "$I" ] || [ "$I" = "Nao identificado" ]; then
  echo "[AVISO] Identificacao incompleta. Backup: $BACKUP"
  exit 1
fi
printf '3.0.2\n' > "$VERSION"
chmod 644 "$VERSION"
echo "===================================================="
echo "[OK] MK AUTH CLOUD v3.0.2 INSTALADO"
echo "[OK] Provedor: $P"
echo "[OK] Versao MK-AUTH: $V"
echo "[OK] IP: $I"
"$CONTROL" status
echo "Backup: $BACKUP"
echo "Nenhum servico reiniciado; hostname preservado."
echo "Abra nova sessao SSH mantendo a atual aberta."
echo "===================================================="
