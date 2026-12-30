/* pixmatic-certd: firma con los certificados personales (docs/decisiones.md §35).
 *
 * systemd lanza una instancia por conexión, con el socket en la entrada estándar.
 * Solo atiende a root y al usuario de /etc/pixmatic/auth.conf (pixmatic-auth), y
 * las firmas las autoriza polkit, con el PIN o una llave (pam_pixmatic), una vez
 * cada 5 minutos por programa y certificado. La clave privada no sale de aquí.
 *
 * Los .p12, sin contraseña, están en CERTS_DIR, que solo lee root: los deja ahí
 * pixmatic-install.
 *
 * Uso: pixmatic-certd [directorio usuario orden]
 *   Los argumentos son para las pruebas sin root (test.sh): la orden sustituye a
 *   pkcheck. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <glob.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/pkcs12.h>
#include <openssl/rsa.h>
#include <openssl/x509.h>
#include <pwd.h>
#include <spawn.h>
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
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#include "proto.h"

#define CERTS_DIR "/var/lib/pixmatic/certificates"
#define CONFIG "/etc/pixmatic/auth.conf"
#define ACTION "dev.pixmatic.certificates.sign"
#define MAX_CERTS 32
/* Una web abre varias conexiones, y Firefox firma en cada una: la autorización
 * vale para ese proceso y ese certificado durante este tiempo (segundos) */
#define GRANT_TIME 300

struct entry {
    X509 *cert;
    EVP_PKEY *key; /* NULL en los de las CA */
    char label[256];
    uint8_t id[CERTS_ID_LEN];
};

static struct entry entries[MAX_CERTS];
static size_t n_entries;
static uint8_t out[CERTS_REPLY_MAX];
static size_t out_len = sizeof(struct certs_reply);
extern char **environ;

static void add(X509 *cert, EVP_PKEY *key) {
    if (!cert || n_entries == MAX_CERTS)
        return;
    /* Las CA vienen repetidas en cada .p12 */
    for (size_t i = 0; i < n_entries; i++)
        if (X509_cmp(entries[i].cert, cert) == 0)
            return;
    struct entry *e = &entries[n_entries];
    unsigned int len = 0;
    if (X509_pubkey_digest(cert, EVP_sha1(), e->id, &len) != 1 || len != CERTS_ID_LEN
        || EVP_PKEY_get_base_id(X509_get0_pubkey(cert)) != EVP_PKEY_RSA)
        return;
    const X509_NAME *name = X509_get_subject_name(cert);
    int pos = X509_NAME_get_index_by_NID(name, NID_commonName, -1);
    unsigned char *utf8 = NULL;
    if (pos >= 0)
        ASN1_STRING_to_UTF8(&utf8, (ASN1_STRING *)X509_NAME_ENTRY_get_data(X509_NAME_get_entry(name, pos)));
    snprintf(e->label, sizeof e->label, "%s", utf8 ? (char *)utf8 : "certificate");
    OPENSSL_free(utf8);
    e->cert = cert;
    e->key = key;
    n_entries++;
}

static void load(const char *dir) {
    char pattern[4096];
    glob_t g = {0};
    snprintf(pattern, sizeof pattern, "%s/*.p12", dir);
    if (glob(pattern, 0, NULL, &g) != 0)
        return;
    for (size_t i = 0; i < g.gl_pathc; i++) {
        FILE *f = fopen(g.gl_pathv[i], "re");
        PKCS12 *p12 = f ? d2i_PKCS12_fp(f, NULL) : NULL;
        EVP_PKEY *key = NULL;
        X509 *cert = NULL;
        STACK_OF(X509) *ca = NULL;
        if (f)
            fclose(f);
        /* Sin el nombre del fichero en el log: puede llevar datos personales */
        if (!p12 || !PKCS12_parse(p12, "", &key, &cert, &ca))
            fprintf(stderr, "certificate file %zu cannot be read\n", i + 1);
        else {
            add(cert, key);
            for (int j = 0; j < sk_X509_num(ca); j++)
                add(sk_X509_value(ca, j), NULL);
        }
        PKCS12_free(p12);
    }
    globfree(&g);
}

