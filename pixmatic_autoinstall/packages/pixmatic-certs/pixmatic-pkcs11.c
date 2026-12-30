/* pixmatic-pkcs11.so: módulo PKCS#11 que enseña a los navegadores los
 * certificados de pixmatic-certd y le pasa las firmas (docs/decisiones.md §35).
 *
 * Un solo token, de solo lectura y sin PIN: la autorización la pide
 * el servicio, con polkit. No depende de ninguna biblioteca. */
#define _GNU_SOURCE
#include <p11-kit/pkcs11.h>
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include "proto.h"

#define MAX_CERTS 32
#define MAX_SESSIONS 256

struct cert {
    bool has_key;
    struct { const uint8_t *data; uint32_t len; } f[CERTS_FIELDS];
};

struct session {
    bool open, finding, signing;
    CK_OBJECT_HANDLE found[MAX_CERTS * 2];
    size_t n_found, next;
    struct certs_request req;
};

static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static bool initialized;
static struct session sessions[MAX_SESSIONS];
static uint8_t reply_buf[CERTS_REPLY_MAX];
static struct cert certs[MAX_CERTS];
static size_t n_certs;

/* Objetos: 2i+1, el certificado i; 2i+2, su clave privada */

static ssize_t call(const struct certs_request *req, void *reply, size_t size) {
    struct sockaddr_un addr = {.sun_family = AF_UNIX, .sun_path = CERTS_SOCKET};
    size_t len = offsetof(struct certs_request, data) + req->data_len;
    const char *test = secure_getenv("PIXMATIC_CERTS_SOCKET"); /* pruebas */
    if (test)
        strncpy(addr.sun_path, test, sizeof addr.sun_path - 1);
    int fd = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return -1;
    ssize_t n = -1;
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) == 0 && send(fd, req, len, MSG_NOSIGNAL) == (ssize_t)len)
        n = recv(fd, reply, size, 0);
    close(fd);
    struct certs_reply *r = reply;
    return n >= (ssize_t)sizeof *r && r->version == CERTS_VERSION ? n : -1;
}

/* Pide la lista hasta tenerla: el servicio puede arrancar más tarde */
static void load(void) {
    if (n_certs)
        return;
    struct certs_request req = {.version = CERTS_VERSION, .op = CERTS_LIST};
    ssize_t n = call(&req, reply_buf, sizeof reply_buf);
    struct certs_reply *r = (void *)reply_buf;
    if (n < 0 || r->status != CERTS_OK || r->count > MAX_CERTS)
        return;
    const uint8_t *p = reply_buf + sizeof *r, *end = reply_buf + n;
    for (uint32_t i = 0; i < r->count; i++) {
        uint32_t v;
        if (end - p < 4)
            return;
        memcpy(&v, p, 4);
        p += 4;
        certs[i].has_key = v;
        for (int j = 0; j < CERTS_FIELDS; j++) {
            if (end - p < 4)
                return;
            memcpy(&v, p, 4);
            p += 4;
            if (v > (size_t)(end - p))
                return;
            certs[i].f[j].data = p;
            certs[i].f[j].len = v;
            p += v;
        }
    }
    n_certs = r->count;
}

static struct session *get(CK_SESSION_HANDLE h) {
    return h >= 1 && h <= MAX_SESSIONS && sessions[h - 1].open ? &sessions[h - 1] : NULL;
}

static void pad(CK_UTF8CHAR *dst, size_t len, const char *src) {
    memset(dst, ' ', len);
    memcpy(dst, src, strnlen(src, len));
}

/* --- Atributos ------------------------------------------------------------ */

