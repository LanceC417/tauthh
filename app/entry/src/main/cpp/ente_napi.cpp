#include <hidebug/hidebug.h>
#include <napi/native_api.h>
#include <sodium.h>

#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <vector>
#include "ente_crypto_core.h"

namespace {
struct Bytes {
    const uint8_t *data = nullptr;
    size_t size = 0;
};
struct Job {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::array<std::vector<uint8_t>, 4> inputs;
    std::vector<uint8_t> plain;
    size_t memLimit = 0;
    uint64_t opsLimit = 0;
    int result = TAUTHH_ENTE_RESOURCE_ERROR;
    ~Job()
    {
        if (!inputs[0].empty()) sodium_memzero(inputs[0].data(), inputs[0].size());
        if (!plain.empty()) sodium_memzero(plain.data(), plain.size());
    }
};
std::atomic_flag running = ATOMIC_FLAG_INIT;

bool ReadBytes(napi_env env, napi_value value, Bytes &bytes)
{
    napi_typedarray_type type;
    void *data = nullptr;
    if (napi_get_typedarray_info(env, value, &type, &bytes.size, &data, nullptr, nullptr) != napi_ok ||
        type != napi_uint8_array || data == nullptr || bytes.size == 0) {
        return false;
    }
    bytes.data = static_cast<const uint8_t *>(data);
    return true;
}
bool ReadUnsigned(napi_env env, napi_value value, uint64_t upper, uint64_t &out)
{
    double n = 0;
    if (napi_get_value_double(env, value, &n) != napi_ok || !std::isfinite(n) || n < 1 ||
        n > double(upper) || std::floor(n) != n) {
        return false;
    }
    out = static_cast<uint64_t>(n);
    return true;
}
bool HasHeadroom(size_t bytes)
{
    // HiDebug API uses KiB. Keep a conservative reserve even if a malicious backup is within
    // the protocol ceiling. If the OS cannot report an app-specific RSS budget, don't allocate
    // the expensive mobile profile; the UI offers offline plain-text export instead.
    const uint64_t kib = (bytes + 1023) / 1024;
    const uint64_t processReserve = 96 * 1024;
    HiDebug_SystemMemInfo system{};
    HiDebug_MemoryLimit limit{};
    HiDebug_NativeMemInfo runtime{};
    OH_HiDebug_GetSystemMemInfo(&system);
    OH_HiDebug_GetAppMemoryLimit(&limit);
    OH_HiDebug_GetAppNativeMemInfo(&runtime);
    if (system.availableMem < kib + 384 * 1024 ||
        runtime.rss == 0 || runtime.vss == 0 ||
        (limit.rssLimit != 0 && limit.rssLimit <= runtime.rss + kib + processReserve) ||
        (limit.vssLimit != 0 && limit.vssLimit <= runtime.vss + kib + processReserve)) {
        return false;
    }
    return kib <= 256 * 1024 || limit.rssLimit != 0;
}
void Execute(napi_env, void *data)
{
    auto &job = *static_cast<Job *>(data);
    if (!HasHeadroom(job.memLimit)) return;
    const auto &a = job.inputs;
    job.result = tauthh_ente_open(a[0].data(), a[0].size(), a[1].data(), a[1].size(), a[2].data(), a[2].size(),
        a[3].data(), a[3].size(), job.memLimit, job.opsLimit, job.plain.data(), job.plain.size());
}

void Reject(napi_env env, napi_deferred deferred, const char *message)
{
    napi_value text, error;
    if (napi_create_string_utf8(env, message, NAPI_AUTO_LENGTH, &text) == napi_ok &&
        napi_create_error(env, nullptr, text, &error) == napi_ok) {
        napi_reject_deferred(env, deferred, error);
    }
}
void Complete(napi_env env, napi_status status, void *data)
{
    std::unique_ptr<Job> job(static_cast<Job *>(data));
    if (status != napi_ok) {
        Reject(env, job->deferred, "Ente 解密任务未完成，请重试");
    } else if (job->result == TAUTHH_ENTE_OK) {
        const size_t length = job->inputs[3].size() - crypto_secretstream_xchacha20poly1305_ABYTES;
        napi_value buffer, bytes;
        void *out = nullptr;
        if (napi_create_arraybuffer(env, length, &out, &buffer) == napi_ok &&
            napi_create_typedarray(env, napi_uint8_array, length, buffer, 0, &bytes) == napi_ok) {
            if (length != 0) std::memcpy(out, job->plain.data(), length);
            napi_resolve_deferred(env, job->deferred, bytes);
        } else {
            Reject(env, job->deferred, "Ente 解密结果内存不足");
        }
    } else if (job->result == TAUTHH_ENTE_AUTH_FAILED) {
        napi_value nullValue;
        if (napi_get_null(env, &nullValue) == napi_ok) {
            napi_resolve_deferred(env, job->deferred, nullValue);
        }
    } else if (job->result == TAUTHH_ENTE_RESOURCE_ERROR) {
        Reject(env, job->deferred, "设备当前无法安全分配 Ente 解密所需的内存。请关闭其他应用后重试，或在 Ente 中导出文本 (.txt)");
    } else {
        Reject(env, job->deferred, "当前备份的 Ente 加密格式不受支持");
    }
    napi_delete_async_work(env, job->work);
    job.reset();
    running.clear();
}

napi_value Open(napi_env env, napi_callback_info info)
{
    size_t argc = 6;
    std::array<napi_value, 6> argv;
    std::array<Bytes, 4> args;
    uint64_t mem, ops;
    if (napi_get_cb_info(env, info, &argc, argv.data(), nullptr, nullptr) != napi_ok || argc != argv.size() ||
        !ReadBytes(env, argv[0], args[0]) || !ReadBytes(env, argv[1], args[1]) ||
        !ReadBytes(env, argv[2], args[2]) || !ReadBytes(env, argv[3], args[3]) ||
        !ReadUnsigned(env, argv[4], 1024ULL * 1024 * 1024, mem) ||
        !ReadUnsigned(env, argv[5], 32, ops) ||
        !tauthh_ente_validate(args[0].size, args[1].size, args[2].size, args[3].size, mem, ops)) {
        napi_throw_type_error(env, nullptr, "Ente 解密参数无效");
        return nullptr;
    }
    if (running.test_and_set()) {
        napi_throw_error(env, nullptr, "已有 Ente 解密任务在运行");
        return nullptr;
    }
    std::unique_ptr<Job> job;
    try {
        job = std::make_unique<Job>();
        job->memLimit = mem;
        job->opsLimit = ops;
        for (size_t i = 0; i < args.size(); i++) {
            job->inputs[i].assign(args[i].data, args[i].data + args[i].size);
        }
        job->plain.resize(args[3].size - crypto_secretstream_xchacha20poly1305_ABYTES + 1);
    } catch (...) {
        job.reset();
        running.clear();
        napi_throw_error(env, nullptr, "Ente 解密任务内存不足");
        return nullptr;
    }
    napi_value promise, name;
    if (napi_create_promise(env, &job->deferred, &promise) != napi_ok ||
        napi_create_string_utf8(env, "TauthHEnteOpen", NAPI_AUTO_LENGTH, &name) != napi_ok ||
        napi_create_async_work(env, nullptr, name, Execute, Complete, job.get(), &job->work) != napi_ok ||
        napi_queue_async_work(env, job->work) != napi_ok) {
        if (job->work != nullptr) napi_delete_async_work(env, job->work);
        job.reset();
        running.clear();
        napi_throw_error(env, nullptr, "无法启动 Ente 解密任务");
        return nullptr;
    }
    job.release();
    return promise;
}

napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = { { "open", nullptr, Open, nullptr, nullptr, nullptr, napi_default, nullptr } };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
napi_module module = {1, 0, nullptr, Init, "tauthh_ente", nullptr, {0}};
}
extern "C" __attribute__((constructor)) void RegisterTauthhEnte()
{
    napi_module_register(&module);
}
