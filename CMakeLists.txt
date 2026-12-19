cmake_minimum_required(VERSION 3.21)
project(ricestudio LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB ricestudio_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM ricestudio_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(ricestudio_core STATIC ${ricestudio_sources})
target_include_directories(ricestudio_core PUBLIC src)
target_link_libraries(ricestudio_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(ricestudio_core PUBLIC -Wall -Wextra)

add_executable(ricestudio src/main.cpp src/resources.qrc)
target_link_libraries(ricestudio PRIVATE ricestudio_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
find_package(Python3 3.11 REQUIRED COMPONENTS Interpreter)
add_test(NAME desktop_setup COMMAND "${Python3_EXECUTABLE}" -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/desktop_setup.py")
add_test(NAME theme_recovery COMMAND "${Python3_EXECUTABLE}" -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/theme_recovery.py")
add_test(NAME personal_install COMMAND "${Python3_EXECUTABLE}" -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/personal_install.py" "${CMAKE_BINARY_DIR}")
add_executable(ricestudio_tests tests/ricestudio_tests.cpp src/resources.qrc)
target_link_libraries(ricestudio_tests PRIVATE ricestudio_core Qt6::Test)
add_test(NAME ricestudio_tests COMMAND ricestudio_tests)
set_tests_properties(ricestudio_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS ricestudio RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/ricestudio.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/ricestudio.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE share/Font-Awesome-LICENSE.txt DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/ricestudio)

# Integration is opt-in, including hooks and widget upgrades.
install(DIRECTORY integration/ DESTINATION ${CMAKE_INSTALL_DATADIR}/ricestudio/widget)
install(FILES src/theme_worker.py src/setup_desktop.py src/workshop.py cmake/20-ricestudio-wallpapers cmake/90-ricestudio-colors DESTINATION ${CMAKE_INSTALL_DATADIR}/ricestudio)

# Keep the agent instructions accessible as ordinary files in both layouts.
add_custom_target(workshop_skills ALL
  COMMAND ${CMAKE_COMMAND} -E copy_directory "${CMAKE_SOURCE_DIR}/skills" "${CMAKE_BINARY_DIR}/skills")
add_dependencies(ricestudio workshop_skills)
add_dependencies(ricestudio_tests workshop_skills)
install(DIRECTORY skills DESTINATION ${CMAKE_INSTALL_DATADIR}/ricestudio)
add_test(NAME workshop COMMAND "${Python3_EXECUTABLE}" -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/workshop_test.py")
