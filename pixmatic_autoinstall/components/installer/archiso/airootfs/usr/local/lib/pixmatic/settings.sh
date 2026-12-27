# shellcheck shell=bash
#
# Lectura de settings.jsonc. Lo usan pixmatic-install, en el live, y el script
# de primer arranque, en el sistema instalado. Se carga con ".", no se ejecuta.

config="/etc/pixmatic/settings.jsonc"
[[ -r ${config} ]] || { echo "ERROR: cannot read ${config}" >&2; exit 1; }
# Solo se quitan líneas de comentario completas, para no tocar valores que
# contengan // (p. ej. URLs). "|| true": grep sale con 1 si no queda nada
json="$(grep -Ev '^[[:space:]]*//' "${config}" || true)"
jq -e 'type == "object"' <<< "${json}" > /dev/null 2>&1 \
    || { echo "ERROR: ${config}: not a JSON object once // lines are removed" \
              "(check: grep -Ev '^[[:space:]]*//' ${config} | jq .)" >&2; exit 1; }

# cfg <clave> [defecto]: sin defecto, la clave es obligatoria
cfg() {
    jq -r --arg k "$1" --arg d "${2-}" --argjson req "$(( $# < 2 ))" \
        'if has($k) then .[$k] elif $req == 1 then error("missing key: \($k)") else $d end' \
        <<< "${json}"
}
