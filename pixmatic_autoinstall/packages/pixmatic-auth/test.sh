#!/bin/bash
# Pruebas del servicio y del módulo PAM sin root, contra un LUKS2 en un
# fichero y un TPM emulado: no tocan el TPM, el PAM ni el disco del equipo.
# Necesita: swtpm, tpm2-tools y pam_wrapper (o TEST_ROOT con esos paquetes
# descomprimidos). De las llaves FIDO2 solo cubre, simulado, que haya varias
# conectadas (para el resto hace falta una real); tampoco el sandbox de la unidad de systemd.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
root="${TEST_ROOT:-}"
libs="${root}/usr/lib:${root}/usr/lib/swtpm"
work="$(mktemp -d)"
port=$((20000 + RANDOM % 10000))
pids=()
trap 'kill "${pids[@]}" 2>/dev/null || :; rm -rf "${work}"' EXIT

make -s
export SYSTEMD_TPM2_DEVICE="swtpm:host=127.0.0.1,port=${port}"
export TPM2TOOLS_TCTI="${SYSTEMD_TPM2_DEVICE}"
tpm() { LD_LIBRARY_PATH="${libs}" "${root}/usr/bin/tpm2" "$@"; }

mkdir "${work}/tpm" "${work}/state" "${work}/pam"
LD_LIBRARY_PATH="${libs}" "${root}/usr/bin/swtpm" socket --tpm2 --tpmstate "dir=${work}/tpm" \
    --server "type=tcp,port=${port}" --ctrl "type=tcp,port=$((port + 1))" \
    --flags not-need-init,startup-clear &
pids+=($!)
sleep 1
tpm dictionarylockout --setup-parameters --max-tries=32 --recovery-time=600 --lockout-recovery-time=600

new_luks() {  # <fichero> <opciones de systemd-cryptenroll...>
    local img="$1"; shift
    truncate -s 32M "${img}"
    printf temp | cryptsetup luksFormat -q --type luks2 --pbkdf pbkdf2 --pbkdf-force-iterations 1000 "${img}" -
    PASSWORD=temp NEWPIN="${NEWPIN:-}" systemd-cryptenroll --tpm2-device="${SYSTEMD_TPM2_DEVICE}" --tpm2-pcrs= \
        "$@" "${img}" > /dev/null
}
# Argon2id barato: por defecto, systemd 262 usaría 2 s y gigas de RAM por PIN
NEWPIN=2468 new_luks "${work}/pin.img" --tpm2-with-pin=yes \
    --tpm2-argon2id-memory=64M --tpm2-argon2id-iterations=1
new_luks "${work}/nopin.img" --tpm2-with-pin=no
new_luks "${work}/none.img" --tpm2-with-pin=no
systemd-cryptenroll --wipe-slot=tpm2 "${work}/none.img" > /dev/null

config() {  # <imagen> [líneas...]
    local img="$1"; shift
    printf '%s\n' "user=$(id -un)" "luks_device=${work}/${img}" "state_dir=${work}/state" \
        "tcti=${SYSTEMD_TPM2_DEVICE}" "$@" > "${work}/auth.conf"
}
# Número de llaves conectadas, simulado: el que diga el fichero "keys"
cat > "${work}/keys.c" <<'EOC'
#include <fido.h>
#include <stdio.h>
#include <stdlib.h>
int fido_dev_info_manifest(fido_dev_info_t *list, size_t max, size_t *found) {
    (void)list, (void)max;
    FILE *f = fopen(getenv("TEST_KEYS"), "re");
    if (!f || fscanf(f, "%zu", found) != 1)
        abort();
    fclose(f);
    return FIDO_OK;
}
EOC
gcc -shared -fPIC -o "${work}/keys.so" "${work}/keys.c"
export TEST_KEYS="${work}/keys"
echo 0 > "${TEST_KEYS}"
config pin.img
systemd-socket-activate --accept --inetd --seqpacket -l "${work}/sock" -E SYSTEMD_TPM2_DEVICE \
    -E TEST_KEYS -E "LD_PRELOAD=${work}/keys.so" \
    "${PWD}/pixmatic-authd" "${work}/auth.conf" 2> "${work}/log" &
pids+=($!)
sleep 1

pam_service() {  # <nombre> <argumentos del módulo>
    printf 'auth sufficient %s/pam_pixmatic.so socket=%s/sock %s\nauth required pam_deny.so\n' \
        "${PWD}" "${work}" "$2" > "${work}/pam/$1"
}
pam_service both ""
pam_service polkit-1 ""
pam_service tpm "methods=tpm2 tries=1"
pam_service key "methods=fido2"
pam_service bad "methods=tpm"

