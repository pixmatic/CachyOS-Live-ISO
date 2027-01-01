# Rust (decisiones §8): el paquete rustup no trae ningún compilador; lo descarga esto, en
# ~/.rustup. Detrás de chezmoi, que espera a la red.
installed rustup || return 0

for attempt in 1 2 3; do
    if as_user rustup default stable < /dev/null; then break; fi
    (( attempt < 3 )) || die "cannot install the stable Rust toolchain"
    sleep 5
done
[[ "$(as_user rustup default)" == stable-* ]] || die "stable is not the default Rust toolchain"
as_user rustc --version
as_user cargo --version
