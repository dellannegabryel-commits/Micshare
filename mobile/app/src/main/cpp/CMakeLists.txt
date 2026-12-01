cmake_minimum_required(VERSION 3.22)
project(micshare_opus C)

# O libopus vendorizado (mobile/third_party/opus) é uma árvore CMake completa.
# Programas e testes ficam fora: no APK só interessa a biblioteca.
set(OPUS_BUILD_PROGRAMS OFF CACHE BOOL "")
set(OPUS_BUILD_TESTING OFF CACHE BOOL "")
# Deep PLC/DRED/OSCE puxam dnn/ (15 MB de pesos) e não são usados pelo Micshare
# (a concealed frame é silêncio com fade no jitter buffer do PC).
set(OPUS_DEEP_PLC OFF CACHE BOOL "")
set(OPUS_DRED OFF CACHE BOOL "")
set(OPUS_OSCE OFF CACHE BOOL "")

# O libopus estático entra dentro do nosso .so: sem PIC o link falha
# ("relocation ... cannot be used when making a shared object"). O NDK já vem
# com PIC, mas declarar deixa o build explícito e testável fora do Android.
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# cpp -> main -> src -> app -> mobile, onde fica third_party/opus.
add_subdirectory(
  ${CMAKE_CURRENT_SOURCE_DIR}/../../../../third_party/opus
  ${CMAKE_CURRENT_BINARY_DIR}/opus
)

add_library(micshare_opus SHARED opus_jni.c)
# O target do libopus é `opus`, e com OPUS_BUILD_SHARED_LIBRARY OFF (default)
# ele vem estático: entra dentro do nosso .so em vez de virar mais um arquivo.
target_link_libraries(micshare_opus PRIVATE opus)
target_include_directories(micshare_opus PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

# Nenhum símbolo além dos JNI_ exportados precisa aparecer no .so.
set_target_properties(micshare_opus PROPERTIES C_VISIBILITY_PRESET hidden)
target_compile_options(micshare_opus PRIVATE -fno-strict-aliasing)