/* Valor de un atributo; false si el objeto no lo tiene */
static bool attribute(CK_OBJECT_HANDLE h, CK_ATTRIBUTE_TYPE type, const void **data, CK_ULONG *len) {
    static const CK_BBOOL yes = CK_TRUE, no = CK_FALSE;
    static const CK_OBJECT_CLASS class_cert = CKO_CERTIFICATE, class_key = CKO_PRIVATE_KEY;
    static const CK_CERTIFICATE_TYPE x509 = CKC_X_509;
    static const CK_KEY_TYPE rsa = CKK_RSA;
    size_t i = (h - 1) / 2;
    bool key = h % 2 == 0;
    if (h < 1 || i >= n_certs || (key && !certs[i].has_key))
        return false;
    int field = -1;
#define VALUE(v) (*data = &(v), *len = sizeof(v), true)
    switch (type) {
    case CKA_CLASS: return key ? VALUE(class_key) : VALUE(class_cert);
    case CKA_TOKEN: return VALUE(yes);
    case CKA_PRIVATE:
    case CKA_MODIFIABLE: return VALUE(no);
    case CKA_LABEL: field = F_LABEL; break;
    case CKA_ID: field = F_ID; break;
    case CKA_SUBJECT: field = F_SUBJECT; break;
    }
    if (field < 0 && !key)
        switch (type) {
        case CKA_CERTIFICATE_TYPE: return VALUE(x509);
        case CKA_TRUSTED: return VALUE(no);
        case CKA_VALUE: field = F_VALUE; break;
        case CKA_ISSUER: field = F_ISSUER; break;
        case CKA_SERIAL_NUMBER: field = F_SERIAL; break;
        }
    if (field < 0 && key)
        switch (type) {
        case CKA_KEY_TYPE: return VALUE(rsa);
        case CKA_SIGN:
        case CKA_SENSITIVE:
        case CKA_ALWAYS_SENSITIVE:
        case CKA_NEVER_EXTRACTABLE: return VALUE(yes);
        case CKA_EXTRACTABLE:
        case CKA_DECRYPT:
        case CKA_UNWRAP:
        case CKA_SIGN_RECOVER:
        case CKA_DERIVE:
        case CKA_LOCAL:
        case CKA_ALWAYS_AUTHENTICATE: return VALUE(no);
        case CKA_MODULUS: field = F_MODULUS; break;
        case CKA_PUBLIC_EXPONENT: field = F_EXPONENT; break;
        }
#undef VALUE
    if (field < 0)
        return false;
    *data = certs[i].f[field].data;
    *len = certs[i].f[field].len;
    return true;
}

static CK_RV get_attribute_value(CK_SESSION_HANDLE s, CK_OBJECT_HANDLE h, CK_ATTRIBUTE_PTR t, CK_ULONG n) {
    const void *data;
    CK_ULONG len;
    CK_RV rv = CKR_OK;
    pthread_mutex_lock(&mutex);
    if (!get(s))
        rv = CKR_SESSION_HANDLE_INVALID;
    else if (!attribute(h, CKA_CLASS, &data, &len))
        rv = CKR_OBJECT_HANDLE_INVALID;
    else
        for (CK_ULONG i = 0; i < n; i++) {
            if (!attribute(h, t[i].type, &data, &len)) {
                bool secret = h % 2 == 0 && t[i].type >= CKA_PRIVATE_EXPONENT && t[i].type <= CKA_COEFFICIENT;
                t[i].ulValueLen = CK_UNAVAILABLE_INFORMATION;
                rv = secret ? CKR_ATTRIBUTE_SENSITIVE : CKR_ATTRIBUTE_TYPE_INVALID;
            } else if (!t[i].pValue) {
                t[i].ulValueLen = len;
            } else if (t[i].ulValueLen < len) {
                t[i].ulValueLen = CK_UNAVAILABLE_INFORMATION;
                rv = CKR_BUFFER_TOO_SMALL;
            } else {
                memcpy(t[i].pValue, data, len);
                t[i].ulValueLen = len;
            }
        }
    pthread_mutex_unlock(&mutex);
    return rv;
}

