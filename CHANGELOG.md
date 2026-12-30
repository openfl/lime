Changelog
=========

8.4.1 (12/30/2026)
------------------

- Fixed HTML5 projects that use `AudioInput` or `CameraInput` failing to compile on Haxe 4.1, with "Array access is not allowed on {+ length : Int }" (#2830).
- Fixed Lime's classes not compiling for Node.js, as OpenFL's npm package builds its command-line tools, with "lime.utils.ArrayBufferView has no field length".
- Fixed HTML5 windows not dispatching `onMouseMove` for the move that brings the mouse into the window, so an application didn't know where the mouse was until it moved again (#2829).
- Fixed `HTTPRequest` on HTML5 sending the items of an array in `formData` with `&amp;` between them in place of `&`, so a server read every item but the first under the wrong name (#2833).
- Fixed the first frame a second OpenGL window draws after it is resized on macOS being stretched and out of place. It stayed on screen until something else was drawn, as in OpenFL applications.
- Fixed `lime rebuild` without `-clean` keeping native files that include a header that had changed since, so parts of the library could disagree about a class and crash. They are compiled again.
- Fixed `VideoDecoder` and `VideoSource` on native targets writing past the end of a frame's memory for a video whose picture is larger than an `Int` can count in bytes. Such a video, over 1 GB a frame, isn't opened, and running out of memory while decoding is an error of the video and doesn't end the application.
- Fixed a leak on Windows each time a video from the network was closed while it was being read.
- Fixed applications on Windows ending when a window opened or closed, or the application started, in the moment a Remote Desktop session is handed from one connection to another. Windows has no display then, and SDL read the one the window was on. An application started in that moment waits up to 5 seconds for a display.
- Fixed HTML5 applications not starting in Safari and on iOS before version 14, with "addEventListener is not a function".

8.4.0 (12/26/2026)
------------------

Highlights:

- Rendering: an experimental Vulkan renderer and Haxe Vulkan bindings on Windows, Linux, Android, macOS and iOS, ANGLE's OpenGL ES 3.0 on Windows and macOS, and the `software-gl` define, which falls back to OpenGL drawn in software.
- Frame timing: `FrameProfile`, `FrameOptions` and `VSyncMode` for how the loop paces frames, and `Application.requestFrame()` with an idle frame rate, for applications that draw only when something changes.
- Video: `VideoSource` and `VideoDecoder` play video on Windows, macOS, iOS, Android, Linux and HTML5, into a texture or into pixels, with HDR tone mapping, gapless loops and network streams.
- Audio: SDL_sound decoding and streaming, including sounds that play from a URL as they download, choosing and following output devices, `AudioInput` for the microphone and `CameraInput` for the camera.
- Windows and input: native menu bars, context menus, tray icons and the macOS Dock (`Menu`, `TrayIcon`, `DockIcon`), `WebView`, drag and drop, transparent and always-on-top windows, custom cursors, and gamepad motion sensors, touchpads and trigger rumble.
- The on-screen keyboard: `Window.screenKeyboardShown`, `screenKeyboardRect`, `onScreenKeyboardShow` and `onScreenKeyboardHide` on Android, iOS and HTML5, `Window.textInputType` for passwords and e-mail addresses, and a keyboard for text input in HTML5 applications in Android's System WebView, as in in-app browsers.
- Networking: `WebSocket` and `WebSocketServer` for `ws://` and `wss://`, `LocalSocket` and `LocalServer` between processes, `NetworkInterface`, and HTTPS requests that check the server's certificate.
- Device and system: `Geolocation` on Android, iOS, macOS and HTML5, and `SecureStorage`, values the system encrypts in its keychain or keystore, as AIR's `EncryptedLocalStore`.
- Files, text and the clipboard: clipboard formats for HTML, images and file lists, installed fonts with `Font.fromSystem()`, variable fonts, `StorageVolume`, `System.moveToTrash()`, and GIF decoding on native targets.
- Platforms: the UIScene life cycle and privacy manifest that current iOS builds need, arm64 iOS simulators, Android adaptive icons and support for Gradle 9, HashLink/C on Apple silicon Macs, and libhxcpp's incremental collector.
- Tools: `lime test html5` served by the tools themselves, with no bundled Node.js, `lime diagnose`, `-noupdate`, `&&`, `!` and parentheses in project.xml conditions, and an experimental `zest` target, which runs a project as a script on a host that is already built.

Deprecated:

- Haxe 3. Lime 8.4 still builds with Haxe 3.4.7, and the command-line tools warn when they run on Haxe 3. Lime 9 removes support for it and requires Haxe 4.3.7 or later, so update Haxe before moving to Lime 9.
- The YUI Compressor (`-yui`), which Lime 9 removes. Minify with `-minify`, or with `-minify -terser`.
- The armv5 and armv6 architectures on Android, which Lime 9 removes. Build armv7 or arm64.

Changes in behavior:

- Every application now has Lime's new haxelib dependencies on its class path, native-desktop, native-ipc, StageWebView and wsproto, which add the top-level packages `desktop` (native-desktop), `stagewebview` and `webview` (StageWebView) and `wsproto`; native-ipc adds none. With an OpenFL before 9.7, StageWebView's macro also adds `openfl.media.StageWebView`, `openfl.events.LocationChangeEvent` and `openfl.events.WebViewDrawEvent`. Haxelib installs them with Lime; rename a module of your own that has the same path as one of theirs.
- `lime setup` installs libhxcpp and points the `hxcpp` haxelib at it, for every project on the machine. Run `haxelib run libhxcpp off` to go back to stock hxcpp.
- Native HTTPS requests check the server's certificate. Set `HTTPRequest.verifyCertificates` to `false`, or define `lime-insecure-https`, for servers with self-signed certificates.
- `HTTPRequest` sends a `Content-Type` header given in its `headers`, where it sent the type every request starts with instead. Take the header out where the server counted on that type.
- The total of a native `HTTPRequest`'s progress is 0 until the length of the response is known, also after an upload, whose size it kept. Allow for 0 before dividing by it.
- `allowHighDPI` on Windows draws at each display's own resolution, rather than stretched from 96 DPI. Size what you draw by `Window.scale`, or turn `allowHighDPI` off to keep the old size.
- `Window.scale` follows changes to the display scale. Projects on OpenFL 9.5.2 or earlier keep the scale a window was created with; define `lime_disable_window_scale_change` to keep it elsewhere.
- Native desktop applications update and render at no more than 30 frames a second while every window is minimised or hidden. Set `FrameOptions.backgroundFrameRate`, or `<window background-fps="0" />`, to keep the full rate.
- A quit request on the desktop, such as Ctrl+C, SIGTERM or Cmd+Q, is a close request on every window, so a `Window.onClose` listener that cancels it now keeps the application running. Let the close through when the application should quit.
- Android builds target SDK 36, with Android Gradle plugin 8.9.1 and Gradle 8.11.1, and iOS builds target iOS 15.0. Set `<config:android target-sdk-version="..." />` or `<config:ios deployment="..." />` to keep older ones.
- `lime test html5` serves the build on `127.0.0.1`, so a phone on the same network can't reach it. Add `--host=0.0.0.0` to test on other devices.
- `-terser` needs Node.js installed, as Lime no longer bundles it. `-watch` doesn't: the tools watch the source themselves.
- Embedded assets are no longer copied to the output folder. Load them as assets rather than as files beside the application.
- The synchronous `Assets` getters throw, through `Log.error`, for an asset that exists but fails to decode, where they gave `null`. Catch the error where a bad asset is expected.
- A repeating `Timer` on native targets that falls behind makes up one missed run at most, where it ran once for every missed period. Read `Timer.stamp()` to keep time, rather than counting runs.
- A `Promise` completed or failed on a worker thread calls its listeners on the main thread, and an exception thrown in a `Future.then()` callback becomes the chained future's error. Handle it with `onError()` on the future `then()` returns.
- `BackgroundWorker` delivers every message that has arrived each frame, where it delivered one. A listener that counted on one message a frame has to allow for several.
- Windows HashLink release builds hide the console window. Set the `SHOW_CONSOLE` environment variable, or `<setenv name="SHOW_CONSOLE" />`, to keep it.
- OpenAL Soft's HRTF is off by default. Set `hrtf` in an `alsoft.ini` or `alsoft.conf` to turn it on.
- The native libraries build zlib-ng in place of zlib, which compresses to different bytes at the same level. Compare decompressed data, not compressed bytes.
- `Image.getPixels()` gives only the part of the rectangle inside the image. Read the result by the rectangle's intersection with the image.
- `ImageDataUtil.gaussianBlur()` keeps the brightness of translucent colors, where it raised it, so OpenFL's `BlurFilter` is darker at soft edges when it is drawn in software. Adjust a blur that was tuned by eye to the brighter colors.
- `DataView` reads and writes floats in big-endian order when `littleEndian` is `false`, where every target but HTML5 used little-endian. Read floats an earlier version wrote that way with `littleEndian` set to `true`.
- A typed array made from a `BytePointer` starts where it points, where it started at or near the first byte, and throws for a position that isn't a multiple of the element's size. Drop any offset added to make up for it.
- `System.openURL()` on desktop targets opens only `http`, `https` and `mailto` URLs. Open other schemes with the platform's own tools.
- `CURL.perform()` hands the body to the write function as it arrives, where it held all of it until the transfer ended. Append each piece rather than taking the first as the whole body.
- `ColorMatrix.concat()` multiplies the two matrices, where 8.3.2 added their multipliers and ignored the second's offsets. Build the summed matrix yourself where that was relied on.
- `Matrix4.createPerspective()` takes the field of view in degrees, as its documentation said. Pass degrees where radians were passed.
- `UTF8String` is a type of its own on Haxe 4, where it was a typedef of `UnicodeString`. It converts to and from `String` and `UnicodeString`, but arrays, maps and function types of one don't take the other: convert explicitly where they mix. On Neko it counts code points, where it counted bytes.
- `RenderContextType.VULKAN`, `MouseCursor.NOT_ALLOWED` and `SensorType.GYROSCOPE` are new values. A `switch` that gives a value over one of these types needs a case or a `default`.
- The `angle` define on Windows takes ANGLE from the new `lime-angle` haxelib, which Lime doesn't install, where 8.3 carried its DLLs. Run `haxelib install lime-angle` before building with it; the tools say so where it is missing.
- Windows C++ builds give the executable its icon through `ApplicationMain.rc`. A project's own copy of that template from 8.3 needs the `ICON` line the tools print.
- `CURLOption.COOKIE`, `CONNECT_TO` and `IGNORE_CONTENT_LENGTH`, and `CURLInfo.CONTENT_LENGTH_UPLOAD_T`, have curl's own values, and `URIParser` ends the authority at the first `/`, `?` or `#` and reads IPv6 hosts. Drop any workaround for the old values or parse.
- `PlatformTarget.clean()` deletes the target directory, where in 8.3.2 it did nothing. A tools extension that calls the base `clean()` has to expect that.

All changes:

- Added an experimental Vulkan renderer for native Windows, Linux, Android, macOS, and iOS targets.
- Added Vulkan on macOS and iOS through MoltenVK, which the `vulkan` define takes from the new `lime-moltenvk` haxelib, into the bundle's Frameworks folder on macOS and as an embedded framework on iOS. Set `SDL_VULKAN_LIBRARY` to use another Vulkan library on macOS. On the iOS simulator, where MoltenVK's Metal argument buffers don't work, Lime sets `MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS=0` unless the environment already sets it.
- Added `<dependency path="...dylib" />` on macOS, which copies a library from the `Mac64` or `MacArm64` folder that matches the build into the bundle's Frameworks folder, for libraries an application opens by itself.
- Added `<dependency path="...framework" />` on macOS, which copies a framework the application opens by itself into the bundle's Frameworks folder, keeping its symbolic links. One given in both the `Mac64` and `MacArm64` folders is taken from the folder that matches the build. No rpath is added, so a framework the executable links against with an `@rpath` install name doesn't load from there (#1693).
- Added `VulkanRenderContext` and Haxe Vulkan bindings for instance, device, swapchain, command, descriptor, memory, and pipeline helpers.
- Added Vulkan bootstrap logging, error details, MSAA resolve support, mapped memory helpers, and descriptor helpers.
- Added the `vulkan` define, which makes Vulkan the default for windows that name no context type, and the `no-vulkan` define to build without Vulkan. Where Vulkan is not available, the window uses OpenGL.
- Added the `software-gl` define, which falls back to OpenGL drawn in software, before Cairo, on Windows, macOS and Linux. Set `LIME_SOFTWARE_GL=1` to test it. OpenGL contexts drawn in software report `attributes.hardware` as `false`. On Windows, `software-gl-on-demand` leaves out the two Mesa libraries, for an application that fetches them into its `mesa` folder when a machine needs them.
- Added the `angle` define on macOS, where ANGLE gives an OpenGL ES 3.0 context on Metal in place of Apple's deprecated OpenGL. ANGLE comes from the `lime-angle` haxelib, for Apple silicon and Intel Macs, and needs macOS 13 or later. Its libraries go in the application bundle's `Contents/Frameworks`, as the tools now copy a `.dylib` dependency in an `ndll/Mac64` or `ndll/MacArm64` folder for the build's architecture there.
- Added `<config:android vulkan-required="false" />` to let Vulkan applications install on devices without Vulkan, and `<config:android vulkan-version="..." />`.
- Added configurable application frame timing with `FrameProfile`, `FrameOptions`, `VSyncMode`, busy-wait, time precision, and uncap controls.
- Added `Application.requestFrame()` and `FrameOptions.idleFrameRate`, for applications that draw only when something changes. With an idle frame rate, frames come that seldom until one is asked for, from any thread, and a frame that is asked for comes as soon as the frame rate allows. Timers still fire on time, and loads, thread pools, WebSockets and web views still deliver when they have something, without bringing a frame: a listener that changes what is drawn asks for one.
- Added `Application.frameDeltaTime`, the time between updates in milliseconds with its fractions, where `onUpdate` gives whole milliseconds.
- Added `AudioInput` and audio input device APIs with native OpenAL, HTML5, and Flash backends. On native targets `onDisconnect` reports a microphone that is lost where OpenAL has `ALC_EXT_disconnect`, as OpenAL Soft and MojoAL do.
- Added `<config:ios microphone-usage-description="..." />` and `<config:mac microphone-usage-description="..." />` for applications that use the microphone.
- Added `AudioInput.permissionStatus`, `AudioInput.requestPermission()` and `AudioInput.onPermission`, with the `PermissionStatus` type, on HTML5, Android, iOS, macOS and Flash. HTML5 now reports a refused microphone instead of leaving `running` false.
- Added `CameraInput`, `CameraInputDevice` and `CameraPosition`, capturing camera frames into `VideoFrame` on Windows, macOS, iOS, Android, Linux and HTML5, with the `camera-usage-description` config for iOS and macOS.
- Added `Geolocation`, with `GeolocationPosition`, `GeolocationOptions`, `GeolocationAccuracy` and `GeolocationError`, which reports the device's location on Android (`LocationManager`), iOS and macOS (CoreLocation) and HTML5 (`navigator.geolocation`), with `permissionStatus`, `requestPermission()` and `onPermission` as for the camera, for OpenFL's `Geolocation`. iOS and macOS give the location only with `<config:ios location-usage-description="..." />` or `<config:mac location-usage-description="..." />`, and an iOS application links CoreLocation only when it has one. Android needs `<android permission="android.permission.ACCESS_FINE_LOCATION" />` or `ACCESS_COARSE_LOCATION`, and `GameActivity.requestPermission()` now asks for permissions separated by commas in one dialog. Windows and Linux report no location.
- Added `AudioInput.echoCancellation`, `noiseSuppression` and `autoGain`, through the platform's voice processing on HTML5, Windows, macOS, iOS, Android and Flash, each reading whether it was applied once the input is running.
- Added `CADisableMinimumFrameDurationOnPhone` to the iOS Info.plist when a window asks for more than 60 frames a second, so ProMotion iPhones reach it, and `<config:ios high-frame-rate="true|false" />` to decide.
- Added a privacy manifest to iOS applications, which App Store Connect requires, declaring the required reason APIs Lime uses, and `<config:ios privacy-accessed-api="TYPE REASON..." />` for an application's own.
- Added the UIScene life cycle on iOS 13 and later, which apps built with iOS 27's SDK need to launch, by porting SDL 3.4's scene support to Lime's copy of SDL 2. iOS applications get Activate and Deactivate events again after they leave the foreground, and keep their landscape layout when they return from the background.
- Added SDL_sound decoding and streaming, including inline stream playback, streams with unknown length, and loop counts.
- Added `AudioBuffer.fromFileStream()`, `AudioBuffer.fromFilesStream()`, `AudioBuffer.fromBytesStream()`, `AudioBuffer.loadFromFileStream()`, and `AudioBuffer.loadFromFilesStream()`, which stream through SDL_sound, or Ogg Vorbis without it.
- Added `Assets.getAudioBufferStream()` and `Assets.loadAudioBufferStream()` for streamed sound assets.
- Added the `lime_asset_access` define, which names a class of the application that decides what its asset libraries may reach. `-D lime_asset_access=my.pack.AssetAccess` gives `AssetAccess.check(kind, value)` each file and each `http` or `https` address a library is about to read, each class a manifest names, and each class a library holds before it makes an object of it, as `"file"`, `"address"` or `"class"`. It returns `null` to go on, or the text of an error, which a call that gets an asset throws and a call that loads one ends in. Without the define, nothing changes.
- Added progressive streaming of URLs to `AudioBuffer.loadFromFileStream()` on native targets with SDL_sound: the sound is given once enough of it has arrived and plays while the rest downloads, and a source that catches up with the download waits for more. Until all of it has arrived, `duration` is 0 and sources seek no further than they have reached. Disposing the buffer stops the download. A source played before any of the sound can be decoded starts once there is data to play, also with `AudioSource.playTogether()` (#2750).
- Added `AudioBuffer.readSamples()`, which reads PCM from any position of a decoded buffer, and of a streamed one on native targets.
- Added `AudioBuffer.duration`, the length of a sound in milliseconds, decoded or streamed, on every target, where the length had to be worked out from the buffer's data or read from each backend's own object.
- Changed streamed sounds on HTML5 (`AudioBuffer.fromFileStream()`, `fromFilesStream()`, `loadFromFileStream()`, `loadFromFilesStream()`, and so `Assets.getAudioBufferStream()`) to play through an audio element, which starts once enough of the file has downloaded and holds no decoded samples, where they were downloaded and decoded whole first, as other sounds are. They have no stereo position, loop with a short gap, and start in turn with `playTogether()`.
- Added recovery of OpenAL Soft audio after its output device changes or is disconnected.
- Added `AudioManager.outputDevices`, `AudioManager.currentOutputDevice` and `AudioManager.setOutputDevice()`, with the `AudioOutputDevice` type, to list the audio outputs and choose the one sound plays through on native targets, and `AudioManager.onOutputDeviceChange` and `onOutputDevicesChange`. A chosen device that is lost leaves sound on the default output until it returns. Where OpenAL can't move its device to another output, as MojoAL can't, the sound gets a new context there, or on the old output where OpenAL refuses to close it and no other can be used, as with SDL's dummy and disk drivers. MojoAL keeps an old output it moved from open, with the buffers it would not let go of (#2755).
- Added `AudioManager.playbackMode`, with the `AudioPlaybackMode` type, and the `lime-audio-playback-mode` define, which choose the iOS audio session category: whether the application's sound stops other applications' audio, and whether the Ring/Silent switch silences it. The define applies it before the output opens, so `ambient` keeps the user's music playing from the start.
- Added `SensorType.GYROSCOPE`, how fast the device turns in radians a second, on Android and iOS through SDL's sensors and on HTML5 through `devicemotion`, and `Sensor.enabled`. A gyroscope starts disabled, as a sensor that reports uses power and wakes an application waiting for input; disabling the accelerometer on Android and iOS stops it too.
- Added `AudioSource.playTogether()`, which starts several sources in the same mixer update on native targets, and on the same Web Audio time on HTML5, for tracks that must stay aligned.
- Added `Window.alwaysOnTop` and transparent window support.
- Added `Window.orderToBack()`, `orderAbove()`, `orderBelow()`, `startMove()` and `startResize()`, with `WindowEdge`, on Windows, macOS and X11.
- Added `Window.onDropStart`, `onDropText` and `onDropEnd`, so files dropped together can be handled as one group, and text drops on macOS, Linux and HTML5.
- Added drag and drop in and out of windows: `Window.dropTarget`, `onDragEnter`, `onDragOver`, `onDragLeave`, `onDrop`, `dropAction` and `doDragDrop()`, with `DragData` in the clipboard's formats and `DropAction`, on Windows, macOS, Linux on X11 and HTML5.
- Added `Window.nativeHandle`, the system's own window and display, for native code that works with them directly.
- Added input event timestamps without changing listener signatures.
- Added the platform's input time to mouse and touch event timestamps on native targets, as key and gamepad events already had.
- Added `Promise.completeAsync()`.
- Added `System.getFreeSpace()` and `System.isSymbolicLink()` on native targets.
- Added `System.moveToTrash()` and `System.moveToTrashAsync()` on Windows, macOS and Linux.
- Added `StorageVolume`, with the mounted volumes and `onMount` and `onUnmount` events, on Windows, macOS and Linux.
- Added `System.cacheDirectory`, a folder of the application's own beside the system's other caches, as Adobe AIR's `File.cacheDirectory`, on native targets.
- Added `System.privateMemory`, the memory of the whole process that belongs to it alone as the system counts it, with what native libraries hold, as Adobe AIR's `System.privateMemory`, on native targets.
- Added `System.userIdleTime`, the time since the user last gave input, as Adobe AIR's `NativeApplication.timeSinceLastUserInput`. Windows and macOS count input to any application, as Linux under X11 does while `System.allowScreenTimeout` is `true`; elsewhere input to the application counts.
- Added `SecureStorage`, values kept by key for the application's package name and encrypted by the system, as Adobe AIR's `EncryptedLocalStore`: in the Keychain on macOS and iOS, with DPAPI on Windows, in the Secret Service through libsecret on Linux, and with an AES key in the Android Keystore on Android 6.0 and later. `SecureStorage.isSupported` is `false` where there is no such store, as on HTML5 and on Linux without a keyring.
- Added `NetworkInterface`, with the network interfaces and their addresses and an `onChange` event, on Windows, macOS, Linux, iOS and Android, and `onChange` on HTML5.
- Added explicit font rendering flags and DPI-aware glyph rendering with `Font.renderGlyphWithLoadFlags()`, unhinted font decomposition with `Font.decomposeUnhinted()`, and HarfBuzz FT font change notifications.
- Added `Font.isBold` and `Font.isItalic`.
- Added `Font.setVariation()` to set the axes of variable fonts.
- Added `Font.stemDarkening` and `Font.stemDarkeningParameters` to make text more readable.
- Added a subpixel offset to `Font.renderGlyphWithLoadFlags()`.
- Added `Font.fromSystem()`, which loads an installed font by its family name, or Flash's device fonts `_sans`, `_serif` and `_typewriter` as the system's usual font of each kind, `Font.fromSystemFallback()`, which loads the installed font the system falls back on for text a font lacks, such as Chinese or Japanese text, and `Font.getSystemFontNames()`, on native targets. They use DirectWrite on Windows, Core Text on macOS and iOS, fontconfig on Linux, and the font list of Android.
- Added a `faceIndex` argument to `Font.fromFile()`, for a collection such as a `.ttc` file, which holds several fonts.
- Added `Cairo.getClipExtents()`, `getFillExtents()` and `getStrokeExtents()`, which give the extents as a `Rectangle`. `clipExtents()`, `fillExtents()` and `strokeExtents()` couldn't give their results and are deprecated.
- Added project.xml support for Android manifest tags and Gradle plugin entries.
- Added Android adaptive icons, which launchers on Android 8 and later mask to their own shape: the project's icon on a background color, with `<config:android adaptive-icon-background="#RRGGBB" />`, or layers given with `<icon path="" adaptive="foreground" />`, `background` and `monochrome`.
- Added AIR options for Android App Bundles, Android Studio output, and shared runtime deployment.
- Added VAO support on macOS.
- Added `GL.copyImageSubData()` for desktop OpenGL 4.3 and `ARB_copy_image`.
- Added `GL.bindVertexBuffer()`, `vertexAttribFormat()`, `vertexAttribIFormat()`, `vertexAttribLFormat()`, `vertexAttribBinding()` and `vertexBindingDivisor()` for desktop OpenGL 4.3 and `ARB_vertex_attrib_binding` on Windows and Linux. They do nothing where the context doesn't have them (#2206).
- Added `GL.pointSize()` for desktop OpenGL, the size of points drawn while `VERTEX_PROGRAM_POINT_SIZE` is disabled (#1211).
- Added `GL.polygonMode()`, for wireframes on desktop OpenGL, with `GL.supportsPolygonMode` and the `POINT`, `LINE`, `FILL` and `POLYGON_MODE` constants.
- Added a size in bytes to `bufferData()` in `WebGLRenderContext` and `WebGL2RenderContext` on native targets, as in WebGL, through the new `GLBufferDataSource` type, so `bufferData(target, size, usage)` makes an empty buffer on every target. Its contents are undefined until they are written, where WebGL fills it with zeros.
- Added an `endian` argument to `Image.getPixels()`, as `setPixels()` has, so pixels can be read in the order `setPixels()` writes them back.
- Added GIF decoding to `Image.fromBytes()`, `Image.fromFile()` and image assets on native targets, which decoded only PNG and JPEG there. The first frame is decoded, as Flash's `Loader` shows a GIF, with what it doesn't cover left transparent.
- Added `Image.willReadFrequently`, which on HTML5 gives the image's canvas the option of that name, so reading its pixels with `getPixel()`, `getPixels()` or `copyPixels()` is much faster and drawing the canvas slower. Set on an image that has a canvas, it makes the canvas again with the same pixels. Other targets keep an image's pixels in memory already, so it stays `false` there (#1994).
- Added support for libhxcpp's incremental collector. With `HXCPP_GC_INCREMENTAL`, native C++ builds use it and advance a collection in the time left before a frame, unless `no-idle-gc` is defined.
- Windows builds tell hxcpp where the application runs (`HXCPP_PGO_RUN_DIR`), so libhxcpp's profile-guided optimisation (`HXCPP_PGO`) works on the application in its own folder.
- Added `VideoSource` and `VideoDecoder` for native video playback, with Media Foundation, AVFoundation, MediaCodec, and GStreamer backends.
- Added texture output, HDR tone mapping, rotation and pixel aspect ratio, clock modes, gapless loops, stereo pan, skipping of late frames, and network streams to video playback, with NV12, RGBA, BGRA, and ARGB frames.
- Added `VideoSource` playback on HTML5 through the browser's `<video>` element.
- Added `VideoSource.loadFromFile()`, and `VideoDecoder.videoUnsupported` and `VideoDecoder.audioUnsupported` for streams of codecs that cannot be decoded.
- Added `VideoSource.rate`, to play videos at 0.25 to 4 times normal speed.
- Added `VideoSource.onReady`, `onSeek` and `onBuffering`, and `VideoSource.frameRate`, `bytesLoaded` and `bytesTotal`.
- Added `VideoSource.fromBytes()`, `VideoSource.openBytes()`, `VideoDecoder.fromBytes()` and `VideoDecoder.openBytes()`. Embedded video assets now play, and URLs play on macOS and iOS, downloaded before they open.
- Added the Vorbis sound of Matroska and WebM videos on Windows, which Media Foundation has no decoder for, read with libwebm and decoded with libvorbis. It works for local files only, not URLs, and plays the file's first audio track where that track is Vorbis.
- Added `Window.flash()`, `Window.mouseRect`, and `Window.keyboardGrab`.
- Added `Window.preciseMouseWheel` for smooth scrolling on touchpads and smooth wheels.
- Added `Window.mouseLock` on HTML5, through the browser's pointer lock, with `onMouseMoveRelative` reporting the mouse's movement while it is locked.
- Added `Window.appearance` and `Window.effectiveAppearance` to prefer light or dark window decorations.
- Added `Window.onDisplayScaleChange`.
- Added `Window.screenKeyboardShown`, `Window.screenKeyboardRect`, `onScreenKeyboardShow` and `onScreenKeyboardHide`, which report the keyboard that text input shows on the screen and the area of the window it covers, on Android, iOS and HTML5, and `Window.supportsScreenKeyboard`, for OpenFL's soft keyboard events and `Stage.softKeyboardRect`.
- Added `Window.textInputType`, which tells the keyboard on the screen that a password or an e-mail address is being typed, so it offers no words for a password, nor learns it, and `Window.textInputReturnKey`, what its return key says, on Android, iOS and HTML5.
- Added `Display.onConnect`, `Display.onDisconnect`, and `Display.onMove`.
- Added `WindowAttributes.display`, to open a window centered on a chosen display, which `<window display="1" />` in project.xml now sets, and `WindowAttributes.displayMode`, to open a window in exclusive fullscreen at a display mode.
- Added `Window.minimizeOnFocusLoss`, to keep a window in exclusive fullscreen while another window has focus.
- Added `Gamepad.type`, motion sensors, touchpad events, trigger rumble, and light color.
- Added AIR externs for `air.net.WebSocket` and `flash.events.WebSocketEvent`.
- Added `Locale.preferredLocales`.
- Added `ThreadPool.idleTimeout`, so idle threads wait for more work before they exit.
- Added `CURL.versionInfo()` values for the library's age, version number, and features.
- Added a `level` argument to `Bytes.compress()`, from 0 to 9, for each algorithm. Without it, compression is unchanged.
- Added `HTTPRequest.verifyCertificates`.
- Added `Menu`, `MenuItem`, `TrayIcon`, and `DockIcon` for native menu bars, context menus, system tray icons, and the macOS Dock, through the new native-desktop dependency.
- Added the default macOS menu bar to `Application.menu`, which starts as a copy of it whose About, Hide, Services, Quit, and Window items keep working when items are added.
- Added menu bars and context menus on HTML5, drawn in the page, for `Window.menu`, `Application.menu`, and `Menu.popup()`.
- Added `FileDialog.open()` on HTML5, through the browser's file picker. Call it from a user input event, as browsers require.
- Added `Clipboard.hasFormat()`, `getData()`, `setData()` and `clear()`, with `ClipboardFormat`, for HTML, rich text, URLs, file lists and images on Windows, macOS and Linux with GTK, and text, HTML and images on HTML5.
- Added `TrayIcon.onMouseDown`, `onMouseUp` and `onDoubleClick`, and the pointer's screen position on `TrayIcon.onClick` and `onRightClick`, on Windows and macOS.
- Added `Menu.onOpen`, dispatched before a menu is shown so its items can still change, and `Menu.onClose`, including for context menus closed without a selection.
- Added `LocalServer` and `LocalSocket` for connections between processes of the same user, through the new native-ipc dependency.
- Added `LocalServer` and `LocalSocket` on HTML5, between pages of the same origin, with `BroadcastChannel`.
- Added `WebView`, a web page in a window on Windows, Linux, macOS, iOS, Android, AIR and in browsers, through the new StageWebView dependency. The `no-webview` define leaves the webview engine out of native and Android applications.
- Added a `FocusDirection` to `WebView.focus()`, to enter the page at its first or last element, as tabbing does. `focus()` no longer enters it at the last element on Windows.
- Added `WebSocket` and `WebSocketServer` for `ws://` and `wss://` clients and servers, through the new wsproto dependency. Native targets need Haxe 4 for them.
- Added `WebSocketError.CERTIFICATE_REJECTED`, dispatched on native targets when a `wss://` server's certificate does not verify.
- Added `WebSocket.pong()`, to send a pong the other end didn't ask for, as a heartbeat in one direction, and `WebSocket.onPong`, dispatched for each pong the other end sends, with its data: its answer to a ping, or a pong of its own. Both are for native targets: in a browser, `pong()` does nothing and `onPong` is not dispatched (#2759).
- Added `AL.getSourcedvSOFT()` for OpenAL Soft's source latency extension.
- Added `ALC.getStringList()` to list every audio output and input device.
- Added `ALC.isExtensionPresent()`.
- Added `ALC.captureOpenDevice()`, `captureStart()`, `captureStop()`, `captureSamples()` and `captureCloseDevice()`, to capture samples from an input device through OpenAL. `captureSamples()` refuses a buffer too short for the frames asked for in the format the device was opened with, as well as no buffer, a negative count and a device `captureOpenDevice()` didn't open, and `ALC.getError()` then gives `ALC.INVALID_VALUE` (#2748).
- Added `AL.deleteAux()`, `AL.deleteEffect()` and `AL.deleteFilter()` to free the effect slots, effects and filters that `AL.createAux()`, `AL.createEffect()` and `AL.createFilter()` make.
- Added `ALC.reopenDevice()` and `ALC.eventIsSupported()` for OpenAL Soft's reopen-device and system-event extensions.
- Added window icons on Linux.
- Added an experimental `zest` target for Windows and Linux, and for macOS when the library has a host for it. `lime test zest` compiles a Lime or OpenFL project to a cppia script, packs it with its assets into a `.zest` file and runs it on a host that is already built, from the new `zest` haxelib, or from `zest-openfl` for an OpenFL project, so it needs no C++ compiler. `lime build zest` makes the `.zest` file, for every platform the haxelib has a host for, and a folder with the application in it. A library's native code, and compiler arguments other than class paths and defines, can't go into a script, and the build names those it leaves out.
- Added the `-noupdate` flag to `lime build` and `lime test` to skip the update step.
- Added the `-arm64` flag to build HashLink/C applications for Apple Silicon on macOS, with binaries from `lime rebuild hl -arm64`. HashLink's JIT does not run on Apple Silicon yet. The HashLink runtime the haxelib carries for it needs macOS 15 or later, as do the Homebrew libraries it carries.
- Added running Windows builds through Wine with `lime test` on other platforms.
- Added arm64 iOS simulator builds, which the simulator runs on Apple silicon Macs without Rosetta. They are made there, or with `-arm64`, when the hxcpp that builds the libraries can make them, as libhxcpp can, and `-x86_64` still makes an x86_64 one. `lime rebuild ios` adds the arm64 simulator libraries.
- Added the `lime_skip_invisible_windows` define to stop rendering windows that are hidden.
- Added `&&`, `!` and parentheses to project.xml `if` and `unless` conditions, read as in Haxe's `#if`, and a warning for a condition that can't be read, which is false.
- Added a warning to native builds and `lime rebuild` when the `hxcpp` haxelib is not libhxcpp while Lime is a git checkout or libhxcpp is installed, with the command that switches it, `haxelib run libhxcpp setup`.
- Added a record of the sources `lime rebuild` built each native library from in a git checkout (`lime.ndll.sources` beside `lime.ndll`: the git tree of `project` and any submodules not at their pinned commits), and a warning in native builds that use a library built from older native sources, naming the `lime rebuild` command that builds it again. Haxelib releases and libraries without a record are not checked.
- Added a warning to `lime rebuild` when submodules are not at the commits the checkout pins, naming `git submodule update --init --recursive`.
- Added `lime diagnose`, which prints the Haxe, Lime, OpenFL and libhxcpp versions, with git commits for git checkouts, the folder `haxelib path hxcpp` gives, the C++ compiler hxcpp picks, the host and what Lime's native libraries were built from, to paste into a bug report.
- Added `<window preserve-drawing-buffer="true" />` and the `preserveDrawingBuffer` option of `lime.embed()`, so an HTML5 application's main window can keep its drawing buffer for `readPixels()` and `toDataURL()`.
- Added deprecation warnings to the command-line tools for what Lime 9 removes: the YUI Compressor (`-yui`), the armv5 and armv6 Android architectures, and Haxe 3, as Lime 9 requires Haxe 4.3.7 or later.
- Added embedding of dynamic iOS frameworks: `<dependency path="MyFramework.framework" embed="true" />` copies a dynamic framework or `.xcframework` into the application and signs it, as a framework holding Swift code needs. A static framework is linked as before.
- Added an `alphaOnly` argument to `ImageDataUtil.gaussianBlur()`, which blurs the alpha alone and leaves the other channels at 0, for glows and drop shadows.
- Added `Window.setCustomCursor()`, to show an image as the mouse cursor. Building Lime on Linux now needs Xcursor's headers, such as `libxcursor-dev`.
- Added `System.isHidden()`, whether a file or folder is hidden: on Windows by its hidden attribute, elsewhere by a name that starts with a dot, and on macOS and iOS also by the hidden flag.
- Added a warning to Windows builds made on Linux or macOS that use Neko, whose executable Windows can't start, naming `-cpp` (MinGW-w64) and `-hl` to build with instead.
- Added the `lime-keep-compositor` define, so windows on Linux with X11 no longer ask the compositor to bypass them, which KWin does by suspending compositing for the whole desktop while the window is open.
- Added the `electron-external-links` define, which opens the web and `mailto:` links an Electron application opens in a new window, with `System.openURL()`, `window.open()` or `target="_blank"`, in the system's browser or mail application instead of a new Electron window.
- Added a `useCache` argument to `Assets.getBytes()`, `getText()`, `loadBytes()` and `loadText()`, which keeps bytes and text in `Assets.cache` as images, sounds and fonts are kept. Without it, they are not cached, as before.
- Changed native streamed audio to refill from a thread of its own, so a stall on the main thread no longer drains a stream's buffers and drops its sound. Define `lime_audio_no_stream_thread` to refill from the main thread as before.
- Changed native audio loading to decode through SDL_sound first, then Lime's own WAV and Ogg Vorbis decoders.
- Changed asset copying and embedding to behave consistently across targets.
- Changed OpenAL Soft HRTF to be disabled by default, where OpenAL Soft turns it on by itself for headphones. An OpenAL Soft configuration file (`alsoft.ini` or `alsoft.conf`) that sets `hrtf` or `stereo-encoding` still decides, and an application's own `AudioContext` keeps what its context asks for. `AudioSource` sounds of more than one channel play each channel to its matching output directly, without HRTF.
- Changed OpenAL output device recovery with OpenAL Soft to move the device to the new output in place, holding every sound through the loss and carrying on from where it was, and to follow the system's default output as it changes where OpenAL Soft reports that.
- Changed `allowHighDPI` on Windows to draw at each display's own resolution, rather than stretched from 96 DPI.
- Changed `Window.alert()` to also request attention on macOS and Linux.
- Changed Windows to show input methods' own composition and candidate windows.
- Changed `FrameProfile.UNCAPPED` to uncap the frame loop.
- Changed a repeating `Timer` on native targets that falls more than a period behind, as each does while the main thread is busy, to make up one of the runs it missed at most. It ran again for every period it had missed, one at each turn of the timers, so after a stall every repeating timer ran in a burst, and an application at an idle frame rate stayed awake until they had. A timer shorter than the frame period still runs with every update. Code that counts a timer's runs to keep time should read `Timer.stamp()` instead.
- Changed native desktop applications to update and render at no more than 30 frames a second while every window is minimised or hidden. Timers still run on time, other than where macOS slows the whole application. Set `FrameOptions.backgroundFrameRate`, or `<window background-fps="" />` in project.xml, to another rate, or to `0` to keep the full rate.
- Changed HTML5 asset URLs to carry a version made from each asset's content, so a build that only changes code or other assets leaves an asset's URL, and the browser's cached copy, as they were. `lime-assets-version` still gives every asset the same version, and `lime-disable-assets-version` none.
- Changed libraries made from asset bundles to decode images, sounds and fonts when they are first asked for, or at `load()` when marked to preload, and to stream music from the bundle. Reading a bundle lets go of each compressed file once it is inflated.
- Changed the default Android target SDK to 36, which Google Play requires, with Android Gradle plugin 8.9.1 and Gradle 8.11.1. On Android 16, the back gesture and back key still reach the application as `APP_CONTROL_BACK`, and an Android application is a game by default (`android:appCategory="game"`), so it keeps its orientation on large screens.
- Changed icons the tools scale down from larger images to average the pixels each one covers, rather than read four of them, so small icons come out smooth.
- Added support for Android Gradle plugin 9 and Gradle 9, which removed `applicationVariants` and Groovy's SwingBuilder.
- Changed Android builds to let Gradle use up to 2 GB of memory, where its default of 512 MB ran out packaging the native libraries of a large debug build. `<gradle-properties org.gradle.jvmargs="..." />` in `<config:android>` still sets another limit.
- Changed native HTTP requests to look up names on a thread of their own on every platform.
- Changed native HTTPS requests to check the server's certificate, against the system's trusted certificates (Mozilla's on iOS and tvOS). Set `HTTPRequest.verifyCertificates` to `false`, or define `lime-insecure-https`, for servers with self-signed certificates.
- Changed static builds to use Lime's own mbedTLS rather than the one bundled with hxcpp.
- Changed asset library load errors to say which bundle or manifest failed to load, and why.
- Changed Windows HashLink release builds to hide the console window. Debug builds keep it, so `trace` output and uncaught errors reach the terminal they run from. Set the `SHOW_CONSOLE` environment variable, or `<setenv name="SHOW_CONSOLE" />`, to keep it in release builds.
- Changed HTML5 on iOS Safari to pause and resume with the page's visibility, rather than window focus.
- Changed `Font.loadFromName()` on HTML5 to use the browser's CSS Font Loading API in Safari, as in other browsers, rather than measuring text for up to three seconds.
- Changed HTML5 applications with a frame rate of 0 to update on every animation frame.
- Changed the error when the main class isn't found to also mention a missing `<source />` path.
- Changed `Window.scale` to follow changes to the display scale, which `Window.onDisplayScaleChange` reports. Define `lime_disable_window_scale_change` to keep the scale a window was created with, as projects that use OpenFL 9.5.2 or earlier do, since those versions read it only once. Define `lime_window_scale_change` to follow it with them anyway.
- Changed SDL to name the application after its first window, as Linux shows it while it plays sound or keeps the screen awake.
- Changed native windows to share OpenGL textures, buffers, and shaders with the main window, and to keep the main window's context current outside of rendering, rather than the last window created or rendered.
- Changed desktop builds to include SDL's virtual joystick driver, as SDL does by default.
- Changed embedded assets to no longer be copied to the output folder.
- Changed asset libraries to drop disposed `AudioBuffer` objects from their caches.
- Changed the iOS Xcode project to Xcode's recommended settings, with identity settings.
- Changed the HTML5, Flash and WebAssembly test server to CrossByte's `HTTPServer`, run by the command-line tools, rather than http-server on a bundled Node.js, which made the haxelib too large to publish. CrossByte was chosen over snake-server because it answers range requests, which audio and video need to seek. The server listens on `127.0.0.1` unless `--host=0.0.0.0` lets other devices reach it. Building the tools now needs Haxe 4.3 or later, as does serving with `-eval`.
- Changed desktop applications to take a quit request, such as Ctrl+C, SIGTERM or Cmd+Q, as a close request on every window, so `Window.onClose` runs and can cancel it, and `Application.onExit` follows.
- Changed `-terser` to run terser through the system's `npx`, as `-npx` did, since Lime no longer bundles Node.js. It needs Node.js installed, and says so when it is not.
- Changed `-watch` to watch the project's Haxe source from the command-line tools, rather than through a script on the bundled Node.js, which Lime no longer has. A change to a `.hx` file in a class path stops the run still going, with what it started, and runs the command again.
- Changed the tools to look up the files of the last update, where they searched the list of every file for each, and to make the regular expression of each `include` and `exclude` pattern once, where they made it again for every file. Projects with thousands of files update faster.
- Changed `lime setup` to install libhxcpp, the continuation of hxcpp, in place of hxcpp, and to run its setup, which points the `hxcpp` haxelib at it so the compiler and every library that asks for hxcpp use it. Stock hxcpp, if installed, is left in place, and `haxelib run libhxcpp off` goes back to it. An `hxcpp` set with `haxelib dev` to a folder of your own is left as it is.
- Changed the default iOS deployment target to 15.0, the oldest current Xcode versions build for.
- Changed PNG and JPEG encoding and decoding on native targets to let the garbage collector run while they work, so an image encoded or decoded on another thread no longer holds up every collection until it finishes.
- Changed native audio decoding to let the garbage collector run while SDL_sound and libvorbis decode a sound, refill a stream or read for `VorbisFile.read()`, and while SDL_sound rewinds or seeks a stream, so decoding on another thread no longer holds up every collection until it finishes.
- Changed `Bytes.compress()` and `Bytes.decompress()` on native targets to let the garbage collector run while zlib and LZMA work, so compressing or decompressing on another thread no longer holds up every collection until it finishes, and to decompress straight into a result that doubles as it grows, rather than growing it by one chunk at a time.
- Changed native windows to let the garbage collector run while a buffer swap waits for the display, so a collection started on another thread no longer waits for the swap to finish.
- Changed Windows file dialogs to open on a worker thread again, as on the other platforms, so the application keeps drawing while one is open, and a dialog over a borderless fullscreen window no longer stays hidden behind it.
- Changed native OpenGL windows to ask for a 24-bit depth buffer, rather than at least 8 bits.
- Changed an OpenGL window whose pixel format the driver refuses, as over Remote Desktop, to try again with a basic one, and then without OpenGL, drawn in software, as with SDL's dummy driver. An application whose first window still can't be made shows why in a message box and exits, rather than run on with nothing on screen.
- Changed setting `Window.frameRate` to the rate it already has to do nothing, and setting a new rate to keep the next frame's time rather than draw a frame at once.
- Changed live resizing on Windows to draw each size the window takes, rather than stretch the last frame.
- Changed native frame timing to use the performance counter in every profile, so a frame starts when it is due rather than on the next whole millisecond. `TimePrecision.MILLISECOND` keeps whole milliseconds.
- Changed Windows applications that are waiting for a frame to be woken by mouse moves, touches and raw input at most once every 2 milliseconds, or every 8 with `FrameProfile.LOW_ENERGY`, so a mouse that reports thousands of times a second no longer wakes them for every report. A key or a mouse button still wakes them at once, every event is still handled before the next frame, and `FrameProfile.PRECISION` is woken as input comes.
- Changed the frame after one that started a whole frame period late to come a whole period after it, as on HTML5, rather than part of a period after it.
- Fixed frames coming at a fraction of the frame rate on macOS while the application is not in front. A window that can be seen keeps its frame rate; with every window minimised or hidden, macOS may still slow the application below `FrameOptions.backgroundFrameRate`, unless that is `0`.
- Updated pixman and platform config for LLVM assembly fixes, ARM NEON, Android NDKs, and Apple platforms.
- Updated MojoAL and gamepad mappings.
- Updated SDL submodule to version 2.32.10.
- Updated OpenAL Soft submodule to version 1.25.2, with upstream's compiler fixes made after it (up to 7f9c6de1). Building Lime's native libraries from source now needs a C++20 compiler (GCC 12 or later on Linux), Android NDK r26 or later, and an hxcpp with the `cxx_standard` attribute, such as libhxcpp or hxcpp 4.3.135 and later.
- Updated mbedTLS to 3.6.8 and curl to 8.23.0, adding TLS 1.3 to native HTTP requests. mbedTLS 3.6.8 fixes a set of security advisories, most of them in TLS 1.3.
- Updated Cairo to 1.18.6 and pixman to 0.46.4. Cairo rejects FreeType glyph bitmaps too large to allocate and fixes a clipping crash, and pixman fixes a crash on arm64 drawing an image with a negative stride.
- Updated libogg to 1.3.6, which handles failed allocations better and fixes undefined behaviour that UBSan found.
- Updated the bundled CA certificates to Mozilla's 2026-10-20 list, which drops three eMudhra roots.
- Updated FreeType to 2.14.3, libpng to 1.6.59, HarfBuzz to 14.6.0, libjpeg-turbo to 2.1.5.1 and libwebm to 1.0.0.32, for security fixes in reading fonts, images and WebM files. FreeType's auto-hinter and hinting changed between versions, so some hinted glyphs and auto-hinted outlines can differ by a few pixels.
- Changed the native libraries to build zlib-ng 2.3.3, in its zlib-compatible mode, in place of zlib. zlib-ng compresses to different bytes than zlib at the same level, so the output of `Bytes.compress()`, PNG encoding and the other native compression differs from 8.3.2's, though it decompresses to the same data. A project that hashes or compares compressed bytes, rather than what they decompress to, has to expect new values.
- Changed `ColorMatrix.concat()` to multiply the two matrices, mapping the second matrix's offsets through the first, where 8.3.2 added their multipliers and ignored the second's offsets. Code that relied on the sum has to build that matrix itself.
- Changed `Image.getPixels()` to give only the part of the rectangle inside the image, so a rectangle that goes past an edge gives fewer bytes than its size implies. Code that reads the result by the rectangle's own size has to use the intersection with the image.
- Changed `Matrix4.createPerspective()` to take the vertical field of view in degrees, as its documentation said. A caller that passed radians gets a different projection, and has to pass degrees.
- Changed `BackgroundWorker` to deliver every message that has arrived each frame, where it delivered one a frame, so a worker that sends often no longer falls behind. A listener that counted on one message a frame has to allow for several.
- Changed the first `deltaTime` after a mobile application returns to the foreground to leave out the time spent in the background, which made the first update after a long pause leap ahead.
- Changed a `Promise` completed or failed on a worker thread to call its listeners later, on the main thread, where it called them at once on the worker. Its outcome is settled at once, by the first call on any thread, so `isComplete`, `value` and `result()` see it. Listeners that touch the display or other main thread state are safe there now; one that expected to run on the worker, before `complete()` returned, no longer does.
- Changed an exception thrown in a `Future.then()` callback to become the chained future's error, where it escaped from the callback. Handle it with `onError()` on the future `then()` returns.
- Changed the synchronous `Assets` getters to throw, through `Log.error`, for an asset that exists but fails to decode, where they gave null with no error. Libraries made from asset bundles, as OpenFL 9.5 makes, decode an asset when it is first asked for, so that is where a bad asset now throws.
- Changed Windows C++ builds to give the executable its icon through `ApplicationMain.rc`, with no `bin/icon.ico` written beside it. A project with its own `ApplicationMain.rc` template, as one made from 8.3's, needs an `ICON` line, and the tools warn when it has none.
- Changed `PlatformTarget.clean()` to delete the target directory, where in 8.3.2 it did nothing. A tools extension that subclasses `PlatformTarget` and calls the base `clean()` now has that directory removed.
- Changed `ImageDataUtil`'s native image operations to pass their arguments to the native library as plain values, without building objects on every call, which makes small operations on many images faster. These flat primitives are used on hxcpp (C++) only: Neko and HashLink keep the older calls, so the speed-up is C++ only. Define `lime_disable_flat_cffi` to use the older calls on C++ too. They compile with `-D scriptable`, which lets cppia scripts call compiled code (#2744).
- Changed `CURL.perform()` to hand the body to the write function as it arrives, where it held all of it until the transfer ended.
- Changed `System.openURL()` on desktop targets to open only `http`, `https` and `mailto` URLs, so a URL that came from outside the application can't start a program. Other schemes have to be opened with the platform's own tools.
- Changed native builds for x86 to include libpng's SSE2 row filters, as ARM builds include its NEON ones, which undo the Sub, Average and Paeth filters of RGB and RGBA PNGs faster while decoding.
- Changed `lime test ios -simulator` to run on an iOS simulator that is already running, as one opened in the Simulator app, when no device is named on the command line. An iPad is still used when one is asked for.
- Changed `Image.getColorBoundsRect()` to read the rows in the order the buffer holds them, and between the first and last rows that match, so trimming an image that is mostly empty around its content reads far fewer pixels. With a mask of the alpha alone, it compares the alpha byte, so a premultiplied image is not unmultiplied.
- Changed the Android Gradle templates to assign `namespace`, `ndkPath`, `ndkVersion` and `signingConfig` with `=`, which Gradle 10 requires.
- Changed Cairo's `fill()`, `fillPreserve()`, `stroke()`, `strokePreserve()`, `paint()`, `paintWithAlpha()`, `mask()` and `maskSurface()` on native targets to let the garbage collector run while they draw, so drawing on another thread no longer holds up every collection until it finishes.
- Changed Android apps that target API 30 or later to run with heap pointer tagging on, as Android intends, now that a `DataPointer` keeps a tagged address. A project whose own native code can't take tagged addresses can set `android:allowNativeHeapPointerTagging="false"` on `<application />` in `<config:android>`.
- Updated HashLink to 1.16.
- Updated ANGLE, which the `angle` define uses on Windows, from a 2015 build to Chrome 158's, with only its Direct3D 11 back end, and it now gives an OpenGL ES 3.0 context, with `gles3` and `webgl2`, where it gave 2.0. The DLLs come from the new `lime-angle` haxelib, for 32-bit and 64-bit Windows, and are copied from the folder for the build's architecture, where Lime carried only 32-bit ones, which a 64-bit application could not load. A project that defines `angle` installs it with `haxelib install lime-angle`, as the tools now say where it is missing, and where `lime-mesa` or `lime-moltenvk` is missing for `software-gl` or `vulkan`. Shaders compile with the `d3dcompiler_47.dll` that Windows 10 and later have, so it is no longer copied beside the executable. Where ANGLE can't give OpenGL ES 3.0, as on GPUs with an older Direct3D feature level, windows get 2.0.
- Updated the macOS `webify`, which converts fonts for HTML5, to 0.1.10.0, and `ios-deploy` to 1.12.2, each with an arm64 build alongside x86_64, so neither needs Rosetta on Apple silicon Macs, and removed the unused `fruitstrap`.
- Fixed an asset embedding regression.
- Fixed `lime rebuild tvos` failing on Apple silicon Macs. It ran a build for an i386 simulator, which never existed, that named no architecture, so hxcpp took the host's arm64 while the tvOS simulator's toolchain compiled x86_64. That build is gone, and with it the update's i386 library folder (#2749).
- Fixed HTML5 applications in an Android System WebView, as in Telegram's in-app browser, getting no keyboard for text input, as every touch was cancelled and a WebView takes the system's focus only from a tap it was left. There a touch is left to the WebView while text input is on, the mouse events the browser then sends for it are not heard again, and the touch element's `touch-action` is `none`. The WebView is told by the `; wv)` token of its user agent, so one whose host application replaces the user agent keeps the old behaviour, as do other browsers (#1941).
- Fixed `ALC.makeContextCurrent(null)` on Neko and C++, which kept the context that was current where it should leave none (#2754).
- Fixed `AL.genBuffers()` and `AL.genSources()` giving null on Neko and C++ when no context is current, where HashLink gave an empty array (#2751).
- Fixed `AL.isExtensionPresent()` giving false for every name where OpenAL is not OpenAL Soft: on iOS, tvOS, WebAssembly and `-static` desktop builds (#2753).
- Fixed WebAssembly builds with `-D scriptable`, which lets cppia scripts call compiled code, failing to compile, as Haxe gave `HTTPRequest`'s fetch callbacks cppia wrappers that don't compile (#2786).
- Fixed `AudioSource.currentTime` of a sound that is not streamed reading twice the time it had played, and a seek landing at half the time set, for 16-bit sound on MojoAL, which `-static` desktop, Switch and WinRT builds use (#2756).
- Fixed `ALC.closeDevice()` forgetting a device OpenAL refused to close, as MojoAL does one with a buffer still on it, so the device of its context was then one Lime didn't know (#2755).
- Fixed `Font.decompose()`, `getGlyphs()` and `getGlyphMetrics()`, and on HashLink the glyph renders and a HarfBuzz buffer's glyph infos and positions, reading a font or buffer that a collection inside the call had freed, when nothing else held it, as in `Font.fromFile(path).decompose()` (#2758).
- Fixed HTML5 builds whose application path has backslashes, as an IDE's `--app-path` or `<app path>` gives on Windows, leaving embedded fonts without their `@font-face` rule in `index.html`, so they never loaded (#2747).
- Fixed `lime test` on Linux stopping with an xdg-open error instead of opening the browser, after starting the test server or for projects with an `app.url`. xdg-open now runs in the background.
- Fixed HashLink on macOS boxing a `false` returned by a native function as `true`, as in a `Future` result: Lime's HashLink runtime clears the upper bits of a `Bool` before boxing it, as HashLink's newer JIT does.
- Fixed Windows cpp icon resource handling when no icon is generated.
- Fixed GL cleanup and desktop GL object collection.
- Fixed native and HashLink `AudioBuffer` layout mismatches.
- Fixed `AudioBuffer.fromBytes()` and `AudioBuffer.fromBase64()` on HTML5 to avoid forcing HTML5 audio buffers.
- Fixed perspective camera matrix calculation.
- Fixed Tizen `appinfo.json` templating.
- Fixed Android architecture parsing for `x86_64` and `x86_32`.
- Fixed `VideoDecoder` leaking a texture each time a `TEXTURE` video was read with another window's context current.
- Fixed collected `GLSync` and `GLTransformFeedback` objects never being deleted.
- Fixed collected framebuffers, vertex arrays, transform feedbacks and queries being deleted in whichever window's OpenGL context was current, and found by name in another window's.
- Fixed 64-bit Android libraries built with NDK r27 or older and hxcpp 4.3.2 not being aligned for devices with 16 KB pages.
- Fixed `::ANDROID_INSTALL_LOCATION::` in Android manifest templates copied from Lime 8.3 and earlier.
- Fixed HTML5 gamepad connect and disconnect events.
- Fixed a `ThreadPool` job started in an HTML5 application's constructor with `lime-threads`, whose worker looked for `undefined.js` and never ran it.
- Fixed HTML5 gamepads in browsers that leave a disconnected pad out of `navigator.getGamepads()`, which never reported the disconnect, and a pad that connected again at the same index.
- Fixed `projectFilePath` for HXP projects.
- Fixed HTML5 transparent docs generation.
- Fixed native HTTP requests freezing the application during slow name lookups (#1769).
- Fixed HashLink collections waiting on threads blocked in native calls.
- Fixed `Future.ready()` and `Future.result()` never seeing threaded work complete.
- Fixed single-threaded `ThreadPool` work running past its share of a frame while waiting.
- Fixed `Font.renderGlyphs()` reading glyphs in an outdated layout, and on HashLink.
- Fixed `Font.decompose()` on HashLink giving kerning pairs with no values: their array was made for 32-bit integers, which the collector doesn't scan and the pairs overran.
- Fixed `getVertexAttribOffset()` and `getBufferPointerv()` writing through a null pointer, and `mapBufferRange()`, `unmapBuffer()`, and `getBufferPointerv()` doing nothing on desktop OpenGL.
- Fixed compositions longer than 31 bytes being cut short in input methods.
- Fixed `AudioBuffer.fromBytes()`, `AudioBuffer.fromBytesStream()`, and WAV files without a `.wav` extension decoding as MP3, such as sounds that fade out to near silence.
- Fixed WAV files with an odd-sized chunk before their samples, or a format chunk longer than 16 bytes, failing to decode.
- Fixed `System.getTimer()`, `Timer`, and `Timer.stamp()` stopping after 24.8 days of uptime.
- Fixed `System.openFile()` and `System.openURL()` on Windows showing a console window for a moment. They open through the shell rather than `cmd`.
- Fixed C++ applications on Linux starting only from their own folder. From another they stopped with "Could not load module lime", or ran on the _lime.ndll_ of the Lime that haxelib has.
- Fixed the main loop freezing on Linux when the system clock changes.
- Fixed SDL frame timing and event handling, and input and window pacing on Windows.
- Fixed HTML5 frame pacing at 60 fps.
- Fixed HTML5 `onUpdate` cutting the fraction off the time it gives, so its times added up to less than the time that passed, as little as 960 ms a second at 60 fps. It is rounded to whole milliseconds, carrying what it rounds off to the next update, as on native targets.
- Fixed a crash in `HTML5Window` when the display scale differs at startup.
- Fixed a crash when a native window is closed while it renders, and leaving no OpenGL context current when the window whose context was current is closed.
- Fixed compressed 3D textures staying empty on desktop OpenGL.
- Fixed PNG decoding from bytes using its reader after it went out of scope.
- Fixed a crash opening compressed assets as files on Android.
- Fixed OpenAL bindings returning uninitialized values, and `AL.sourceUnqueueBuffers()` returning buffers it didn't unqueue.
- Fixed OpenAL objects deadlocking the collector when finalized, leaking buffers collected before their sources, and deleting the objects of a replacement device.
- Fixed `AL.isFilter()` telling whether a source had the filter's name instead of whether it was a filter.
- Fixed exceptions thrown in event listeners losing their original call site.
- Fixed `Event` skipping a listener, or calling one again, when a listener adds or removes listeners while it runs.
- Fixed constructing `Bytes` with no arguments on HashLink.
- Fixed `Bytes.compress()` and `Bytes.decompress()` with LZMA on HTML5, and `Bytes.decompress()` on HTML5 accepting truncated ZLIB, GZIP and DEFLATE data, ZLIB data as GZIP and GZIP as ZLIB, and reading only the first member of a GZIP file.
- Fixed `FileDialog` wildcard filters.
- Fixed the Windows icon resource not being rebuilt when the icon changes.
- Fixed template assets failing to copy when their destination directory doesn't exist.
- Fixed the XRandR library name on Linux.
- Fixed HXP projects processing Haxelib include files twice.
- Fixed HashLink/C builds on macOS with newer Xcode versions.
- Fixed WebAssembly builds with newer Emscripten versions.
- Fixed loading an `HTTPRequest` again using a curl handle that had been freed, so the load never reached the server, or changed another request.
- Fixed `CURLOption.ERRORBUFFER` handing libcurl a string to write errors to, which corrupted memory when a transfer failed. The handle now has a buffer of its own, read with `CURL.getErrorBuffer()`.
- Fixed a `VorbisFile` opened from bytes reading them after they were collected.
- Fixed a small memory leak for each `VorbisFile`.
- Fixed `VorbisFile.read()`, `info()` and the methods that give a position or a length giving another thread's result when two threads used VorbisFiles at once, as a streamed sound does while the main thread plays or seeks another.
- Fixed `Font` glyph lookups for characters beyond U+FFFF, such as emoji, and for UTF-8 led by the bytes 0xE0, 0xED, and 0xF0, such as Devanagari and Thai.
- Fixed `Window.maxWidth` setting the minimum size.
- Fixed `Window.maximized` staying `true` after the system restores a maximized window, from its title bar or a keyboard shortcut.
- Fixed `WindowAttributes.x` and `y`, and `<window x="" y="" />`, which native windows ignored, and `Window.x` and `y` on CommonJS builds, which used each other's accessors.
- Fixed a window staying black after it entered or left fullscreen until something drew it again. `onExpose` is now dispatched for the first frames after the change.
- Fixed the AIR `DNSResolverEvent` extern giving `bubbles` a String default, which failed builds that use it.
- Fixed Android windows that aren't fullscreen drawing under the status and navigation bars on Android 15 and later, which draw applications that target API 35 or later edge to edge.
- Fixed natively decoded PNG and JPEG images always being marked as transparent, JPEGs included, so OpenFL drew opaque bitmaps with blending.
- Fixed a leak when a PNG fails to decode, and JPEG decoding reading past the end of its data when a marker claims more than is left.
- Fixed PNG and JPEG `encode()` of an image that is part of a larger buffer encoding more than the image, and BMP `encode()` leaving 24-bit rows unpadded and writing ICO masks a byte per pixel.
- Fixed `Image.resize()` truncating its colours, and wrapping the right and bottom edges' colours onto the left and top when scaling up.
- Fixed `Image.resize()` taking a pixel's alpha from the source pixel before it for some sizes, such as a width of 7 or 11 kept as it was, and the native and Haxe code disagreeing on which pixels.
- Fixed `Image.getPixels()` and `setPixels()` without a format not using RGBA32 on every target.
- Fixed `Image.copyPixels()` and `fillRect()` taking whole-image shortcuts where they give a different result.
- Fixed `Image.merge()`, `copyChannel()` and `threshold()` with a destination point or rectangle past an edge shifting pixels and changing their arguments, and `copyPixels()` reading the alpha image from the wrong point.
- Fixed `Image.floodFill()` not filling a lone pixel, reading a start point outside the image, and filling past an image that is part of a larger buffer.
- Fixed `Image.threshold()` comparing the masked pixel with the whole threshold, and comparing colours byte by byte rather than as ARGB numbers.
- Fixed `ImageDataUtil.gaussianBlur()` ignoring its strength, so OpenFL's glows and drop shadows drawn in software came out as the same faint halo whatever their strength.
- Fixed `ImageDataUtil.gaussianBlur()` with a source rectangle larger than the image writing past the image's pixels, as OpenFL's `BitmapData.applyFilter()` can, blurring an image one pixel tall with the row after it, and blurring a rectangle of no size. As in Flash, it blurs the part of the rectangle inside both images.
- Fixed `ImageDataUtil.gaussianBlur()` of an ARGB32 image taking its blue as its alpha.
- Fixed writing a premultiplied colour changing the caller's colour, and native code premultiplying with different rounding.
- Fixed `ARGB.readUInt8()` reading some formats' bytes into the wrong channels.
- Fixed `ImageBuffer.clone()` on Flash sharing the original's pixel data.
- Fixed `Image.scroll()` on Flash and AIR adding the image's offset in its bitmap to the amounts, and scrolling the whole bitmap for an image that is part of a larger one.
- Fixed `Font.renderGlyph()` and `renderGlyphs()` rendering a font's embedded bitmaps as LCD.
- Fixed `Font.fromFile()` returning null on Windows for paths with characters outside the system's code page, such as a user name in it.
- Fixed fonts without a full name having no family name, and font names freed the wrong way.
- Fixed `CairoImageSurface.fromImage()` of an image that is part of a larger buffer drawing into the buffer's top left, `CairoImageSurface.data` on HashLink, `Cairo.showText(null)` ending the process on HashLink, `Cairo.fontOptions` always being null, and colour stops on patterns that aren't gradients.
- Fixed a HarfBuzz font made from a `Font` reading its face after the `Font` was collected, `HBBlob.data` giving 0 on C++, and HarfBuzz getters that gave the wrong value.
- Fixed `Matrix3.transformRect()` placing its result at the wrong position.
- Fixed `Matrix4.appendRotation()` and `prependRotation()` not turning about the pivot point, and `pointAt()`, `deltaTransformVector()` and `interpolate()` not doing what Flash's `Matrix3D` does.
- Fixed `Vector4.angleBetween()` giving NaN for parallel and opposite vectors.
- Fixed typed arrays on native targets throwing when made from another type, copying past the view, writing `set()` at the wrong offset, and taking `subarray()` indices outside the view, and `UInt8ClampedArray` not clamping negative values to 0 on every CPU. Element access outside a view is ignored in debug builds.
- Fixed `DataView`'s `getFloat32()`, `getFloat64()`, `setFloat32()` and `setFloat64()` using little-endian order with `littleEndian` set to `false`, on every target but HTML5. Floats an earlier version wrote that way are little-endian, so read them with `littleEndian` set to `true`.
- Fixed the `WebGL2RenderContext` overloads that take `srcOffset`, `srcLength` or `length` counting bytes rather than elements on native targets.
- Fixed `GL.getUniform()` on native targets reading another uniform, or with the wrong type, where the driver's locations differ from the indices.
- Fixed `GL.getActiveAttrib()` and `GL.getActiveUniform()` on native targets sizing the name's buffer from a GL constant rather than the longest name the program has, and leaking the name on HashLink.
- Fixed a crash when OpenGL objects are made or deleted while another thread collects.
- Fixed `Bytes.decompress()` on native targets accepting truncated ZLIB, GZIP and DEFLATE data and reading only the first member of a GZIP file, and LZMA ending the process for empty or short data and failing on streams of unknown size.
- Fixed the HTML5 LZMA library failing with "Cannot set properties of undefined (setting 'LZMA_WORKER')" when the application's script runs as a JavaScript module.
- Fixed `GZip.compress()` and `decompress()` on Flash, and empty streams, concatenated GZIP members and data after the last member on Flash and AIR.
- Fixed `Bytes` made in native code having a trailing zero on Neko, and `Bytes.fromFile()` giving null for an empty file.
- Fixed `UTF8String` counting bytes rather than code points on Neko with Haxe 4, where it was a typedef of `UnicodeString`, which counts bytes there. On Haxe 4 it is now a type of its own on every target, which converts to and from `String` and `UnicodeString`, over `UnicodeString` where that counts code points and over `String` with Neko's own `neko.Utf8` on Neko, so an application that calls its methods, as OpenFL's text does, isn't warned that `haxe.Utf8` is deprecated.
- Fixed `HTTPRequest.timeout` being ignored on native targets, so a server that never answered, or stopped partway, was waited on for good. It is how long a request may go without receiving or sending data, as OpenFL's `URLRequest.idleTimeout`, which sets it, so a download or upload still under way carries on past it.
- Fixed `HTTPRequest.cancel()` not stopping the transfer, and a redirect that turns a request into a GET keeping its content.
- Fixed loading a local file again with a native `HTTPRequest` before its last load finished, which could complete the new load with the earlier file.
- Fixed loading an HTML5 `HTTPRequest` again before its last load finished, which held one of the page's 17 places for loads under way for good, so that once they were all held every load waited forever. The earlier load is dropped, as on native targets.
- Fixed HTML5 `HTTPRequest.cancel()` not stopping a load that waited its turn behind the page's other loads, and a cancelled load reporting an error with status 0. Nothing more is reported for it, as on native targets and with `URLLoader.close()`.
- Fixed `HTTPRequest` error statuses losing the response body, text responses keeping a BOM, and `responseHeaders` coming from an earlier response of a redirect and splitting values at every colon.
- Fixed the last progress report of a native `HTTPRequest` missing the end of the body, and a new request waiting up to a second while others waited on their servers.
- Fixed a PUT without data reading its body from standard input, and text POST and PUT bodies, such as OpenFL's `URLLoader` sends by default, going out chunked and with their line endings changed outside Windows.
- Fixed native `HTTPRequest` sending no body for PATCH, DELETE, OPTIONS and other methods besides POST and PUT, so a server saw their data, or their form data, as empty.
- Fixed `CURL.getInfo()` with string and 64-bit infos, cookies not being kept between requests on HashLink, `CURL.escape()` and `unescape()` with UTF-8, `CURLOption` and `CURLInfo` values that didn't match curl's, cloned handles sharing their original's headers and data, and `POSTFIELDS` freed before the transfer.
- Fixed races between threads using CURL multi handles, and finalizing CURL handles deadlocking the collector.
- Fixed `AL.getString()` with an unknown name ending the process on HashLink, refused vector queries giving uninitialized values, the three-value getters filling the wrong elements, and creating buffers and sources clearing an error the application hadn't read.
- Fixed Ogg Vorbis decoding writing past its buffer.
- Fixed `VorbisFile.readFloat()` doing nothing on native targets. It now decodes into the given bytes as interleaved 32-bit floats.
- Fixed `AudioBuffer.dispose()` keeping the decoded samples and their OpenAL buffer on native targets.
- Fixed a streamed `AudioSource` seeked before it plays replaying its first buffers, a seek starting it early, a `currentTime` set before `play()` being lost, and `currentTime` jumping to 0 at the end of a sound.
- Fixed an `AudioSource` on native targets, streamed or not, being stopped, and completing, a few milliseconds before OpenAL had played its end, as its completion timer keeps to the clock, which is ahead of the output. It completes once OpenAL has stopped it, and one with a `length` that ends before its sound does stops at that length, as before (#838).
- Fixed an `AudioSource` on native targets never completing when its `length` was set, while it played, to a time it had already played past, as it played on to the end of its data, and the same when its `pitch` changed once OpenAL had finished the sound (#2762).
- Fixed sources playing one `AudioBuffer.fromVorbisFile()` buffer at once, as OpenFL's music does on two channels, reading and seeking one decoder between them, so each skipped what the others read and a seek moved them all.
- Fixed asset libraries not preloading again on `load()` after `unload()`, `isLocal()` and `Assets.list()` giving ids that don't work, a corrupt manifest or bundle ending the application rather than failing `loadLibrary()`, `AssetManifest.parse()` losing the version and absolute paths, `AssetBundle.fromFile()` with a file it can't read, and `PackedAssetLibrary` `unload()`, `loadText()` with zip packs, loaders run before the pack loads, `isLocal()` giving every id, and getters and loaders throwing for an id the pack doesn't hold.
- Fixed `<`, `<=`, `>` and `>=` in project.xml `${...}` comparisons comparing versions and numbers as text, so 9.2.0 came after 10.0.0.
- Fixed project.xml `<haxelib path>` not being relative to its file, nested `<assets>` directories and `<binary>` and `<text>` types, `<window>` x, y and display, `if` and `unless` inside `<config>`, included files being read more than once, and an included file's defines not replacing earlier ones.
- Fixed a project.xml `<config:...>` child element repeated with only text in it adding each value after the first twice, once as an object, which gave AndroidManifest.xml a bogus `<uses-permission>` line for a second `<permission>` and did the same to repeated iOS and tvOS `<linker-flags>` (#2804).
- Fixed asset include and exclude patterns matching part of a file name, `if="js"` being false in HTML5 builds, WebAssembly embedding assets not marked to embed, project windows sharing their settings, and gzip packs.
- Fixed titles and meta values with `&`, `<` or quotes breaking generated files, Android Gradle plugin versions of 10 and later, merged config lists losing values, and SVG icons sized only by a viewBox.
- Fixed a haxelib with a path of its own, such as Lime in a local haxelib repository or one given with `--haxelib-NAME=`, leaving out its `extraParams.hxml`, which broke embedded sounds.
- Fixed defining `AIR_SDK` with `-D` or `<define>` crashing the tools unless the environment variable was set too.
- Fixed `-static` desktop builds failing to link.
- Fixed `Future.ofEvents()` forwarding only the first progress update, and a second `Promise.complete()` or `error()` replacing the first.
- Fixed a `once` listener still being a listener while it runs.
- Fixed `ObjectPool.release()` corrupting the pool in release builds for an object that isn't active in it.
- Fixed `URIParser` with an `@` after the host, and with IPv6 hosts.
- Fixed `ThreadPool.cancelJob()` cancelling another job, and jobs taken before `cancel()` going uncounted.
- Fixed dropped files reaching every window's `onDropFile`, cloned mouse events naming window 0, `Window.onFullscreen` listeners reading `fullscreen` as `false`, and each window resize being dispatched twice on macOS, Linux and mobile.
- Fixed setting the desktop's own display mode making every later fullscreen exclusive.
- Fixed leaving fullscreen on Windows giving back a window larger than the display, which Windows then took for a fullscreen window and kept the taskbar behind. It is now made to fit, with the same shape.
- Fixed `vsync="adaptive"` and `vsync="auto"` in project.xml asking for plain vertical sync.
- Fixed HashLink leaking the text of each text input event and dropped file path, and `sys.io.Process` failing for every command on HashLink on Windows.
- Fixed the tools opening a console window titled with the address on Windows, rather than the browser, for a project's `<app url>` and `lime setup`'s download pages, and `<command open>` doing the same for a path.
- Fixed iOS and tvOS applications built with libhxcpp not linking Security.framework, which libhxcpp's TLS (`sys.ssl`, HTTPS through `haxe.Http`, `WebSocket` over `wss://`) uses there to check certificates. Lime links it only when the hxcpp in use asks for it, so builds with hxcpp 4.3 are unchanged.
- Fixed `FileSystem.fullPath()` on HashLink for Windows giving only the first half of each name in its case on disk.
- Fixed decoding sounds from bytes on macOS and iOS crashing when SDL_sound's Core Audio decoder tries them, as it does for M4A, AAC and CAF data and for bytes that aren't a sound.
- Fixed HTML5 `-minify` and `-final` builds minifying the embedded JavaScript libraries along with the application, so libraries such as howler.min.js were minified a second time. Only the application is minified now, and the embedded libraries are added as they are.
- Fixed the `Assets` getters giving null with no error when an asset exists but fails to load, such as an Ogg file the decoder can't read, or throwing an unclear cache error for a sound or image. They now report it with `Log.error`, as for a missing asset, and leave it out of the cache.
- Fixed `Assets` loaders keeping an image, sound or font in `Assets.cache` that finished loading after its library was unloaded or replaced, so the next library of that name was given the old one's, or after the cache was disabled.
- Fixed C++ builds with the build folder outside the project running hxcpp from the global haxelib repository, rather than the project's local repository.
- Fixed `lime display` giving the build arguments of the last update after the project file had changed, so an IDE kept the old ones until the next build. It compared their date with that of the user's Lime config rather than the project file's.
- Fixed `lime run` and `lime test` not accepting `--args` as they do `-args` and `--`, reading the arguments after it as a project path rather than passing them at launch.
- Fixed the iOS App Store icon keeping its transparency and alpha channel, which App Store Connect rejects. It is now drawn over white and written without an alpha channel.
- Fixed iOS builds failing to sign with a distribution provisioning profile, as the entitlements always set `get-task-allow` to true. The provisioning profile now sets it, as in projects Xcode makes, so development builds can still be debugged.
- Fixed Cairo clipping thick strokes under a matrix that stretches one axis and shrinks the other by about the same factor.
- Fixed `System.desktopDirectory` and `System.documentsDirectory` on Linux always giving `~/Desktop` and `~/Documents`, rather than the folders the desktop's user-dirs.dirs file names, such as `~/Bureau` in French.
- Fixed `window.displayMode.refreshRate` reading 0 where SDL has no refresh rate for the window's mode, as on Linux: it now gives the display's current rate.
- Fixed documentation builds that define `doc_gen` without `lime-doc-gen`, as flixel-doc's does, failing for HashLink on `GLShader.fromInt`.
- Fixed `Window.fullscreen` reading `false` while a window is still fullscreen: after it is minimized and restored, as with Alt+Tab, when macOS enters fullscreen with a maximize, and when a maximized window goes fullscreen. It now reads SDL's own state at those events.
- Fixed iOS simulators whose names hold parentheses, such as "iPad Air 11-inch (M2)", getting the wrong ID and name, so `lime test ios -simulator` could not start them.
- Fixed a `DataPointer` on 64-bit Android dropping the low bits of an address the heap tags in its top byte, which handed OpenGL, Cairo, HarfBuzz and `Bytes` the wrong address.
- Fixed `JNI.getEnv()` on 64-bit Android 11 and later rounding the `JNIEnv` pointer, which the heap tags in its top byte. It is now a `DataPointer`, which native code reads back with `DataPointerToAddress`.
- Fixed a Java exception from a JNI member method being left pending, which ended a debuggable Android application at the next JNI call. It is thrown to Haxe, as one from a static method is, and a static call that throws no longer keeps its local references.
- Fixed `System.openFile()` opening nothing on Android 7 and later, which refuse the `file://` URI it gave the viewer. The file is given through a content provider that Lime's Android manifest template declares, which a manifest template copied from an earlier Lime needs too.
- Fixed `Display.safeArea` on Android keeping the insets of the rotation it was first read in.
- Fixed the iOS and tvOS OpenGL ES 3 check keeping its context, with renderbuffers the size of the screen, for the life of the application.
- Fixed native HTTP requests not loading a `file:` URL, as AIR's `File.url` gives, whether written `file:///path`, `file:/path` or `file://localhost/path`.
- Fixed `Image.colorTransform()` on native targets giving the wrong colors when two threads transform images at once.
- Fixed a native window's size and position reading uninitialised memory when SDL can't read the window.
- Fixed an iOS project without assets failing to build with Xcode 27, as the assets folder its Xcode project names wasn't made. tvOS projects get the folder too.
- Fixed HashLink keeping the memory of each `Bytes` that native code filled, as compressing and decoding do, after the `Bytes` itself was collected, and crashing when native code resized a `Bytes` that already had memory.
- Fixed HTML5 on macOS and iOS never dispatching `onKeyUp` for a key released while Command is held, as the browser sends no keyup for it. The key comes up when Command is released.
- Fixed packed asset libraries (`type="pak"`, `deflate`, `zip` or `gzip`) failing to build when an asset was given as text rather than a file, as a library handler can add, or when one of their files was newer than the output folder, which the tools then tried to copy it onto.
- Fixed `<library name="..." embed="true" />` not embedding the library's asset manifest, which is now embedded in the application as the default library's is on HTML5. The library is registered when the application starts, so loading it from an HTML5 preloader no longer waits for its manifest while the default library's assets load first, and with `preload="true"` it is preloaded with the default library rather than after it.
- Fixed `-watch` failing with "Could not run Lime tools from this directory" for a project whose path has a space in it, as the command it runs again split the path in two.
- Fixed a `once` listener that adds itself again while it runs being called again in the same dispatch.
- Fixed a `ThreadPool` job canceled while it waited on the threads' queue still running, and a main thread job canceled by its own output holding up the next one.
- Fixed a canceled `BackgroundWorker` run being heard as the next run, as runs shared their messages and canceled flag.
- Fixed `BackgroundWorker.run()` throwing "Threads are not supported on Emscripten" on WebAssembly. There it does the work on the calling thread, as on HTML5 and as a `ThreadPool` job does (#2787).
- Fixed removing the default asset library leaving what it cached under its bare IDs, a load started before `unload()` going on reporting to the library, so it didn't load again, and an asset a packed library doesn't hold whole, or that doesn't decompress, not failing its load.
- Fixed `AssetLibrary.unload()` dropping the classes of embedded assets on Haxe 3, so an asset library couldn't give them once it was loaded again.
- Fixed an application started from a network share on Windows, such as `\\server\apps`, not finding its assets.
- Fixed addresses in asset manifests losing the `//` in their query, `file:///` losing a slash, and `..` removing the host.
- Fixed an asset library loaded from an address with a `/` in its query, or from a `.bundle` address with any query, looking for its assets in the wrong folder.
- Fixed `AssetLibrary.fromManifest()` changing the paths of sounds in the manifest it was given, so a second library made from it didn't find them.
- Fixed `loadBytes()` failing for a text asset of an asset bundle, and `getBytes()` crashing for one whose file isn't in the bundle.
- Fixed a change to a library that `Assets.loadLibrary()` loaded leaving its old assets in the cache, and still being reported by `Assets.onChange` once the library was unloaded.
- Fixed the page keeping every message its HTML5 workers send after `onMessage` heard them, the HTML5 cursor setters throwing on a window with no element, and an HTML5 frame rate within 2 ms of a faster display's refresh not being capped.
- Fixed the tools' version conditions not ordering pre-release versions as semver does and not ignoring build metadata, the application title not being escaped in Apple Info.plist files and Xcode projects, and a haxelib given a path of its own leaving out its dependencies' class paths.
- Fixed tvOS builds setting `get-task-allow`, which belongs to the provisioning profile, having no privacy manifest, and mixing arm64 simulator libraries with device ones, as iOS builds don't.
- Fixed Android builds copying packed assets out beside their pack.
- Fixed `OpenALAudioContext.getSourcefv()` not passing its count, so OpenAL could write past the array, `VorbisFile.crosslap()` giving null on Neko, and `AudioManager.shutdown()` leaving the OpenAL cleanup timer running, with each `init()` starting another.
- Fixed a stream looped from its stream timer not replacing the timer, a libvorbis stream's length being 0, and a looping stream's position, buffer order and loop count.
- Fixed Lime's own WAV decoder reading a chunk past the end of the data, offsets overflowing in large files, and 24-bit sound, which it now gives as 16-bit.
- Fixed `HTTPRequest` with a null URI throwing on HashLink and Neko rather than failing, a URL with an upper case `HTTP://` scheme not loading and other schemes reaching curl, loading again leaving the replaced transfer open, redirects being followed to `ftp://` and `ftps://`, a redirect's Referer keeping the user, password and fragment, a response cut off in its headers counting as complete, transfers that end together losing each other's cookies, and the last progress report going back when the upload is larger than the response.
- Fixed `CURL`'s `*_LARGE` options being passed to curl as doubles, and a header function that calls `cleanup()` reading the header list it had freed.
- Fixed `System.openFile()` and `openURL()` on HashLink, `openFile()` on Linux waiting for the program it opens with, and strings beyond ASCII reaching native file opening, Vorbis, the OpenAL device, Cairo text and shader sources as UTF-16 on C++.
- Fixed reading the clipboard's text on Linux replacing the clipboard and losing its other formats, and leaking each read on HashLink.
- Fixed `Image.copyPixels()` with an alpha image and no `alphaPoint` reading it from the wrong place after clipping, image operations on a view that starts partway into its buffer, `resize()` of an image that is a window into a larger buffer changing the larger buffer, `setPixels()` with too few bytes reading past them on native targets, `setPixel()` and `merge()` offsets on Flash, `ColorMatrix`'s native colour tables giving one less for some multipliers, and a PNG or JPEG too large for its size to fit an int writing past its buffer.
- Fixed Cairo crashing as wrappers were made and collected on several threads, `popGroup()` leaking every popped group's pattern and surface, `textPath(null)` on HashLink, `setFontSize()` and a font's variation being ignored once Cairo had seen the font, Pixman sharing one fast path cache between every thread drawing on Windows, and HarfBuzz faces and fonts not being safe to use and collect across threads.
- Fixed `Font.decompose()` crashing for a font with no style name, `Font.renderGlyphs()` writing a glyph wider than its atlas past the atlas' end, and `HB.shape()` with features crashing on C++, with `HBFeature` given its tag, value, start and end.
- Fixed the OpenGL ES 3 calls, such as queries, transform feedback, syncs, `bindBufferBase()` and `uniform*ui`, doing nothing on Windows, macOS and Android, which now say once when the context lacks one, `getAttachedShaders()`, `getFramebufferAttachmentParameter(OBJECT_NAME)`, `transformFeedbackVaryings()` and `getTransformFeedbackVarying()` on native targets, and the WebGL 2 getters, such as `getQueryParameter()` and `getSyncParameter()`, giving null or 0 there.
- Fixed `Window.readPixels()` on OpenGL windows reading whichever context and framebuffer were current, and `onRenderContextRestored` giving the null context the loss left, after which the window never rendered again.
- Fixed `Window.cursor`, `mouseLock`, `warpMouse()` and `readPixels()` after `close()`, a cursor or mouse lock set on one window being skipped after another changed it, as SDL keeps one for the process, a new window turning off text input in the others, OpenGL attributes carrying over from earlier windows, a window closed from `onRender` making the next one miss its frame, a collected window being deleted from the collector's thread, and timers made on another thread being lost.
- Fixed the macOS safe area insets of a display index past the screens raising `NSRangeException`, as after a display was unplugged.
- Fixed `Clipboard.setData()` with data of the wrong type for its format throwing, and every later `setData()` throwing until `clear()`. It returns `false` and keeps nothing, as `DragData.setData()` does.
- Fixed `FileWatcher` never being freed, with its thread, and `addDirectory()` ending the process on HashLink. A watcher that watches no folder can be collected, and the new `dispose()` stops one.
- Fixed `Window.setIcon()` keeping an icon, one USER and three GDI objects, each time it was called on Windows, until no window, cursor or icon could be made. The icon it replaces is destroyed, and the last is destroyed with its window.
- Fixed `VideoDecoder.readAudio()` with a range outside its buffer marking the decoder in error and ending the video's sound. It returns 0 and leaves the decoder as it was.
- Fixed `AudioSource.playTogether(null)` throwing. It does nothing, as `playTogether([])` does.
- Fixed a 16-bit FLAC decoding a step off on ARM, and a sound decoding to slightly different samples on different processors, as SDL's sample converters round on x86 and cut on ARM. Lime makes the samples SDL_sound decodes 16-bit itself.
- Fixed a web view's message waiting, with an idle frame rate, for whatever woke the application next on Linux and macOS. It is heard within a frame period, and on Linux the loop gives GTK time every 16 ms while a web view is open.
- Fixed a web view keeping three handles after it was closed on Windows, with StageWebView 1.1.2.
- Fixed an application with an idle frame rate waking each frame period, for as long as the system took to time out a WebSocket connect that was given up on.
- Fixed a throw while a native `HTTPRequest` read a local file ending the application, where it fails that request.
- Fixed `angle` builds drawing with the GPU driver's own OpenGL instead of ANGLE, as SDL turned WGL on for a feature Lime's SDL configuration defined as 0.
- Fixed `getBufferSubData()` reading nothing on OpenGL ES 3 contexts, as on iOS and with `angle`, which now read the buffer through a mapping, as WebGL 2 does over OpenGL ES.
- Fixed texture frames from `VideoDecoder` on Windows losing the frame at which Direct3D couldn't convert them and decoding went on in memory, the first frame where Direct3D runs in software, as on Microsoft's Basic Render Driver.
- Fixed a thread spinning forever in Cairo on macOS, Linux, Android, iOS and tvOS when two threads made the application's first image surfaces at the same moment, as Cairo was built there without atomic operations.
- Fixed `FileDialog` dialogs opened while another is open corrupting each other's paths and memory, as tinyfiledialogs keeps them in the same buffers. A dialog now opens once the one before it closes.
- Fixed `AudioBuffer.readSamples()` of streamed buffers on two threads at once corrupting the list of open readers, so that reads failed or ended the application, and a read closing a reader another thread was decoding with.
- Fixed `lime create project` from a haxelib install making a project that doesn't build, as the template's empty `Assets` folder wasn't in the package, and `lime create extension` leaving out the template's `.gitignore`.
- Fixed a `Timer` made on another thread on native targets never running, or stopping the main thread on HashLink, as threads changed the list of running timers at once (#2628).
- Fixed `new PlatformTarget()` crashing without a project, though its arguments are optional.
- Fixed the first update after a project's own copy of one of Lime's templates, such as `index.html`, was taken out of project.xml deleting the file that Lime's template had just written.
- Fixed assets taken out of a project staying in the application on macOS, iOS, tvOS and Android until the output folder was cleaned.
- Fixed a system environment variable named after a target, such as `android`, still making `if="android"` hold in builds for other targets.
- Fixed a system environment variable that a project removes with `<unset>` still reaching its templates.
- Fixed `setenv()` in HXP projects not replacing a variable the system had already set in what the platform and its templates read, such as `ANDROID_SDK`, and not removing one given `null`.
- Fixed `HXProject.setenv()` with an empty value leaving the variable's old value in the project's environment.
- Fixed templates seeing the host's own values, such as `SET_DESKTOP` and `SET_CPP`, in builds for other targets, as in an HTML5 build.
- Fixed `if="js"` being false in UWP builds, as it was in HTML5 builds.
- Fixed `HXProject.clone()` bringing back defines and target flags the project had removed, and sharing its environment with the project.
- Fixed `--haxelib-NAME=path` with a project that asks for another version of that haxelib taking its include.xml and native libraries from the path but its classes from haxelib, or stopping where haxelib doesn't have the version.
- Fixed an asset whose name only changed its case missing from the next build on Windows and macOS.
- Fixed `-nocolor` not reaching hxcpp on Windows, so C++ builds and `lime rebuild` still printed color codes.
- Fixed `-minify -npx` failing on Windows for a script with a source map, or with `-source-map`, as the `|` in one of the Closure Compiler's arguments was taken for a pipe.
- Fixed `-minify -terser` leaving the source map of the script before it was minified, and no link to it. The map terser makes is now kept, as the Closure Compiler's is.
- Fixed `<module source="" />` giving classes the wrong names where the name of the source folder is in their own path as well, such as `game.Level` in a folder named `game`.
- Fixed `lime test ios -simulator` choosing a Plus, Pro or Pro Max as the standard iPhone that it runs on when no device is named and none is running.
- Fixed `type="bytes"` on an asset nested in an `<assets>` tag of project.xml being ignored, so the asset had the type of its extension, and an unknown type there being ignored with no warning, along with the type of the tag around it.
- Fixed the assets of a `.bundle` folder not being found on HTML5 when the bundle is renamed or comes from a haxelib or an included file, as the application looked for them where they are in the project, and the bundle being read as an ordinary folder where Lime's native library doesn't load.
- Fixed the values a `<meta>` tag sets, such as `${APP_TITLE}`, keeping what the project had before an included file whose `<meta>` replaced it.
- Fixed a `<window background="..." />` that isn't a hexadecimal color, such as `white`, being read as black. It is ignored with a warning, as other values that can't be read are.
- Fixed the tools ending with "launchStoryboard is missing attribute width" for an `<imageset>` whose width or height isn't a number, where they meant to warn and go on.
- Fixed `if` and `unless` being ignored on the `<arg>` tags of `<prebuild>` and `<postbuild>` commands, so every argument was passed.
- Fixed `${...}` not being replaced in the `team-id` and `identity` of `<certificate>`, so the Xcode project was given the text as it was.
- Fixed the `type` of a `<certificate>` in an included file being lost when the project had a certificate already, or when a project was cloned, so AIR packages were signed as the wrong type.
- Fixed `lime config` and `lime setup` writing a value with an `&`, a `<` or a quote, such as a path under `C:\R&D`, as it was, which left a Lime config that isn't XML, so every command ended with an error.
- Fixed `Application.createWindow()` throwing when `context` was given as `null` in its attributes, on native targets and HTML5.
- Fixed `Window.setIcon()` on native targets giving the wrong colors for an image with BGRA or premultiplied pixels, as an OpenFL `BitmapData` has, the whole sheet for an image that is part of a larger one, and crashing for one without pixels.
- Fixed an `AudioSource` on native targets moved to its end or past it with `currentTime` as it played, or given an offset past its sound, playing the whole sound again from the start and never dispatching `onComplete`. It completes, or plays its next loop.
- Fixed an `AudioSource` on native targets that had completed ignoring a `currentTime` set after, which read back as the end while the sound played from its start, and staying at its end after `stop()`.
- Fixed `HTTPRequest` sending two `Content-Type` headers for a `HTTPRequestHeader` whose name was not written `Content-Type` exactly, such as `content-type`, as native servers saw both and browsers joined them into one value.
- Fixed `HTTPRequest` ignoring a `Content-Type` header given in its `headers` unless its `contentType` was set to `null`, as the type every request starts with was sent instead.
- Fixed the progress of a native `HTTPRequest` counting the body of a redirect on the way, and going past its total for a chunked response, whose total was that of a short upload or of the redirect before it. The total is 0 until such a response has ended.
- Fixed `ImageDataUtil.gaussianBlur()` blurring the first pixels of the buffer, as rows of the wrong width, when given a part of an image to blur, or an image that is part of a larger buffer. OpenFL's `DropShadowFilter` with a distance gives it a part when it is drawn in software. The part is blurred alone, and the pixels around it keep their values.
- Fixed `ImageDataUtil.gaussianBlur()` making translucent colors brighter, so an even area of `0x40404040` blurred to white. OpenFL's `BlurFilter` came out too bright at soft edges and over translucent pixels when it was drawn in software. An even color now blurs to itself, whatever its alpha.
- Fixed `Image.threshold()` with a color that has no alpha, such as `0xFF0000`, making pixels of an image that is not transparent see-through, and black in a premultiplied one. They are opaque, as `setPixel32()` and `fillRect()` make them.
- Fixed `Image.threshold()` with `copySource` leaving the image's `dirty` and `version` as they were when it copied pixels but none passed the test, so a texture made from the image was not updated.
- Fixed `Image.copyPixels()` on an HTML5 canvas clearing other pixels than those it copied to, when `destPoint` was not in whole pixels or the image was part of a larger buffer, and `Image.fillRect()` there filling past its rectangle in an image that is part of a larger buffer.
- Fixed `AudioBuffer.dispose()` on HTML5 throwing for a buffer that has no Howl, such as one made with `new AudioBuffer()` and given its own `data`.
- Fixed an audio output that opens but gives no OpenAL context being left open by `AudioManager.init()`, which on HashLink then threw an access violation. It is closed, and tried again as a missing output is.
- Fixed an `AudioSource` on native targets made before `AudioManager.shutdown()` stopping a sound made after `AudioManager.init()` when it was sought, stopped or disposed, as OpenAL gives both the same id. It plays through the new output instead, with the gain it had.
- Fixed `Matrix3.concat()` giving a wrong matrix when given the matrix itself, and `transformVector()` and `deltaTransformVector()` giving a wrong `y` when `result` is the vector they transform.
- Fixed `Image.merge()` and `Image.threshold()` with the image itself as the source, and `Image.copyPixels()` with the image itself as the alpha image, reading pixels they had already written when the pixels moved by less than their size.
- Fixed `Image.getPixels()` with a rectangle of negative width or height failing to allocate its bytes, or giving bytes of 0 where both were negative. It gives no bytes, as for other rectangles with nothing in the image.
- Fixed `Image.fromBase64()` on native targets giving an image without a buffer for data that is not an image, where its documentation says `null`.
- Fixed `Image.resize()` crashing on native targets, and throwing on HTML5, for an image whose width or height is 0, such as one resized to nothing before. The image is clear at its new size.
- Fixed a `ThreadPool` job on the main thread still running after an `onRun` listener canceled it, and a job that calls `cancel()` on its own pool throwing at the next event it sent. The event is ignored, and the job goes on to its end.
- Fixed `ThreadPool.activeJob.duration` being the time on the computer's clock, in seconds, rather than 0 for a job on a thread in `onRun`, and for one canceled with an error before a thread took it.
- Fixed `BackgroundWorker.completed` being `true` while a run was going on, once a canceled run before it sent its completion.
- Fixed a copy of a `Font`, which is what OpenFL's fonts are, having no `strikethroughPosition` or `strikethroughThickness`.
- Fixed `Font.getGlyph(null)` ending the application on Neko and throwing an access violation on HashLink, where `getGlyph()`, `getGlyphs()`, `getGlyphMetrics()`, `renderGlyph()` and `renderGlyphs()` also threw one for a font that has no data, as `new Font()` has none. They give glyph 0, no glyphs or `null`. `getGlyphMetrics()` gives `null` for a glyph the font does not have, where it threw.
- Fixed a typed array made from a `BytePointer` starting at or near the first byte rather than where it points, as its position in bytes was divided by the size of an element in bits. A position that isn't a multiple of the element's size now throws, as it does for the array's own constructor.
- Fixed setting `Window.title` to `null` throwing an access violation on HashLink, and `Window.setTextInputRect(null)` ending the application on Neko. The title is empty then, and the rectangle stays as it was.
- Fixed `HB.shape()` with the `HBFTFont` of a `Font` that has no data, which is `null`, ending the application on Neko and throwing an access violation on HashLink, as `HBBuffer.addUTF8(null)` also did there.

8.3.2 (05/13/2026)
------------------

- Fixed SDL sleep and refined frame timing.
- Fixed failing to capture backspace key on Android.
- Fixed GL objects failing to get garbage collected on HashLink.
- Fixed clipboard failing to update on Android, iOS, iPadOS, and tvOS.
- Fixed big endian issues in `ArrayBufferView`.
- Fixed copying between `ArrayBufferView` instances that have different `bytesPerElement` values.
- Fixed certain OpenGL functions missing from desktop targets that weren't mobile only.
- Fixed broken compatibility with Haxe 3 when using HXP project.
- Fixed default OpenAL backend without include.xml.
- Fixed RunScript o use local haxelib paths.
- Fixed incompatible-pointer-types error when compiling for HashLink/C with gcc 14 or clang 22.
- Fixed webassembly compilation and rendering issues.

8.3.1 (02/16/2026)
------------------

- Added validation for `ANDROID_SDK`, `ANDROID_NDK_ROOT`, `JAVA_HOME` and `AIR_SDK` paths to ensure that they exist and are directories.
- Added verbose log message when rebuilding a Haxelib's tools to show the name of the Haxelib.
- Added warning log message when rebuilding a Haxelib's tools when no rebuild script is found.
- Added warning log message when `<architecture/>` value is unrecognized.
- Added error when attemping to rebuild HashLink for ARM64.
- Added internal exception message to error reported when NDLL loading fails.
- Fixed exception on some targets in `AudioBuffer` when trying to read codec signature string from bytes.
- Fixed `length` value of `Bytes` on HTML5 target when using `Bytes.fromBytes()`.
- Fixed _lime.ndll_ build on systems with GCC 15 compiler.
- Fixed _lime.ndll_ build on ARM64 Linux distributions other than Raspberry Pi OS.
- Fixed `--no-output` behavior in Android build that exited before all architectures were handled.
- Fixed `JNISafety` to make it safe for macro context.
- Fixed warnings when building pixman with Android NDKs before r22.
- Fixed _lime.ndll_ build when using MinGW compiler.
- Fixed format of `PLATFORM` define for Android.
- Fixed support for spaces in paths when building for iOS or tvOS.
- Fixed DCE incorrectly disabling orientation change listeners on Android.
- Fixed value of `context.attributes.hardware` for `HTML5Window` when creating context.
- Fixed SDL submodule build for some Linux distributions including Raspberry Pi OS.
- Fixed emulated `sys.io.File` on Adobe AIR to use `File.workingDirectory` for relative paths, if available.

8.3.0 (11/11/2025)
------------------

- Added `onDisplayOrientation` and `onDeviceOrientation` events to `Application` to detect mobile device orientation changes.
- Added `safeArea` property to `Display` to detect region safe from cutouts and rounded corners.
- Added `rumble()` method to `Gamepad`.
- Added `-json` flag, which works similarly to the `-xml` flag, but outputs types in JSON format.
- Added `layoutInDisplayCutoutMode` to `<config:android>`, which may be set to `default`, `always`, `never`, or `shortEdges`.
- Added support for Windows resource file to set metadata in executable.
- Added `pannerAttr()` method to `Howler` to configure panner node's attributes for a sound or group of sounds.
- Added `addString()` method to `HBBuffer` to properly handle encoding conversions in native code.
- Added `screensize` and `screenDPI` to `<config:air>` to customize the mobile simulator.
- Added `onUncaughtError` event to `ThreadPool` to allow main thread to handle exceptions in `doWork`.
- Added `strikethroughPosition` and `strikethroughThickness` to `Font`.
- Added separate `lime-openalsoft` and `lime-mojoal` defines to help detect which library is used.
- Added `gradle-properties` to `<config:android>` to customize properties for Android Gradle builds.
- Fixed missing `hl-ver` define to configure the Haxe compiler to target Lime's bundled HashLink (unless a custom `HL_PATH` is set).
- Fixed display of preload progress for packed asset libraries.
- Fixed mouse move and mouse up event failing to dispatch outside window bounds when mouse button is down.
- Fixed `hardware` attribute not being set on context creation.
- Fixed some window properties not getting set properly from attributes on window creation.
- Fixed performance issues in `ThreadPool` by overhauling job scheduling.
- Fixed exception on Windows when exiting program by using `SDL_QuitSubSystem` in native code.
- Fixed separate private variables for `visible` and `hidden` that got out of sync.
- Fixed crash on HashLink when passing `NULL` device to OpenAL bindings.
- Fixed many variables that defaulted to `Dynamic` because they did not declare a type and were not initialized.
- Fixed `ThreadPool` throwing an exception when `Application.current` is `null`.
- Fixed old _run.n_ in Haxelib because the CI server did not build it.
- Changed Android rebuild to use NDK r28c for Haxelib to support new 16KB native library aligment requirement.
- Changed Android target SDK version to 35. May require updating to JDK 17 or newer.
- Changed default Android architecture for x86 from x86_32 to x86_64 (can still rebuild x86_32 manually).
- Changed default Android emulator architectures to include ARM64 to better support ARM64 on macOS.
- Changed default Adobe AIR SDK version from 28.0 to 32.0 because 28.0 is no longer available for download from Adobe.
- Changed `minimum-sdk-version` in `<config:android>` to customize the `PLATFORM` or `PLATFORM_NUMBER` values used by Android builds.
- Changed _index.html_ template to use `mobile-web-app-capable` instead of deprecated `apple-mobile-web-app-capable`.
- Removed Linux x86_32 binaries from Haxelib (but can still rebuild them manually).
- Removed custom implementation of `haxe.io.Bytes`.
- Updated bundled HashLink executable version to 1.14.
- Updated SDL submodule to version 2.30.12.

8.2.3 (10/01/2025)
------------------

- Fixed JPEG rendering on 32-bit platforms.
- Fixed application hang in `FileDialog` on Windows by forcing `SINGLE_THREADED` flag.
- Fixed iOS device installation on versions older than iOS 16.
- Fixed how iOS 16 and newer devices are selected for testing to support more available devices.
- Fixed ability to specify the version of a Haxelib when using a local _.haxelib_ repository.
- Fixed exception when initializing vibration on Android and permission was disabled.
- Fixed parent directory incorrectly opened in `FileDialog` if the default path is a directory.
- Fixed Unicode system path conversions on Linux.
- Fixed `password`, `alias`, and `aliasPassword` being assigned incorrectly in Lime tools.
- Fixed crash in `AudioManager` when `alc.openDevice()` returns `null`.
- Fixed references to certain types for stricter rules in Haxe 5.
- Fixed `FFECT_AUTOWAH` typo by adding correct `EFFECT_AUTOWAH` value.
- Fixed exception in `HTML5HTTPRequest` in some environments when `request.upload` is `null`.
- Fixed `EXC_BAD_ACCESS` when decoding PNGs and the bytes are `null` or length is `0`.
- Fixed iOS app sometimes running in iPhone simulator when `<config:ios device="ipad"/>` is specified.
- Fixed iOS app sometimes not starting in simulator by recognizing more valid simulator IDs.
- Fixed incorrect request for confirmation when `-alias` or `-cli` flags are specified.
- Fixed conversions between key codes and scan codes in both directions.
- Fixed memory leak in cURL bindings from header values not getting freed.
- Added `CURLOPT_ACCEPT_ENCODING` option for native HTTP requests.
- Fixed missing macos define when using cpp target on macOS.
- Fixed compatibility with Haxe 3 in `HTML5Thread` and Lime tools.
- Fixed failed static build linking on Windows caused by missing _.lib_ file.
- Fixed failed static builds caused by conflicts between hxcpp's and Lime's mbedtls versions.
- Fixed missing UTF-8 conversion in `hb_buffer_add_utf8`.
- Fixed `Font.getGlyphs()` returning an array of zeroes on HashLink.
- Fixed `Font.getGlyphs()` getting stuck in an infinite loop on encountering an invalid character.
- Fixed `System.getDirectory()` UTF-16 encoding.
- Fixed error not getting displayed when NDK 20 or newer is required for Android.
- Fixed OpenAL Soft build on Android by adding `-std=c++11` option.
- Fixed deprecation warning on Android caused by using deprecated no-arg constructor in `android.os.Handler`.
- Fixed unnecessary `untyped __js__` in `ImageCanvasUtil` because externs are now available.
- Fixed crashes when SDL functions return `NULL` on some targets.
- Fixed `Timer.stop()` performing redundant iterations.
- Added `-cli`, `-alias`, and `-noalias` flags to usage instructions.
- Added instructions to use `lime config remove HL_PATH` to clear a custom HashLink version.
- Changed `non-exempt-encryption` default for iOS from `true` to `false`.
- Removed usage of legacy `MAC_USE_CURRENT_SDK` define in Lime tools when targeting macOS.
- Updated Cairo submodule to version 1.18.2 from a snapshot release.
- Updated HarfBuzz submodule to version 10.2.0.
- Updated cURL submodule to version 7.87.0.
- Updated zlib submodule to version 1.2.13.
- Updated png submodule to version 1.6.46.
- Updated efsw submodule to version 1.4.1.
- Updated tinyfiledialogs submodule to version 3.19.1 and fix compatibility with zenity.

8.2.2 (12/19/2024)
------------------

- Fixed broken breakpoints in HTML5 debug builds.
- Fixed unecessary operations in `Promise` by inlining some getter functions.
- Fixed failure to read `gradle-plugin` attribute in `<config:android>` tag.
- Fixed failed installation of app on iOS Simulator by choosing only simulators that are considered available.
- Fixed `lime test ios` to install and launch on a device when using Xcode 16 or newer.
- Fixed reported version of OpenAL library.
- Fixed memory cleanup when encoding PNG and JPEG images.
- Fixed error reporting `@rpath/libhl.dylib` not found on macOS when using HashLink nightly build.
- Fixed building HashLink on macOS that required cleaning between compiles.
- Fixed `embedBytes()` macro incorrectly running when `embedByteArray()` macro was also running.
- Fixed `ImageDataUtil.copyPixels()` causing crash on HashLink.
- Fixed missing `neko` target flag when cross-compiling to Windows without `-mingw` or `-cpp` flags.
- Fixed occasional failure running Lime tools by switching certain paths from relative to absolute.
- Fixed missing warning when `lime rebuild` commands fail because C++ source is not available from Haxelib.
- Fixed command instructions to specify requirement for absolute paths when setting up a platform.
- Added detection of `-cpp` flag when cross-compiling to Windows, which works like `-mingw`.
- Updated FreeType submodule to version 2.12.1 again. Resolved issues encountered when using this version in Lime 8.2.0.

8.2.1 (11/01/2024)
------------------

- Fixed `Sys.exit()` causing hang instead of exiting application.
- Fixed paths for _.ndll_ files when targeting Raspberry Pi.
- Fixed compiling `BackgroundWorker` when targeting HashLink before Haxe 4.
- Fixed errors compiling `ThreadPool` for HashLink with Haxe 4.0 and 4.1.
- Fixed `Font.renderGlyph` to support 32-bit colors, including alpha.
- Fixed OpenFL line height issues by rolling back FreeType submodule to version 2.9.1.

8.2.0 (10/21/2024)
------------------

- Added Apple Silicon (ARM64) support for macOS target.
- Added new `hlc` target to support compiling for HashLink/C. Both generates C code and compiles to an executable (requires Haxe 4.3.4 or newer).
- Added support for inserting attributes into the `<application/>` or `<activity/>` elements of _AndroidManifest.xml_
- Added `createPerspective()` to `Matrix4`.
- Added `removeLibrary()` to `lime.utils.Assets`, which removes a library, but makes unloading optional.
- Added `SINGLE_THREADED` mode to `ThreadPool`, which is used by default when threading is not available.
- Added `workLoad` property to `ThreadPool` to limit total time spent per frame on green threads.
- Added optional `-noalias` flag to `lime setup` to skip creating the **lime** executable alias.
- Added optional `-nosign` flag to `lime build ios` to skip code signing when targeting iOS.
- Added support for `-64` flag to force compiling for 64-bit Raspberry Pi.without requiring a custom template.
- Added option to configure `preserveDrawingBuffer` on HTML5 target.
- Added LZMA compression to HTML5 target.
- Added automatic deletion of "stale" assets and dependency files.
- Added `VIEW` intents on Android target.
- Added support for `-mingw` flag when cross-compiling to Windows from another operating system.
- Added support for `-cpp` flag when cross-compiling to Linux from another operating system (requires homebrew-macos-cross-toolchains on macOS).
- Added support for `tsa` option in `<config:air>` to pass timestamp URL to Adobe AIR's adt tool.
- Fixed `lime display` command incorrectly printing old _.hxml_ content after _project.xml_ file has been modified, skipping requirement to build project or restart editor to get valid code intelligence.
- Fixed HashLink _.app_ bundles on macOS to include all Homebrew library dependencies, so that they run on computers without Homebrew.
- Fixed `@android:style/Theme.NoTitleBarnull` in generated _AndroidManifest.xml_.
- Fixed `Image` in a web worker by storing it as `DATA` type.
- Fixed cURL C++ to Haxe callbacks when targeting HashLink.
- Fixed icon generation for Android target with `accept-file-intent` config.
- Fixed exception in Lime tools when resolving full path of Neko _.n_ file.
- Fixed keyboard input incorrectly getting enabled by default when creating a new window, which could show an IME when unexpected.
- Fixed `ALC.getContextsDevice()` when targeting HashLink.
- Fixed potentially uninitialized values in `Matrix3`.
- Fixed wrong type for `Socket.objectEncoding` in Flash/AIR externs.
- Fixed `BackgroundWorker` not using threads on HashLink.
- Improved support for Raspberry Pi 64-bit builds.
- Changed custom `haxe.Timer` to fall back to the original in a macro context.
- Changed `Promise` to remove `@:generic` when in a macro context.
- Changed `Matrix3` to be an abstract over `Float32Array`, similar to `Matrix4`.
- Changed Raspberry Pi keyboard shortcut to exit to Ctrl + Esc.
- Changed `-64` and `-32` flags for Intel architectures to `-x86_64` and `-x86_32` to make their purpose more clear (the old flags still work, for now).
- Removed Joystick trackball APIs because they is supported only on Linux, with a single piece of hardware, and will be removed from SDL 3.
- Removed ARMV5 architecture from Android rebuilds by default because hxcpp doesn't support it with NDK versions >= 20.
- Removed 32-bit _liblime.iphonesim.a_ as a default binary because 32-bit iOS is no longer supported by Apple.
- Updated Cairo submodule to version 1.17.6 and point to upstream repository instead of fork.
- Updated cURL submodule to version 7.83.1 and point to upstream repository instead of fork.
- Updated efsw submodule to version 1.2.0 and point to upstream repository instead of fork.
- Updated FreeType submodule to version 2.12.1 and point to upstream repository instead of fork.
- Updated HarfBuzz submodule to version 6.0.0 and point to upstream repository instead of fork.
- Updated libpng submodule to version 1.6.37 and point to upstream repository instead of fork.
- Updated libjpg-turbo submodule to version 2.1.3 and point to upstream repository instead of fork.
- Updated libvpx submodule to version 1.11.0 and point to upstream repository instead of fork.
- Updated libwebm submodule to version 1.0.0.28 and point to upstream repository instead of fork.
- Updated Mbed TLS submodule to version 2.28.7 and point to upstream repository instead of fork.
- Updated MojoAL submodule to commit e08dbf3 and point to upstream repository instead of fork.
- Updated Ogg submodule to version 1.3.5 and point to upstream repository instead of fork.
- Updated OpenAL-Soft submodule to version 1.20.1 and point to upstream repository instead of fork.
- Updated Pixman submodule to version 0.42.2 and point to upstream repository instead of fork.
- Updated SDL submodule to version 2.24.0 and point to upstream repository instead of fork.
- Updated Tinyfiledialogs submodule to version 3.8.8 (still uses fork due to SourceForge limitationss).
- Updated Vorbis submodule to version 1.3.7 and point to upstream repository instead of fork.
- Updated zlib submodule to version 1.2.12 and point to upstream repository instead of fork.

8.1.3 (07/22/2024)
------------------

- Fixed Unicode conversion issues with various APIs, including as clipboard, window text, file dialogs, and fonts.
- Fixed Android builds with the `-emulator` flag that broke when using newer Android SDKs.
- Fixed "Could not link to neko" error message on macOS when lime.ndll is built with Xcode 15.
- Fixed system environment variables with the same name as common targets conflicting with other targets.
- Fixed `<echo/>` and `<log/>` output confusing Haxe's completion server. Now skipped when `display` is defined.
- Fixed `Clipboard.text` incorrectly getting cleared to null when targeting HTML5.
- Fixed integer value parsing in _project.xml_, including immediately reporting errors for invalid values.
- Fixed incorrect path discovery for NDLL files that found source directory instead.
- Fixed missing error message if HXP project class name does not match file name.
- Fixed unspecified behavior from `null` keys in `ObjectPool`.
- Fixed some issues when running Haxe built natively for Apple Silicon.
- Fixed missing cancellation of vibration on Android when app is paused or destroyed.
- Fixed static linking of native curl library on macOS.
- Fixed deprecation warnings in Android Gradle builds.

8.1.2 (03/13/2024)
------------------

- Fixed error handling when failing to get joystick information in html5.
- Fixed error handling when creating `openfl` alias on Linux.
- Fixed error handling when getting information about Haxelibs.
- Fixed error when loading fonts in HL.
- Fixed error when loading grouped music/sound assets.
- Fixed errors when building on Apple Silicon without Rosetta.
- Fixed assets not being loaded when using nested asset tags (e.g., `<assets path="assets"> <image path="MyImage.png" /> </assets>`).
- Fixed VC runtime potentially not being bundled into HL apps built on Windows.
- Fixed error in `AssetsMacro` when building with Haxe 4.3.4 or newer.
- Fixed crash on iOS during network operations.
- Updated howler.js to 2.2.3.
- Removed ARMv7 architecture from Android default architectures.
- Removed deprecated ARMv7 architecture from iOS default architectures.

8.1.1 (11/08/2023)
------------------

- Fixed subset of characters escaped in file paths to fix Android builds on Windows.
- Fixed playback of very long sounds by changing arithmetic to avoid integer overflow.

8.1.0 (10/16/2023)
------------------

- Added `visible` property to `Window` to allow it to be shown and hidden
- Added `opacity` property to `Window`
- Added `minWidth`, `minHeight`, `maxWidth`, `maxHeight`, `setMinSize()`, and `setMaxSize()` to `Window`
- Added new `onShow` and `onHide` events to `Window`
- Added support for _include.hxp_ file in libraries, similar to _include.xml_
- Added support for multiple file extension filters on `FileDialog` operations
- Added `-eval` option to run Lime tools without Neko
- Added `-terser` option to Lime tools for html5 builds to optionally use Terser minifier
- Added `-npx` option to Lime tools to run minifiers, or Electron, using `npx` instead of the bundled versions
- Updated the bundled version of Node.js to 18 LTS for the html5 target's HTTP server
- Exposed more information to _project.xml_, such as `${project.host}` and `${config.android.target-sdk-version}`
- Updated the Android Gradle plugin
- Disabled pointer tagging on Android
- Fixed issues in `emscripten` target and renamed it to `webassembly`
- Fixed unpopulated `responseData` on `HTTPRequest` when server returns error status code
- Fixed `Clipboard` contents being empty when app starts up on Windows and macOS
- Fixed Unicode string conversion for `alert()` method on `Window` on HashLink target
- Fixed asset cache clearing when unloading asset library
- Fixed incorrect timer pause and resume behavior when window goes into background and back to foreground
- Fixed _.app_ file extension for macOS when building Adobe AIR captive runtime bundle
- Fixed incorrect "Lime Application" window title for Adobe AIR applications
- Fixed null check when opening file with `FileDialog`
- Fixed expired Adobe AIR debug certificate
- Fixed Haxe 3 compatibility for enum abstracts
- Fixed running native apps with current working directory that does not match the program directory
- Fixed assets being incorrectly located from `Sys.programPath()` instead of `System.applicationDirectory`
- Fixed timing on html5 target by using `performance.now()` so that system clock changes don't cause issues
- Fixed parsing of JNI class names
- Fixed cleanup when windows are closed and the Lime application exits
- Removed the defunct Kha backend

8.0.2 (05/31/2023)
------------------

- Resolve new `@:enum abstract` warnings for Haxe 4.3 by replacing with `enum abstract`, if current Haxe version supports it
- Resolve new `@:extern` warnings for Haxe 4.3 by replacing with `extern`, if current Haxe version supports it
- Fixed HTTPS requests failing on macOS by updating cURL and mbedtls dependencies
- Fixed calling `JNI.callMember()` and `JNI.callStatic()` with more than 7 arguments
- Fixed DPI detection on Android by using `getDisplayMetrics()`
- Fixed passing `null` or empty string for default library to `Assets.registerLibrary()` to be more consistent with other APIs
- Fixed failed Lime tools build with some Haxe versions by removing `-D no-inline`
- Fixed Haxe argument type of OpenAL `alFilteri` wrapper that should be `Int` instead of `Dynamic`
- Fixed bad UTF string conversion for `FileDialog` that sometimes displayed incorrect characters on some platforms
- Fixed HTTP request status 400 being incorrectly treated as successful on html5 target
- Fixed failed Adobe AIR for iOS build on Windows by removing check for simulators, which are available on macOS only
- Fixed detection of default iPhone simulator to avoid exceptions and support future versions of Xcode
- Fixed conflict between `window.Image` and `lime.graphics.Image` when using Genes on html5 target
- Fixed exception in Lime tools if assets directory does not exist
- Removed legacy `armv7` from default iOS target architectures because it now results in an error (now defaults to `arm64`)
- AIR for iOS or Android may specify `listen="port"` in `<config:air/>` element to use USB debugging instead of wifi debugging
- Improved fix for text fields updating properly on Android devices with html5 target
- Replaced "Could not find Neko API interface" error message with more detailed explanation and instructions

8.0.1 (02/21/2023)
------------------

- Fixed error where low-priority SVG icons (such as the Flixel icon) would override normal- or high-priority PNGs
- Fixed `NativeHTTPRequest` buffer management for neko
- Fixed text field losing focus after copying in HTML5
- Fixed extra or missing slashes in certain cases when loading assets
- Fixed `Assets.isLocal(null)` not checking all asset types
- Fixed getting `Clipboard.text` on Linux
- Fixed building `-static -debug` Windows apps
- Fixed sounds playing twice on iOS
- Fixed command line arguments not being passed to HashLink on macOS
- Fixed a null pointer exception when setting sound position in HTML5
- Fixed cURL not resending data if there's a redirect
- Fixed `FileDialog` behavior when filtering by multiple file extensions, or 0 file extensions
- Fixed error when importing `JNI` during a macro while building for Android
- Fixed building `-static` Linux apps
- Fixed crash when compiling iOS apps with no background color
- Fixed `System.openFile()` on Linux
- Fixed requiring a keystore to sign AIR apps
- Fixed requiring a path to create a keystore
- Fixed HTML5 text fields not updating promptly on Android devices

8.0.0 (08/30/2022)
------------------

- Updated HashLink to version 1.12
- Updated Android minimum SDK version to 21
- Updated Electron template to version 18
- Updated HTML5 to high DPI by default
- Added `--template` command line option to Lime tools
- Added `--appstore` and `--adhoc` command line options for AIR on iOS to Lime tools (to match iOS native)
- Added `-air-simulator` command line option for AIR to Lime tools (avoids packaging full AIR app)
- Added `<config:air profile="value"/>` to optionally support custom AIR profiles in simulator
- Added `setTextInputRect` to `Window` to specify a rectangle that has focus for text input
- Added `JNISafety` to improve JNI communication on Android
- Added `manageCookies` to `HTTPRequest` to support cookies on native platforms (only session for now)
- Added `pitch` property to `AudioSource`
- Added `-Delectron` flag to Electron builds so that it's possible to use `#if electron`
- Added icon priorities to allow a library to provide a default icon that the user can override
- Improved HashLink _.app_ file generation on macOS
- Improved performance of `HTTPRequest` on native platforms with better buffer management
- Improved support for Android 12 (SDK 31) and newer
- Improved output file size if no assets are defined (sets `disable_preloader_assets` define)
- Improved stage sizing on Electron (defaults to `0` for fluid width/height, same as regular browsers)
- Fixed garbage collector crash issue on iOS 12
- Fixed iOS build that failed because of missing _Metal.framework_ dependency
- Fixed switching between light and dark modes on Android destroying the Lime activity
- Fixed `getCurrentTime` on `AudioSource` for streaming sounds on native platforms
- Fixed wrong types on `NativeMenuItem` Flash externs
- Fixed set clipboard when `null` is passed (now changes to an empty string automatically)
- Fixed warnings for deprecated "devicemotion" events on Firefox
- Fixed incompatibility with "genes" Haxelib to allow generating JS Modules

7.9.0 (03/10/2021)
------------------

_Notice: We are moving from our custom build server to Github Actions for releases._
_As a result, official releases support only current macOS versions. Earlier macOS_
_releases are still supported when building Lime from the source._

- Updated support for Haxe 4.2
- Updated the default iOS deployment to 9.0
- Updated `ios-deploy` tool to support newer iOS and Xcode versions
- Added `failIfMajorPerformanceCaveat` setting for window (default false)
- Added bindings for OGG Vorbis on the HashLink target
- Improved iOS target to exclude Core Bluetooth framework
- Improved the performance for AIR application boot times
- Improved error message when attempting to use HashLink target on Haxe 3
- Fixed support for Android screen orientation
- Fixed touch support on Android hardware that return unusual touch IDs
- Fixed an issue with excess bytes saved from `FileDialog` on HTML5
- Fixed null-termination issues on strings returned from `lime.system.System`
- Fixed support for IEM input text on HTML5
- Fixed audio stutter on HTML5 when `force-html-audio` is defined

7.8.0 (06/24/2020)
------------------

- Updated to SDL 2.0.12
- Updated Google Closure to v20200315
- Added support for *.xcframework dependencies on iOS
- Added support for merging "-Info.plist" files from native extensions on iOS
- Fixed warnings when compiling on HTML5 using Haxe 4.1
- Fixed HTML5 focus to return to previous element after using `lime.app.Clipboard`
- Fixed an unnecessary `setTextInputEnabled` workaround on Android
- Fixed return type for `gl.getParameter(GL.RENDERBUFFER_BINDING)`
- Fixed old default iOS simulator version
- Fixed the search string for HaxeObject/JNI to be more precise
- Fixed support for building using `-Djs-es=6`

7.7.0 (01/27/2020)
------------------

- Updated SDL with a patch for high DPI resolution on macOS
- Updated tinyfiledialogs with a Unicode patch on Windows
- Updated macOS to use OpenAL-Soft (rather than deprecated Apple OpenAL library)
- Added missing properties/methods to `lime.utils.ArrayBuffer`
- Added support for NVX_gpu_memory_info OpenGL extension
- Added support for using launch storyboards instead of launch images on iOS
- Updated Android template to use Gradle 5.6.3 and Android Gradle Plugin 3.5.1
- Improved `Assets.unloadLibrary` to allow unloading the default asset library
- Improved HTML5 WebGL to fallback to canvas if "major performance caveat"
- Improved the Electron output template to work without `-lib hxelectron`
- Improved support for x86-64 on Android target
- Improved handling of asset library root paths
- Improved garbage collection performance on `GLRenderbuffer`
- Fixed "auto" window orientation in the AIR template
- Fixed launch of iOS simulator on some systems
- Fixed support for `Clipboard` on HTML5
- Fixed minimize/maximize on some desktop windows that are not resizable
- Fixed `Image.fromBitmapData` to set `buffer.transparent`
- Fixed some issues when toggling fullscreen on Android
- Fixed a potential crash when getting the system locale on iOS or macOS
- Fixed cleanup of Howler.js sounds after they are stopped
- Fixed `FileDialog` to not return as completed if the path is an empty string
- Fixed the default launch screen sizes on the iOS target
- Fixed Gradle paths to jcenter/Google for HTTPS support

7.6.3 (09/11/2019)
------------------

- Fixed copying of 64-bit binaries when using Neko on Windows with Haxe 4
- Fixed support for both 32- and 64-bit Neko on Windows (for Haxe 3 and 4)
- Fixed support for loading `HTTPRequest` data using the HL target

7.6.2 (09/05/2019)
------------------

- Fixed support for 64-bit Neko on Windows (included in Haxe 4 RC 4)

7.6.1 (09/04/2019)
------------------

- Fixed support for array-based form parameters when making HTTP requests
- Fixed incorrect default root path for asset manifests on some platforms
- Fixed a crash on the HL target when pasting non-text data

7.6.0 (08/20/2019)
------------------

- Updated support for Haxe 4 dev versions
- Updated SDL to 2.10
- Updated the default Android target API to 28 (per Google guidelines)
- Updated HashLink support to 1.10 (requires Haxe 4 RC3 or greater)
- Added official support for Android ARM64 architecture
- Added ARM64 as a default architecture in Android builds
- Added `lime.utils.AssetBundle` for standard compressed libraries
- Added support for pure JSON-based asset manifest data
- Added AMD support to generated JavaScript output
- Added `remove` to `lime.utils.ObjectPool`
- Added initial support for `window.onMove` on the AIR target
- Improved the performance of `Image.loadFromBytes` on HTML5
- Improved `DataPointer` to be a more reliable implementation in JavaScript
- Improved support for pre-generated asset libraries
- Improved the same origin check for `HTTPRequest` data-based URIs
- Improved the native main loop behavior on the Android target
- Fixed a compile error when using `flash.system.SystemIdleMode`
- Fixed issues with WebGL on the HTML5 target caused by `DataPointer`
- Fixed an issue where antialiasing was always enabled on HTML5
- Fixed the behavior of `image.copyPixels` in a few cases
- Fixed minor issues when using the `-npm` HTML5 template

7.5.0 (05/14/2019)
------------------

- Update version

7.4.0 (05/14/2019)
------------------

- Renamed the "ndll" folder to "lib"
- Updated SDL to latest development version
- Updated the minimum target Android API from 14 to 16
- Added support for CMYK JPEG decoding on native platforms
- Added an `-npm` option for HTML5 to use Webpack
- Added "hashlink" as an alias for the HL target
- Improved the Zlib default compression level
- Improved support for WinRT applications
- Improved the internal blur implementation
- Improved support for native joystick connection/disconnection
- Improved the output HTML5 script wrapper with better Haxe 3.2 support
- Fixed the values in `lime.ui.MouseButton` to match Lime's historic values (zero based)
- Fixed issues effecting proper `Image` pixel-level APIs when targeting HL
- Fixed a missing button value when dispatching HL mouse events

7.3.0 (04/01/2019)
------------------

- Updated support for Haxe 4 dev versions
- Updated SDL to 2.0.9
- Updated howler.js to 2.1.1
- Added initial display options to improve debugging with VS Code
- Added initial HashLink 1.9 support (requires Haxe 4 dev)
- Added initial support for embedding HTML5 projects in unique isolated JS closures
- Added support for appending dependency JS scripts to the application file
- Added initial support for haptic feedback on HTML5
- Improved `lime display` when `lime build` has not been called
- Improved support for WinRT native builds
- Improved the behavior of `URLRequest` to re-use `Bytes` when writing
- Improved the performance of `URLRequest` on native platforms
- Improved `window.onDropFile` with an initial workaround for HTML5 support
- Moved internal code style to use the Haxe "formatter" library for consistency
- Fixed possible incorrect names in generated package.json for Electron output
- Fixed support for building for Android using ARMv5 or ARMv6 only
- Fixed the event types in `lime.system.ThreadPool`
- Fixed a possible rounding error when calculating application update times
- Fixed cases where HTML5 canvas was not properly enabling image smoothing
- Fixed the behavior of `threadPool.minThreads` to keep threads active
- Fixed incorrect extern in "lime/graphics/opengl/ext" classes on HTML5
- Fixed incorrect `imageBuffer.bitsPerPixel` handling in `Font.renderGlyph`
- Fixed incorrect offset when using `image.copyPixels` with an alpha image
- Fixed Java `HaxeObject.create` to return `null` if handle is `null`
- Fixed exposure of generated `__ASSET__` classes to display completion

7.2.1 (01/07/2019)
------------------

- Updated howler.js to 2.1.0
- Improved the internal HTTP request limit for better transfer speed on HTML5
- Improved the performance for native HTTP requests
- Improved the quality of embedded font meta-data on the HTML5 target
- Improved `lime.utils.Assets` to allow disabling or setting the cache break number
- Fixed `Window` to not dispatch `onClose` on HTML5 (due to some mobile browsers)
- Fixed ability to cancel context menus on HTML5 when they occur on mouse down
- Fixed font support for some video game console targets

7.2.0 (12/04/2018)
------------------

- Improved support for Haxe 4 preview 5
- Improved detection of HTML5 browser key codes to convert to Lime key values
- Improved support for Turkish lowercase values in `lime.text.UTF8String`
- Improved `HTTPRequest` with `-Dallow-status-0` to allow code 0 as success
- Improved project XML to allow `<window background="null" />` or `"transparent"`
- Improved `fileDialog.save` support optional MIME types on HTML5
- Improved munit support by enabling headless testing on the AIR target
- Improved the Electron target template with minor updates
- Improved the standard index.html template for cases when the window is transparent
- Improved performance when converting `lime.utils.DataPointer` on the C++ target
- Improved support for native `Clipboard` events
- Improved use of the `-rebuild` flag when targeting Neko on Windows
- Fixed a memory leak when certain kinds of bytes were loaded from disk
- Fixed a possible multi-thread crash in Lime native Bytes
- Fixed the failure case when loading corrupted PNG images
- Fixed an issue where `window.cursor = null` did not hide the cursor on HTML5
- Fixed cases where the HTML5 backend attempted to cancel non-cancelable events
- Fixed support for `Font.renderGlyph` and `Font.renderGlyphs`
- Fixed an error in `haxe.Timer` if `System.getTimer` returned 0
- Fixed native libraries to build with SSE3 support for better performance
- Fixed use of the `-Ddom` define to force HTML5 DOM render mode

7.1.1 (10/02/2018)
------------------

- Improved the timing on native `HTTPRequest` to process more quickly
- Improved handling of `haxe.Timer` to pause and resume when the application suspends
- Fixed `lime rebuild mac` using Xcode 10 (disabled 32-bit rebuilds by default)
- Fixed an issue in the newer howler.js library regarding IE support
- Fixed a regression in older desktop CPU support
- Fixed an issue when using larger than 64-bit background color values on Flash
- Fixed `context.antialiasing` setting on HTML5 `Window`

7.1.0 (09/26/2018)
------------------

- Updated Harfbuzz to 1.8.8
- Updated OpenAL to 1.19.0
- Updated howler.js to 2.0.15
- Updated build configuration of pixman to better support each platform
- Added `application.meta.version` to the default application template
- Added support for `<undefine name="" />` for undefining values
- Added support for `<window title="" />` in project.xml
- Renamed `cairo.operator` to `cairo.setOperator`/`getOperator` on Haxe 4 builds
- Updated `lime.text.Font` to allow for changes to the font metric meta values
- Removed `-Ddisplay` on `lime display` output for better cached compilation
- Removed prefixes on `imageSmoothingEnabled` internally to remove HTML5 warnings
- Improved use of howler.js to enable sound position
- Improved HTML5 support for certain MP3 audio files
- Improved `Image.loadFromBase64`/`Image.fromBase64` to work on non-HTML5 platforms
- Fixed a possible error when processing directories ending in ".bundle"
- Fixed an issue where multiple `HTTPRequest` instances on native could hang
- Fixed support for `<library type="zip" />` as an alias for type "deflate"
- Fixed minor issues in `TextField` when working with non-UTF8 `String` values
- Fixed use of specific iOS target devices in the AIR project template
- Fixed an exception caused in garbage collection for cURL requests
- Fixed an issue when using `window.readPixels` on HTML5
- Fixed possible exceptions when working with Harfbuzz languages
- Fixed a minor encoding issue in `image.encode (BMP)`
- Fixed setting of `window.parameters` using `WindowAttributes` on creation
- Fixed default use of Visual Studio Community when older versions are installed
- Fixed an exception when checking locale on certain iOS devices
- Fixed compiler errors when using `webgl2.texImage2D` with certain parameters
- Fixed use of WebGL 2, when available, as the default context on HTML5
- Fixed support for `-static` native builds for Windows
- Fixed an issue where `Assets` cache breaking was not working properly
- Fixed compilation issues in Haxe 4 development builds

7.0.0 (08/09/2018)
------------------

- Major API re-design to improve workflow outside of command-line tools
- Migrated the core of the command-line tools into a new project called HXP
- Updated Freetype to 2.9.1
- Updated Android minimum SDK to API 14 and the default target SDK to API 26
- Updated window defaults to always enable depth and stencil buffers
- Updated window defaults to use a 32-bit (instead of 16-bit) backbuffer
- Removed `lime.graphics.Renderer`, functionality moved to `Window`
- Removed `lime.app.Config`, moved `app.frameRate` to `Window`
- Removed `lime.graphics.format.*`, functionality moved to `image.encode`
- Removed `lime.utils.compress.*`, functionality moved to `lime.utils.Bytes`
- Removed `lime.ui.Mouse`, functionality moved to `Window`
- Renamed `lime.app.Preloader` to `lime.utils.Preloader`
- Removed `lime.text.TextLayout`, replaced with native Harfbuzz bindings
- Moved `lime.project` types into `lime.tools`
- Moved `lime.utils.GLUtils` functionality to `GLProgram` and `GLShader`
- Added new `lime.graphics.RenderContext` with more lightweight API bindings
- Divided OpenGL support into separate `OPENGL`, `OPENGLES` and `WEBGL` types
- Compatibility APIs are provided in one direction (GL -> GLES -> WebGL)
- Added `lime.ui.WindowAttributes` with broader context creation control
- Sub-classing `Application` now requires no `window` argument for most methods
- Multi-window applications should listen to `app.onWindowCreate` instead
- Added support for Haxe Eval target, and beta support for HashLink (on dev)
- Added Windows 64-bit support, Android ARM64 support, progress on WinRT support
- Added bindings for the Harfbuzz native text layout library
- Added `lime.ui.MouseButton` and `lime.ui.MouseWheelMode`
- Added MojoAL support (as an alternative to OpenAL-Soft) in dev builds
- Added cURL Multi support
- Added support for `<config:air languages="" />`
- Exposed `window.stage` and `window.element` on Flash/HTML5 targets
- Improved native build times by not relying on macros for CFFI
- Improved mouse event bindings, improved consistency of mouse wheel behavior
- Improved HTML5 fullscreen exit to dispatch a restore, not a resize event
- Improved `lime.math.*` classes to allow for less GC activity
- Improved support for Electron on Linux to allow for WebGL on more drivers
- Improved quality for HTML5 frame rate when set to lower than VSync
- Improved `HTTPRequest` to dispatch a progress event when loading locally
- Fixed some cases where allocation could occur during native GC
- Fixed use of future.then when the result is an error condition
- Fixed issues with some of the equations in `lime.math.*`
- Fixed warning in Chrome caused by default HTML5 template
- Fixed unnecessary AL cleanup message on exit
- Fixed replay of existing native AudioSource sounds
- Fixed Unicode paths on Windows when returning paths from the system
- Fixed pasting Clipboard data when application first launches
- Fixed webfont loading on mobile Safari
- Fixed issue with AL.source3i types
- Fixed support for iOS entitlements paths that include spaces

6.4.0 (06/01/2018)
------------------

- Updated NPM dependency to `file-saver` from `file-saverjs`
- Updated Android ARMv7 builds to use `armeabi-v7a` instead of `armeabi-v7`
- Added (Beta) support for `electron` (`html5 -electron`) target
- Added `window.onExpose` event (useful when not rendering every frame)
- Added `raspberrypi` or `rpi` as a target alias
- Improved `Locale` to better handle `en_US-en` style strings
- Improved handling of iOS locale values
- Improved support for current Xcode versions by using an `.entitlements` file
- Improved support for mouse "release outside" behavior on HTML5
- Improved support for current Raspberry Pi OpenGL/EGL libraries
- Improved Android Gradle template to include Maven for native extensions
- Improved error handling when a library handler does not execute properly
- Fixed crash in `ObjectPool` when setting initial size
- Fixed setting `powerOfTwo = true` for an `ImageBuffer` with a canvas source
- Fixed SWF font generation to limit kerning values to the SWF spec maximum
- Fixed some cases where `HOME` environment variable might return `null`

6.3.1 (05/11/2018)
------------------

- Improved support for \*.bundle libraries within an asset folder
- Improved the output of `lime help`
- Fixed the behavior of `<define />` to behave like `<haxedef />` + `<set />`

6.3.0 (05/04/2018)
------------------

- Updated SDL to 2.0.8
- Updated howler.js to 2.0.9
- Updated Android NDK platform to a minimum of API 14
- Updated macOS minimum support version to 10.9
- Added support for `-D foo` in addition to `-Dfoo`
- Added support for `--` in addition to `-args` for runtime arguments
- Added catching of key/value runtime arguments as `window.config.parameters`
- Added support for `--window-` flags at runtime on Lime applications
- Added a workaround to fix memory leaks in Apple's OpenAL implementation
- Added initial HTML5 accelerometer sensor support
- Added support for exporting multiple iOS IPA types when using `lime deploy`
- Added `ENHANCED` profile to AIR extern types
- Improved the behavior of `lime setup`
- Improved the output of `lime help`
- Improved failed sound loading on HTML5 to print a runtime warning
- Improved support for multiple threads in OpenAL, Cairo and cURL GC
- Improved the generation of webfonts to ignore non-essential formats
- Improved behavior when calling closure compiler to minify JS
- Improved `openfl.Vector` to typed array conversion to support OpenFL 8
- Improved `Assets.getPath` to return the first path if using a path group
- Improved support for `KHR_debug` in OpenGL
- Improved handling of errors within OpenAL generation of sources and buffers
- Improved window focus mouse clicks to still fire an event
- Improvde handling of disposed native `AudioSource` objects
- Improved support for opening files with spaces in the path
- Improved the Gradle template to use jcenter instead of maven for dependencies
- Fixed detection of font family names on some Android 4.x devices
- Fixed support for `-dce full` with `embed=true` assets on native
- Fixed a small memory leak in Zlib compress
- Fixed a small memory leak when using cURL request headers
- Fixed a small memory leak in `gamepad.guid`
- Fixed support for a software fallback when GL support is too old
- Fixed a regression in support for static desktop builds
- Fixed a possible garbage collection issue in cURL support
- Fixed calling `UTF8String.substr()` internally without a length field
- Fixed request of keyboard input on WebKit when in fullscreen
- Fixed a possible issue when building on macOS with spaces in the Lime directory
- Fixed the behavior of `embed="false"` assets on HTML5
- Fixed a possible race condition in `-Dsimulate-preloader` on Flash target
- Fixed support for additional iOS icon sizes
- Fixed fullscreen text input on WebKit browsers
- Fixed an issue using `Image.fromBase64` in ES6/NPM-based builds
- Fixed disabling of vsync on native targets when not desired

6.2.0 (02/16/2018)
------------------

- Added new implementation of `Font.renderGlyphs` for native platforms
- Added generation of font metrics for embedded HTML5 fonts
- Improved support for ANGLE builds on Windows
- Improved accuracy of file seeking in streaming OGG Vorbis sounds on native
- Fixed regression in `renderer.readPixels` when using an OpenGL renderer
- Fixed addition of an empty character when using arrow keys on HTML5 text input
- Fixed fallback for OpenGL ES 2.0 on older iOS devices when 3.0 is not available
- Fixed using environment variables to define the path to the Emscripten SDK
- Fixed letting the user focus outside a Lime embed when text input is enabled
- Fixed `FileDialog.save` to require FileSaver.js when using CommonJS

6.1.0 (02/07/2018)
------------------

- Added OpenGL ES 3.0 support on iOS
- Added `System.deviceVendor` and `System.deviceModel`
- Added `System.platformLabel`, `.platformName` and `.platformVersion`
- Added support for `<config:html5 dependency-path="lib" />`
- Added support for `<config:air sdk-version="25.0" />`
- Improved garbage collection behavior in `lime.net.curl.CURL`
- Improved performance when requesting static `System` values repeatedly
- Improved Xcode template for iPhone X and Xcode 9.2
- Renamed `-Dmodular` to `-Dlime-modular` (to allow for using lib modular)
- Fixed a possible crash in `ImageDataUtil.gaussianBlur`
- Fixed an iOS template path for "haxe/Build.hxml"
- Fixed an issue when setting volume in HTML5 before playback starts
- Fixed default framebuffer binding when using iOS simulator
- Fixed support for properly detecting MP3 format in some files
- Fixed support for builds on macOS/Linux when `$HOME` variable is not present
- Fixed crash in continuous-testing when no window can be initialized

6.0.1 (01/16/2018)
------------------

- Minor fix for `haxelib run openfl setup` command-line alias installation

6.0.0 (01/15/2018)
------------------

- Added `-watch` for simple \*.hx file watching support on commands
- Added support for OpenAL effects extension where available
- Added support for forcing a WebGL 1 context at runtime
- Added support for defining an HTML5 DOM renderer at runtime
- Added support for automatic iOS device provisioning and registration
- Added improved support for CommonJS output
- Improved support for the `haxe-modular` library
- Improved support for haxelibs that define `classPath` in haxelib.json
- Improved performance of `image.copyPixels` on HTML5 when image is not a canvas
- Improved use of external libraries when using CommonJS
- Improved the quality of locale values returned on Windows
- Improved handling of null responses in `HTTPRequest`
- Improved `ObjectPool` to not use generics on HTML5 for better file size
- Fixed issues preventing compilation of tools for Node.js
- Fixed use of `rootPath` when loading packed asset libraries
- Fixed launch image sizes for iPhone X
- Fixed support for `-Dnocffi` when compiling CLI tools
- Fixed a possible range error in `DataPointer`
- Fixed a minor debug message when HXCPP "std" is statically linked

5.9.1 (11/30/2017)
------------------

- Updated howler.js with minor fixes for IE11 and Firefox browsers

5.9.0 (11/29/2017)
------------------

- Added support for {{variable}} substitution in template file/folder names
- Added support for packed asset libraries, with optional compression
- Added initial support for Adobe native extensions (ANE) for AIR
- Added `-Dlime-default-timeout` to override the default HTTPRequest timeout
- Added a prompt for keystore password on Android if no password is provided
- Added a hint to request a discrete GPU on dual-GPU Windows systems
- Added a general "ios/template" template path for copying additional files
- Added ability to export iOS `-archive` on build
- Added ability to `lime deploy ios` and output IPA for store or ad-hoc
- Improved `-verbose` to be ignored by default on `lime display` for IDEs
- Improved iOS launch image list to support iPhone X fullscreen resolution
- Improved CSS font generation to skip formats that are not able to convert
- Improved the behavior of `<window resizable="false" />` on HTML5
- Fixed handling of HTTP status 0 as an error when not running on Tizen HTML5
- Fixed an issue with `ContextMenuItem`/`NativeContextMenuItem` for Flash/AIR
- Fixed the AIR target install folder if `<meta company="" />` is empty
- Fixed reference to the `EMSCRIPTEN_SDK` when targeting Emscripten/WebAssembly
- Fixed an issue with double playing of sound on Firefox using howler.js
- Fixed a possible error in some web browsers when reloading the current page
- Fixed handling of the newer iOS simulator and file extensions for AIR builds
- Fixed return to Android fullscreen when dismissing an on-screen keyboard
- Fixed a minor naming issue when using newer HXCPP and MSVC for static builds
- Fixed setting of "ios" and "android" project values when using AIR iOS/Android
- Fixed handling of Haxe version output with newer Haxe development build

5.8.2 (11/10/2017)
------------------

- Updated cURL to 7.56.1 and changed SSL library from axTLS to mbedTLS
- Updated howler.js to 2.0.5, FileSaver.js to 1.3.3
- Added `-Dcurl-verbose` for additional cURL debug info in native `HTTPRequest`
- Improved support for `<window color-depth="32" />` on HTML5 target
- Improved `renderer.readPixels` on native platforms to allow transparency
- Fixed the behavior of `<asset path="Assets" library="default" />`

5.8.1 (11/06/2017)
------------------

- Added support for `AudioBuffer.fromBytes` on HTML5
- Added initial support for `fileDialog.save` on HTML5 (using FileSaver.js)
- Added initial support for native extensions on the Adobe AIR target
- Improved the behavior of missing webfonts to no longer crash a web application
- Improved `window.onClose` to be cancelable on HTML5
- Improved tools to print warning for unrecognized `<asset type="" />` values
- Fixed support for Adobe AIR where `nativeWindow` is `null`

5.8.0 (10/24/2017)
------------------

- Added `httpRequest.withCredentials` for sending cookies with web requests
- Added initial support for `Touch.onCancel` events
- Restored `false` as the default `httpRequest.enableResponseHeaders` value
- Improved image loading to better support progress events on some browsers
- Improved support for `HTTPRequest` headers on native platforms
- Improved the handling of `lime.utils.Log` output on web browsers
- Improved `lime.utils.ObjectPool` to allow abstract types
- Improved AIR builds to support the `<certificate />` tag for signing
- Improved the default window size for AIR output for mobile platforms
- Improved AIR template to respect `<window allow-high-dpi="" />` for iOS
- Improved AIR template to support additional icon sizes for mobile
- Fixed the behavior of tailing the `trace` log on Windows/Flash target
- Fixed HTML5 "same origin" calculation for CORS requests
- Fixed return to Android fullscreen after losing window focus
- Fixed support for `ANDROID_GRADLE_TASK` with command-line arguments
- Fixed support for relative provisioning profile paths for AIR target

5.7.1 (10/12/2017)
------------------

- Updated default `MACOSX_DEPLOYMENT_TARGET` on macOS to 10.7
- Improved native `HTTPRequest` to complete as error if response status is error
- Fixed `HTTPRequest` to treat HTTP status code 400 as an error

5.7.0 (10/10/2017)
------------------

- Updated Freetype to 2.7.1, compiled with Harfbuzz/PNG support enabled
- Added initial Adobe AIR backend support for multiple windows, alerts, etc
- Added `threadPool.onRun` to be notified when work is about to be run
- Added `ModuleHelper.addModuleSource` to improve JS modules from HXP projects
- Added initial Dockerfile script
- Added a polyfill for `performance.now()` to restore iPhone 4 HTML5 support
- Improved Raspberry Pi support by adding "Escape" as a default key to exit
- Improved support for non-premultiplied alpha in `imageDataUtil.gaussianBlur`
- Improved native `HTTPRequest` to size bytes initially based on Content-Length
- Improved support for Xcode 9.1
- Improved support for combined characters in `TextLayout`
- Fixed setting of `MACOSX_DEPLOYMENT_TARGET` on macOS
- Fixed support for resolving iOS provisioning profiles for AIR/iOS on Windows
- Fixed the addition of the HTML5 default cache break string for assets
- Fixed default asset type assignment for files with upper-case file extensions
- Fixed support for Raspberry Pi
- Fixed `threadPool.onProgress` to dispatch in the proper foreground thread
- Fixed native `HTTPRequest` to calculate timeout from when requests run

5.6.0 (09/26/2017)
------------------

- Added `lime.system.FileWatcher` for notifications of file events
- Added support for color output on the Windows 10 standard command prompt
- Added support for `lime config NAME VALUE` to add/set config values
- Added initial template support for `lime test winjs` for HTML5/UWP support
- Updated haxe.io.Bytes to match current official version
- Improved key events to always set the key modifier on alt/ctrl/shift key press
- Improved support for Adobe AIR iOS and Android builds
- Improved Android builds to minimize to background on back button and not exit
- Improved Linux target to build without HXCPP liblinuxcompat.a
- Improved support for setting `-dce` on the command-line
- Fixed support for setting `--window-minimized`, maximized and hidden using CLI
- Fixed escaping of spaces in Windows paths
- Fixed the behavior of `image.copyPixels` using an alpha image
- Fixed the class path order when embedding Flash assets in certain conditions
- Fixed support for Tizen HTML5 applications
- Fixed progress event update on HTML5 HTTPRequest uploads
- Fixed `ImageHelper.resizeImage` to properly handle null parameters

5.5.0 (09/12/2017)
------------------

- Added an instance-based API for cURL (such as `new CURL ()`)
- Added `<config:ios non-exempt-encryption="true" />` setting value
- Added generation of source map when minifying HTML5 on debug
- Deprecated `lime.net.curl.CURLEasy` in favor of `CURL`
- Updated tinyfiledialogs to 2.9.3
- Updated bundled Google Closure Compiler to v20170806
- Improved the functionality of `System.endianness`
- Improved Adobe AIR `deploy` command to generate a \*.bundle file
- Improved the behavior of native HTTPRequest for better memory management
- Fixed endianness issues in `image.setPixels`
- Fixed support for `image.copyPixels` using alpha image and offset point
- Fixed support for newer HXCPP, including dynamic libs only on Haxe 3.2.1
- Fixed ability to exclude default architectures on builds
- Fixed support for `<window fullscreen="false" />` on Android
- Fixed minor issues caused by detecting some AWD files as text

5.4.0 (08/25/2017)
------------------

- Added tooling for Adobe AIR (`lime test air`, `lime test windows -air`, etc)
- Added externs for Adobe AIR classes and types
- Added `<haxelib repository="" />` for choosing a custom haxelib repository path
- Added OpenGL ES 3 API support (currently enabled on Linux and Emscripten)
- Added support for setting `HAXELIB_PATH` environment variable in projects
- Changed the output directory to not include the build type by default
- Improved HTML5 to default images to canvas, not a typed array
- Improved HXP to handle `-nocolor`, `-verbose` and other compile flags
- Improved HXP to be able to update environment variables for build process
- Fixed tvOS target to use `<config:tvos provisioning-profile="" />`
- Fixed Android builds when using an Android SDK older than API 23
- Fixed an issue when running command-line tools from a root directory
- Fixed UTF-8 `charCodeAt` when index is out of range
- Fixed the `strength` property of `ImageDataUtils.gaussianBlur`

5.3.0 (07/31/2017)
------------------

- Added support for WebAssembly (`emscripten -webassembly` or `-wasm`)
- Added `lime -version` for simpler Lime version output
- Added `@:compiler` to add extra compiler arguments to HXP projects
- Updated howler.js to 2.0.4, plus an additional Firefox WebAudio patch
- Improved support for using Lime in local .haxelib directories
- Improved detection of default asset type in command-line tools
- Improved support for HTML5 -Dmodular builds
- Improved handling of error messages from howler.js
- Fixed support for asset libraries in Emscripten/WebAssembly target
- Fixed `lime create extension` to preserve `ANDROID_GRADLE_PLUGIN` variable
- Fixed support for preloading fonts on Safari

5.2.1 (06/21/2017)
------------------

- Improved HTTPRequest with default "Content-Type" headers when sending data
- Fixed case where HTML5 could preload sounds twice, unintentionally
- Fixed support for compiling HTML5 -Dmodular builds

5.2.0 (06/20/2017)
------------------

- Added ability to override the target output directory
- Added `Assets.hasLibrary` to check if a given library is registered
- Improved webfonts to cache upon generation and not save in asset directory
- Updated JavaScript timers to use `performance.now()` instead of `new Date()`
- Fixed support for *.bundle directories which include "include.xml"
- Fixed `AssetLibrary` to preload non-embedded assets if set to preload
- Fixed an issue when converting non-String values to `UTF8String`
- Fixed an issue with Node http-server resolving properly to localhost
- Fixed support for `lime test linux -32` on 64-bit systems

5.1.0 (06/07/2017)
------------------

- Added `lime.text.UTF8String` with unifill for handling UTF-8 text
- Added support for `Clipboard.onUpdate` on native and HTML5
- Added initial support for HTML5 fullscreen
- Added initial support for `window.setIcon` and `window.title` on HTML5
- Added support for 32-bit GL color depth on native platforms
- Added support for making 64-bit Windows builds
- Added support for automatically detecting latest Android build tools
- Added support for setting `<config:android build-tools-version="" />`
- Added support for `<config:ios allow-insecure-http="" />`
- Added support for `<config:android gradle-build-directory="" />`
- Updated Node http-server to version 0.10.0
- Improved handling of crossOrigin requests on HTML5 for same-origin
- Improved the accuracy of `image.copyPixels` when using alpha image
- Improved performance of ObjectPool when constantly recycling objects
- Improved `image.setPixels` to accept bytes and offset
- Improved performance of creating a new Image with no fill color
- Fixed issue with OpenAL GC
- Fixed loading of some WAV files
- Fixed minor issues in using output of `lime display` for code completion
- Fixed semi-transparent fillRect on canvas-based Image
- Fixed minor issues with cURL

5.0.3 (05/24/2017)
------------------

- Reverted inclusion of custom haxelib build in Lime tools
- Support for wildcard versioning requires a compatible install of haxelib
- Added support for optional runtime overriding of haxelib script
- Improved handling of haxelib errors during HXML generation
- Fixed support for uploading larger byte objects using HTTPRequest
- Fixed support for config.rootPath

5.0.2 (05/22/2017)
------------------

- Improved support for finding versioned haxelib path when using haxelib git

5.0.1 (05/22/2017)
------------------

- Fixed an issue with PathHelper.getHaxelib outside of Lime tools
- Fixed regressions in haxelib path resolution

5.0.0 (05/19/2017)
------------------

- Updated the OpenGL bindings for better performance on HTML5
- WebGL-specific signatures are now available using "WEBGL" suffix
- Added support for wildcard haxelib versions (such as "1.0.\*")
- Added a new joystick.onTrackballMove with both x and y values
- Added support for ThreadPool when there is no Application instance
- Added haxelib to Lime tools to support path resolution fixes
- Added ProjectXMLParser.fromFile for consistency
- Updated default SWF version to 17 to prevent common compile issues
- Removed deprecated config.assetsPrefix (use config.rootPath)
- Improved support for HXP projects on Windows
- Improved performance of image.copyPixels
- Improved the `lime create extension <name>` template
- Improved the behavior of Flash Player logging on Linux
- Improved memory use in Matrix4 and TextLayout
- Improved render event to allow canceling (avoids a screen flip)
- Improved `lime setup` to quiet the "no setup required" message
- Fixed dead-code-elimination with OpenGL extension classes
- Fixed support for >, <, >=, <= and == in XML "unless" attribute
- Fixed complete exit on Android when using the back button

4.1.0 (05/04/2017)
------------------

- Updated SDL to latest development version
- Updated Freetype to 2.7.1
- Updated Harfbuzz to 1.4.6
- Updated Howler.js to 2.0.3
- Added window.alwaysOnTop, with initial support on Windows and Linux
- Added WebP compatibility on HTML5, improved file format detection
- Added EXT_texture_compression_s3tc to GL extensions
- Added ability to specify architecture when performing iOS simulator builds
- Removed deprecated HTML meta for Google Chrome Frame
- Improved macro compile performance
- Improved asset manifests to embed when all of their assets are embedded
- Improved the web template for Flash for better relative URL resolution
- Improved support for OpenGL extensions when dead-code-elimination is enabled
- Improved the suspend/resume behavior on Android
- Improved System.endianness to return BIG_ENDIAN on Flash Player
- Improved file copying in tools to not copy templates that have not changed
- Improved Cairo bindings to return the same object reference when possible
- Improved OpenAL bindings to return the same object reference when possible
- Fixed an issue with exiting fullscreen on HTML5
- Fixed an issue with escaped paths when generating Neko executables
- Fixed possible cases where paths could have been escaped twice in Haxe 3.3
- Fixed support for GL.compressedTexImage on HTML5
- Fixed CORS exception on HTML5 if there is no content-type header
- Fixed static initialization order of core lime.system.CFFI methods
- Fixed a dead-code-elimination issue in NativeHTTPRequest
- Fixed the Android Gradle Plugin setting in the Lime extension template

4.0.3 (03/28/2017)
------------------

- Added support for GL EXT_packed_depth_stencil
- Improved safety around DataPointer when performing arithmetic
- Improved Image.loadFromBytes when bytes are not a known image type
- Improved the performance of Image.fillRect in some cases

4.0.2 (03/21/2017)
------------------

- Added an internal transfer queue for limiting simultaneous HTML5 requests
- Added an internal thread pool for limiting simultaneous native HTTPRequests
- Fixed compilation support with newer Haxe releases on Raspberry Pi
- Fixed the default "end" argument value of ArrayBufferView subarray
- Fixed a performance regression in WebGL support
- Fixed native HTTPRequest so that it always returns on the correct thread
- Fixed path resolution to APK-based assets using HTTPRequest on Android
- Fixed "unused pattern" warning caused by duplicate constant in GL bindings
- Fixed a mismatch between intptr_t and uintptr_t (affecting Android)
- Fixed several Window properties when creating a new window without a config

4.0.1 (03/17/2017)
------------------

- Improved error message when an asset library is not found
- Improved generated code performance when using ArrayBufferView
- Fixed some issues with incorrect OpenGL garbage collection
- Fixed AssetLibrary loadText to use text (not binary) loading on HTML5
- Fixed support `<library />` tag without using a "path" attribute
- Fixed premature loading of `embed="false"` assets on HTML5
- Fixed missing bufferData API in WebGLContext
- Fixed OpenGL bindings to return null OpenGL objects if an ID is zero

4.0.0 (03/15/2017)
------------------

- Added support for WebGL 2 APIs on HTML5
- Recreated GL bindings in preparation for GLES3 support
- Added support for running different Lime tools to match project version
- Added WebGL, WebGL 2, GLES 2 and GLES 3 abstracts
- Added initial support for WebGL/GLES2 extension constants
- Added GL context, type and version properties
- Added window.displayMode for full-screen display mode switching
- Added lime.utils.DataPointer for managing native pointers
- Added lime.utils.BytePointer for Bytes + offset without a new typed array
- Added lime.utils.ObjectPool as a convenience API for object pooling
- Added support for `<assets path="" library="" />` for library packing
- Added support for loading \*.bundle directories as asset libraries
- Added support for `${meta.title}` and other project data in project.xml
- Added support for Cairo textPath
- Added support for multiple Lime embeds, rewrote HTML5 embed code
- Added asset type to verbose Preloader messages
- Added `-Dwebgl1` to use a WebGL 1 context instead of WebGL 2 on HTML5
- Removed deprecated behaviors from Lime 3
- Updated Gamepad mappings to support additional models
- Updated HTML5 window to dispatch resize event if parent element is resized
- Improved support for deferred loading of asset libraries
- Improved Asset error events, updated to throw errors when assets not found
- Improved handling of GL context loss on WebGL
- Improved behavior of asset manifests included as assets of another library
- Improved behavior of path groups for audioBuffer assets
- Improved error message if ANDROID_SDK or ANDROID_NDK_ROOT is not defined
- Fixed caching for HTML5 cache groups
- Fixed native HTTPRequest if file is not found or uses ~/ for home directory
- Fixed copying of files when a directory exists of the same name
- Fixed dispatch of Renderer.onRender when there is no context
- Fixed dispatch of Renderer.onContextLost on native platforms
- Fixed use of image.threshold when source is canvas or HTML5 image
- Fixed missing warning if `<icon path="" />` is null
- Fixed `<app path="" />` to be relative to include.xml path
- Fixed `<splashScreen path="" />` to be relative to include.xml path
- Fixed case where assets could be processed as templates
- Fixed support for ATF textures on Flash target
- Fixed ID value for Joystick/Gamepad guid property
- Fixed double dispatch of preloader complete verbose message
- Fixed path of `-options` parameter when calling HXCPP

3.7.4 (02/15/2017)
------------------

- Improved AudioBuffer/Font/Image/Sound.loadFromFile to support URLs
- Deprecated AudioBuffer.fromURL and onload/onerror callbacks
- Added verbose log messages during asset library preload
- Fixed crash on iOS when rewinding or looping sounds

3.7.3 (02/13/2017)
------------------

- Improved support for Raspberry Pi
- Improved configuration for Gradle version on Android builds
- Fixed a crash in VorbisFile.fromBytes
- Fixed httpRequest.timeout to timeout only on opening a connection
- Fixed setting of system clipboard when using Clipboard.text on HTML5
- Fixed Assets.getBytes for cached text assets
- Fixed the final progress value when using -Dsimulate-preloader
- Fixed valid image check when returning cached image assets
- Fixed a minor memory leak in System application directories
- Fixed filters and default file name in FileDialog
- Fixed AudioBuffer.loadFromFile on native for remote assets

3.7.2 (01/26/2017)
------------------

- Reverted high-DPI HTML5 mouse scale change
- Improved the DPI values returned from display.dpi
- Fixed "Update to Recommended Settings" message on Xcode 8.2

3.7.1 (01/25/2017)
------------------

- Improved output of Flash Player log output
- Fixed minor issues with Flash Player preload logic
- Fixed use of AudioBuffer in multiple native AudioSource instances

3.7.0 (01/24/2017)
------------------

- Added `<define />` (implies `<set />` and `<haxedef />`)
- Added `<dependency force-load="" />` (will default to false in Lime 4)
- Added `-Dsimulate-preloader=3000` for simulating preload progress
- Improved Image.loadFromBase64/loadFromBytes/loadFromFile on HTML5
- Improved Image.loadFromBytes/loadFromFile support on Flash target
- Improved support for "library.json" files that are not embedded
- Improved support for browsers that do not have context.isPointInPath
- Improved `lime setup linux` command for some newer environments
- Improved caching behavior of text assets in AssetLibrary
- Improved seeking behavior for AudioSource on native targets
- Improved preload behavior on Flash target
- Fixed metadata-based font embedding for Flash Player
- Fixed issues with Windows paths when building tools with Haxe 3.4
- Fixed preloading of fonts similar to default sans-serif on HTML5
- Fixed base path for assets loaded from non-default asset libraries
- Fixed scale of mouse events dispatched for high-DPI HTML5 windows

3.6.2 (01/20/2017)
------------------

- Improved error when making a directory on an unavailable drive letter
- Fixed regression in support for HTML5 font preloading
- Fixed possible font overflow when embedding fonts on Flash target
- Fixed crash on Neko when using AudioSource with no AudioBuffer

3.6.1 (01/18/2017)
------------------

- Added streaming audio support to AudioSource
- Fixed issues in bytesLoaded/bytesTotal calculation
- Fixed a regression in support for static-linking
- Fixed a regression in support for lime.utils.JNI

3.6.0 (01/16/2017)
------------------

- Moved "lime.audio" to "lime.media"
- Added Vorbis bindings under "lime.media.codecs.vorbis"
- Added lime.ui.ScanCode, with conversion support to/from KeyCode on native
- Added tool support for the "--no-output" argument
- Migrated from NFD to tinyfiledialogs for better dialog support
- Made window.close cancelable on desktop platforms
- Updated libjpeg to 9b
- Updated howler.js to 2.0.2
- Improved support for Haxe 3.4
- Improved support for progress events while preloading
- Fixed force install when deploying to Android (API 16+ devices)
- Fixed an invalid state when returning from background on Android
- Fixed playback of a single audio buffer multiple times on HTML5
- Fixed initial volume level in AudioSource on HTML5
- Fixed a regression in the default architecture list for iOS
- Fixed merging of multiple `<architecture />` tags in project files
- Fixed a possible crash when retrieving OpenGL strings
- Fixed the default template for HTML5 when multiple projects are embedded
- Fixed support for non-preloaded assets on HTML5
- Fixed support for image.copyChannel on HTML5 when using WebGL
- Fixed support for command-line arguments with "lime rebuild"

3.5.2 (12/19/2016)
------------------

- Fixed issues related to @:bitmap, @:file and @:sound
- Fixed support for HTML5 font preloading
- Fixed issue with HTTPRequest and IE 11
- Fixed an issue when merging multiple project.config values
- Reverted bytes changes to resolve C++ GC issues

3.5.1 (12/16/2016)
------------------

- Made major changes to Assets and the behavior of asset libraries
- Made progress on a better asset manifest system
- Made significant improvements to the iOS project templates
- Moved lime.Assets to lime.utils.Assets
- Added lime.utils.AssetLibrary, lime.utils.AssetType, lime.utils.AssetManifest
- Added static "loadFrom" constructors for core types
- Improved C++ performance on debug builds, added -Dlime-debug
- Updated CFFI bytes to better support C# target
- Fixed the 'cannot find build target "by"' error with current Haxe releases
- Fixed support for *.hxp projects
- Fixed some compile errors when core types were used in macros
- Fixed a minor issue with HTTPRequest on HTML5
- Fixed Android template so READ\_PHONE\_STATE is not a required permission
- Fixed support for `<haxelib name="" path="" />`
- Fixed a regression with the quality of generated SVG icons

3.5.0 (12/07/2016)
------------------

- Significantly improved lime.net.HTTPRequest
- Added support for lime.system.Clipboard on HTML5
- Added System.openURL to launch a website externally
- Added System.openFile to open a file using a system default application
- Added -nolaunch option for HTML5 "test" command
- Added support for `<config:ios provisioning-profile="" />` for iOS
- Updated SDL to dev version to fix Linux keyboard events
- Updated lime.app.Future with better progress events
- Updated to initialize WebGL2 on HTML5, when available
- Refactored certificate storage in HXProject
- Improved the parsing and merge support for default Lime config
- Improved the GL context in anticipation for GLES3/WebGL2 support
- Improved HTML5 mouse events to allow canceling
- Improved auto-build number detection to support SVN
- Improved support for toggling window.resizable on native
- Fixed audioBuffer.dispose for Howler.js buffers
- Fixed use of deprecated APIs in lime.ui.Haptic implementation on iOS
- Fixed use of deprecated APIs in accelerometer implementation on iOS
- Fixed crash when resuming iOS applications from the background
- Fixed crash if an asset manifest is not found and live reloading is enabled
- Fixed handling of the default framebuffer on iOS
- Fixed handling of \*.jpeg file extension when making Flash builds
- Fixed an issue in bytes handling for C#
- Fixed the behavior of window onEnter/onLeave on DOM
- Fixed the behavior of image.scroll
- Fixed garbage collection for lime.audio.openal.ALSource
- Fixed incorrect window scale calculation on the iPhone Plus
- Fixed some standard APIs when making modular HTML5 builds
- Fixed crash when setting window.title
- Fixed the return value of gl.shaderInfoLog on some platforms
- Fixed the behavior of Event.ACTIVATE when resuming on iOS
- Fixed missing input event initially on HTML5

3.4.1 (11/01/2016)
------------------

- Fixed order of Assets.registerLibrary and app.onPreloaderComplete
- Added a workaround for HAXE_STD_PATH error on -Dmodular

3.4.0 (10/31/2016)
------------------

- Moved Lime config from ~/.hxcpp_config.xml to ~/.lime/config.xml
- Added a new "lime config" command to print the current config
- Added "lime config VARNAME" command to print a value from the current config
- Added initial support for modular HTML5 builds (generates separate lime.js)
- Added support for comparisons in project XML (like ${haxe >= 3.2.1})
- Added lime.ui.Haptic for initial support of vibrate on iOS/Android
- Added `<log />` to project XML for info/warning/error/verbose messages
- Added a build-time error if Haxe is less than 3.2.0
- Added support for GIT-based meta build number value
- Added initial high-DPI support for HTML5
- Updated SDL to version 2.0.5
- Improved support for Android immersive mode
- Improved idle performance on macOS
- Improved Gradle template to output APK filenames based on build type
- Improved verbose messages for embedded fonts
- Removed Neko template binaries, updated tools to use host version
- Fixed IPHONE_VER issues with certain versions of HXCPP
- Fixed iOS device deployment on macOS Sierra
- Fixed iOS simulator deployment on macOS Sierra
- Fixed node.js HTTP server support on macOS Sierra
- Fixed duplicate symbol error on iOS
- Fixed support for older CPUs without SSE4 instruction support
- Fixed crash on negative seek position for HTML5 AudioSource
- Fixed initial gain and position when playing HTML5 AudioSource sound
- Fixed compatibility issues with current Haxe development versions

3.3.0 (10/10/2016)
-----------------

- Added Future.ready and Future.result
- Added AudioBuffer.loadFromFile and AudioBuffer.loadFromFiles
- Added favicon support to HTML5 builds
- Added automatic garbage collection to OpenAL bindings
- Improved the behavior of AudioSource, added Howler.js for HTML5
- Improved CFFI bindings to prevent early GC of bytes
- Improved the behavior of \*.hxp project files
- Improved support for the C# target
- Improved `<meta build-number="" />` to allow a value of 0
- Improved support for "-lib lime" from plain HXML
- Implemented relative mouse movement events for Flash and HTML5
- Implemented Locale support for Android
- Updated the behavior of "lime run" to imply "trace" (unless "-notrace")
- Updated Android template to allow submission to non-touchscreen devices
- Fixed support for `<java path="" />` on Android
- Fixed the value of Assets.isLocal for certain non-embedded assets
- Fixed an issue affecting touch events after an HTML5 build was rotated
- Fixed use of a custom HAXELIB_PATH for iOS builds (in Xcode)
- Fixed numpad key values in HTML5
- Fixed C++ casting when converting openfl.Vector to Float32Array
- Fixed support for `<window allow-high-dpi="true" />`
- Fixed Android compilation using debug

3.2.1 (09/20/2016)
------------------

- Fixed an issue when GC was executed from another thread

3.2.0 (09/19/2016)
------------------

- Updated to support Xcode 8 and iOS 10
- Added lime.system.Locale
- Added initial changes to support the C# target
- Updated to OpenAL-Soft 1.17.2
- Cleaned up some API paths with GC optimizations
- Changed macOS to use OpenAL.framework, not OpenAL-Soft
- Changed Android to use the standard OpenAL-Soft release
- Improved suspend/resume support for Android audio
- Improved support for `lime setup` on Linux
- Improved CADisplayLink support for iOS
- Improved the behavior of ColorMatrix
- Fixed some crash issues in lime.system.System
- Fixed setting of window.title
- Fixed an issue with the Android NDK and debuggable=false
- Fixed a possible crash when using multiple windows
- Fixed the Android template for `lime create extension`
- Corrected support for high DPI windows

3.1.0 (08/29/2016)
------------------

- Switched from Ant to Gradle for Android builds
- Added workarounds for some Haxe 3.3.0-rc1 issues
- Added support for hidden windows on the desktop
- Improved HTML5 mouse move by ignoring repeat events
- Fixed issues in ArrayBuffer when values were null
- Fixed a cross-origin issue that affected some browsers
- Fixed support for System directories on Android
- Fixed null fromBytes/fromImage conversion

3.0.3 (07/27/2016)
------------------

- Improved "lime test flash -web" behavior to use HTTP server
- Fixed an issue with Neko native byte resizing

3.0.2 (07/22/2016)
------------------

- Added lime.utils.compress.* Deflate, GZip, LZMA and Zlib
- Added -Dcairo to force use of Cairo software rendering on native
- Deprecated lime.utils.LZMA
- Fixed issue where assets were not found on Linux

3.0.1 (07/20/2016)
------------------

- Improved the exclude/include filter behavior on `<asset />` tags
- Fixed an issue that caused Window to duplicate event dispatches
- Fixed the name of generated folder for HTML5 output
- Fixed support for OpenAL getSource3f

3.0.0 (07/08/2016)
------------------

- Changed to different build directories for release/debug/final
- Added support for transparent HTML5 windows
- Added support for cairo.showGlyphs
- Added garbage collection to the OpenGL bindings
- Added audioSource.position for panning
- Improved the behavior of Image when using WebGL
- Improved the behavior of the HTML5 cache string
- Improved the Flash target to embed unsupported audio assets
- Improved support for integer positioning of unscaled HTML5 content
- Updated the SVG tool using the latest SVG/OpenFL versions
- Updated the module system to be more resilient to API changes
- Updated the iOS plist for newer app store submission guidelines
- Updated the HTML5 canvas to allow for premultiplied alpha
- Integrated changes to improve tvOS support
- Fixed issues in the Cairo bindings for improved Neko support
- Fixed image.copyPixels when using a negative destination
- Fixed the fillRect behavior when using alpha on native
- Fixed an issue with PNG encoding on HTML5
- Fixed an issue in typed arrays where offset/length were ignored
- Fixed a crash in ExternalInterface
- Fixed a case where displayInfo.currentMode is not active yet

2.9.1 (03/28/2016)
------------------

- Added automatic support for mouse capture when dragging
- Added initial support for `<haxelib path="" \>`
- Added window.onDropFile, window.maximized
- Added a missing dependency in the iOS project template
- Added a polyfill for context.isPointInStroke (for IE support)
- Added a flag to disable "allow-high-dpi" support
- Improved support for Assets.loadBytes on Flash
- Fixed some minor memory leaks when allocating CFFI strings
- Fixed a rare crash in the tools when `haxelib path` does not work
- Fixed the name suffix for Windows builds on newer HXCPP versions
- Fixed an issue where Cairo could render text at the wrong size
- Fixed the default company meta to be blank instead of a dummy value
- Fixed the window position and size to update after fullscreen

2.9.0 (01/22/2016)
------------------

- Updated to SDL 2.0.4
- Updated to Cairo 1.14.6 and pixman 0.32.8
- Changed default Android SDK version to 19 (enables immersive mode)
- Added initial support for display.dpi
- Added initial support for window.borderless and window.resizable
- Added initial support for renderer.readPixels
- Added support for image.threshold
- Added open directory support to file dialog
- Added support for stopping propagation of browser keyboard events
- Added support for environment variables in if/unless conditionals
- Added support for variable substitution in if/unless conditionals
- Added MIPS and MIPSEL to architectures in tools
- Improved guards against using lime.* classes with legacy
- Improved support for the newer Android NDK
- Improved handling of reference leaks in JNI access
- Removed @:finalizer support, due to issues it caused
- Fixed compatibility with HXCPP changes regarding Visual Studio 2015
- Fixed support for window.display on scaled windows
- Fixed a tool crash when using an unrecognized -armvX flag

2.8.3 (01/02/2016)
------------------

- Improved support for the latest Android NDK
- Improved cross-domain image loading on HTML5
- Improved support for rebuilding and using tools without haxelib
- Ensured that OpenAL is disabled in static builds by default
- Fixed support for the current Haxe development build
- Fixed the setup command to ensure all requested dependencies
- Fixed a compile error when using `<source />` and an empty path
- Fixed the -notrace flag (to disable "trace" on "test" commands)

2.8.2 (12/16/2015)
------------------

- Enabled WebGL by default on HTML5
- Added support for Lime event canceling
- Added default keyboard shortcuts for toggling fullscreen
- Added default Android back button behavior to quit
- Added support for `<window resizable="false" />` on HTML5 template
- Changed iOS default system font path to be more generic
- Fixed issues with OGG decoding on newer Android NDK
- Fixed AudioSource complete event when setting currentTime or length
- Fixed minor issue compiling Neko Windows binaries from Linux
- Minor updates to the default Android ADB output filter
- Updated ANGLE binaries to resolve ALT + Enter fullscreen issue
- Fixed font paths on iOS (legacy)

2.8.1 (12/09/2015)
------------------

- Disable ANGLE by default on Windows, need to do additional testing
- Added support for optional haxelib references in XML
- Fixed an issue with incorrect joystick IDs on connect

2.8.0 (12/07/2015)
------------------

- Removed lime.utils.ByteArray in favor of Haxe (3.2+) Bytes
- Enabled ANGLE on Windows builds by default
- Restored compatibility with Windows XP
- Added support for HTML5 gamepad/joystick events
- Removed lime.net.URLLoader, added HTTPRequest as a temporary patch
- Added cache-break support to HTML5 based on each build
- Fixed use of 32-bit Windows builds on recent HXCPP versions
- Fixed support for correct touch event coordinates in HTML5 fullscreen
- Fixed importing of lime.system.JNI on platforms other than Android
- Fixed an issue that could cause native crashes on null Vector2 values
- Fixed embed of runtime-generate asset files
- Fixed default font paths on new versions of iOS (legacy)

2.7.0 (10/28/2015)
------------------

- Added a minimum version check for OpenGL (software fallback otherwise)
- Improved the consistency of frame time on native platforms
- Fixed an issue where Android applications would crash on unfound files
- Updated the Neko template for Lime legacy builds

2.6.9 (10/15/2015)
------------------

- Fixed an issue with certain predictive text keyboards on Android
- Fixed an issue where ImageBuffer did not update after certain changes
- Fixed a red tint that occurred on some mobile graphics
- Fixed a crash on closing applications on OS X 10.11 due to OpenAL
- Fixed an issue with VERIFY_HOST in the cURL bindings
- Additional fixes for tvOS compatibility
- Made minor template updates
- Fixed the default virtual keyboard type on BlackBerry (legacy)

2.6.8 (10/05/2015)
------------------

- Updated to a new SDL development version
- Added window.scale, window size and mouse events are in points
- Added Lime Joystick events (alongside Gamepad events)
- Added JPEG and PNG encode support for HTML5
- Improved tooling support for tvOS builds

2.6.7 (10/02/2015)
------------------

- Added initial changes to support Apple tvOS
- Added System.allowScreenTimeout to allow screensaver/sleep
- Updated CFFI to fix "hx_register_prim" issue on Android
- Improved "lime setup linux"
- Fixed preload when the same asset is listed twice
- Fixed an issue with importing lime.Assets in legacy builds

2.6.6 (09/24/2015)
------------------

- Patch support for static C++ builds without use of HXCPP dev
- Fixed a crash that could occur in Flixel 3.x

2.6.5 (09/23/2015)
------------------

- Improved automatic garbage collection for native references
- Removed Cairo reference/destroy (handled internally now)
- Added lime.system.CFFIPointer
- Added *.fla to default exclude asset filter
- Disabled ENABLE_BITCODE on iOS by default
- Fixed an issue with Image.fromBitmapData when using OpenFL
- Fixed a minor issue with copyPixels on Firefox

2.6.4 (09/21/2015)
------------------

- Changed cURL bindings to use Bytes instead of String for callbacks
- Fixed iOS support for CFFI prime (requires HXCPP update)
- Reverted SDL2 version to fix regression in iOS window size
- Disabled Cairo finalizer (for now) to resolve some crash problems
- Reduced "unreachable code" warnings in Firefox
- Fixed iOS multitouch behavior (legacy)

2.6.3 (09/19/2015)
------------------

- Added initial support for CFFI-based finalizer callbacks
- Added initial accelerometer support
- Fixed an issue with erratic mouse values on Mac
- Fixed a minor issue with touch events
- Updated to a newer SDL development version
- Improved the handling of alpha when using image.setPixel
- Updated System.exit to go to background on Android if not an error
- Improved dirty logic with Image pixel operations
- Added an optimization for repeated Font path lookups
- Improved support for non-US keyboard layouts (legacy)

2.6.2 (09/08/2015)
------------------

- Added support for Raspberry Pi 2
- Added lime.app.Future/lime.app.Promise
- Migrated asynchronous lime.Assets calls to use futures
- Added lime.system.CFFI and a new @:cffi macro to use prime
- Migrated Lime CFFI bindings to use new (faster) prime bindings
- Added window.alert (taskbar flash, optional message popup)
- Set the "lime" shortcut on Mac and Linux to use "/usr/local/bin"
- Set the Lime tools to use optional CFFI (can run without NDLL)
- Added -Ddisplay when running "lime display" to help code completion
- Added some minor Windows XP fixes
- Improved lime.app.Event to be more resilient to other macros
- Fixed lime.ui.FileDialog on Mac
- Fixed dispatch of mouse events from touch on HTML5
- Added "onBackPressed" to Android extensions

2.6.1 (08/26/2015)
------------------

- Added window.focus for raising and focusing windows
- Added lime.ui.FileDialog for save/open dialogs
- Made application renderer and window return the first of each array
- Added renderer.type for simpler comparisons
- Implemented AudioBuffer.fromURL for OpenFL Sound support
- Switched to current Lime architecture when processing SVG files
- Fixed color order in image.getColorBoundsRect
- Fixed font embedding for HTML5
- Fixed Cairo inFill, inStroke, inClip
- Fixed some issues in image.copyPixels
- Fixed missing callback in Assets.loadLibrary
- Fixed multi-touch on iOS (legacy)

2.6.0 (08/20/2015)
------------------

- Added support for multiple windows
- Improved Lime application config for multiple windows
- Renamed application.init to application.onWindowCreate
- Changed many application events to include a window reference
- Expanded touch input support, added lime.ui.Touch
- Moved game input events from Window to Gamepad
- Added application onPreloadProgress/onPreloadComplete events
- Added onModuleExit events (for a clean shutdown)
- Added additional key mappings for Flash and HTML5
- Fixed HTML5 text input with spaces
- Fixed event.remove
- Fixed an issue with software-based windows
- Fixed an unused reference in the Android template
- Fixed "std@module_read" errors on Neko

2.5.3 (08/13/2015)
------------------

- Ported the JNI class for Android extension support without legacy
- Added a new Display API for information on connected screens
- Added lime.system.Clipboard and support for System.endianness
- Added window.display and window.setTitle
- Merged updates to the game console render context
- Standardized touch events to use normalized x/y coordinates
- Standardized touch events to dispatch mouse events as well
- Added support for unicode text input on HTML5
- Added support for specifying the iOS simulator device type
- Added conversion to/from UInt for Int abstracts
- Fixed the output color order when image encoding
- Reduced allocations when using gl.vertexAttribPointer
- Improved font hinting when using Cairo
- Fixed decoding support for some JPEG images
- Fixed support for embedded assets on iOS and Android
- Fixed a possible issue in the Flash preloader
- Fixed passing of Haxe defines in the iOS build template
- Fixed support for lime.utils.Log
- Fixed support for event.has

2.5.2 (07/23/2015)
------------------

- Added support for automatic software fallback on native platforms
- Improved the behavior of image getPixel/setPixel
- Fixed native fillRect/floodFill when using certain color values
- Improved color conversion support for Flash
- Fixed issue preventing Neko from reading 32-bit integers correctly

2.5.1 (07/21/2015)
------------------

- Made Image properly support all PixelFormat/premultiplied types
- Updated PixelFormat names to be more descriptive
- Added prefix support for generated library class names
- Fixed an issue with Assets.loadImage on HTML5
- Fixed support for OpenAL playback using a starting offset

2.5.0 (07/17/2015)
------------------

- Added guards against duplicate gamepad connect events
- Added guards against gamepad events after a disconnect
- Added dead zone and repeat value filtering for gamepad axis
- Added CairoImageSurface, properly separate from CairoSurface
- Improved HTML5 to use the project FPS setting
- Improved asset libraries to have an "unload" method
- Fixed repeated calls to Assets.load* with the same ID
- Fixed "lime build" to not progress without sources
- Fixed a regression in ByteArray.fromFile on Android
- Fixed a bug in arrayBufferView.set
- Quieted libpng "known incorrect profile" messages
- Added a patch to allow Wii Remote detection (legacy)

2.4.9 (07/13/2015)
------------------

- Added lime.system.ThreadPool
- Added lime.utils.Log
- Added image.scroll
- Added event.has
- Improved performance of Flash target logging
- Improved "lime upgrade" when Git is not in the PATH
- Improved image.clone when using canvas
- Updated for compatibility with newer lime-samples
- Updated to use a default icon when none is available
- Updated Assets to use a ThreadPool for asynchronous loads
- Updated to pass -verbose during "run" when in verbose mode
- Fixed an issue when tracing null typed arrays
- Fixed image.copyChannel when clipping is necessary
- Fixed use of cURL basic types as Int
- Improved support for asynchronous SSL requests (legacy)

2.4.8 (07/09/2015)
------------------

- Improved lime.system.BackgroundWorker onComplete
- Improved native bytes to guard against premature GC
- Fixed ENABLE_BITCODE when targeting older iOS versions
- Fixed possible double mouse events on iOS
- Fixed embedded font support on iOS
- Fixed "lime rebuild ios" with some versions of HXCPP
- Fixed mouse middle/right/wheel events on desktop (legacy)

2.4.7 (07/06/2015)
------------------

- Fixed regression in HTML5 typed array support

2.4.6 (07/06/2015)
------------------

- Added lime.system.BackgroundWorker for easy threads
- Made Assets loadImage/loadBytes asynchronous on native
- Removed the ByteArray \__init__ and matching CFFI functions
- Improved the help documentation when using "lime create"
- Fixed a crash that could occur when using Bytes
- Fixed audioSource.play on native when there is no data
- Fixed event.remove when using during an event dispatch
- Fixed the cleanup of OpenAL when closing applications
- Fixed a crash that could occur using cURL on Mac
- Fixed static builds for the Mac target

2.4.5 (07/02/2015)
------------------

- Changed to a new, better Haxe typed array implementation
- Added an improved Bytes (internal) for native targets
- Added lime.utils.LZMA for LZMA compression/decompression
- Expanded support for gamepad devices
- Improved desktop multitouch support
- Exposed decodeBytes/decodeFile for PNG and JPG formats
- Added support for header-only decoding of PNG or JPG
- Improved support for Flash log output
- Improved the "update" command to support GIT submodules
- Restored previous rendering behavior on high-DPI Apple devices
- Fixed support for non-embedded assets on HTML5
- Fixed other cases in the Assets loading code on HTML5
- Fixed imageBuffer.bitsPerPixel to default 32, not 4 (bytes)
- Updated webgl-debug.js for use with HTML5 -Dwebgl -debug
- Fixed a regression in middle and right click events (legacy)
- Fixed possible file handle leaks in the audio code (legacy)
- Added DPI-aware keyboard height for iOS (legacy)
- Added a hack to identify the type of connected gamepads (legacy)
- Fixed the sourceRect coordinates for blitChannel (legacy)
- Added screen resolution width/height for BlackBerry (legacy)
- Fixed a possible overflow in the LZMA buffer (legacy)

2.4.4 (06/08/2015)
------------------

- Handle Flash traces, similar to native logging
- Improved performance of TextLayout
- Improved the behavior of the Android Activity class
- Added window activate/deactivate events on mobile
- Added retina support on Mac desktop
- Allow --meta overrides when using `lime create project`
- Added sleep after Android touch events for better performance
- Improved build support for Raspberry Pi 2
- Fixed -force_load flag on iOS builds
- Fixed GL.clearDepth and GL.depthRange bindings
- Fixed negative System.getTimer value on HTML5
- Added multi-touch desktop support (legacy)
- Improved WAV format loading (legacy)
- Fixed iswalpha crash on BlackBerry (legacy)

2.4.3 (06/01/2015)
------------------

- Improved support for embedded fonts
- Fixed regression when embedding certain OTF fonts

2.4.2 (05/30/2015)
------------------

- Improved iOS and Android build support
- Add support for application.frameRate
- Reduce cURL connection timeout to 30 seconds
- Improved handling of non-transparent image buffers
- Add cubic support to font decomposition
- Added Cairo window resize handling
- Added Cairo Freetype support
- Added check to remove duplicated `<dependency />` references
- Minor fix to image premultiply alpha
- Minor fix to "lime create" command
- Minor fix to rectangle.transform
- Fixed Windows Neko builds when not running on Windows

2.4.1 (05/13/2015)
------------------

- Improve handling of custom error types in HTML5 target
- Guard icon helpers if PNG encoding fails
- Fixed Emscripten rebuild
- Fixed issue on the build server

2.4.0 (05/12/2015)
------------------

- Added Cairo render context and bindings
- Added support for software windows, using Cairo not OpenGL
- Added text input/edit events
- Added onEnter/onLeave events for Window mouse focus
- Added Image getColorBoundsRect
- Added build support for ANGLE
- Removed prevent default for HTML5 arrow and space keys
- Improved Image copyPixels with merge alpha
- Fixed static build support
- Fixed a case where fonts might not be embedded
- Fixed occasional crash with OpenAL on Neko

2.3.3 (04/21/2015)
------------------

- Added audioSource.loops, audioSource.offset, audioSource.length
- Renamed audioSource.timeOffset to audioSource.currentTime
- Fixed onComplete for AudioSource instances
- Fixed support for embedded bytes on HTML5
- Fixed support for hardware anti-aliasing on SDL2 targets
- Fixed some loose file handles in the format decoders
- Fixed a possible crash in copyPixels
- Improved accuracy of URLLoader progress

2.3.2 (04/15/2015)
------------------

- Improved performance of pixel-based operations in Image
- Added support for RGBA (default) and ARGB color order
- Added --port=123 to change the webserver port on HTML5 builds
- Added support for Unicode Windows system paths
- Added larger icon sizes requested by Windows 10
- Improved functionality of BMP.encode
- Fixed compilation on Android without Sound.java
- Fixed support for -Doptional-cffi
- Fixed haxe.Timer (legacy)

2.3.1 (04/08/2015)
------------------

- Renamed Lime legacy to "lime-legacy" to support hybrid builds
- Added -Dhybrid for using Lime 2 and Lime legacy in the same project
- Improved support for standalone Neko builds on Linux
- Fixed loading of OGG sounds on Android
- Fixed Emscripten support for newer HXCPP
- Fixed a crash using gl.texSubImage2D on Neko
- Fixed missing System.fontsDirectory on Linux
- Fixed crash on NULL system directories
- Fixed crash when font or JPEG file paths are not found
- Added softKeyboardRect support for iOS (legacy)

2.3.0 (03/26/2015)
------------------

- Added initial Lime 2 support for iOS
- Added Mouse.lock and Mouse.warp on native platforms
- Added window.onMouseMoveRelative for use with mouse locking
- Added System.exit
- Added Lime 2 support for haxe.Timer
- Changed window.onMouseMove to dispatch only (x, y)
- Improved window width/height reporting after creation
- Updated ios-deploy, fixed the run command for iOS
- Fixed the ByteArray size returned from Image.getPixels
- Fixed Flash builds for Mac and Haxe 3.2
- Fixed js.Boot for new changes in Haxe 3.2
- Fixed an issue in the Gamepad API
- Fixed the ZipHelper for Haxe 3.2
- Fixed the -Dstats define for HTML5 builds

2.2.2 (03/25/2015)
------------------

- Restored support for OpenFL 2.2
- Added System.fontsDirectory
- Improved Font.fromFile when the file is not available
- Improved HTTP server to allow access from other devices
- Improved System.getTimer to work without haxe.Timer
- Fixed a crash when using GL.bufferData with zero-length data

2.2.1 (03/21/2015)
------------------

- Fixed -rebuild for 32-bit Mac/Linux with newer HXCPP
- Fixed ImageBuffer with newer HXCPP
- Compile fix

2.2.0 (03/20/2015)
------------------

- Added formal support for fonts
- Added formal support for complex text layout
- Added Gamepad input support
- Added Haxe 3.2 support
- Added support for Window fullscreen
- Added support for Window minimized
- Added System directories (user, documents, etc)
- Added the foundation for iOS support
- Improved support for node.js
- Improved support for Lime modules
- Added support for embedded images and sounds
- Changed Module init() to occur sooner
- Implemented Assets.getBytes for Flash BitmapData
- Fixed Assets.isLocal for Flash sound assets
- Fixed Image and ImageBuffer clone()
- Fixed support for HXCPP 3.2.x
- Fixed -rebuild when using the Lime 2 desktop NDLL
- Fixed "lime rebuild" when in the Lime directory

2.1.3 (03/02/2015)
------------------

- Added lime.ui.KeyModifier
- Added key modifier support to Flash and HTML5 keyboard events
- Added support for iOS builds using HXCPP 3.2
- Now "create project" creates unique package IDs instead of a common one
- Now "-clean" is ignored where it does not make sense (such as "run -clean")
- Changed default fullscreen for native targets to SDL_WINDOW_FULLSCREEN_DESKTOP
- Fixed escaping for quotes and spaces in macro calls on Flash target
- Removed Lime native dependency defines from Flash and HTML5 builds
- Improved the behavior of shader isValid/isInvalid
- Added a request for focus after resuming on Android
- Fixed an IME issue that affected some Android keyboards
- Fixed Linux setup on Arch 32-bit systems
- Fixed an issue when building iOS projects to an absolute build path
- Fixed issue where iOS builds may lack some defines (such as HXCPP_API_LEVEL)
- Patched support for Assets.loadSound on Flash target
- Fixed a null check in lime_alc_open_device

2.1.2 (02/20/2015)
------------------

- Minor fixes for upcoming Haxe 3.2 release
- Added "lime deploy" to zip and support upload targets
- Added initial support for Google Drive using "lime deploy"
- Added "Options.txt" reading for iOS builds to include -Dhxcpp_api_level
- Changed "lime update ios" to only update, and not open Xcode
- Added "-xcode" flag to open Xcode on iOS "build" or "run" command
- Fixed the use of "lime" from Windows batch/command files
- Improved "haxelib path" error message when a dependency haxelib is missing
- Improved PathHelper.relocatePath to resolve issues with absolute paths
- Fixed issue preventing projects from changing Flash scaleMode/align
- Improved web font loading on HTML5 target
- Fixed JavaScript minification that was failing on some systems
- Fix issue with disappearing keyboards on certain Android devices
- Fix "isValid" check in GLShader to check for zero
- Set `<config:android install-location="auto" />` by default
- Request focus in resume on Android, in case an extension has focus (legacy)
- Added TILE_BLEND_SUBTRACT (legacy)

2.1.1 (02/13/2015)
------------------

- Added initial Emscripten target support
- Fixed regression in HTML5 font asset embedding
- Minor improvement to SWF embedding for Flash target

2.1.0 (02/11/2015)
------------------

- Refactored, made many events instance-based, not static
- Removed event managers, moved input events to Window class instances
- Moved many Lime tool classes into the public lime.* API
- Added initial Lime 2 support for Android
- Added official Android X86 emulator support
- Added support for munit unit testing suite
- Added System.getTimer for faster delta time calculations
- Added application.removeWindow and window.close
- Added support for a custom asset root URL on HTML5
- Added forced OpenAL cleanup, in case of an unclean exit
- Fixed support for Haxe 3.2 haxelib behavior
- Fixed createImageData issue on HTML5 for WebGL
- Improvements to in-progress Lime text layout API
- Improved handling of Android Debug Bridge on Linux
- Improved handling of ANT_HOME for use with ADB
- Fixed the output of textField.htmlText on Android (legacy)
- Updated TextField implementation (legacy)
- Fixed behavior of ColorMatrixFilter (legacy)
- Fixed textField.setTextFormat with different font (legacy)
- Fixed crash in Capabilities.language on iOS (legacy)

2.0.6 (01/22/2015)
------------------

- Resolved asset embedding for Lime resources
- Added "js-flatten" and "dce full" to HTML5 -final builds
- Made "-minify" occur by default on HTML5 -final builds
- Improved the copy behavior for assets on Android and BlackBerry
- Improved the getDeviceSDKVersion call for Android
- Fixed support for making typed arrays from OpenFL Vector data
- Removed unneeded iOS CFBundleIcon references
- Updated the default iOS deployment to version 5.1.1 for arm64
- Updated to the latest Google Closure compiler version
- Added a ConsoleRenderContext, to continue to grow with console efforts
- Refactored Application, Window, Renderer and other "backend" classes
- Fixed crash in BitmapData rendering (legacy)
- Fixed rotation of TextField instances (legacy)

2.0.5 (01/13/2015)
------------------

- Improved the Windows ICO generation support
- Added support for embedded ICO resources in Windows applications
- Added caching to improve performance when icons exist
- Added lime.graphics.format.JPEG/PNG/BMP classes for encoding
- Improved KeyCode so it automatically casts to/from Int
- Improved the behavior of Android ADB management
- Migrated to an "Asset Catalog" for iOS icons and launch images
- Added missing iOS icon and launch image sizes
- Added image.merge support for software image blending
- Fixed the color order for Windows icon generation
- Fixed a possible crash issue in empty Image instances
- Fixed support for forwarding HXCPP defines on iOS builds
- Fixed support for dead-code elimination full
- Guarded Android API calls that require newer device versions
- Improved lime.embed to support either a DOM object or ID string
- Improved the behavior of BitmapData getPixels (legacy)
- Exposed support for shifting pitch on OpenAL (legacy)
- Fixed a crash in iOS Capabilities.language (legacy)
- Added bitmapData.merge support (legacy)

2.0.4 (12/31/2014)
------------------

- Added system mouse cursor support in lime.ui.Mouse
- Added hide/show cursor support in lime.ui.Mouse
- Improved the behavior of the embedded web server
- Fixed the behavior of Image.getPixels
- Fixed embedded font support for OpenFL HTML5
- Fixed the Windows application icon
- Fixed handling of dummy ANT_HOME or JAVA_HOME HXCPP values
- Improved default context menu behavior on Flash/OpenFL
- Improved fixed orientation support on iOS (legacy)

2.0.3 (12/27/2014)
------------------

- Improved linking of OpenAL for Android
- Added support for cached `<library />` processing
- Fixed exit code behavior when calling HXCPP
- Fixed minor issues with "lime rebuild tools"

2.0.2 (12/21/2014)
------------------

- Added ARMV7S, ARM64 and X86_64 support for iOS
- Added unofficial Java support
- Added xxhdpi and xxxhdpi icons for Android
- Added initial support for Android (without legacy)
- Upgraded to a newer SDL2 release for desktop
- Improved the behavior of Image.setPixels
- Improved Image.fromBytes for HTML5
- Improved Image.fillRect for HTML5
- Fixed issue causing "bin" directories to appear on rebuild
- Fixed issues with Android ADB
- Fixed an issue with HTML5 copyPixels
- Fixed an infinite loop when loading WAV audio
- Fixed an infinite loop when loading WAV audio (legacy)
- Fixed GL.getShaderPrecisionFormat (legacy)
- Removed unnecessary iOS libraries (legacy)
- Fixed Android x86 builds (legacy)
- Fixed TextField leading (legacy)

2.0.1 (12/04/2014)
------------------

- Added GL.isContextLost
- Added Renderer onRenderContextLost/onRenderContextRestored
- Improved Android device version check
- Changed Firefox to type WEB instead of MOBILE
- Fixed HTML5 touch event coordinates

2.0.0 (11/20/2014)
------------------

- Improved the "lime rebuild" command
- Added a "-dryrun" flag to help test the tools
- Fixed zero width/height in lime.graphics.Image
- Populate environment with HXCPP config defines
- Fixed double dispatch of HTML5 mouse events
- Improved the "lime.embed" JS command
- Fixed "lime create openfl"
- Made fixes to support the newer Blackberry SDK
- Fixed GraphicsPath on Neko (legacy)

2.0.0-beta (11/13/2014)
-----------------------

- Merged the Lime "legacy" codebase
- Initial steps towards Lime node.js support
- Sped up rasterization of SVG icon images
- Sped up splash image generation
- Improved lime.graphics.Image for some browsers
- Added native PNG/JPG encoding
- Improved $variable handling in project parsing
- Other minor fixes

2.0.0-alpha.8 (11/08/2014)
--------------------------

- Guarded certain CFFI calls
- Fixed discovery of Java install on OS X
- Omitting Android force downgrade on old devices

2.0.0-alpha.7 (11/01/2014)
--------------------------

- Improved handling of haxelib library versions
- Add patched haxe.CallStack to fix C++ stack order
- Fix fonts to use the true font name
- Automatically register fonts embedded in the project
- Fixed and documented the "-args" tool flag
- Added the force downgrade argument when installing on Android

2.0.0-alpha.6 (10/28/2014)
--------------------------

- Added initial support for cubic bezier font outlines
- Added better OpenFL ASCII color on Mac
- Maybe Java optional during build process for SVG rasterizer
- Improved "isText" file detection
- Fixed loading of type BINARY files as TEXT

2.0.0-alpha.5 (10/23/2014)
--------------------------

- Added patched Haxe Boot class, to fix Std.is on Safari
- Added support for the "openfl" command
- Using the proper font name when embedding in Flash
- Improved the handling of font family name detection
- Minor fixes

2.0.0-alpha.4 (10/21/2014)
--------------------------

- Improved parsing of HXML when compiling for the Flash target
- Improved the `<config />` data system
- Enabled splash screen generation for iOS again

2.0.0-alpha.3 (10/20/2014)
--------------------------

- Fixed handling of HXML with comments when targeting Flash
- Added initial support for ".bundle" asset folders
- Added initial support for `<library path="" preload="true" />`
- Passing "-verbose" when appropriate to library handlers
- Improved code completion for FlashDevelop
- Improved population of defines in project file handling
- Fixed "lime create extension"
- Improvements to `<config />` tag merging
- Added Tilesheet TILE_RECT support (legacy)

2.0.0-alpha.2 (10/16/2014)
--------------------------

- Added Lime "legacy" binaries for OpenFL v2 native support
- Merged the Aether tools into Lime
- Improved the "lime rebuild" command
- Added onSaveInstanceState/onRestoreInstanceState on Android
- Added TouchEvent handling on HTML5
- Fixed handling of GL depth and stencil buffers
- Fixed ImageDataUtil fillRect, copyPixels, colorTransform
- Fixed iOS framework paths which include spaces
- Fixed ByteArray.writeBytes when the length is zero
- Fixed the iOS linker flags project option
- Moved to JSON asset libraries instead of serialized ones
- Improved handling of SWF asset embedding
- Improved handling of HTML5 key events
- Disabled HTML5 page scrolling using the arrow keys
- Improved ByteArray support on HTML5
- Fixed HTML5 mouse coordinates when letterboxing
- Fixed "bin" tool paths when Lime is not included in the project
- Many other small fixes
- Fixed sound.length when using streaming OGG audio (legacy)
- Added a proper shutdown for OpenAL audio (legacy)
- Fixed null data in URLLoader on Neko (legacy)
- Added a dead zone filter for joystick events (legacy)

2.0.0-alpha (10/14/2014)
------------------------

- Created an all-new Lime API
- The core architecture is built around Application, Window and Renderer
- Events are similar to C# or signals/slots, and strongly-typed
- Add support for Flash, DOM, Canvas or GL render contexts
- Added bindings to OpenAL, as well a simple unified audio API
- Added networking support, with bindings to cURL on native platforms
- Added cross-target pixel image manipulation features
- Fixed support for Xcode 6 publishing for iOS 8
- Fixed support for BlackBerry 10.3
- Restored support for old Android devices
- Added support for static linking on Windows, Mac and Linux
- Added support for externally defined platform targets
- Improved Flash asset embedding, to handle larger projects
- Added Firefox OS publishing using "lime publish firefox"
- Made the asset library system more flexible
- Many other tool improvements

1.0.1 (06/24/2014)
------------------

- Fixed BlackBerry support
- Fixed a memory leak when using LZMA decoding

1.0.0 (05/29/2014)
-----------------

0.9.9 (05/28/2014)
-----------------

- Fixed ACTIVATE/DEACTIVATE for Windows on minimize/restore
- Fixed Mac fullscreen handling
- Silenced "missing NDLL" warning when not in -verbose mode
- Added "-nocolor" option

0.9.8 (05/27/2014)
------------------

- Fixed issues with Android JNI
- Fixed a GPU texture issue on iOS
- Fixed keyboard to only show if a TextField is type INPUT
- Fixed support for OpenGL on Nvidia drivers for Linux
- Fixed a bug where OpenGL textures were freed improperly
- Improved support for reading audio file length
- Added support for custom user agents in URL requests
- Other minor fixes

0.9.7 (04/22/2014)
------------------

- Merged Lime with NME for code collaboration
- Fixed software rendering path
- Fixed compile for older Android devices
- Added OpenAL support for BlackBerry
- Moved to C++11 by default for iOS builds
- Added additional Android extension callbacks
- Improved handling of Android keyboard/gamepad input
- Confirmed support for the Amazon FireTV
- Improved cursor visibility when switching to/from fullscreen
- Improved support for iOS virtual text input
- Fixed support for BWF wave files
- Fixed color order for PNG encoding

0.9.6 (03/18/2014)
------------------

- Fixed Android library instantiation order
- Fixed Android onKeyUp event
- Fixed volume and back keys on Android
- Added stereoscopic 3D support on Android
- Fixed TextField.textColor rendering
- Improved support for key codes
- Improved support for looping audio
- Minor fixes

0.9.5 (03/04/2014)
------------------

- Improvements to Lime wrapper
- Fixed cURL to support larger header sizes
- Updated the SDL2 backend to support initialization without AA if not supported
- Added support for Android "immersive mode"
- Improved default \_sans, \_serif and \_typewriter font matching for Mac and iOS
- Multiple improvements to Android JNI support
- Added "count" support for drawTiles rendering
- Optimized renderer to perform more with a single draw array
- Improvements for anti-aliased hardware lines
- Optimizations to tessellation algorithm
- Added better support for pre-multiplied alpha, currently per surface
- Memory fixes for Freetype fonts
- Fix listing of Lime samples when running "lime create openfl"
- Added proper charCode and keyCode support for Android keyboard input
- Minor improvement to OpenAL sound
- Multi-threading fix for Android
- Fixed OpenGL ES 2 context support for Tizen
- Keyboard event support on Tizen
- Resolved rare issue when loading BitmapData from bytes
- Minor fixes for Emscripten
- Updated for automated builds: <http://openfl.org/builds/lime>

0.9.4 (01/27/2014)
------------------

- Fixed support for 8-bit PNG images with alpha
- Fixed software fallback for certain older cards

0.9.3 (01/22/2014)
------------------

- Improved the Android extension API
- Improved OpenAL audio panning behavior
- Fixed crash in ColorMatrixFilter
- Fixed GL drawArrays issue on desktop

0.9.2 (12/31/2013)
------------------

- Fixed Tizen storage directory
- Fixed support for Emscripten

0.9.1 (12/18/2013)
------------------

- Lime wrapper improvements
- Improved performance when loading OGG samples in memory
- Added support for the Tizen emulator

0.9.0 (12/10/2013)
------------------

- Added Tizen support
- Initial wrapper implementation
- Android JNI improvements
- Add OpenGL context lost/restored events
- Fixed support for Android OpenAL audio
