#include "EMSocket.h"
#include "vm/vm.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <netdb.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif

enum { Again = -2, ErrorBase = 100, MaxEndpoints = 64, MaxLookups = 16, HostLength = 256 };
enum { Client = 1, Listener, DatagramSocket, DatagramPeer };

typedef struct {
    pthread_mutex_t lock;
    bool done, abandoned;
    int type, error;
    char host[HostLength], service[6];
    struct addrinfo *result;
} Lookup;

typedef struct {
    int id, type, fd, family, error;
    bool ready;
    Lookup *lookup;
    struct addrinfo *addresses, *candidate;
} Endpoint;

// Only the VM thread accesses endpoints. Detached resolvers own their work separately.
static Endpoint endpoints[MaxEndpoints];
static int nextId;
static pthread_mutex_t lookupLock = PTHREAD_MUTEX_INITIALIZER;
static unsigned lookupCount;

static int NetworkError(int code)
{
    return -ErrorBase - code;
}

static int SocketError(int code)
{
    return (code == EWOULDBLOCK || code == EAGAIN || code == EINTR) ? Again : NetworkError(code);
}

static Endpoint *FindEndpoint(int id)
{
    if (id > 0) {
        for (unsigned i = 0; i < MaxEndpoints; i++) {
            if (endpoints[i].id == id) return &endpoints[i];
        }
    }
    return NULL;
}

static void FreeLookup(Lookup *lookup)
{
    if (lookup->result) freeaddrinfo(lookup->result);
    pthread_mutex_destroy(&lookup->lock);
    free(lookup);
}

static void AbandonLookup(Lookup *lookup)
{
    if (!lookup) return;
    pthread_mutex_lock(&lookup->lock);
    bool finished = lookup->done;
    lookup->abandoned = true;
    pthread_mutex_unlock(&lookup->lock);
    if (finished) FreeLookup(lookup);
}

static void *ResolveDNS(void *context)
{
    Lookup *lookup = context;
    struct addrinfo hints = {0};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = lookup->type;
    hints.ai_flags = AI_NUMERICSERV;
    struct addrinfo *results = NULL;
    int result = getaddrinfo(lookup->host, lookup->service, &hints, &results);
    int error = result == EAI_SYSTEM ? errno : EHOSTUNREACH;
    pthread_mutex_lock(&lookupLock);
    lookupCount--;
    pthread_mutex_unlock(&lookupLock);

    pthread_mutex_lock(&lookup->lock);
    lookup->result = results;
    lookup->error = result ? error : 0;
    lookup->done = true;
    bool abandoned = lookup->abandoned;
    pthread_mutex_unlock(&lookup->lock);
    if (abandoned) FreeLookup(lookup);
    return NULL;
}

static Lookup *StartLookup(const char *host, int port, int type, int *error)
{
    Lookup *lookup = calloc(1, sizeof *lookup);
    if (!lookup) {
        *error = ENOMEM;
        return NULL;
    }
    *error = pthread_mutex_init(&lookup->lock, NULL);
    if (*error) {
        free(lookup);
        return NULL;
    }
    snprintf(lookup->host, sizeof lookup->host, "%s", host);
    snprintf(lookup->service, sizeof lookup->service, "%d", port);
    lookup->type = type;

    pthread_mutex_lock(&lookupLock);
    if (lookupCount >= MaxLookups) {
        pthread_mutex_unlock(&lookupLock);
        FreeLookup(lookup);
        *error = EBUSY;
        return NULL;
    }
    lookupCount++;
    pthread_mutex_unlock(&lookupLock);
    pthread_t thread;
    pthread_attr_t attributes;
    *error = pthread_attr_init(&attributes);
    if (!*error) {
        *error = pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
        if (!*error) *error = pthread_create(&thread, &attributes, ResolveDNS, lookup);
        pthread_attr_destroy(&attributes);
    }
    if (!*error) return lookup;

    pthread_mutex_lock(&lookupLock);
    lookupCount--;
    pthread_mutex_unlock(&lookupLock);
    FreeLookup(lookup);
    return NULL;
}

static void CloseEndpoint(Endpoint *entry)
{
    if (entry->fd >= 0) close(entry->fd);
    if (entry->addresses) freeaddrinfo(entry->addresses);
    AbandonLookup(entry->lookup);
    memset(entry, 0, sizeof *entry);
}

