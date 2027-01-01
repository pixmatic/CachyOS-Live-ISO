# Gestos del ratón (decisiones §47): los de ~/.config/mouse-gestures.json, que trae chezmoi,
# para Cesturefy (Chromium) y Gesturefy (Firefox). Las extensiones se instalan después, al
# abrir cada navegador, y los encuentran. Solo escribe ficheros, sin abrir los navegadores ni
# comprobar el resultado: si algo cambia en ellos, saldrían los gestos de serie.
gestures="${home}/.config/mouse-gestures.json"
[[ -e ${gestures} ]] || return 0

# Chromium guarda los datos de cada extensión en un LevelDB: aquí, uno con una sola escritura
if installed chromium; then
    as_user python3 - "${gestures}" \
        "${home}/.config/chromium/Default/Local Extension Settings/bifgfhokfobhebifcogneljkpaaloonp" <<'EOF'
import json, os, struct, sys

source, target = sys.argv[1:]
os.umask(0o077)
if os.path.exists(target):
    sys.exit()

def varint(n):
    out = b""
    while n > 127:
        out += bytes([n & 127 | 128])
        n >>= 7
    return out + bytes([n])

def text(data):
    return varint(len(data)) + data

def record(data):   # un registro entero en un bloque de 32 KiB, con su CRC-32C
    assert len(data) <= 32768 - 7, "too many gestures"
    crc = 0xFFFFFFFF
    for byte in b"\x01" + data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0x82F63B78 if crc & 1 else 0)
    crc ^= 0xFFFFFFFF
    crc = ((crc >> 15 | crc << 17) + 0xA282EAD8) & 0xFFFFFFFF
    return struct.pack("<IHB", crc, len(data), 1) + data

with open(source) as file:
    settings = json.load(file)
batch = struct.pack("<QI", 1, len(settings))
for key, value in settings.items():
    batch += b"\x01" + text(key.encode()) + text(json.dumps(value).encode())
# Comparador, número del log, siguiente fichero y última secuencia
manifest = b"\x01" + text(b"leveldb.BytewiseComparator") + b"\x02\x03" + b"\x03\x04" + b"\x04\x00"

os.makedirs(target)
for name, data in (("000003.log", record(batch)), ("MANIFEST-000002", record(manifest)),
                   ("CURRENT", b"MANIFEST-000002\n")):
    with open(os.path.join(target, name), "wb") as file:
        file.write(data)
EOF
fi

# Firefox importa storage.js, el formato antiguo, al instalar la extensión; para eso está
# keepStorageOnUninstall en el módulo firefox. El perfil se crea aquí, vacío, y [Install...]
# lo hace predeterminado: el número sale de la ruta /usr/lib/firefox.
firefox_dir="${home}/.config/mozilla/firefox"
if installed firefox && [[ ! -e ${firefox_dir}/profiles.ini ]]; then
    gesturefy="{506e023c-7f2b-40a3-8066-bc5deb40aebe}"
    profile="${firefox_dir}/${username}.default-release"
    as_user mkdir -p "${home}/.config"
    as_user mkdir -p -m700 "${home}/.config/mozilla" "${firefox_dir}" "${profile}"
    as_user mkdir -p "${profile}/browser-extension-data/${gesturefy}"
    as_user cp "${gestures}" "${profile}/browser-extension-data/${gesturefy}/storage.js"
    # Permiso opcional, para reabrir pestañas
    jq -n --arg id "${gesturefy}" '{ ($id): { permissions: ["sessions"], origins: [], data_collection: [] } }' \
        | as_user tee "${profile}/extension-preferences.json" > /dev/null
    as_user tee "${firefox_dir}/profiles.ini" > /dev/null <<EOF
[Install4F96D1932A9F858E]
Default=${profile##*/}
Locked=1

[Profile0]
Name=default-release
IsRelative=1
Path=${profile##*/}

[General]
StartWithLastProfile=1
Version=2
EOF
fi