static CK_RV find_init(CK_SESSION_HANDLE h, CK_ATTRIBUTE_PTR t, CK_ULONG n) {
    CK_RV rv = CKR_OK;
    pthread_mutex_lock(&mutex);
    struct session *s = get(h);
    if (!s)
        rv = CKR_SESSION_HANDLE_INVALID;
    else if (s->finding)
        rv = CKR_OPERATION_ACTIVE;
    else {
        load();
        s->finding = true;
        s->n_found = s->next = 0;
        for (CK_OBJECT_HANDLE o = 1; o <= n_certs * 2; o++) {
            const void *data;
            CK_ULONG len;
            bool match = attribute(o, CKA_CLASS, &data, &len);
            for (CK_ULONG i = 0; i < n && match; i++)
                match = attribute(o, t[i].type, &data, &len) && len == t[i].ulValueLen
                    && memcmp(data, t[i].pValue, len) == 0;
            if (match)
                s->found[s->n_found++] = o;
        }
    }
    pthread_mutex_unlock(&mutex);
    return rv;
}

static CK_RV find(CK_SESSION_HANDLE h, CK_OBJECT_HANDLE_PTR out, CK_ULONG max, CK_ULONG_PTR count) {
    CK_RV rv = CKR_OK;
    pthread_mutex_lock(&mutex);
    struct session *s = get(h);
    if (!s || !s->finding)
        rv = s ? CKR_OPERATION_NOT_INITIALIZED : CKR_SESSION_HANDLE_INVALID;
    else
        for (*count = 0; *count < max && s->next < s->n_found; ++*count)
            out[*count] = s->found[s->next++];
    pthread_mutex_unlock(&mutex);
    return rv;
}

static CK_RV find_final(CK_SESSION_HANDLE h) {
    pthread_mutex_lock(&mutex);
    struct session *s = get(h);
    if (s)
        s->finding = false;
    pthread_mutex_unlock(&mutex);
    return s ? CKR_OK : CKR_SESSION_HANDLE_INVALID;
}

/* --- Firma ---------------------------------------------------------------- */

static uint32_t hash_bits(CK_MECHANISM_TYPE hash, CK_ULONG mgf) {
    return hash == CKM_SHA256 && mgf == CKG_MGF1_SHA256 ? 256
        : hash == CKM_SHA384 && mgf == CKG_MGF1_SHA384  ? 384
        : hash == CKM_SHA512 && mgf == CKG_MGF1_SHA512  ? 512
                                                        : 0;
}

static CK_RV sign_init(CK_SESSION_HANDLE h, CK_MECHANISM_PTR m, CK_OBJECT_HANDLE key) {
    CK_RV rv = CKR_OK;
    pthread_mutex_lock(&mutex);
    struct session *s = get(h);
    const void *data;
    CK_ULONG len;
    if (!s) {
        rv = CKR_SESSION_HANDLE_INVALID;
        goto out;
    }
    if (key % 2 || !attribute(key, CKA_ID, &data, &len) || len != CERTS_ID_LEN) {
        rv = CKR_KEY_HANDLE_INVALID;
        goto out;
    }
    s->req = (struct certs_request){.version = CERTS_VERSION, .op = CERTS_SIGN};
    memcpy(s->req.id, data, len);
    if (m->mechanism == CKM_RSA_PKCS) {
        s->req.padding = CERTS_PKCS1;
    } else if (m->mechanism == CKM_RSA_PKCS_PSS && m->ulParameterLen == sizeof(CK_RSA_PKCS_PSS_PARAMS)) {
        CK_RSA_PKCS_PSS_PARAMS *p = m->pParameter;
        s->req.padding = CERTS_PSS;
        s->req.hash_bits = hash_bits(p->hashAlg, p->mgf);
        s->req.salt_len = p->sLen;
        if (!s->req.hash_bits)
            rv = CKR_MECHANISM_PARAM_INVALID;
    } else {
        rv = CKR_MECHANISM_INVALID;
    }
    s->signing = rv == CKR_OK;
out:
    pthread_mutex_unlock(&mutex);
    return rv;
}

