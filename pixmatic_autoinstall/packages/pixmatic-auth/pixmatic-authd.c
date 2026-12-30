/* pixmatic-authd: comprueba el PIN del TPM2 o una llave FIDO2 contra los
 * tokens de la cabecera LUKS2 del sistema, sin activar nada
 * (docs/decisiones.md §17).
 *
 * Una instancia por conexión (pixmatic-auth.socket, Accept=yes): la conexión
 * es la entrada estándar. Uso: pixmatic-authd [fichero de configuración] */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <fido.h>
#include <json-c/json.h>
#include <libcryptsetup.h>
#include <poll.h>
#include <pthread.h>
#include <pwd.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <tss2/tss2_esys.h>
#include <tss2/tss2_tctildr.h>
#include <unistd.h>

#include "proto.h"

#define CONFIG "/etc/pixmatic/auth.conf"

/* Prefijos de prioridad de syslog, que journald interpreta en stderr */
#define log_err(fmt, ...) fprintf(stderr, "<3>" fmt "\n", ##__VA_ARGS__)
#define log_warn(fmt, ...) fprintf(stderr, "<4>" fmt "\n", ##__VA_ARGS__)
#define log_info(fmt, ...) fprintf(stderr, "<6>" fmt "\n", ##__VA_ARGS__)

static const char *const method_name[] = {"tpm2", "fido2"};
static const char *const token_type[] = {"systemd-tpm2", "systemd-fido2"};

static struct {
    char user[64];
    char luks_name[64];    /* volumen abierto cuya cabecera se usa */
    char luks_device[256]; /* pruebas: cabecera en un fichero */
    char state_dir[256];
    char tcti[256];
    unsigned max_failures[2];
    unsigned lock_seconds;
} cfg = {
    .luks_name = "root",
    .state_dir = "/run/pixmatic-auth",
    .tcti = "device:/dev/tpmrm0",
    .max_failures = {0, 3}, /* 0: sin límite propio */
    .lock_seconds = 600,
};

/* --- Configuración: "clave=valor", líneas "#" --------------------------- */

static bool set_str(char *dst, size_t size, const char *value) {
    return (size_t)snprintf(dst, size, "%s", value) < size;
}

static bool set_uint(unsigned *dst, const char *value) {
    char *end;
    errno = 0;
    unsigned long n = strtoul(value, &end, 10);
    if (errno || end == value || *end || *value == '-' || n < 1 || n > 86400)
        return false;
    *dst = (unsigned)n;
    return true;
}

static bool read_config(const char *path) {
    FILE *f = fopen(path, "re");
    if (!f) {
        log_err("%s: %m", path);
        return false;
    }
    char line[512];
    bool ok = true;
    for (unsigned n = 1; ok && fgets(line, sizeof line, f); n++) {
        line[strcspn(line, "\n")] = '\0';
        if (!line[0] || line[0] == '#')
            continue;
        char *value = strchr(line, '=');
        ok = value != NULL;
        if (ok) {
            *value++ = '\0';
            if (!strcmp(line, "user"))
                ok = set_str(cfg.user, sizeof cfg.user, value);
            else if (!strcmp(line, "tpm2_max_failures"))
                ok = !strcmp(value, "0") ? (cfg.max_failures[PIXMATIC_TPM2] = 0, true)
                                          : set_uint(&cfg.max_failures[PIXMATIC_TPM2], value);
            else if (!strcmp(line, "fido2_max_failures"))
                ok = set_uint(&cfg.max_failures[PIXMATIC_FIDO2], value);
            else if (!strcmp(line, "lock_seconds"))
                ok = set_uint(&cfg.lock_seconds, value);
            else if (!strcmp(line, "luks_name"))
                ok = set_str(cfg.luks_name, sizeof cfg.luks_name, value);
            else if (!strcmp(line, "luks_device"))
                ok = set_str(cfg.luks_device, sizeof cfg.luks_device, value);
            else if (!strcmp(line, "state_dir"))
                ok = set_str(cfg.state_dir, sizeof cfg.state_dir, value);
            else if (!strcmp(line, "tcti"))
                ok = set_str(cfg.tcti, sizeof cfg.tcti, value);
            else
                ok = false;
        }
        if (!ok)
            log_err("%s:%u: invalid line", path, n);
    }
    fclose(f);
    return ok;
}

/* --- Contador de fallos por método --------------------------------------- */

struct state {
    uint32_t failures;
    uint32_t pad;
    int64_t last; /* CLOCK_BOOTTIME, segundos */
};