static Endpoint *NewEndpoint(int type)
{
    if (nextId == INT_MAX) return NULL;
    for (unsigned i = 0; i < MaxEndpoints; i++) {
        Endpoint *entry = &endpoints[i];
        if (!entry->id) {
            entry->id = ++nextId;
            entry->fd = -1;
            entry->type = type;
            return entry;
        }
    }
    return NULL;
}

static bool ConfigureSocket(int fd)
{
    if (fcntl(fd, F_SETFL, O_NONBLOCK) < 0 || fcntl(fd, F_SETFD, FD_CLOEXEC) < 0) return false;
#ifdef SO_NOSIGPIPE
    int one = 1;
    if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one) < 0) return false;
#endif
    return true;
}

static int MakeSocket(int family, int type)
{
    int fd = socket(family, type, 0);
    if (fd < 0) return -1;
    if (ConfigureSocket(fd)) return fd;
    int code = errno;
    close(fd);
    errno = code;
    return -1;
}

static int BindSocket(int family, int type, int port)
{
    int fd = MakeSocket(family, type);
    if (fd < 0) return -1;
    if (type == SOCK_STREAM) {
        int one = 1;
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    }

    int result;
    if (family == AF_INET6) {
        int zero = 0;
        struct sockaddr_in6 addr = {0};
#if defined(__APPLE__)
        addr.sin6_len = sizeof addr;
#endif
        addr.sin6_family = AF_INET6;
        addr.sin6_port = htons((uint16_t)port);
        addr.sin6_addr = in6addr_any;
        result = setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &zero, sizeof zero);
        if (!result) result = bind(fd, (struct sockaddr *)&addr, sizeof addr);
    } else {
        struct sockaddr_in addr = {0};
#if defined(__APPLE__)
        addr.sin_len = sizeof addr;
#endif
        addr.sin_family = AF_INET;
        addr.sin_port = htons((uint16_t)port);
        addr.sin_addr.s_addr = htonl(INADDR_ANY);
        result = bind(fd, (struct sockaddr *)&addr, sizeof addr);
    }
    if (!result && type == SOCK_STREAM) result = listen(fd, 8);
    if (!result) return fd;

    int code = errno;
    close(fd);
    errno = code;
    return -1;
}

static int EndpointStatus(Endpoint *entry)
{
    if (entry->ready) return 0;
    if (entry->lookup) {
        Lookup *query = entry->lookup;
        pthread_mutex_lock(&query->lock);
        if (!query->done) {
            pthread_mutex_unlock(&query->lock);
            return Again;
        }
        entry->addresses = entry->candidate = query->result;
        entry->error = query->error;
        query->result = NULL;
        pthread_mutex_unlock(&query->lock);
        entry->lookup = NULL;
        FreeLookup(query);

        if (entry->type == DatagramPeer && entry->addresses) {
            entry->ready = true;
            return 0;
        }
    }
    if (entry->fd >= 0) {
        struct pollfd wait = {entry->fd, POLLOUT, 0};
        int result = poll(&wait, 1, 0);
        if (!result || (result < 0 && errno == EINTR)) return Again;
        int code = 0;
        socklen_t length = sizeof code;
        if (result < 0 || getsockopt(entry->fd, SOL_SOCKET, SO_ERROR, &code, &length) < 0) code = errno;
        if (!code && !(wait.revents & POLLNVAL)) {
            entry->ready = true;
            return 0;
        }
        entry->error = code ? code : EBADF;
        close(entry->fd);
        entry->fd = -1;
    }
    while (entry->candidate) {
        const struct addrinfo *candidate = entry->candidate;
        entry->candidate = candidate->ai_next;
        int fd = MakeSocket(candidate->ai_family, SOCK_STREAM);
        if (fd < 0) {
            entry->error = errno;
            continue;
        }
        if (connect(fd, candidate->ai_addr, candidate->ai_addrlen) == 0) {
            entry->fd = fd;
            entry->ready = true;
            return 0;
        }
        entry->error = errno;
        if (errno == EINPROGRESS || errno == EALREADY || errno == EINTR) {
            entry->fd = fd;
            return Again;
        }
        close(fd);
    }
    return NetworkError(entry->error ? entry->error : EHOSTUNREACH);
}

static Endpoint *ReadyEndpoint(int id)
{
    Endpoint *entry = FindEndpoint(id);
    return entry && entry->ready && entry->fd >= 0 ? entry : NULL;
}

static bool ByteRange(Object *array, int offset, int length)
{
    return array && array->cls->elem_type == 'B' && offset >= 0 && length >= 0 &&
           offset <= ARRAY_LEN(array) - length;
}

