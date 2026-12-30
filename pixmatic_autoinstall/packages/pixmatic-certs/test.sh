#!/bin/bash
# Pruebas sin root y sin ventana, con personas ficticias y una autorización
# simulada: Chromium y Firefox contra un servidor web local que exige certificado.
# No toca el servicio, los certificados ni los perfiles del equipo. No cubre
# polkit ni el sandbox de la unidad de systemd. Necesita bubblewrap.
set -euo pipefail
src="$(dirname "$(readlink -f "$0")")"
work="$(mktemp -d "${XDG_RUNTIME_DIR}/pxc.XXXX")"   # corto: la ruta de un socket admite 107
pids=()
trap 'kill "${pids[@]}" 2> /dev/null || :; rm -rf "${work}"' EXIT
cd "${work}"
mkdir build run etc etc/firefox etc/firefox/policies etc/chromium etc/chromium/policies etc/chromium/policies/managed
cp "${src}"/{Makefile,proto.h,pixmatic-certd.c,pixmatic-pkcs11.c} build/
make -s -C build
"${src}/test-certs.sh" "${work}/c"
rm c/p12/dos.p12   # Firefox elige solo: que haya una persona
export PIXMATIC_CERTS_SOCKET="${work}/s"
module="${work}/build/pixmatic-pkcs11.so"

# Autorización simulada: segundos y código, de <nombre>/auth. El nombre, de la ruta
# del perfil en la línea de órdenes del navegador
cat > auth <<EOC
#!/bin/bash
name="\$(tr '\0' ' ' < "/proc/\${4%%,*}/cmdline" | grep -oE '/[a-z0-9]+/p( |\$)' | head -n 1 | cut -d/ -f2)"
echo "\${name} \$8" >> "${work}/auth.log"
read -r delay code < "${work}/\${name}/auth"
sleep "\${delay}"; exit "\${code}"
EOC
chmod +x auth; touch auth.log
serve() {  # <socket> <usuario>
    systemd-socket-activate --accept --seqpacket --inetd -E "RUNTIME_DIRECTORY=${work}/run" -l "$1" \
        build/pixmatic-certd "${work}/c/p12" "$2" "${work}/auth" 2>> certd.log &
    pids+=($!)
}
serve "${work}/s" "$(id -un)"
serve "${work}/other" nobody
python3 "${src}/test-server.py" "${work}/c" > srv.log 2>&1 &
pids+=($!)

# Las políticas: la del paquete para Firefox, y en Chromium, elegir sin preguntar
sed "s#/usr/lib/pixmatic/pixmatic-pkcs11.so#${module}#" "${src}/firefox-policies.json" > etc/firefox/policies/policies.json
python3 - > etc/chromium/policies/managed/t.json <<'EOC'
import json
f = {"SUBJECT": {"CN": "ANA PRUEBA UNO - 00000001A"}}
print(json.dumps({"AutoSelectCertificateForUrls": [json.dumps({"pattern": f"https://localhost:{p}", "filter": f}) for p in (8443, 8444)]}))
EOC
box() { bwrap --dev-bind / / --overlay-src /etc --overlay-src "${work}/etc" --tmp-overlay /etc \
    --setenv HOME "${work}/$1" --unsetenv XDG_DATA_HOME --unsetenv XDG_CONFIG_HOME \
    -- "${@:2}"; }
nss() {  # <directorio>, como el primer arranque
    mkdir -p "$1"
    certutil -N -d "sql:$1" --empty-password
    certutil -A -d "sql:$1" -n ca -t C,, -i c/ca.pem
}
browser() {  # <nombre> <chromium|firefox> <retraso> <código> <puerto> <segundos>
    local url="https://localhost:$5/"
    mkdir "$1"; echo "$3 $4" > "$1/auth"
    if [[ $2 == chromium ]]; then
        nss "$1/.local/share/pki/nssdb"
        modutil -dbdir "sql:$1/.local/share/pki/nssdb" -add pixmatic -libfile "${module}" -force &> /dev/null < /dev/null
        box "$1" timeout "$6" chromium --headless=new --no-sandbox --disable-gpu \
            --user-data-dir="${work}/$1/p" --dump-dom "${url}" > "$1.out" 2>&1 || :
    else
        nss "$1/p"
        echo 'user_pref("security.default_personal_cert", "Select Automatically");' > "$1/p/user.js"
        box "$1" timeout "$6" firefox --headless --profile "${work}/$1/p" \
            --screenshot "${work}/$1.png" "${url}" > "$1.out" 2>&1 || :
        [[ ! -s $1.png ]] || echo "Identificado" >> "$1.out"
    fi
}
sleep 1
browser c13 chromium 1 0 8443 20 & t=($!)
browser c12 chromium 1 0 8444 20 & t+=($!)
browser cno chromium 0 1 8443 10 & t+=($!)
# Chromium corta a los 30 s, y no se puede cambiar; Firefox también, sin la política
browser cslow chromium 25 0 8443 40 & t+=($!)
browser f13 firefox 1 0 8443 25 & t+=($!)
browser f12 firefox 1 0 8444 25 & t+=($!)
browser fno firefox 0 1 8443 10 & t+=($!)
browser fslow firefox 35 0 8443 50 & t+=($!)
wait "${t[@]}"

failed=0
check() { if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; failed=1; fi; }
asked() { grep -c "^$1 " auth.log || :; }
for b in c f; do
    n=Chromium; [[ $b == c ]] || n=Firefox
    for v in 13 12; do
        check "${n}, TLS 1.${v#1}: se identifica" "grep -q Identificado ${b}${v}.out"
        check "${n}, TLS 1.${v#1}: una sola autorización" "[[ \$(asked ${b}${v}) == 1 ]]"
    done
    check "${n}: sin autorizar no entra" "! grep -q Identificado ${b}no.out && [[ \$(asked ${b}no) -ge 1 ]]"
    check "${n}: espera $([[ $b == c ]] && echo 25 || echo 35) s" "grep -q Identificado ${b}slow.out"
done
check "otro usuario: no ve nada" "[[ \$(python3 -c '
import socket, struct, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET); s.connect(sys.argv[1])
s.send(struct.pack(\"=II20sIIII\", 1, 1, b\"\", 0, 0, 0, 0)); r = s.recv(9999); print(len(r), *struct.unpack(\"=III\", r[:12]))
' ${work}/other) == '12 1 2 0' ]]"
(( failed == 0 )) && echo "Todo bien" || { cp -r auth.log srv.log certd.log ./*.out "${TEST_LOGS:-/dev/null}" 2> /dev/null; exit 1; }