static int state_fd = -1;
static struct state before; /* estado sin el intento en curso */
static pthread_mutex_t state_mutex = PTHREAD_MUTEX_INITIALIZER;
static bool reserved;

static int64_t now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_BOOTTIME, &ts);
    return ts.tv_sec;
}

static int state_open(enum pixmatic_method method) {
    char path[320];
    snprintf(path, sizeof path, "%s/%s", cfg.state_dir, method_name[method]);
    int fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0)
        log_err("%s: %m", path);
    return fd;
}

static bool state_write(int fd, const struct state *s) {
    return pwrite(fd, s, sizeof *s, 0) == sizeof *s;
}

/* El fallo se apunta ANTES del intento y se borra si acierta: matar el
 * proceso a medias no regala intentos. El candado (flock) serializa los
 * intentos de un mismo método hasta que termina el proceso. */
static enum pixmatic_status state_reserve(enum pixmatic_method method) {
    state_fd = state_open(method);
    if (state_fd < 0 || flock(state_fd, LOCK_EX) < 0)
        return PIXMATIC_UNAVAILABLE;
    if (pread(state_fd, &before, sizeof before, 0) != sizeof before)
        before = (struct state){0};

    unsigned max = cfg.max_failures[method];
    if (max && before.failures >= max) {
        if (now() - before.last < cfg.lock_seconds)
            return PIXMATIC_LOCKED;
        before.failures = max - 1; /* tras la espera, un solo intento */
    }
    struct state s = {.failures = before.failures + 1, .last = now()};
    pthread_mutex_lock(&state_mutex);
    reserved = state_write(state_fd, &s);
    pthread_mutex_unlock(&state_mutex);
    return reserved ? PIXMATIC_OK : PIXMATIC_UNAVAILABLE;
}

/* Deshace la reserva: el PIN no llegó a comprobarse */
static void state_refund(void) {
    pthread_mutex_lock(&state_mutex);
    if (reserved)
        state_write(state_fd, &before);
    reserved = false;
    pthread_mutex_unlock(&state_mutex);
}

static void state_clear(enum pixmatic_method method) {
    pthread_mutex_lock(&state_mutex);
    reserved = false;
    state_write(state_fd, &(struct state){0});
    pthread_mutex_unlock(&state_mutex);
    /* Una llave correcta desbloquea también el PIN del TPM */
    if (method == PIXMATIC_FIDO2) {
        int fd = state_open(PIXMATIC_TPM2);
        if (fd >= 0) {
            state_write(fd, &(struct state){0});
            close(fd);
        }
    }
}

/* Con una llave, el intento espera el toque. Si el cliente se va (Ctrl+C),
 * se abandona sin contar el fallo: del PIN de la llave ya lleva la cuenta
 * ella misma. */
static void *watch_client(void *arg) {
    (void)arg;
    struct pollfd p = {.fd = STDIN_FILENO, .events = POLLRDHUP};
    while (poll(&p, 1, -1) < 0 && errno == EINTR)
        ;
    state_refund();
    log_info("fido2: client gone, giving up");
    _exit(0);
}

/* --- Bloqueo global del TPM ---------------------------------------------- */

static bool tpm_property(ESYS_CONTEXT *esys, uint32_t property, uint32_t *value) {
    TPMI_YES_NO more;
    TPMS_CAPABILITY_DATA *data = NULL;
    TSS2_RC rc = Esys_GetCapability(esys, ESYS_TR_NONE, ESYS_TR_NONE, ESYS_TR_NONE,
                                    TPM2_CAP_TPM_PROPERTIES, property, 1, &more, &data);
    bool ok = rc == TSS2_RC_SUCCESS && data->data.tpmProperties.count == 1
              && data->data.tpmProperties.tpmProperty[0].property == property;
    if (ok)
        *value = data->data.tpmProperties.tpmProperty[0].value;
    Esys_Free(data);
    return ok;
}

/* Los fallos del PIN cuentan para el bloqueo global del TPM, compartido con el
 * arranque, y acertar no los borra. Se prueba hasta que se bloquee, sin reservar
 * intentos para el arranque (decisión del usuario): entonces, solo la llave. */
static enum pixmatic_status tpm_lockout(void) {
    TSS2_TCTI_CONTEXT *tcti = NULL;
    ESYS_CONTEXT *esys = NULL;
    uint32_t failures = 0, max = 0;
    enum pixmatic_status status = PIXMATIC_UNAVAILABLE;

