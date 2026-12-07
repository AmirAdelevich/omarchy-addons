cmake_minimum_required(VERSION 3.21)
project(omarchy-addons LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB omarchy-addons_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM omarchy-addons_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(omarchy-addons_core STATIC ${omarchy-addons_sources})
target_include_directories(omarchy-addons_core PUBLIC src)
target_link_libraries(omarchy-addons_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(omarchy-addons_core PUBLIC -Wall -Wextra)

add_executable(omarchy-addons src/main.cpp src/resources.qrc)
target_link_libraries(omarchy-addons PRIVATE omarchy-addons_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(omarchy-addons_tests tests/omarchy-addons_tests.cpp src/resources.qrc)
target_link_libraries(omarchy-addons_tests PRIVATE omarchy-addons_core Qt6::Test)
add_test(NAME omarchy-addons_tests COMMAND omarchy-addons_tests)
set_tests_properties(omarchy-addons_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS omarchy-addons RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/omarchy-addons.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/omarchy-addons.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/omarchy-addons)
