#pragma once
#include <apple_auth/core.hpp>

namespace apple_auth {


inline constexpr std::size_t session_key_size = 32;
inline constexpr std::size_t session_encryption_overhead = 37;
APPLE_AUTH_EXPORT Bytes generate_session_key();
APPLE_AUTH_EXPORT Bytes encrypt_session(ByteView plaintext, ByteView key);
APPLE_AUTH_EXPORT Bytes decrypt_session(ByteView encrypted, ByteView key);

} 