static CK_RV sign(CK_SESSION_HANDLE h, CK_BYTE_PTR data, CK_ULONG len, CK_BYTE_PTR sig, CK_ULONG_PTR sig_len) {
    pthread_mutex_lock(&mutex);
    struct session *s = get(h);
    CK_ULONG size = 0;
    if (s && s->signing)
        for (size_t i = 0; i < n_certs; i++)
            if (certs[i].has_key && memcmp(certs[i].f[F_ID].data, s->req.id, CERTS_ID_LEN) == 0)
                size = certs[i].f[F_MODULUS].len;
    if (!size || !sig || *sig_len < size) {
        CK_RV rv = !s ? CKR_SESSION_HANDLE_INVALID : !size ? CKR_OPERATION_NOT_INITIALIZED
            : sig ? CKR_BUFFER_TOO_SMALL : CKR_OK;
        *sig_len = size;
        pthread_mutex_unlock(&mutex);
        return rv;
    }
    s->signing = false;
    struct certs_request req = s->req;
    /* Sin el mutex: esperar a polkit no debe parar a los demás hilos */
    pthread_mutex_unlock(&mutex);

    if (len > CERTS_DATA_MAX)
        return CKR_DATA_LEN_RANGE;
    memcpy(req.data, data, len);
    req.data_len = len;
    uint8_t buf[sizeof(struct certs_reply) + 1024];
    struct certs_reply r;
    ssize_t n = call(&req, buf, sizeof buf);
    if (n < 0)
        return CKR_DEVICE_ERROR;
    memcpy(&r, buf, sizeof r);
    if (r.status == CERTS_CANCELLED)
        return CKR_FUNCTION_CANCELED;
    if (r.status != CERTS_OK || r.count != size || (size_t)n != sizeof r + r.count)
        return CKR_FUNCTION_FAILED;
    memcpy(sig, buf + sizeof r, r.count);
    *sig_len = r.count;
    return CKR_OK;
}

/* --- Token y sesiones ------------------------------------------------------ */

static CK_RV initialize(void *args) {
    CK_C_INITIALIZE_ARGS *a = args;
    /* Solo hilos del sistema */
    if (a && a->CreateMutex && !(a->flags & CKF_OS_LOCKING_OK))
        return CKR_CANT_LOCK;
    pthread_mutex_lock(&mutex);
    CK_RV rv = initialized ? CKR_CRYPTOKI_ALREADY_INITIALIZED : CKR_OK;
    initialized = true;
    pthread_mutex_unlock(&mutex);
    return rv;
}

static CK_RV finalize(void *reserved) {
    (void)reserved;
    pthread_mutex_lock(&mutex);
    CK_RV rv = initialized ? CKR_OK : CKR_CRYPTOKI_NOT_INITIALIZED;
    initialized = false;
    n_certs = 0;
    memset(sessions, 0, sizeof sessions);
    pthread_mutex_unlock(&mutex);
    return rv;
}

static CK_RV get_info(CK_INFO_PTR info) {
    *info = (CK_INFO){.cryptokiVersion = {2, 40}, .libraryVersion = {0, 1}};
    pad(info->manufacturerID, sizeof info->manufacturerID, "pixmatic");
    pad(info->libraryDescription, sizeof info->libraryDescription, "Personal certificates");
    return CKR_OK;
}

static CK_RV get_slot_list(CK_BBOOL present, CK_SLOT_ID_PTR list, CK_ULONG_PTR count) {
    (void)present;
    if (list && *count < 1)
        return CKR_BUFFER_TOO_SMALL;
    if (list)
        list[0] = 1;
    *count = 1;
    return CKR_OK;
}

