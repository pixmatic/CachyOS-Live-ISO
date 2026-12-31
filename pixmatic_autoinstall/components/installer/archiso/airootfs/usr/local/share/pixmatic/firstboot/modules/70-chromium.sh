# Chromium (decisiones §40), con políticas del sistema. Son obligatorias: las
# recomendadas no admiten las extensiones. Para verlas aplicadas: chrome://policy
installed chromium || return 0
policy="/etc/chromium/policies/managed/pixmatic.json"

# normal_installed: se instalan solas, y se pueden desactivar en la interfaz.
# default_pinned: fijadas en la barra, y se pueden soltar.
policy_json="$(jq -n '{
    ExtensionSettings: ({
        nngceckbapebfimnlniiiahkandclblb: { toolbar_pin: "default_pinned" },   # Bitwarden
        ddkjiahejlhfcafbddmgiahcphecmpfh: { toolbar_pin: "default_pinned" },   # uBlock Origin Lite
        oeopbcgkkoapgobdbedcemjljbihmemj: { toolbar_pin: "default_pinned" },   # Checker Plus for Gmail
        eimadpbcbfnmbkopoojfekhnkhdbieeh: { toolbar_pin: "default_pinned" },   # Dark Reader
        bifgfhokfobhebifcogneljkpaaloonp: {},   # Cesturefy
        dhdgffkkebhmkfjojejmpbldmpobfkfo: {},   # Tampermonkey
        olniibfhfamjaaoemamgiimnheibhpdp: {},   # HBO Max Speeder
        mifkpohchhbpnbmnohoknippibohglke: {},   # Prime Video Speeder
        fnmmlbopakcflnhnldihaeclneolhing: {}    # Speeder para Disney+
    } | map_values({
        installation_mode: "normal_installed",
        update_url: "https://clients2.google.com/service/update2/crx"
    } + .)),

    # uBlock Origin Lite, sin filtrar nada salvo en las webs donde se active a mano
    "3rdparty": { extensions: {
        ddkjiahejlhfcafbddmgiahcphecmpfh: { defaultFiltering: "none" }
    } },

    # Google, fijado: así tampoco pide elegir buscador en el primer inicio
    DefaultSearchProviderEnabled: true,
    DefaultSearchProviderName: "Google",
    DefaultSearchProviderKeyword: "google.com",
    DefaultSearchProviderSearchURL: "{google:baseURL}search?q={searchTerms}&ie={inputEncoding}",
    DefaultSearchProviderSuggestURL: "{google:baseURL}complete/search?client=chrome&q={searchTerms}",

    RestoreOnStartup: 1,   # las pestañas de la última sesión
    ShowHomeButton: true,
    PromptForDownloadLocation: true,
    BackgroundModeEnabled: false,   # nada en marcha tras cerrarlo
    DnsOverHttpsMode: "off",

    # Contraseñas, en Bitwarden
    PasswordManagerEnabled: false,
    PasswordLeakDetectionEnabled: false,

    # Notificaciones: 2, nadie puede enviarlas ni pedir permiso, salvo Google
    DefaultNotificationsSetting: 2,
    NotificationsAllowedForUrls: ["https://[*.]google.com", "https://[*.]google.es", "https://[*.]youtube.com"],

    # Direcciones, tarjetas y demás datos, tampoco: ni guardarlos ni decir a las webs si
    # los hay. Las dos ...Enabled salen como obsoletas, pero quitan la opción de Ajustes.
    AutofillSettings: [{ url_pattern: "*", blocked_types: ["all"] }],
    AutofillAddressEnabled: false,
    AutofillCreditCardEnabled: false,
    PaymentMethodQueryEnabled: false,

    # Telemetría: uso y fallos (incluye las encuestas), y direcciones visitadas
    MetricsReportingEnabled: false,
    DomainReliabilityAllowed: false,
    UrlKeyedAnonymizedDataCollectionEnabled: false,

    # IA, función a función: GenAiDefaultSettings, que las cubre todas, solo se admite
    # desde la nube de Google. Desactivado es 1 o 2, según la política.
    AIModeSettings: 1,
    ChromeSuggestionsSettings: 1,
    GeminiSettings: 1,
    GenAILocalFoundationalModelSettings: 1,   # no descarga modelos
    SearchContentSharingSettings: 1,
    SmartTabSharingSettings: 1,
    BuiltInAIAPIsEnabled: false,   # las de JavaScript, para las webs
    AutofillGenAiSettings: 2,
    CreateThemesSettings: 2,
    DevToolsGenAiSettings: 2,
    HelpMeWriteSettings: 2,
    TryOnYouSettings: 2,
    VoiceTypingSettings: 2
}')"
install -Dm644 /dev/stdin "${policy}" <<< "${policy_json}"
is 9 "$(jq '.ExtensionSettings | length' "${policy}")" "extensions in ${policy}"

# Lo que no tiene política: valores iniciales, que Chromium copia al perfil cuando lo
# crea y luego se cambian en la interfaz. Solo los lee de aquí, junto al binario.
# Pestañas verticales y ocultas; se expanden al pasar el ratón, que ya es lo normal.
initial="/usr/lib/chromium/initial_preferences"
install -Dm644 /dev/stdin "${initial}" <<'EOF'
{
  "vertical_tabs": {
    "enabled": true,
    "collapsed_state": true
  }
}
EOF
jq -e . "${initial}" > /dev/null || die "invalid JSON: ${initial}"

# Tampoco tienen política, y son de todo el navegador, no del perfil: van en "Local
# State", que Chromium completa al abrirse. Sin «Alertas de problemas de rendimiento», y
# el perfil, con el nombre del usuario: con políticas, el asistente del primer inicio lo
# llamaría «Trabajo», así que se da por terminado (first_run_finished).
state="${home}/.config/chromium/Local State"
if [[ ! -e ${state} ]]; then
    as_user mkdir -p "${home}/.config"
    as_user mkdir -p -m700 "${state%/*}"
    as_user tee "${state}" > /dev/null <<EOF
{
  "browser": { "first_run_finished": true },
  "performance_tuning": { "intervention_notification": { "enabled": false } },
  "profile": { "info_cache": { "Default": { "name": "${username}", "is_using_default_name": false } } }
}
EOF
fi
is false "$(jq .performance_tuning.intervention_notification.enabled "${state}")" "performance alerts"