static int NativeResolve(Thread *t, Slot *args, Slot *ret)
{
    bool stream = args[2].i != 0;
    Object *name = args[0].ref;
    int port = args[1].i;
    char host[HostLength];
    ret->i = NetworkError(EINVAL);
    if (!name || port < 1 || port > 65535 ||
        GET_INT(name, vm.f_String_count) >= (int)sizeof host) return NATIVE_OK;
    str_to_utf8(name, host, sizeof host);
    if (!host[0]) return NATIVE_OK;

    Endpoint *entry = NewEndpoint(stream ? Client : DatagramPeer);
    if (!entry) {
        ret->i = NetworkError(EMFILE);
        return NATIVE_OK;
    }
    int error = 0;
    entry->lookup = StartLookup(host, port, stream ? SOCK_STREAM : SOCK_DGRAM, &error);
    if (entry->lookup) ret->i = entry->id;
    else {
        CloseEndpoint(entry);
        ret->i = NetworkError(error);
    }
    return NATIVE_OK;
}

static int NativeBind(Thread *t, Slot *args, Slot *ret)
{
    int port = args[0].i;
    bool stream = args[1].i != 0;
    int type = stream ? SOCK_STREAM : SOCK_DGRAM;
    if (port < 0 || port > 65535) {
        ret->i = NetworkError(EINVAL);
        return NATIVE_OK;
    }
    Endpoint *entry = NewEndpoint(stream ? Listener : DatagramSocket);
    if (!entry) {
        ret->i = NetworkError(EMFILE);
        return NATIVE_OK;
    }
    entry->family = AF_INET6;
    entry->fd = BindSocket(entry->family, type, port);
    if (entry->fd < 0 && errno != EADDRINUSE && errno != EACCES) {
        entry->family = AF_INET;
        entry->fd = BindSocket(entry->family, type, port);
    }
    if (entry->fd < 0) {
        ret->i = NetworkError(errno);
        CloseEndpoint(entry);
    } else {
        entry->ready = true;
        ret->i = entry->id;
    }
    return NATIVE_OK;
}

static int NativePoll(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *entry = FindEndpoint(args[0].i);
    ret->i = entry ? EndpointStatus(entry) : NetworkError(EBADF);
    return NATIVE_OK;
}

static int NativeAccept(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *listener = ReadyEndpoint(args[0].i);
    if (!listener || listener->type != Listener) {
        ret->i = NetworkError(EBADF);
        return NATIVE_OK;
    }
    int fd = accept(listener->fd, NULL, NULL);
    if (fd < 0) {
        ret->i = SocketError(errno);
        return NATIVE_OK;
    }
    if (!ConfigureSocket(fd)) {
        ret->i = NetworkError(errno);
        close(fd);
        return NATIVE_OK;
    }
    Endpoint *entry = NewEndpoint(Client);
    if (!entry) {
        ret->i = NetworkError(EMFILE);
        close(fd);
    } else {
        entry->fd = fd;
        entry->ready = true;
        ret->i = entry->id;
    }
    return NATIVE_OK;
}

static int NativeStreamIO(Thread *t, Slot *args, Slot *ret, bool write)
{
    Endpoint *entry = ReadyEndpoint(args[0].i);
    Object *bytes = args[1].ref;
    int offset = args[2].i, length = args[3].i;
    if (!entry || entry->type != Client) ret->i = NetworkError(EBADF);
    else if (!ByteRange(bytes, offset, length)) ret->i = NetworkError(EINVAL);
    else {
        uint8_t *buffer = ARRAY_DATA(bytes, uint8_t) + offset;
        ssize_t count = write ? send(entry->fd, buffer, length, MSG_NOSIGNAL)
                              : recv(entry->fd, buffer, length, 0);
        ret->i = count < 0 ? SocketError(errno) : (jint)count;
    }
    return NATIVE_OK;
}

static int NativeRead(Thread *t, Slot *args, Slot *ret)
{
    return NativeStreamIO(t, args, ret, false);
}

static int NativeWrite(Thread *t, Slot *args, Slot *ret)
{
    return NativeStreamIO(t, args, ret, true);
}

static int NativeAvailable(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *entry = ReadyEndpoint(args[0].i);
    int count = 0;
    if (!entry || entry->type != Client) ret->i = NetworkError(EBADF);
    else if (ioctl(entry->fd, FIONREAD, &count) < 0) ret->i = NetworkError(errno);
    else ret->i = count;
    return NATIVE_OK;
}

