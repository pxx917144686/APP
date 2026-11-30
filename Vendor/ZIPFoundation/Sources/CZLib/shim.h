









#ifndef zlib_shim_h
#define zlib_shim_h





#include <stdio.h>
#include <zlib.h>


#ifndef _LARGEFILE64_SOURCE
#  define _LARGEFILE64_SOURCE 1
#endif

#ifndef _FILE_OFFSET_BITS
#  define _FILE_OFFSET_BITS 64
#endif

#ifndef _LFS64_LARGEFILE
#  define _LFS64_LARGEFILE 1
#endif

#endif
