cmake_minimum_required(VERSION 3.22.1)
project(dango_discord LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

option(DANGO_DISCORD_SDK "Link the Discord Social SDK" ON)

add_library(dango_discord SHARED discord_presence.cpp)
target_compile_options(dango_discord PRIVATE -Wall -Wextra -fvisibility=hidden)
target_link_options(dango_discord PRIVATE
    "-Wl,-z,max-page-size=16384"
    "-Wl,--version-script,${CMAKE_CURRENT_SOURCE_DIR}/discord_presence.map"
    "-Wl,--icf=safe"
    "-Wl,--pack-dyn-relocs=android")
set_property(TARGET dango_discord APPEND PROPERTY LINK_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/discord_presence.map")

if(DANGO_DISCORD_SDK)
    find_package(discord_partner_sdk REQUIRED CONFIG)
    target_compile_definitions(dango_discord PRIVATE DANGO_DISCORD_SDK=1)
    target_link_libraries(dango_discord PRIVATE discord_partner_sdk::discord_partner_sdk)
endif()