    if (Tss2_TctiLdr_Initialize(cfg.tcti, &tcti) == TSS2_RC_SUCCESS
        && Esys_Initialize(&esys, tcti, NULL) == TSS2_RC_SUCCESS
        && tpm_property(esys, TPM2_PT_LOCKOUT_COUNTER, &failures)
        && tpm_property(esys, TPM2_PT_MAX_AUTH_FAIL, &max)) {
        status = failures < max ? PIXMATIC_OK : PIXMATIC_LOCKED;
        if (status == PIXMATIC_LOCKED)
            log_warn("tpm2: %u of %u failures in the TPM lockout counter, not trying", failures, max);
    } else
        log_err("tpm2: cannot read the lockout counter");

    if (esys)
        Esys_Finalize(&esys);
    if (tcti)
        Tss2_TctiLdr_Finalize(&tcti);
    return status;
}

/* --- Llaves conectadas ---------------------------------------------------- */

/* Con varias, systemd envía el PIN a la primera inscrita que encuentra: si el
 * PIN es de otra, gasta un intento de esa llave sin que se note, y bloquearla
 * obliga a restablecerla (y perder su acceso al LUKS2). Se exige una sola. */
static enum pixmatic_status single_key(void) {
    size_t found = 0, max = 16;
    fido_init(0);
    fido_dev_info_t *list = fido_dev_info_new(max);
    if (!list)
        return PIXMATIC_UNAVAILABLE;
    int r = fido_dev_info_manifest(list, max, &found);
    fido_dev_info_free(&list, max);
    if (r != FIDO_OK || found == 0) {
        log_info("fido2: no key found");
        return PIXMATIC_UNAVAILABLE;
    }
    if (found > 1) {
        log_warn("fido2: %zu keys connected, not trying", found);
        return PIXMATIC_SEVERAL_KEYS;
    }
    return PIXMATIC_OK;
}

/* --- Tokens de la cabecera LUKS2 ----------------------------------------- */

static void print_crypt_error(int level, const char *msg, void *arg) {
    (void)arg;
    if (level == CRYPT_LOG_ERROR)
        fprintf(stderr, "<3>cryptsetup: %s", msg);
}

static bool json_true(struct json_object *token, const char *key) {
    struct json_object *value;
    return json_object_object_get_ex(token, key, &value)
           && json_object_is_type(value, json_type_boolean) && json_object_get_boolean(value);
}

/* Un token inscrito sin PIN se abre con cualquier texto: no autentica a
 * nadie. En las llaves se exige además el toque. */
static bool token_requires_pin(struct crypt_device *cd, int id, enum pixmatic_method method) {
    const char *json;
    if (crypt_token_json_get(cd, id, &json) < 0)
        return false;
    struct json_object *token = json_tokener_parse(json);
    if (!token)
        return false;
    bool ok = method == PIXMATIC_TPM2
                  ? json_true(token, "tpm2-pin")
                  : json_true(token, "fido2-clientPin-required") && json_true(token, "fido2-up-required");
    json_object_put(token);
    if (!ok)
        log_warn("%s: token %d does not require a PIN%s, ignored", method_name[method], id,
                 method == PIXMATIC_FIDO2 ? " and touch" : "");
    return ok;
}

/* Con pin_len 0 no prueba nada: solo dice si hay algún token de ese método */
static enum pixmatic_status check_tokens(enum pixmatic_method method, const char *pin, size_t pin_len) {
    struct crypt_device *cd = NULL;
    enum pixmatic_status status = PIXMATIC_UNAVAILABLE;

    crypt_set_log_callback(NULL, print_crypt_error, NULL);
    /* Por nombre: la cabecera es la del volumen ya abierto, no la de un disco
     * que alguien pueda conectar con la misma etiqueta */
    int r = cfg.luks_device[0] ? crypt_init(&cd, cfg.luks_device) : crypt_init_by_name(&cd, cfg.luks_name);
    if (r >= 0 && cfg.luks_device[0])
        r = crypt_load(cd, CRYPT_LUKS2, NULL);
    if (r >= 0 && (!crypt_get_type(cd) || strcmp(crypt_get_type(cd), CRYPT_LUKS2)))
        r = -EINVAL;
    if (r < 0) {
        log_err("cannot load the LUKS2 header: %s", strerror(-r));
        goto out;
    }

