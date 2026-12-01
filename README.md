[![MIT License](https://img.shields.io/badge/license-MIT-blue.svg?style=flat)](LICENSE.md) [![Haxelib Version](https://img.shields.io/github/tag/openfl/lime.svg?style=flat&label=haxelib)](http://lib.haxe.org/p/lime) [![Build Status](https://img.shields.io/github/actions/workflow/status/openfl/lime/main.yml?branch=develop)](https://github.com/openfl/lime/actions) [![Community](https://img.shields.io/discourse/posts?color=24afc4&server=https%3A%2F%2Fcommunity.openfl.org&label=community)](https://community.openfl.org/c/lime/19) [![Discord Server](https://img.shields.io/discord/415681294446493696.svg?color=7289da)](https://discordapp.com/invite/tDgq8EE)

Lime
====

Lime is a flexible, lightweight layer for Haxe cross-platform developers.

Lime supports native, Flash and HTML5 targets with unified support for:

 * Windowing
 * Input
 * Events
 * Audio
 * Render contexts
 * Network access
 * Assets

Lime does not include a renderer, but exposes the current context:

 * Cairo
 * Canvas
 * DOM
 * Flash
 * GL
 * Vulkan

The GL context is based upon the WebGL standard, implemented for both OpenGL and OpenGL ES as needed.
On Windows and macOS, the `angle` define draws through [ANGLE](https://chromium.googlesource.com/angle/angle), on Direct3D 11 or Metal, in place of the GPU's own OpenGL, with an OpenGL ES 3.0 context. It needs the `lime-angle` haxelib, which holds ANGLE for 32-bit and 64-bit Windows and for Apple silicon and Intel Macs, and Lime's native library rebuilt with the define: `lime rebuild windows -Dangle` or `lime rebuild mac -Dangle`. On macOS, ANGLE needs macOS 13 or later.
Where a desktop has no usable GPU OpenGL, native windows fall back to Cairo. With the `software-gl` define, Windows, macOS and Linux try OpenGL drawn in software first: Mesa's llvmpipe on Windows and Linux, and Apple's software renderer on macOS. Windows builds copy Mesa from the `lime-mesa` haxelib into a `mesa` folder beside the executable, for 64-bit builds without `angle`. Linux needs Mesa installed. On Apple silicon, Apple's software renderer draws some lines and textures wrongly ([actions/runner-images#9712](https://github.com/actions/runner-images/issues/9712)). A context drawn in software reports `window.context.attributes.hardware` as `false`. To test a `software-gl` build as a machine without a GPU would run it, set the `LIME_SOFTWARE_GL=1` environment variable.
On Linux with X11, SDL asks the compositor to bypass each window, which saves a full screen game the compositor's work, and KWin does it by suspending compositing for the whole desktop while the window is open. With the `lime-keep-compositor` define (`-Dlime-keep-compositor`, or `<define name="lime-keep-compositor" />` in project XML), windows leave the compositor running, as transparent windows always do. For a build without the define, setting the `SDL_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR=0` environment variable does the same.
Native Vulkan support is experimental: its API can change in a minor release. It exposes an explicit Vulkan API layer for renderer backends, including native window/swapchain integration and resource/command primitives.
Native Vulkan support is included in standard Windows, Linux, Android, macOS and iOS Lime builds. Windows and Linux C++ builds also define the matching Haxe API, and on Android, macOS and iOS the `vulkan` define turns it on. macOS and iOS run Vulkan on Metal through MoltenVK, which the `vulkan` define takes from the `lime-moltenvk` haxelib: macOS applications carry it in their bundle's `Contents/Frameworks` folder, and iOS applications embed its framework. To use another Vulkan library on macOS, such as the Vulkan SDK's loader with its validation layers, set the `SDL_VULKAN_LIBRARY` environment variable to its path. MoltenVK implements most of Vulkan but not all of it, and its devices list what they leave out through the `VK_KHR_portability_subset` extension. tvOS has no Vulkan support yet.
To request a Vulkan window, use the standard `RenderContextType.VULKAN` context selection, or build with `-Dvulkan` (or `<define name="vulkan" />` before `<haxelib name="lime" />` in project XML) to make Vulkan the default for windows that name no type.
The in-repo `tests/vulkan-smoke` project is used as the current Vulkan CI smoke app.

Lime provides a unified audio API, but also provides access to OpenAL for advanced audio on native targets.


License
=======

Lime is free, open-source software under the [MIT license](LICENSE.md).


Installation
============

First, install the latest version of [Haxe](http://www.haxe.org/download).

Then, install Lime from Haxelib and run Lime's setup command.

    haxelib install lime
    haxelib run lime setup


Development Builds
==================

When there are changes, Lime is built nightly. Builds are available for download [here](https://github.com/openfl/lime/actions?query=branch%3Adevelop+is%3Asuccess).

To install a development build, use the "haxelib local" command:

    haxelib local lime-haxelib.zip


Building from Source
====================

1. Clone the Lime repository, as well as the submodules:

        haxelib git lime https://github.com/openfl/lime

2. Install required dependencies:

        haxelib install format
        haxelib install hxp
        haxelib install native-desktop 1.2.2
        haxelib install native-ipc 1.0.0
        haxelib install StageWebView 1.1.2
        haxelib install wsproto 1.1.2
        haxelib install crossbyte 1.0.1

3. Copy the ndll directory from the latest [Haxelib release](https://lib.haxe.org/p/lime/), or see [project/README.md](project/README.md) for details about building native binaries.

4. After any changes to the [tools](tools) or [lime/tools](src/lime/tools) directories, rebuild from source:

        lime rebuild tools

    This needs Haxe 4.3 or later, for CrossByte, which serves `lime test html5`. Applications still build with older Haxe versions.

5. To switch away from a source build:

        haxelib set lime [version number]


Sample
======

You can build a sample Lime project with the following commands:

    lime create HelloWorld
    cd HelloWorld
    lime test neko

You can also list other projects that are available using "lime create".


Targets
=======

Lime currently supports the following targets:

    lime test windows
    lime test mac
    lime test linux
    lime test android
    lime test ios
    lime test html5
    lime test flash
    lime test air
    lime test neko
    lime test hl

Desktop builds are currently designed to be built on the same host OS


Join the Community
==================

Have a question? Want a new place to hang out?

 * [Forums](https://community.openfl.org/c/lime/19)
 * [Discord](https://discordapp.com/invite/tDgq8EE)
