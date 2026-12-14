# Sustituye a util-iso.sh:gen_iso_fn() en la copia de build/ (build.sh añade
# la carga de este fichero al final de la copia de util-iso.sh, con cualquier
# perfil): nombre fijo, sin la fecha de upstream
# (cachyos-<perfil>-linux-AAMMDD), para que la ISO y su pkgs.txt tengan
# siempre la misma ruta. build.sh define PIXMATIC_ISO_NAME y comprueba que la
# ISO sale con ese nombre (si upstream deja de usar gen_iso_fn, fallará ahí).
gen_iso_fn(){
    echo "${PIXMATIC_ISO_NAME:?}"
}
