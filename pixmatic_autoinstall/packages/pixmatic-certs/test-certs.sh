#!/bin/bash
# Certificados ficticios para las pruebas: una CA raíz y una intermedia (como las
# de la FNMT), dos personas (.p12 sin contraseña) y el servidor.
# Uso: test-certs.sh <directorio nuevo>
set -euo pipefail
umask 077
mkdir "$1"; cd "$1"; mkdir p12
new() { openssl req -newkey rsa:2048 -noenc -keyout "$1.key" -out "$1.csr" -subj "$2" 2> /dev/null; }
sign() {  # <nombre> <CA> <extensiones>
    openssl x509 -req -in "$1.csr" -CA "$2.pem" -CAkey "$2.key" -days 90 -out "$1.pem" \
        -extfile <(printf '%b' "$3") 2> /dev/null
}
openssl req -x509 -newkey rsa:2048 -noenc -days 90 -subj "/C=ES/O=PRUEBA/CN=CA raiz de prueba" \
    -keyout ca.key -out ca.pem 2> /dev/null
new sub "/C=ES/O=PRUEBA/CN=CA usuarios de prueba"
sign sub ca "basicConstraints=critical,CA:true\nkeyUsage=critical,keyCertSign,cRLSign\n"
for p in "uno:ANA PRUEBA UNO - 00000001A" "dos:LUIS PRUEBA DOS - 00000002B"; do
    new "${p%%:*}" "/C=ES/CN=${p#*:}"
    sign "${p%%:*}" sub "keyUsage=critical,digitalSignature,nonRepudiation,keyEncipherment\nextendedKeyUsage=clientAuth\n"
    openssl pkcs12 -export -inkey "${p%%:*}.key" -in "${p%%:*}.pem" -certfile <(cat sub.pem ca.pem) \
        -passout pass: -out "p12/${p%%:*}.p12"
done
new server "/CN=localhost"
sign server ca "subjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\n"
cat ca.pem sub.pem > clients.pem   # como los servidores reales, que ya tienen la intermedia