static CK_RV get_slot_info(CK_SLOT_ID slot, CK_SLOT_INFO_PTR info) {
    if (slot != 1)
        return CKR_SLOT_ID_INVALID;
    *info = (CK_SLOT_INFO){.flags = CKF_TOKEN_PRESENT};
    pad(info->slotDescription, sizeof info->slotDescription, "Certificados personales");
    pad(info->manufacturerID, sizeof info->manufacturerID, "pixmatic");
    return CKR_OK;
}

static CK_RV get_token_info(CK_SLOT_ID slot, CK_TOKEN_INFO_PTR info) {
    if (slot != 1)
        return CKR_SLOT_ID_INVALID;
    *info = (CK_TOKEN_INFO){
        .flags = CKF_TOKEN_INITIALIZED | CKF_WRITE_PROTECTED,
        .ulTotalPublicMemory = CK_UNAVAILABLE_INFORMATION,
        .ulFreePublicMemory = CK_UNAVAILABLE_INFORMATION,
        .ulTotalPrivateMemory = CK_UNAVAILABLE_INFORMATION,
        .ulFreePrivateMemory = CK_UNAVAILABLE_INFORMATION,
    };
    pad(info->label, sizeof info->label, "Certificados personales");
    pad(info->manufacturerID, sizeof info->manufacturerID, "pixmatic");
    pad(info->model, sizeof info->model, "polkit");
    pad(info->serialNumber, sizeof info->serialNumber, "1");
    pad(info->utcTime, sizeof info->utcTime, "");
    return CKR_OK;
}

static const CK_MECHANISM_TYPE mechanisms[] = {CKM_RSA_PKCS, CKM_RSA_PKCS_PSS};

static CK_RV get_mechanism_list(CK_SLOT_ID slot, CK_MECHANISM_TYPE_PTR list, CK_ULONG_PTR count) {
    if (slot != 1)
        return CKR_SLOT_ID_INVALID;
    if (list && *count < 2)
        return CKR_BUFFER_TOO_SMALL;
    if (list)
        memcpy(list, mechanisms, sizeof mechanisms);
    *count = 2;
    return CKR_OK;
}

static CK_RV get_mechanism_info(CK_SLOT_ID slot, CK_MECHANISM_TYPE type, CK_MECHANISM_INFO_PTR info) {
    if (slot != 1)
        return CKR_SLOT_ID_INVALID;
    if (type != mechanisms[0] && type != mechanisms[1])
        return CKR_MECHANISM_INVALID;
    *info = (CK_MECHANISM_INFO){.ulMinKeySize = 2048, .ulMaxKeySize = 4096, .flags = CKF_HW | CKF_SIGN};
    return CKR_OK;
}

static CK_RV open_session(CK_SLOT_ID slot, CK_FLAGS flags, void *app, CK_NOTIFY notify, CK_SESSION_HANDLE_PTR h) {
    (void)app, (void)notify;
    if (slot != 1)
        return CKR_SLOT_ID_INVALID;
    if (!(flags & CKF_SERIAL_SESSION))
        return CKR_SESSION_PARALLEL_NOT_SUPPORTED;
    if (flags & CKF_RW_SESSION)
        return CKR_TOKEN_WRITE_PROTECTED;
    CK_RV rv = CKR_SESSION_COUNT;
    pthread_mutex_lock(&mutex);
    for (size_t i = 0; i < MAX_SESSIONS; i++)
        if (!sessions[i].open) {
            sessions[i] = (struct session){.open = true};
            *h = i + 1;
            rv = CKR_OK;
            break;
        }
    pthread_mutex_unlock(&mutex);
    return rv;
}

static CK_RV close_session(CK_SESSION_HANDLE h) {
    pthread_mutex_lock(&mutex);
    struct session *s = get(h);
    if (s)
        s->open = false;
    pthread_mutex_unlock(&mutex);
    return s ? CKR_OK : CKR_SESSION_HANDLE_INVALID;
}

static CK_RV close_all(CK_SLOT_ID slot) {
    if (slot != 1)
        return CKR_SLOT_ID_INVALID;
    pthread_mutex_lock(&mutex);
    memset(sessions, 0, sizeof sessions);
    pthread_mutex_unlock(&mutex);
    return CKR_OK;
}