    if (pin_len == 0)
        status = PIXMATIC_NOT_ENROLLED;
    int max = crypt_token_max(CRYPT_LUKS2);
    for (int id = 0; id < max; id++) {
        const char *type = NULL;
        crypt_token_info info = crypt_token_status(cd, id, &type);
        if (info == CRYPT_TOKEN_INACTIVE || info == CRYPT_TOKEN_INVALID || !type
            || strcmp(type, token_type[method]) || !token_requires_pin(cd, id, method))
            continue;
        if (pin_len == 0) {
            status = PIXMATIC_OK;
            break;
        }

        /* Sin nombre de volumen: solo comprueba, no activa nada */
        r = crypt_activate_by_token_pin(cd, NULL, token_type[method], id, pin, pin_len, NULL, 0);
        if (r >= 0) {
            log_info("%s: token %d accepted", method_name[method], id);
            status = PIXMATIC_OK;
            break;
        }
        if (r == -ENOANO)
            status = PIXMATIC_BAD;
        else if (r != -EAGAIN) /* EAGAIN: no está el TPM o esa llave */
            log_warn("%s: token %d: %s", method_name[method], id, strerror(-r));
    }
out:
    crypt_free(cd);
    return status;
}

/* --- Petición ------------------------------------------------------------- */

static enum pixmatic_status handle(struct pixmatic_request *req, ssize_t len) {
    struct ucred peer;
    socklen_t peer_len = sizeof peer;
    if (getsockopt(STDIN_FILENO, SOL_SOCKET, SO_PEERCRED, &peer, &peer_len) < 0) {
        log_err("SO_PEERCRED: %m");
        return PIXMATIC_DENIED;
    }
    size_t header = offsetof(struct pixmatic_request, pin);
    if (len < (ssize_t)header || req->version != PIXMATIC_VERSION || req->method > PIXMATIC_FIDO2
        || req->pin_len > PIXMATIC_PIN_MAX || (size_t)len != header + req->pin_len
        || memchr(req->pin, '\0', req->pin_len)) {
        log_warn("invalid request from uid %u", peer.uid);
        return PIXMATIC_DENIED;
    }
    struct passwd *pw = cfg.user[0] ? getpwnam(cfg.user) : NULL;
    if (!pw || pw->pw_uid == 0) {
        log_err("no valid \"user\" configured");
        return PIXMATIC_DENIED;
    }
    if (req->uid != pw->pw_uid || (peer.uid != 0 && peer.uid != pw->pw_uid)) {
        log_warn("uid %u denied (authenticating uid %u)", peer.uid, req->uid);
        return PIXMATIC_DENIED;
    }

    enum pixmatic_method method = req->method;
    if (req->pin_len == 0)
        return method == PIXMATIC_FIDO2 ? single_key() : check_tokens(method, NULL, 0);
    if (method == PIXMATIC_FIDO2) {
        pthread_t thread;
        if (pthread_create(&thread, NULL, watch_client, NULL) != 0)
            return PIXMATIC_UNAVAILABLE;
    }
    enum pixmatic_status status = state_reserve(method);
    if (status != PIXMATIC_OK) {
        if (status == PIXMATIC_LOCKED)
            log_warn("%s: too many failures, not trying", method_name[method]);
        return status;
    }
    if (method == PIXMATIC_TPM2 && (status = tpm_lockout()) != PIXMATIC_OK) {
        state_refund();
        return status;
    }
    if (method == PIXMATIC_FIDO2 && (status = single_key()) != PIXMATIC_OK) {
        state_refund();
        return status;
    }

    status = check_tokens(method, req->pin, req->pin_len);
    if (status == PIXMATIC_OK)
        state_clear(method);
    else if (status == PIXMATIC_UNAVAILABLE)
        state_refund();
    if (status == PIXMATIC_BAD)
        log_warn("%s: wrong PIN (request from uid %u, pid %d)", method_name[method], peer.uid, peer.pid);
    return status;
}

int main(int argc, char **argv) {
    prctl(PR_SET_DUMPABLE, 0);
    setrlimit(RLIMIT_CORE, &(struct rlimit){0, 0});
    umask(0077);

    if (!read_config(argc > 1 ? argv[1] : CONFIG))
        return 1;

    struct pixmatic_request req = {0};
    setsockopt(STDIN_FILENO, SOL_SOCKET, SO_RCVTIMEO, &(struct timeval){.tv_sec = 5}, sizeof(struct timeval));
    ssize_t len = recv(STDIN_FILENO, &req, sizeof req, MSG_TRUNC);
    if (len <= 0)
        return 1;

    struct pixmatic_reply reply = {.version = PIXMATIC_VERSION, .status = handle(&req, len)};
    explicit_bzero(&req, sizeof req);
    /* _exit: sin esperar al hilo watch_client */
    _exit(send(STDIN_FILENO, &reply, sizeof reply, MSG_NOSIGNAL) == sizeof reply ? 0 : 1);
}