failed=0
check() {  # <descripción> <OK|FAIL> <servicio> <respuestas, una por línea> [texto esperado]
    local out result=FAIL
    out="$(printf '%b' "$4" | PAM_WRAPPER=1 PAM_WRAPPER_SERVICE_DIR="${work}/pam" \
        LD_PRELOAD="${root}/usr/lib/libpam_wrapper.so" ./pixmatic-auth-check "$3" 2>&1)" && result=OK
    out_last="${out}"
    if [[ ${result} == "$2" && ${out} == *"${5:-}"* ]]; then
        echo "ok    $1"
    else
        echo "FAIL  $1: ${result}, expected $2 ${5:-}"$'\n'"${out}"; failed=1
    fi
}
counter() { tpm getcap properties-variable | awk '/LOCKOUT_COUNTER/ {print strtonum($2)}'; }
reset() { rm -f "${work}"/state/*; tpm dictionarylockout --clear-lockout; }

check "PIN correcto"                          OK   both '2468\n'
check "PIN malo y luego bueno"                OK   both '1111\n2468\n' "PIN incorrecto"
check "acertar borra nuestro contador"        OK   tpm  '2468\n'
check "PIN malo"                              FAIL tpm  '1111\n' "PIN incorrecto"
reset
check "Intro en blanco pasa a la llave"       FAIL both '\n\n' "PIN de la llave"
[[ $(counter) == 0 ]] && echo "ok    Intro en blanco no gasta intentos" || { echo "FAIL  contador $(counter)"; failed=1; }
check "un espacio pasa a la llave"            FAIL both ' \n\n' "PIN de la llave"
[[ $(counter) == 0 ]] && echo "ok    un espacio no gasta intentos" || { echo "FAIL  contador $(counter)"; failed=1; }
check "polkit: un espacio pasa a la llave"    FAIL polkit-1 ' \n1234\n' "PIN de la llave"
check "polkit: PIN correcto"                  OK   polkit-1 '2468\n' "espacio e Intro"
check "polkit: ida y vuelta entre PIN y llave" OK polkit-1 '\n\n\n\n2468\n'
check "polkit: PIN malo tres veces"           FAIL polkit-1 '1111\n1111\n1111\n1111\n' "PIN incorrecto"
[[ ${out_last} != *"PIN de la llave"* ]] && echo "ok    polkit: tras fallar no pide la llave" || { echo "FAIL  pide la llave"; failed=1; }
reset
check "sin llave conectada o inscrita"        FAIL both '\n1234\n' "Llave no disponible"
echo 2 > "${TEST_KEYS}"
check "dos llaves: termina"                   FAIL both '\n1234\n' "varias llaves"
[[ ${out_last} != *"PIN de la llave"* ]] && echo "ok    dos llaves: sin pedir el PIN" || { echo "FAIL  pide el PIN"; failed=1; }
check "dos llaves y PIN del TPM"              OK   both '2468\n'
check "dos llaves, solo FIDO2: no la prueba"  FAIL key  '1234\n' "varias llaves"
echo 0 > "${TEST_KEYS}"
check "argumento desconocido"                 FAIL bad  '2468\n'
check "PIN larguísimo"                        FAIL tpm  "$(printf '1%.0s' {1..300})\n"

reset
config pin.img tpm2_max_failures=5
for _ in {1..5}; do check "fallo" FAIL tpm '1111\n' "incorrecto"; done
check "bloqueado: ni el PIN bueno"            FAIL tpm  '2468\n' "bloqueado"
[[ $(counter) == 5 ]] && echo "ok    bloqueado no llega al TPM" || { echo "FAIL  contador $(counter)"; failed=1; }
config pin.img tpm2_max_failures=5 lock_seconds=1; sleep 2
check "tras la espera, el PIN bueno entra"    OK   tpm  '2468\n'
config pin.img tpm2_max_failures=5

reset
clients=()
for _ in {1..12}; do
    printf '1111\n' | PAM_WRAPPER=1 PAM_WRAPPER_SERVICE_DIR="${work}/pam" \
        LD_PRELOAD="${root}/usr/lib/libpam_wrapper.so" ./pixmatic-auth-check tpm &> /dev/null &
    clients+=($!)
done
wait "${clients[@]}" || :
[[ $(counter) == 5 ]] && echo "ok    12 intentos a la vez: solo 5 llegan al TPM" || { echo "FAIL  contador $(counter)"; failed=1; }

reset
tpm dictionarylockout --setup-parameters --max-tries=6 --recovery-time=600 --lockout-recovery-time=600
config pin.img tpm2_max_failures=0
for _ in {1..5}; do check "fallo (límite 6 del TPM)" FAIL tpm '1111\n' "incorrecto"; done
check "con 5 fallos, el PIN bueno entra"      OK   tpm  '2468\n'
check "sexto fallo"                           FAIL tpm  '1111\n' "incorrecto"
check "TPM bloqueado: ni el PIN bueno"        FAIL tpm  '2468\n' "bloqueado"
[[ $(counter) == 6 ]] && echo "ok    ningún límite antes que el del TPM" || { echo "FAIL  contador $(counter)"; failed=1; }

reset
config nopin.img
check "token sin PIN: no vale cualquier texto" FAIL tpm '1111\n' "no disponible"
for img in none.img nopin.img; do
    config "${img}"
    check "${img}: sin PIN inscrito, directamente la llave" FAIL both '1234\n' "PIN de la llave"
    [[ ${out_last} != *"PIN del TPM"* ]] && echo "ok    sin preguntar el PIN del TPM" || { echo "FAIL  pregunta el PIN"; failed=1; }
done
echo 2 > "${TEST_KEYS}"
check "sin PIN y dos llaves: pregunta y no la prueba" FAIL both '1234\n' "varias llaves"
echo 0 > "${TEST_KEYS}"
config pin.img; sed -i 's/^user=.*/user=nobody/' "${work}/auth.conf"
check "usuario distinto del configurado"      FAIL tpm  '2468\n'
sed -i 's/^user=.*/user=/' "${work}/auth.conf"
check "sin usuario configurado"               FAIL tpm  '2468\n'
echo "basura" > "${work}/auth.conf"
check "configuración no válida"               FAIL tpm  '2468\n' "no disponible"

(( failed == 0 )) && echo "Todo bien" || { echo "--- log del servicio"; cat "${work}/log"; exit 1; }
