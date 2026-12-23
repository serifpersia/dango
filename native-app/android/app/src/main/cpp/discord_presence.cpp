#include <jni.h>

#ifdef DANGO_DISCORD_SDK
#define DISCORDPP_IMPLEMENTATION
#include <discordpp.h>
#include <chrono>
#include <memory>
#include <string>
#include <thread>

namespace {
std::unique_ptr<discordpp::Client> client;
int status = 0;
uint64_t generation = 0;
bool waiting = false;
std::chrono::steady_clock::time_point requested;
// The Discord app can take several seconds to cold start its RPC service.
constexpr std::chrono::seconds kResultTimeout{20};

std::string utf8(JNIEnv* env, jstring value) {
    // JNI modified UTF-8 corrupts supplementary characters such as emoji.
    auto stringClass = env->FindClass("java/lang/String");
    auto getBytes = env->GetMethodID(stringClass, "getBytes", "(Ljava/lang/String;)[B");
    auto charset = env->NewStringUTF("UTF-8");
    auto bytes = static_cast<jbyteArray>(env->CallObjectMethod(value, getBytes, charset));
    std::string result;
    if (bytes) {
        result.resize(env->GetArrayLength(bytes));
        env->GetByteArrayRegion(bytes, 0, static_cast<jsize>(result.size()),
                               reinterpret_cast<jbyte*>(result.data()));
        env->DeleteLocalRef(bytes);
    }
    env->DeleteLocalRef(charset);
    env->DeleteLocalRef(stringClass);
    return result;
}
}  // namespace
#endif

#define JNI_METHOD(name) Java_com_serifpersia_dango_nativeapp_DiscordPresenceBridge_##name

extern "C" JNIEXPORT jboolean JNICALL JNI_METHOD(nativeStart)(JNIEnv*, jobject,
                                                              [[maybe_unused]] jlong appId) {
#ifdef DANGO_DISCORD_SDK
    if (!client) {
        client = std::make_unique<discordpp::Client>();
        client->SetApplicationId(static_cast<uint64_t>(appId));
        client->SetEngineManagedAudioSession(true);
        status = 0;
    }
    return true;
#else
    return false;
#endif
}

extern "C" JNIEXPORT jint JNICALL JNI_METHOD(nativeTick)(JNIEnv*, jobject) {
#ifdef DANGO_DISCORD_SDK
    discordpp::RunCallbacks();
    // A connection dropped by the Discord app never answers; count it as failed.
    if (waiting && std::chrono::steady_clock::now() - requested > kResultTimeout) {
        waiting = false;
        status = 2;
    }
    return status;
#else
    return 2;
#endif
}

extern "C" JNIEXPORT void JNICALL JNI_METHOD(nativeUpdate)(
    [[maybe_unused]] JNIEnv* env, jobject,
    [[maybe_unused]] jstring title, [[maybe_unused]] jstring state,
    [[maybe_unused]] jstring image, [[maybe_unused]] jint type,
    [[maybe_unused]] jlong start, [[maybe_unused]] jlong end) {
#ifdef DANGO_DISCORD_SDK
    if (!client) return;
    discordpp::Activity activity;
    activity.SetName("dango");
    activity.SetType(type == 2 ? discordpp::ActivityTypes::Listening
                               : discordpp::ActivityTypes::Watching);
    activity.SetDetails(utf8(env, title));
    activity.SetState(utf8(env, state));
    activity.SetStatusDisplayType(discordpp::StatusDisplayTypes::Details);
    const auto art = utf8(env, image);
    if (!art.empty()) {
        discordpp::ActivityAssets assets;
        assets.SetLargeImage(art);
        assets.SetLargeText(utf8(env, title));
        activity.SetAssets(assets);
    }
    bool hasTimestamps = false;
    discordpp::ActivityTimestamps timestamps;
    if (start > 0) {
        timestamps.SetStart(static_cast<uint64_t>(start));
        hasTimestamps = true;
    }
    if (end > 0) {
        timestamps.SetEnd(static_cast<uint64_t>(end));
        hasTimestamps = true;
    }
    if (hasTimestamps) activity.SetTimestamps(timestamps);
    discordpp::ActivityButton button;
    button.SetLabel("Learn More");
    button.SetUrl("https://github.com/serifpersia/dango");
    activity.AddButton(button);
    auto request = ++generation;
    waiting = true;
    requested = std::chrono::steady_clock::now();
    client->UpdateRichPresence(activity, [request](discordpp::ClientResult result) {
        if (generation != request) return;
        waiting = false;
        status = result.Successful() ? 1 : 2;
    });
#endif
}

extern "C" JNIEXPORT void JNICALL JNI_METHOD(nativeClear)(JNIEnv*, jobject) {
#ifdef DANGO_DISCORD_SDK
    ++generation;
    waiting = false;
    if (client) client->ClearRichPresence();
    status = 0;
#endif
}

extern "C" JNIEXPORT void JNICALL JNI_METHOD(nativeStop)(JNIEnv*, jobject) {
#ifdef DANGO_DISCORD_SDK
    ++generation;
    waiting = false;
    if (client) {
        client->ClearRichPresence();
        for (int i = 0; i < 50; ++i) {
            discordpp::RunCallbacks();
            std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
        client->Disconnect();
        for (int i = 0; i < 20; ++i) {
            discordpp::RunCallbacks();
            std::this_thread::sleep_for(std::chrono::milliseconds(5));
        }
        client.reset();
    }
    status = 0;
#endif
}
