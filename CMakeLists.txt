set(CMAKE_POLICY_VERSION_MINIMUM 3.5)
cmake_minimum_required(VERSION 3.20.0)
find_package(Zephyr REQUIRED HINTS $ENV{ZEPHYR_BASE})

project(omi_slt_test)

enable_language(C ASM)

target_sources(app PRIVATE
    src/main.c
    src/slt.c
    src/shell_sd.c
)

set(OPUS_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../omi/firmware/omi/src/lib/core/lib/opus-1.2.1")
if(EXISTS "${OPUS_DIR}/CMakeLists.txt")
    add_subdirectory(${OPUS_DIR} ${CMAKE_CURRENT_BINARY_DIR}/opus_codec)
    target_link_libraries(app PRIVATE opus_codec)
    target_include_directories(app PRIVATE ${OPUS_DIR})
endif()