static int NativeCloseSide(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *entry = ReadyEndpoint(args[0].i);
    if (entry && entry->type == Client) shutdown(entry->fd, args[1].i ? SHUT_WR : SHUT_RD);
    return NATIVE_OK;
}

static int NativeClose(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *entry = FindEndpoint(args[0].i);
    if (entry) CloseEndpoint(entry);
    return NATIVE_OK;
}

static int NativeOption(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *entry = ReadyEndpoint(args[0].i);
    if (!entry || entry->type != Client) {
        ret->i = NetworkError(EBADF);
        return NATIVE_OK;
    }
    int option = args[1].i;
    int value = args[2].i;
    bool write = value >= 0;
    int level = SOL_SOCKET, key;
    struct linger linger = {0};
    void *data = &value;
    socklen_t length = sizeof value;
    switch (option) {
        case 0:
            level = IPPROTO_TCP;
            key = TCP_NODELAY;
            value = !value;
            break;
        case 1:
            key = SO_LINGER;
            linger.l_onoff = value > 0;
            linger.l_linger = value > 0 ? value : 0;
            data = &linger;
            length = sizeof linger;
            break;
        case 2: key = SO_KEEPALIVE; break;
        case 3: key = SO_RCVBUF; break;
        case 4: key = SO_SNDBUF; break;
        default: ret->i = NetworkError(EINVAL); return NATIVE_OK;
    }
    if (write) {
        ret->i = setsockopt(entry->fd, level, key, data, length) < 0 ? NetworkError(errno) : 0;
    } else if (getsockopt(entry->fd, level, key, data, &length) < 0) {
        ret->i = NetworkError(errno);
    } else if (option == 0) ret->i = !value;
    else if (option == 1) ret->i = linger.l_onoff ? linger.l_linger : 0;
    else ret->i = value;
    return NATIVE_OK;
}

static int SocketName(Endpoint *entry, bool local, char *host, size_t capacity)
{
    if (!entry) return NetworkError(EBADF);
    struct sockaddr_storage storage;
    struct sockaddr *addr = (struct sockaddr *)&storage;
    socklen_t length = sizeof storage;
    int result = local ? getsockname(entry->fd, addr, &length) : getpeername(entry->fd, addr, &length);
    if (result < 0) return NetworkError(errno);
    char service[6];
    if (getnameinfo(addr, length, host, (socklen_t)capacity, service, sizeof service,
                    NI_NUMERICHOST | NI_NUMERICSERV)) return NetworkError(EINVAL);
    return atoi(service);
}

static int NativePort(Thread *t, Slot *args, Slot *ret)
{
    ret->i = SocketName(ReadyEndpoint(args[0].i), args[1].i != 0, NULL, 0);
    return NATIVE_OK;
}

static int NativeAddress(Thread *t, Slot *args, Slot *ret)
{
    char host[NI_MAXHOST];
    int result = SocketName(ReadyEndpoint(args[0].i), args[1].i != 0, host, sizeof host);
    if (result < 0) vm_throw_new(t, "java/io/IOException", strerror(-result - ErrorBase));
    else ret->ref = str_new_utf8(t, host);
    return NATIVE_OK;
}

static bool DatagramAddress(int family, const struct addrinfo *entry,
                            struct sockaddr_storage *storage, socklen_t *length)
{
    if (entry->ai_family == family) {
        *length = entry->ai_addrlen;
        memcpy(storage, entry->ai_addr, *length);
        return true;
    }
    if (family == AF_INET6 && entry->ai_family == AF_INET) {
        const struct sockaddr_in *v4 = (const struct sockaddr_in *)entry->ai_addr;
        struct sockaddr_in6 *v6 = (struct sockaddr_in6 *)storage;
        memset(v6, 0, sizeof *v6);
#if defined(__APPLE__)
        v6->sin6_len = sizeof *v6;
#endif
        v6->sin6_family = AF_INET6;
        v6->sin6_port = v4->sin_port;
        v6->sin6_addr.s6_addr[10] = v6->sin6_addr.s6_addr[11] = 0xff;
        memcpy(&v6->sin6_addr.s6_addr[12], &v4->sin_addr, sizeof v4->sin_addr);
        *length = sizeof *v6;
        return true;
    }
    return false;
}