static CK_RV get_session_info(CK_SESSION_HANDLE h, CK_SESSION_INFO_PTR info) {
    pthread_mutex_lock(&mutex);
    bool ok = get(h) != NULL;
    pthread_mutex_unlock(&mutex);
    if (!ok)
        return CKR_SESSION_HANDLE_INVALID;
    *info = (CK_SESSION_INFO){.slotID = 1, .state = CKS_RO_PUBLIC_SESSION, .flags = CKF_SERIAL_SESSION};
    return CKR_OK;
}

/* Todo lo demás. Con argumentos sin declarar: vale para cualquier función
 * (convención de llamada de x86-64) */
static CK_RV unsupported(void) { return CKR_FUNCTION_NOT_SUPPORTED; }
#define NO (void *)unsupported

static CK_RV get_function_list(CK_FUNCTION_LIST_PTR_PTR list);

static CK_FUNCTION_LIST functions = {
    .version = {2, 40},
    .C_Initialize = initialize, .C_Finalize = finalize, .C_GetInfo = get_info,
    .C_GetFunctionList = get_function_list, .C_GetSlotList = get_slot_list,
    .C_GetSlotInfo = get_slot_info, .C_GetTokenInfo = get_token_info,
    .C_GetMechanismList = get_mechanism_list, .C_GetMechanismInfo = get_mechanism_info,
    .C_OpenSession = open_session, .C_CloseSession = close_session,
    .C_CloseAllSessions = close_all, .C_GetSessionInfo = get_session_info,
    .C_GetAttributeValue = get_attribute_value, .C_FindObjectsInit = find_init,
    .C_FindObjects = find, .C_FindObjectsFinal = find_final,
    .C_SignInit = sign_init, .C_Sign = sign,
    .C_InitToken = NO, .C_InitPIN = NO, .C_SetPIN = NO, .C_GetOperationState = NO,
    .C_SetOperationState = NO, .C_Login = NO, .C_Logout = NO, .C_CreateObject = NO,
    .C_CopyObject = NO, .C_DestroyObject = NO, .C_GetObjectSize = NO, .C_SetAttributeValue = NO,
    .C_EncryptInit = NO, .C_Encrypt = NO, .C_EncryptUpdate = NO, .C_EncryptFinal = NO,
    .C_DecryptInit = NO, .C_Decrypt = NO, .C_DecryptUpdate = NO, .C_DecryptFinal = NO,
    .C_DigestInit = NO, .C_Digest = NO, .C_DigestUpdate = NO, .C_DigestKey = NO, .C_DigestFinal = NO,
    .C_SignUpdate = NO, .C_SignFinal = NO, .C_SignRecoverInit = NO, .C_SignRecover = NO,
    .C_VerifyInit = NO, .C_Verify = NO, .C_VerifyUpdate = NO, .C_VerifyFinal = NO,
    .C_VerifyRecoverInit = NO, .C_VerifyRecover = NO, .C_DigestEncryptUpdate = NO,
    .C_DecryptDigestUpdate = NO, .C_SignEncryptUpdate = NO, .C_DecryptVerifyUpdate = NO,
    .C_GenerateKey = NO, .C_GenerateKeyPair = NO, .C_WrapKey = NO, .C_UnwrapKey = NO,
    .C_DeriveKey = NO, .C_SeedRandom = NO, .C_GenerateRandom = NO, .C_GetFunctionStatus = NO,
    .C_CancelFunction = NO, .C_WaitForSlotEvent = NO,
};

static CK_RV get_function_list(CK_FUNCTION_LIST_PTR_PTR list) {
    *list = &functions;
    return CKR_OK;
}

__attribute__((visibility("default"))) CK_RV C_GetFunctionList(CK_FUNCTION_LIST_PTR_PTR list) {
    return get_function_list(list);
}