/* --- LIST ----------------------------------------------------------------- */

static bool put(const void *data, size_t len) {
    if (out_len + len > sizeof out)
        return false;
    memcpy(out + out_len, data, len);
    out_len += len;
    return true;
}

static bool put_field(const void *data, int len) {
    uint32_t n = len;
    return len >= 0 && put(&n, sizeof n) && put(data, n);
}

static bool put_bn(EVP_PKEY *key, const char *param) {
    BIGNUM *bn = NULL;
    uint8_t buf[1024];
    bool ok = EVP_PKEY_get_bn_param(key, param, &bn) == 1 && BN_num_bytes(bn) <= (int)sizeof buf
        && put_field(buf, BN_bn2bin(bn, buf));
    BN_free(bn);
    return ok;
}

#define PUT_DER(call)                                 \
    ({                                                \
        unsigned char *der = NULL;                    \
        int der_len = call;                           \
        bool der_ok = put_field(der, der_len);        \
        OPENSSL_free(der);                            \
        der_ok;                                       \
    })

static enum certs_status list(uint32_t *count) {
    for (size_t i = 0; i < n_entries; i++) {
        struct entry *e = &entries[i];
        EVP_PKEY *pub = X509_get0_pubkey(e->cert);
        uint32_t has_key = e->key != NULL;
        if (!put(&has_key, sizeof has_key) || !put_field(e->label, strlen(e->label))
            || !put_field(e->id, sizeof e->id) || !PUT_DER(i2d_X509(e->cert, &der))
            || !PUT_DER(i2d_X509_NAME(X509_get_subject_name(e->cert), &der))
            || !PUT_DER(i2d_X509_NAME(X509_get_issuer_name(e->cert), &der))
            || !PUT_DER(i2d_ASN1_INTEGER(X509_get_serialNumber(e->cert), &der))
            || !put_bn(pub, "n") || !put_bn(pub, "e"))
            return CERTS_ERROR;
    }
    *count = n_entries;
    return CERTS_OK;
}

/* --- SIGN ----------------------------------------------------------------- */

/* Momento de arranque del proceso, para que polkit no confunda un PID reusado */
static unsigned long long start_time(pid_t pid) {
    char path[64], buf[2048];
    snprintf(path, sizeof path, "/proc/%d/stat", pid);
    FILE *f = fopen(path, "re");
    if (!f)
        return 0;
    size_t n = fread(buf, 1, sizeof buf - 1, f);
    fclose(f);
    buf[n] = '\0';
    char *p = strrchr(buf, ')'); /* el nombre puede llevar espacios */
    unsigned long long t = 0;
    if (p)
        sscanf(p + 2, "%*c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %*u %*u %*d %*d %*d %*d %*d %*d %llu", &t);
    return t;
}

