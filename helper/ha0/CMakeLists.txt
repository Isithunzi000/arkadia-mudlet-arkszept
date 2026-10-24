cmake_minimum_required(VERSION 3.20)
project(arkszept_audio_ha0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

option(ARKSZEPT_TEST_HOOKS "Deterministyczne zrodla testowe; nigdy w artefaktach" OFF)

find_package(PkgConfig REQUIRED)
pkg_check_modules(WEBP REQUIRED IMPORTED_TARGET libwebp)
pkg_check_modules(AVIF REQUIRED IMPORTED_TARGET libavif)
pkg_check_modules(PNG REQUIRED IMPORTED_TARGET libpng)

set(CODEC2_ROOT "" CACHE PATH "Zrodlo codec2 @310777b")
set(CODEC2_LIBRARY "" CACHE FILEPATH "Zbudowana biblioteka libcodec2.a")
set(MINIAUDIO_ROOT "" CACHE PATH "Katalog z miniaudio.h 0.11.23")
set(OPUS_ROOT "" CACHE PATH "Zrodlo Opus @503d81b")
set(OPUS_LIBRARY "" CACHE FILEPATH "Zbudowana biblioteka libopus.a")
if(NOT EXISTS "${CODEC2_ROOT}/src/codec2.h")
  message(FATAL_ERROR "CODEC2_ROOT musi wskazywac zrodlo codec2 z src/codec2.h")
endif()
if(NOT EXISTS "${CODEC2_LIBRARY}")
  message(FATAL_ERROR "CODEC2_LIBRARY musi wskazywac libcodec2.a")
endif()
if(NOT EXISTS "${MINIAUDIO_ROOT}/miniaudio.h")
  message(FATAL_ERROR "MINIAUDIO_ROOT musi wskazywac katalog z miniaudio.h")
endif()
if(NOT EXISTS "${OPUS_ROOT}/include/opus.h")
  message(FATAL_ERROR "OPUS_ROOT musi wskazywac zrodlo Opus z include/opus.h")
endif()
if(NOT EXISTS "${OPUS_LIBRARY}")
  message(FATAL_ERROR "OPUS_LIBRARY musi wskazywac libopus.a")
endif()

add_executable(arkszept-audio arkszept_audio.cpp)
target_include_directories(arkszept-audio PRIVATE
  "${CODEC2_ROOT}/src" "${MINIAUDIO_ROOT}" "${OPUS_ROOT}/include")
target_compile_definitions(arkszept-audio PRIVATE ARKSZEPT_CODEC2_VERSION="1.2.0")
if(ARKSZEPT_TEST_HOOKS)
  target_compile_definitions(arkszept-audio PRIVATE ARKSZEPT_TEST_HOOKS=1)
endif()
target_link_libraries(arkszept-audio PRIVATE
  "${CODEC2_LIBRARY}"
  "${OPUS_LIBRARY}"
  PkgConfig::WEBP PkgConfig::AVIF PkgConfig::PNG
  m dl pthread)
