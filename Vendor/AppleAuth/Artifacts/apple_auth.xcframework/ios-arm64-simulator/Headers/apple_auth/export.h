
#ifndef APPLE_AUTH_EXPORT_H
#define APPLE_AUTH_EXPORT_H

#ifdef APPLE_AUTH_STATIC_DEFINE
#  define APPLE_AUTH_EXPORT
#  define APPLE_AUTH_NO_EXPORT
#else
#  ifndef APPLE_AUTH_EXPORT
#    ifdef apple_auth_EXPORTS
        
#      define APPLE_AUTH_EXPORT 
#    else
        
#      define APPLE_AUTH_EXPORT 
#    endif
#  endif

#  ifndef APPLE_AUTH_NO_EXPORT
#    define APPLE_AUTH_NO_EXPORT 
#  endif
#endif

#ifndef APPLE_AUTH_DEPRECATED
#  define APPLE_AUTH_DEPRECATED __attribute__ ((__deprecated__))
#endif

#ifndef APPLE_AUTH_DEPRECATED_EXPORT
#  define APPLE_AUTH_DEPRECATED_EXPORT APPLE_AUTH_EXPORT APPLE_AUTH_DEPRECATED
#endif

#ifndef APPLE_AUTH_DEPRECATED_NO_EXPORT
#  define APPLE_AUTH_DEPRECATED_NO_EXPORT APPLE_AUTH_NO_EXPORT APPLE_AUTH_DEPRECATED
#endif


#if 0 
#  ifndef APPLE_AUTH_NO_DEPRECATED
#    define APPLE_AUTH_NO_DEPRECATED
#  endif
#endif

#endif 
