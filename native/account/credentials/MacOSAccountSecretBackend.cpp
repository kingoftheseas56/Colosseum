#include "AccountSecretBackend.h"

#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>

#include <type_traits>

namespace {
struct CFDeleter {
    void operator()(CFTypeRef value) const { CFRelease(value); }
};

template <typename Ref>
using ScopedCF = std::unique_ptr<std::remove_pointer_t<Ref>, CFDeleter>;

ScopedCF<CFMutableDictionaryRef> keychainQuery() {
    ScopedCF<CFMutableDictionaryRef> query(CFDictionaryCreateMutable(
        kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks));
    CFDictionarySetValue(query.get(), kSecClass, kSecClassGenericPassword);
    CFDictionarySetValue(query.get(), kSecAttrService,
                         CFSTR("org.brotherhood.Colosseum.AccountSecret.v1"));
    return query;
}

ScopedCF<CFMutableDictionaryRef> keychainQuery(const QString &target) {
    auto query = keychainQuery();
    const ScopedCF<CFStringRef> account(target.toCFString());
    CFDictionarySetValue(query.get(), kSecAttrAccount, account.get());
    return query;
}

class MacOSAccountSecretBackend final : public AccountSecretBackend {
public:
    bool isAvailable() const override {
        // The file-based login keychain also works for source builds without
        // the signing entitlements required by the data protection keychain.
        SecKeychainStatus status = 0;
        constexpr auto required = kSecUnlockStateStatus | kSecReadPermStatus | kSecWritePermStatus;
        return SecKeychainGetStatus(nullptr, &status) == errSecSuccess
            && (status & required) == required;
    }

    bool write(const QString &target, const QByteArray &blob) override {
        if (target.isEmpty() || blob.isEmpty())
            return false;

        auto query = keychainQuery(target);
        const ScopedCF<CFDataRef> data(blob.toCFData());
        CFTypeRef keys[] = {kSecValueData};
        CFTypeRef values[] = {data.get()};
        const ScopedCF<CFDictionaryRef> replacement(CFDictionaryCreate(
            kCFAllocatorDefault, keys, values, 1,
            &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks));

        const OSStatus updated = SecItemUpdate(query.get(), replacement.get());
        if (updated != errSecItemNotFound)
            return updated == errSecSuccess;

        auto attributes = keychainQuery(target);
        CFDictionarySetValue(attributes.get(), kSecValueData, data.get());
        const OSStatus added = SecItemAdd(attributes.get(), nullptr);
        if (added == errSecDuplicateItem)
            return SecItemUpdate(query.get(), replacement.get()) == errSecSuccess;
        return added == errSecSuccess;
    }

    std::optional<QByteArray> read(const QString &target) const override {
        auto query = keychainQuery(target);
        CFDictionarySetValue(query.get(), kSecReturnData, kCFBooleanTrue);
        CFTypeRef item = nullptr;
        const OSStatus status = SecItemCopyMatching(query.get(), &item);
        const ScopedCF<CFTypeRef> result(item);
        if (status != errSecSuccess || !result || CFGetTypeID(result.get()) != CFDataGetTypeID())
            return std::nullopt;
        return QByteArray::fromCFData(static_cast<CFDataRef>(result.get()));
    }

    bool remove(const QString &target) override {
        const auto query = keychainQuery(target);
        const OSStatus status = SecItemDelete(query.get());
        return status == errSecSuccess || status == errSecItemNotFound;
    }

    QStringList targets(const QString &prefix) const override {
        auto query = keychainQuery();
        CFDictionarySetValue(query.get(), kSecReturnAttributes, kCFBooleanTrue);
        CFDictionarySetValue(query.get(), kSecMatchLimit, kSecMatchLimitAll);
        CFTypeRef items = nullptr;
        const OSStatus status = SecItemCopyMatching(query.get(), &items);
        const ScopedCF<CFTypeRef> result(items);
        if (status != errSecSuccess || !result || CFGetTypeID(result.get()) != CFArrayGetTypeID())
            return {};

        QStringList targets;
        const auto array = static_cast<CFArrayRef>(result.get());
        for (CFIndex index = 0; index < CFArrayGetCount(array); ++index) {
            const auto item = CFArrayGetValueAtIndex(array, index);
            if (!item || CFGetTypeID(item) != CFDictionaryGetTypeID())
                continue;
            const auto account = CFDictionaryGetValue(static_cast<CFDictionaryRef>(item), kSecAttrAccount);
            if (!account || CFGetTypeID(account) != CFStringGetTypeID())
                continue;
            const QString target = QString::fromCFString(static_cast<CFStringRef>(account));
            if (target.startsWith(prefix))
                targets.append(target);
        }
        return targets;
    }
};
} // namespace

std::shared_ptr<AccountSecretBackend> createAccountSecretBackend() {
    return std::make_shared<MacOSAccountSecretBackend>();
}
