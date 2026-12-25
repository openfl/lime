# Migrating from Lime 8 to Lime 9

Lime 9 removes what Lime 8 deprecated, drops the targets and compilers that no one maintained, and moves desktop builds to SDL 3. This guide has an entry for each change that can break a project, with what to do about it.

This is a prototype. [lime-9-status.md](lime-9-status.md) lists what is done, what is tested and what is still to come.

## Before you start

1. Update to Lime 8.4 and fix its deprecation warnings.
2. Update Haxe to 4.3.7. Lime 9 stops with an error on anything older.
3. Update hxcpp to 4.3 or later. `lime setup` installs libhxcpp 6, which Lime is developed with.

## Compilers

| Change | What to do |
|---|---|
| Haxe 3 and Haxe 4 before 4.3.7 are not supported. | Update Haxe. |
| hxcpp 3 is not supported. | Update hxcpp, or run `lime setup`. |

## Removed targets

| Removed | What to use |
|---|---|
| `java`, `cs`, and `-java` and `-cs` on a desktop target | C++ or HashLink |
| `nodejs` and `-nodejs` | HTML5 with `-electron`, C++ or HashLink |
| `winjs`, `uwp`, and `-winjs` and `-uwp` | Windows or HTML5 |
| `tizen`, `webos`, `firefox`, `firefoxos` | HTML5 |
| `blackberry` | Nothing takes its place |

A command that asks for one of these stops with a message that says so. `#if java`, `#if cs` and similar conditions in your own code no longer have a build that sets them.

Electron builds still define `nodejs`, as hxnodejs does.

## Removed options

| Removed | What to do |
|---|---|
| `-minify -yui` | Use `-minify`, which runs the Closure Compiler, or `-minify -terser`. |
| `-asmjs` | Leave it out. WebAssembly is what Emscripten has built for years. The flag gives a warning. |
| `lime publish` | It had no working publisher. |
| Android `armv5` and `armv6` | Leave them out of your project. |
| Android `armv7` by default | Add `<architecture name="armv7" />` to build it. |

## Removed API

| Removed | What to use |
|---|---|
| `AL.genSource()`, `AL.genBuffer()`, and the same on `OpenALAudioContext` | `createSource()`, `createBuffer()` |
| `Rectangle.containsPoint()` | `Rectangle.containsVector()` |
| `Cairo.clipExtents()`, `fillExtents()`, `strokeExtents()` | `getClipExtents()`, `getFillExtents()`, `getStrokeExtents()`, which return a `Rectangle` |
| `ThreadPool.doWork` | Pass the function to `ThreadPool.run()`. Its first argument is now required. |
| `lime.net.oauth` | An OAuth haxelib. Only the Firefox Marketplace publisher used it. |

## Changed types

### Progress counts are `Float`

`Future.onProgress()`, `Promise.progress()`, `Preloader.onProgress` and `Application.onPreloadProgress()` give `Float` where they gave `Int`. An `Int` counts to 2 GB, and a larger download reported nonsense past it.

A listener that names its types has to change:

```haxe
// Lime 8
future.onProgress(function(loaded:Int, total:Int) {});

// Lime 9
future.onProgress(function(loaded:Float, total:Float) {});
```

A listener that leaves the types out, such as `(loaded, total) -> ...`, compiles as it is, unless it stores a count in an `Int`. An override of `onPreloadProgress()` has to name `Float`.

`Promise.progress()` still takes an `Int`, as an `Int` is a `Float` too.

### `Promise` is not `@:generic`

`Promise<T>` is one class for every `T`. Code that used a type such as `Promise_String`, or cast between two of them, should use `Promise<T>`.

### `Architecture` is an `enum abstract`

In a `project.hxp` or a tool, `lime.tools.Architecture` is an `enum abstract` over `String`. `switch` works as before. `Type.enumEq()` and other `Type` functions for enums do not.

### `Window.onDropFile` on HTML5

`onDropFile` is dispatched for each dropped file with a `String`, as on native targets. The string is a `blob:` URL, as a page isn't told a file's path. In Lime 8 it was dispatched once for the whole drop, with the page's `FileList` in place of the `String`, which had to be cast.

```haxe
// Lime 8
window.onDropFile.add(function(file) {
	var files:js.html.FileList = cast file;
});

// Lime 9
window.onDropFile.add(function(url) {
	Image.loadFromFile(url).onComplete(function(image) {});
});
```

- The browser keeps the file until the page closes. Call `js.html.URL.revokeObjectURL(url)` when you're done with a large one.
- For the names of the files, in the same order, set `window.dropTarget` to `true` and read `data.getData(FILE_LIST)` in `window.onDrop`.

## SDL 3

Windows, macOS and Linux builds use SDL 3. Mobile and web builds stay on SDL 2. Lime's Haxe API is the same with both, and key codes keep the values they had.

What can differ:

- **IDs of gamepads and joysticks start at 1**, where they started at 0. Keep the ID you are given, rather than counting from 0.
- **`Display.dpi` follows the system's scale** (96 times it on Windows and Linux, 72 for each pixel in a point on macOS), rather than the size the monitor says it has.
- **Mouse positions can have a fraction** on displays with scaling.
- **Extensions that link to SDL 2** or include its headers have to be ported to SDL 3.

To go back to SDL 2 on the desktop, rebuild Lime's native libraries:

```bash
lime rebuild windows -Dlime-sdl2
```

This changes the installed copy of Lime, so every project that uses it gets SDL 2.

## OpenFL

- OpenFL's own progress listeners name `Int`, so an OpenFL release made for Lime 9 is needed.
- Lime no longer turns off `Window.onDisplayScaleChange` for OpenFL 9.5.2 and earlier. To stay on one of those, add `<haxedef name="lime_disable_window_scale_change" />` to the project.
