# Firefox (decisiones §41), con políticas del sistema: solo lo que no trae la cuenta de
# Firefox al iniciar sesión. Para verlas aplicadas: about:policies
installed firefox || return 0
policy="/etc/firefox/policies/policies.json"

policy_json="$(jq -n '{ policies: {
    ShowHomeButton: true,

    # En lugar de los cuatro de serie. Solo al crear el perfil.
    Containers: { Default: [
        { name: "Account 2", icon: "circle", color: "blue" },
        { name: "No account", icon: "circle", color: "yellow" }
    ] },

    # DuckDuckGo y ninguno más. Los nombres dependen del idioma y de la región.
    SearchEngines: {
        Default: "DuckDuckGo",
        Remove: ["Google", "Bing", "Ecosia", "Perplexity", "Qwant", "Wikipedia (es)", "Wikipedia (en)", "eBay"]
    },

    # Contraseñas, en Bitwarden: ni guardarlas ni preguntar
    PasswordManagerEnabled: false,

    # Extensiones fijadas en la barra al instalarlas la cuenta, que no sincroniza la barra
    ExtensionSettings: {
        "uBlock0@raymondhill.net": { default_area: "navbar" },
        "addon@darkreader.org": { default_area: "navbar" },
        "{446900e4-71c2-419f-a6a7-df9c091e268b}": { default_area: "navbar" }   # Bitwarden
    },

    # Ninguna web puede enviarlas ni pedir permiso
    Permissions: { Notifications: { BlockNewRequests: true, Locked: true } },

    DNSOverHTTPS: { Enabled: false, Locked: true },
    DisableTelemetry: true,
    DisableFirefoxStudies: true,

    # Sin IA. Firefox cuenta el traductor como tal: se queda, pero sin ofrecerse solo.
    AIControls: {
        Default: { Value: "blocked", Locked: true },
        Translations: { Value: "available", Locked: false }
    },

    Preferences: {
        "browser.translations.automaticallyPopup": { Value: false, Status: "default" },
        # Pestañas verticales, que se expanden al pasar el ratón
        "sidebar.verticalTabs": { Value: true, Status: "default" },
        "sidebar.visibility": { Value: "expand-on-hover", Status: "default" },
        # Para que Gesturefy importe los gestos al instalarse (módulo gestures). A cambio, los
        # datos de las extensiones se quedan en el perfil al desinstalarlas.
        "extensions.webextensions.keepStorageOnUninstall": { Value: true, Status: "default" }
    }
} }')"

# Firefox solo lee este fichero, y pixmatic-certs trae ahí lo de los certificados: se
# añade a lo que haya. Es un fichero de configuración del paquete: pacman lo respeta.
before="{}"
[[ ! -e ${policy} ]] || before="$(jq . "${policy}")"
merged="$(jq -n --argjson a "${before}" --argjson b "${policy_json}" '$a * $b')"
install -Dm644 /dev/stdin "${policy}" <<< "${merged}"
is true "$(jq --argjson a "${before}" --argjson b "${policy_json}" \
    '. as $p | ($p * $a) == $p and ($p * $b) == $p' "${policy}")" "policies in ${policy}"