static int NativeSendDatagram(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *entry = ReadyEndpoint(args[0].i), *peer = FindEndpoint(args[1].i);
    Object *bytes = args[2].ref;
    int offset = args[3].i, length = args[4].i;
    if (!entry || entry->type != DatagramSocket || !peer || !peer->ready || peer->type != DatagramPeer) {
        ret->i = NetworkError(EBADF);
        return NATIVE_OK;
    }
    if (!ByteRange(bytes, offset, length)) {
        ret->i = NetworkError(EINVAL);
        return NATIVE_OK;
    }
    ret->i = NetworkError(EAFNOSUPPORT);
    for (const struct addrinfo *it = peer->addresses; it; it = it->ai_next) {
        struct sockaddr_storage target;
        socklen_t size;
        if (!DatagramAddress(entry->family, it, &target, &size)) continue;
        ssize_t sent = sendto(entry->fd, ARRAY_DATA(bytes, uint8_t) + offset, length, 0,
                              (const struct sockaddr *)&target, size);
        ret->i = sent < 0 ? SocketError(errno) : (jint)sent;
        if (sent >= 0 || ret->i == Again) break;
    }
    return NATIVE_OK;
}

static int NativeReceiveDatagram(Thread *t, Slot *args, Slot *ret)
{
    Endpoint *entry = ReadyEndpoint(args[0].i);
    Object *bytes = args[1].ref, *sender = args[4].ref;
    int offset = args[2].i, length = args[3].i;
    if (!entry || entry->type != DatagramSocket) ret->i = NetworkError(EBADF);
    else if (!ByteRange(bytes, offset, length) || !sender || sender->cls->elem_type != 'L' ||
             ARRAY_LEN(sender) != 1) ret->i = NetworkError(EINVAL);
    else {
        struct sockaddr_storage storage;
        struct sockaddr *source = (struct sockaddr *)&storage;
        socklen_t size = sizeof storage;
        ssize_t lengthRead = recvfrom(entry->fd, ARRAY_DATA(bytes, uint8_t) + offset, length, 0, source, &size);
        if (lengthRead < 0) ret->i = SocketError(errno);
        else {
            char host[NI_MAXHOST], service[6];
            if (getnameinfo(source, size, host, sizeof host, service, sizeof service,
                            NI_NUMERICHOST | NI_NUMERICSERV)) ret->i = NetworkError(EINVAL);
            else {
                char address[NI_MAXHOST + 32];
                snprintf(address, sizeof address, strchr(host, ':') ? "datagram://[%s]:%s" : "datagram://%s:%s",
                         host, service);
                Object *name = str_new_utf8(t, address);
                if (name) ARRAY_DATA(sender, Object *)[0] = name;
                ret->i = (jint)lengthRead;
            }
        }
    }
    return NATIVE_OK;
}

static int NativeMessage(Thread *t, Slot *args, Slot *ret)
{
    int code = args[0].i;
    ret->ref = str_new_utf8(t, code <= -ErrorBase && code >= -ErrorBase - 4096
                            ? strerror(-code - ErrorBase) : "Network error");
    return NATIVE_OK;
}

static const NativeEntry socketNatives[] = {
    {"nanojava/Sockets", "resolve", "(Ljava/lang/String;IZ)I", NativeResolve},
    {"nanojava/Sockets", "bind", "(IZ)I", NativeBind},
    {"nanojava/Sockets", "poll", "(I)I", NativePoll},
    {"nanojava/Sockets", "accept", "(I)I", NativeAccept},
    {"nanojava/Sockets", "read", "(I[BII)I", NativeRead},
    {"nanojava/Sockets", "write", "(I[BII)I", NativeWrite},
    {"nanojava/Sockets", "available", "(I)I", NativeAvailable},
    {"nanojava/Sockets", "closeSide", "(IZ)V", NativeCloseSide},
    {"nanojava/Sockets", "close", "(I)V", NativeClose},
    {"nanojava/Sockets", "option", "(III)I", NativeOption},
    {"nanojava/Sockets", "port", "(IZ)I", NativePort},
    {"nanojava/Sockets", "address", "(IZ)Ljava/lang/String;", NativeAddress},
    {"nanojava/Sockets", "send", "(II[BII)I", NativeSendDatagram},
    {"nanojava/Sockets", "receive", "(I[BII[Ljava/lang/String;)I", NativeReceiveDatagram},
    {"nanojava/Sockets", "message", "(I)Ljava/lang/String;", NativeMessage},
    {NULL, NULL, NULL, NULL}
};

void EMRegisterSockets(void)
{
    nextId = 0;
    native_register(socketNatives);
}

void EMShutdownSockets(void)
{
    for (unsigned i = 0; i < MaxEndpoints; i++) {
        if (endpoints[i].id) CloseEndpoint(&endpoints[i]);
    }
}
