# Build the portable, minimal upstream source set with DevEco CMake/Ninja.
# No network, host shell, extra build tools, or prebuilt binaries are needed.
set(sodium_version "1.0.22")
set(sodium_archive "${CMAKE_CURRENT_LIST_DIR}/libsodium-${sodium_version}.tar.gz")
file(SHA256 "${sodium_archive}" sodium_hash)
if(NOT sodium_hash STREQUAL "adbdd8f16149e81ac6078a03aca6fc03b592b89ef7b5ed83841c086191be3349")
    message(FATAL_ERROR "libsodium archive checksum mismatch")
endif()
set(sodium_unpack "${CMAKE_CURRENT_BINARY_DIR}/vendor")
set(sodium_root "${sodium_unpack}/libsodium-${sodium_version}/src/libsodium")
if(NOT EXISTS "${sodium_root}/Makefile.am")
    file(MAKE_DIRECTORY "${sodium_unpack}")
    file(ARCHIVE_EXTRACT INPUT "${sodium_archive}" DESTINATION "${sodium_unpack}")
endif()
file(READ "${sodium_root}/Makefile.am" sodium_makefile)
string(FIND "${sodium_makefile}" "libsodium_la_SOURCES =" sodium_source_start)
string(FIND "${sodium_makefile}" "if HAVE_TI_MODE" sodium_source_end)
if(sodium_source_start LESS 0 OR sodium_source_end LESS sodium_source_start)
    message(FATAL_ERROR "Invalid libsodium source list boundaries")
endif()
math(EXPR sodium_source_length "${sodium_source_end} - ${sodium_source_start}")
string(SUBSTRING "${sodium_makefile}" ${sodium_source_start} ${sodium_source_length} sodium_base_source)
string(REGEX MATCHALL "[a-zA-Z0-9_/-]+[.]c[ \t\n]+" sodium_c_files "${sodium_base_source}")
set(sodium_sources "")
foreach(source IN LISTS sodium_c_files)
    string(STRIP "${source}" source)
    list(APPEND sodium_sources "${sodium_root}/${source}")
endforeach()
if(NOT sodium_sources)
    message(FATAL_ERROR "Could not read the pinned libsodium minimal source list")
endif()
list(APPEND sodium_sources
    "${sodium_root}/crypto_stream/salsa20/ref/salsa20_ref.c"
    "${sodium_root}/crypto_pwhash/argon2/argon2-fill-block-neon.c"
    "${sodium_root}/randombytes/internal/randombytes_internal_random.c"
    "${sodium_root}/randombytes/sysrandom/randombytes_sysrandom.c")
set(VERSION "${sodium_version}")
set(SODIUM_LIBRARY_VERSION_MAJOR 26)
set(SODIUM_LIBRARY_VERSION_MINOR 4)
set(SODIUM_LIBRARY_MINIMAL_DEF "#define SODIUM_LIBRARY_MINIMAL 1")
configure_file("${sodium_root}/include/sodium/version.h.in"
               "${sodium_root}/include/sodium/version.h" @ONLY)
add_library(tauthh_sodium STATIC ${sodium_sources})
set_target_properties(tauthh_sodium PROPERTIES C_STANDARD 11 C_STANDARD_REQUIRED YES
    POSITION_INDEPENDENT_CODE YES C_VISIBILITY_PRESET hidden)
target_include_directories(tauthh_sodium PUBLIC "${sodium_root}/include"
    PRIVATE "${sodium_root}/include/sodium")
target_compile_definitions(tauthh_sodium PRIVATE MINIMAL=1 CONFIGURED=1
    NATIVE_LITTLE_ENDIAN=1 HAVE_PTHREAD=1 HAVE_ATOMIC_OPS=1 HAVE_GCC_MEMORY_FENCES=1
    HAVE_ALLOCA=1 HAVE_SYS_MMAN_H=1 HAVE_MMAP=1 HAVE_MLOCK=1 HAVE_MADVISE=1
    HAVE_MPROTECT=1 HAVE_RAISE=1 HAVE_SYSCONF=1 HAVE_GETPID=1
    HAVE_POSIX_MEMALIGN=1 HAVE_NANOSLEEP=1 HAVE_CLOCK_GETTIME=1)
if(APPLE)
    target_compile_definitions(tauthh_sodium PRIVATE HAVE_ARC4RANDOM_BUF=1)
else()
    target_compile_definitions(tauthh_sodium PRIVATE _GNU_SOURCE HAVE_GETRANDOM=1 HAVE_SYS_RANDOM_H=1)
endif()
if(CMAKE_SIZEOF_VOID_P EQUAL 8)
    target_compile_definitions(tauthh_sodium PRIVATE HAVE_TI_MODE=1)
endif()
target_compile_options(tauthh_sodium PRIVATE -O2 -fno-strict-aliasing -fno-strict-overflow
    -ffunction-sections -fdata-sections)
