#pragma once
#include <apple_auth/core.hpp>

namespace apple_auth {


APPLE_AUTH_EXPORT Bytes generate_kbsync(std::uint64_t dsid,
                                        ByteView hardware,
                                        ByteView entropy = {});



class TestFlightTransport {
  public:
    APPLE_AUTH_EXPORT TestFlightTransport(ByteView hardware20, ByteView dp_info88);
    APPLE_AUTH_EXPORT ~TestFlightTransport();
    APPLE_AUTH_EXPORT TestFlightTransport(TestFlightTransport&&) noexcept;
    APPLE_AUTH_EXPORT TestFlightTransport& operator=(TestFlightTransport&&) noexcept;
    TestFlightTransport(const TestFlightTransport&) = delete;
    TestFlightTransport& operator=(const TestFlightTransport&) = delete;
    APPLE_AUTH_EXPORT void decrypt_chunk(std::span<std::uint8_t> chunk) const;

  private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};


class AppStoreMacTransport {
  public:
    APPLE_AUTH_EXPORT AppStoreMacTransport(ByteView hardware6, ByteView dp_info88);
    APPLE_AUTH_EXPORT ~AppStoreMacTransport();
    APPLE_AUTH_EXPORT AppStoreMacTransport(AppStoreMacTransport&&) noexcept;
    APPLE_AUTH_EXPORT AppStoreMacTransport& operator=(AppStoreMacTransport&&) noexcept;
    AppStoreMacTransport(const AppStoreMacTransport&) = delete;
    AppStoreMacTransport& operator=(const AppStoreMacTransport&) = delete;
    APPLE_AUTH_EXPORT void decrypt_chunk(std::span<std::uint8_t> chunk) const;

  private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

} 
