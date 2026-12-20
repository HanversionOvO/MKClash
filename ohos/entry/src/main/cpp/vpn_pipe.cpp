#include <napi/native_api.h>
#include <cerrno>
#include <cstdint>
#include <dlfcn.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

namespace {
constexpr int Pending = -1;
constexpr int Disconnected = -2;

struct Endpoint {
    int listener = -1;
    int peer = -1;
    sockaddr_un bound{};
    int32_t handle = 0;
    size_t received = 0;

    void closeListener() {
        if (listener >= 0) close(listener);
        listener = -1;
        if (bound.sun_path[0]) unlink(bound.sun_path);
        bound = {};
    }

    void reset() {
        closeListener();
        if (peer >= 0) close(peer);
        peer = -1;
        received = 0;
    }

    ~Endpoint() { reset(); }

    bool sameUser() const {
        ucred who{};
        socklen_t size = sizeof(who);
        return getsockopt(peer, SOL_SOCKET, SO_PEERCRED, &who, &size) == 0 && who.uid == getuid();
    }

    bool open(const sockaddr_un& addr, bool server) {
        reset();
        int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
        if (fd < 0) return false;
        if (server) {
            listener = fd;
            if (bind(fd, reinterpret_cast<const sockaddr*>(&addr), sizeof(addr)) == 0) {
                bound = addr;
                if (chmod(addr.sun_path, 0600) == 0 && listen(fd, 1) == 0) return true;
            }
        } else {
            peer = fd;
            if (connect(fd, reinterpret_cast<const sockaddr*>(&addr), sizeof(addr)) == 0 && sameUser()) return true;
        }
        reset();
        return false;
    }

    int receive() {
        if (peer < 0 && listener >= 0) {
            peer = accept4(listener, nullptr, nullptr, SOCK_CLOEXEC | SOCK_NONBLOCK);
            if (peer < 0) return retry();
            closeListener();
            if (!sameUser()) {
                reset();
                return Disconnected;
            }
        }
        if (peer < 0) return Disconnected;
        auto count = recv(peer, reinterpret_cast<char*>(&handle) + received,
                          sizeof(handle) - received, MSG_DONTWAIT);
        if (count < 0) return retry();
        if (!count) return Disconnected;
        received += count;
        if (received < sizeof(handle)) return Pending;
        return handle > 0 ? handle : Disconnected;
    }

    static int retry() {
        return errno == EAGAIN || errno == EINTR ? Pending : Disconnected;
    }