static bool authorized(const char *command, const struct entry *e) {
    struct ucred peer;
    socklen_t peer_len = sizeof peer;
    if (getsockopt(STDIN_FILENO, SOL_SOCKET, SO_PEERCRED, &peer, &peer_len) < 0)
        return false;
    char process[64], path[64], exe[4096] = "?";
    unsigned long long start = start_time(peer.pid);
    if (!start)
        return false;
    snprintf(process, sizeof process, "%d,%llu,%u", peer.pid, start, peer.uid);
    snprintf(path, sizeof path, "/proc/%d/exe", peer.pid);
    ssize_t n = readlink(path, exe, sizeof exe - 1);
    if (n > 0)
        exe[n] = '\0';
    const char *base = strrchr(exe, '/');
    char *argv[] = {(char *)command, "--action-id", ACTION, "--process", process,
                    "--allow-user-interaction", "--detail", "certificate", (char *)e->label,
                    "--detail", "program", (char *)(base ? base + 1 : exe), NULL};
    pid_t child;
    int status;
    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_addopen(&fa, STDIN_FILENO, "/dev/null", 0, 0);
    /* pkcheck escribe los detalles, con el nombre del titular: fuera del log */
    posix_spawn_file_actions_addopen(&fa, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
    if (posix_spawn(&child, command, &fa, NULL, argv, environ) != 0 || waitpid(child, &status, 0) != child)
        return false;
    fprintf(stderr, "signature requested by %s (pid %d): %s\n", base ? base + 1 : exe, peer.pid,
            status == 0 ? "authorized" : "not authorized");
    return status == 0;
}

struct grant {
    int64_t granted, denied; /* CLOCK_BOOTTIME, nanosegundos; 0: nunca */
};

static int64_t now(void) {
    struct timespec t;
    clock_gettime(CLOCK_BOOTTIME, &t);
    return t.tv_sec * 1000000000LL + t.tv_nsec;
}

/* Como authorized(), pero recordando la respuesta en RUNTIME_DIRECTORY. Las
 * firmas simultáneas esperan a la primera, y comparten su respuesta: también si
 * se ha cancelado. */
static bool authorized_once(const char *command, const struct entry *e) {
    int64_t start = now();
    struct ucred peer;
    socklen_t peer_len = sizeof peer;
    const char *dir = getenv("RUNTIME_DIRECTORY");
    unsigned long long started;
    if (!dir || getsockopt(STDIN_FILENO, SOL_SOCKET, SO_PEERCRED, &peer, &peer_len) < 0
        || !(started = start_time(peer.pid)))
        return authorized(command, e);
    char path[4096], id[CERTS_ID_LEN * 2 + 1];
    for (int i = 0; i < CERTS_ID_LEN; i++)
        sprintf(id + i * 2, "%02x", e->id[i]);
    snprintf(path, sizeof path, "%s/%d-%llu-%s", dir, peer.pid, started, id);
    int fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0 || flock(fd, LOCK_EX) < 0)
        return false;
    struct grant g = {0};
    if (pread(fd, &g, sizeof g, 0) != sizeof g)
        g = (struct grant){0};
    if (g.denied >= start)
        return false;
    if (g.granted && now() - g.granted < GRANT_TIME * 1000000000LL)
        return true;
    bool ok = authorized(command, e);
    g = ok ? (struct grant){.granted = now()} : (struct grant){.denied = now()};
    /* Sin poder guardarlo, vale solo para esta firma */
    if (pwrite(fd, &g, sizeof g, 0) != sizeof g)
        fprintf(stderr, "cannot save the authorization: %m\n");
    return ok; /* el bloqueo se suelta al salir */
}

static const EVP_MD *hash(uint32_t bits) {
    return bits == 256 ? EVP_sha256() : bits == 384 ? EVP_sha384() : bits == 512 ? EVP_sha512() : NULL;
}

static enum certs_status sign(const struct certs_request *req, const char *command, uint32_t *count) {
    struct entry *e = NULL;
    for (size_t i = 0; i < n_entries && !e; i++)
        if (entries[i].key && memcmp(entries[i].id, req->id, CERTS_ID_LEN) == 0)
            e = &entries[i];
    const EVP_MD *md = hash(req->hash_bits);
    if (!e || (req->padding == CERTS_PSS ? !md || req->data_len != (uint32_t)EVP_MD_get_size(md) || req->salt_len > 64
                                         : req->padding != CERTS_PKCS1))
        return CERTS_ERROR;
    if (!authorized_once(command, e))
        return CERTS_CANCELLED;

