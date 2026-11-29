cmake_minimum_required(VERSION 3.21)
project(xinm_qpa LANGUAGES CXX)
set(CMAKE_AUTOMOC ON)
find_package(Qt6 REQUIRED COMPONENTS Gui)
qt_add_plugin(xinm_qpa PLUGIN_TYPE platforms CLASS_NAME QXinMIntegrationPlugin)
target_sources(xinm_qpa PRIVATE
    qixinmintegration.cpp qixinmscreen.cpp qixinmwindow.cpp
    qixinmbackingstore.cpp xinm_surface.cpp qixinmplugin.cpp
    qixinmintegration.h qixinmscreen.h qixinmwindow.h
    qixinmbackingstore.h xinm_surface.h qixinmplugin.h)
target_link_libraries(xinm_qpa PRIVATE Qt6::Gui Qt6::GuiPrivate)