    bool connected() const {
        if (peer < 0) return false;
        char data;
        return recv(peer, &data, 1, MSG_PEEK | MSG_DONTWAIT) < 0 && retry() == Pending;
    }
};

// The extension and the Flutter ability own different processes and different endpoints.
Endpoint endpoint;

napi_value boolean(napi_env env, bool value) {
    napi_value result;
    napi_get_boolean(env, value, &result);
    return result;
}

template<bool Server>
napi_value openPipe(napi_env env, napi_callback_info info) {
    napi_value path;
    size_t argc = 1, length = 0;
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    if (napi_get_cb_info(env, info, &argc, &path, nullptr, nullptr) != napi_ok || argc != 1 ||
        napi_get_value_string_utf8(env, path, nullptr, 0, &length) != napi_ok ||
        !length || length >= sizeof(addr.sun_path) ||
        napi_get_value_string_utf8(env, path, addr.sun_path, sizeof(addr.sun_path), &length) != napi_ok) {
        return boolean(env, false);
    }
    return boolean(env, endpoint.open(addr, Server));
}

void* concord() {
    static void* lib = dlopen("libconcord.so", RTLD_NOW | RTLD_LOCAL);
    return lib;
}

bool startCore(int fd, const char* path, const char* token) {
    using Start = int (*)(void (*)(void*), void*);
    using Serve = int (*)(const char*, const char*);
    using Adopt = uint64_t (*)(int);
    void* lib = concord();
    if (!lib || endpoint.peer < 0 || fd < 0) return false;
    auto start = reinterpret_cast<Start>(dlsym(lib, "concord_start"));
    auto serve = reinterpret_cast<Serve>(dlsym(lib, "concord_ohos_serve"));
    auto adopt = reinterpret_cast<Adopt>(dlsym(lib, "concord_adopt_fd"));
    if (!start || !serve || !adopt || start(nullptr, nullptr) != 0 || serve(path, token) != 0) return false;
    int copy = fcntl(fd, F_DUPFD_CLOEXEC, 0);
    if (copy < 0) return false;
    auto value = adopt(copy);
    if (!value || value > INT32_MAX) return false;
    int32_t handle = static_cast<int32_t>(value);
    return send(endpoint.peer, &handle, sizeof(handle), MSG_NOSIGNAL) == sizeof(handle);
}

template<size_t N>
bool readString(napi_env env, napi_value value, char (&buffer)[N]) {
    size_t length = 0;
    return napi_get_value_string_utf8(env, value, nullptr, 0, &length) == napi_ok &&
        length > 0 && length < N &&
        napi_get_value_string_utf8(env, value, buffer, N, &length) == napi_ok;
}

napi_value serve(napi_env env, napi_callback_info info) {
    napi_value args[3];
    size_t argc = 3;
    int32_t fd = -1;
    char path[sizeof(sockaddr_un::sun_path)]{};
    char key[33]{};
    return boolean(env, napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) == napi_ok &&
        argc == 3 && napi_get_value_int32(env, args[0], &fd) == napi_ok &&
        readString(env, args[1], path) && readString(env, args[2], key) && startCore(fd, path, key));
}

napi_value receiveHandle(napi_env env, napi_callback_info) {
    napi_value result;
    napi_create_int32(env, endpoint.receive(), &result);
    return result;
}

napi_value isConnected(napi_env env, napi_callback_info) { return boolean(env, endpoint.connected()); }

napi_value networkChanged(napi_env env, napi_callback_info) {
    using ResetNetwork = void (*)();
    void* lib = concord();
    auto notify = lib ? reinterpret_cast<ResetNetwork>(dlsym(lib, "concord_ohos_network_changed")) : nullptr;
    if (notify) notify();
    return boolean(env, notify != nullptr);
}

napi_value traffic(napi_env env, napi_callback_info info) {
    using Read = bool (*)(bool, int64_t*);
    void* lib = concord();
    auto read = lib ? reinterpret_cast<Read>(dlsym(lib, "concord_ohos_traffic")) : nullptr;
    size_t argc = 1;
    napi_value input, result;
    bool onlyProxy = false;
    int64_t totals[2]{};
    napi_create_array(env, &result);
    if (!read || napi_get_cb_info(env, info, &argc, &input, nullptr, nullptr) != napi_ok ||
        argc != 1 || napi_get_value_bool(env, input, &onlyProxy) != napi_ok || !read(onlyProxy, totals)) {
        return result;
    }
    for (uint32_t i = 0; i < 2; i++) {
        napi_value value;
        napi_create_int64(env, totals[i], &value);
        napi_set_element(env, result, i, value);
    }
    return result;
}

napi_value reset(napi_env env, napi_callback_info) {
    endpoint.reset();
    napi_value result;
    napi_get_undefined(env, &result);
    return result;
}

napi_value init(napi_env env, napi_value exports) {
    napi_property_descriptor functions[] = {
        {"listen", nullptr, openPipe<true>, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"connect", nullptr, openPipe<false>, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"serve", nullptr, serve, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"networkChanged", nullptr, networkChanged, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"traffic", nullptr, traffic, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"receive", nullptr, receiveHandle, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"connected", nullptr, isConnected, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"close", nullptr, reset, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(functions) / sizeof(functions[0]), functions);
    return exports;
}
napi_module module = {1, 0, nullptr, init, "vpn_pipe", nullptr, {0}};
}

extern "C" __attribute__((constructor)) void registerVpnPipe() { napi_module_register(&module); }