    EVP_PKEY_CTX *ctx = EVP_PKEY_CTX_new(e->key, NULL);
    size_t len = sizeof out - out_len;
    bool ok = ctx && EVP_PKEY_sign_init(ctx) == 1;
    if (req->padding == CERTS_PSS)
        ok = ok && EVP_PKEY_CTX_set_rsa_padding(ctx, RSA_PKCS1_PSS_PADDING) == 1
            && EVP_PKEY_CTX_set_signature_md(ctx, md) == 1 && EVP_PKEY_CTX_set_rsa_mgf1_md(ctx, md) == 1
            && EVP_PKEY_CTX_set_rsa_pss_saltlen(ctx, req->salt_len) == 1;
    else
        ok = ok && EVP_PKEY_CTX_set_rsa_padding(ctx, RSA_PKCS1_PADDING) == 1;
    ok = ok && EVP_PKEY_sign(ctx, out + out_len, &len, req->data, req->data_len) == 1;
    EVP_PKEY_CTX_free(ctx);
    if (!ok) {
        ERR_print_errors_fp(stderr);
        return CERTS_ERROR;
    }
    out_len += len;
    *count = len;
    return CERTS_OK;
}

/* Usuario configurado en pixmatic-auth */
static bool configured_user(char *user, size_t size) {
    FILE *f = fopen(CONFIG, "re");
    char line[512];
    bool found = false;
    while (f && !found && fgets(line, sizeof line, f)) {
        line[strcspn(line, "\n")] = '\0';
        found = !strncmp(line, "user=", 5) && line[5] && strlen(line + 5) < size;
        if (found)
            strcpy(user, line + 5);
    }
    if (f)
        fclose(f);
    return found;
}

static bool allowed(const char *user) {
    struct ucred peer;
    socklen_t peer_len = sizeof peer;
    struct passwd *pw = getpwnam(user);
    if (!pw || getsockopt(STDIN_FILENO, SOL_SOCKET, SO_PEERCRED, &peer, &peer_len) < 0)
        return false;
    if (peer.uid == 0 || peer.uid == pw->pw_uid)
        return true;
    fprintf(stderr, "uid %u denied\n", peer.uid);
    return false;
}

int main(int argc, char **argv) {
    prctl(PR_SET_DUMPABLE, 0);
    setrlimit(RLIMIT_CORE, &(struct rlimit){0, 0});
    umask(0077);
    if (argc != 1 && argc != 4)
        return 2;
    const char *dir = argc > 1 ? argv[1] : CERTS_DIR;
    const char *command = argc > 1 ? argv[3] : "/usr/bin/pkcheck";
    char user[64] = "";
    if (argc > 1)
        snprintf(user, sizeof user, "%s", argv[2]);
    else if (!configured_user(user, sizeof user)) {
        fprintf(stderr, "no valid \"user\" in " CONFIG "\n");
        return 1;
    }

    struct certs_request req = {0};
    size_t header = offsetof(struct certs_request, data);
    setsockopt(STDIN_FILENO, SOL_SOCKET, SO_RCVTIMEO, &(struct timeval){.tv_sec = 5}, sizeof(struct timeval));
    ssize_t len = recv(STDIN_FILENO, &req, sizeof req, MSG_TRUNC);
    if (len <= 0)
        return 1;

    struct certs_reply reply = {.version = CERTS_VERSION, .status = CERTS_ERROR};
    if (len >= (ssize_t)header && req.version == CERTS_VERSION && req.data_len <= CERTS_DATA_MAX
        && (size_t)len == header + req.data_len && allowed(user)) {
        load(dir);
        if (req.op == CERTS_LIST)
            reply.status = list(&reply.count);
        else if (req.op == CERTS_SIGN)
            reply.status = sign(&req, command, &reply.count);
    }
    if (reply.status != CERTS_OK) {
        reply.count = 0;
        out_len = sizeof reply;
    }
    memcpy(out, &reply, sizeof reply);
    return send(STDIN_FILENO, out, out_len, MSG_NOSIGNAL) == (ssize_t)out_len ? 0 : 1;
}
