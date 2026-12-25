# Lime 9 prototype: status

The `9.0.0-prototype` branch starts from `develop` at `efd26db88`, which is Lime 8.4.0. It follows the 9.0 cut proposed in the [Lime 9 roadmap](https://github.com/openfl/lime/issues/2764), one commit for each change. [migrating-to-lime-9.md](migrating-to-lime-9.md) says what each change means for a project.

## Done

| Change | Where it came from |
|---|---|
| Haxe 4.3.7 and hxcpp 4.3 as the minimum, checked when a project builds | New, after `9.0.0-dev` |
| hxcpp 3, YUI Compressor, Android `armv5` and `armv6` removed, `armv7` not built by default | `9.0.0-dev` |
| `Promise` not `@:generic`, `Architecture` as an `enum abstract`, `Future.all()` and its kind | `9.0.0-dev` |
| SDL 3.4.22 and SDL_sound 3.2.0 on Windows, macOS and Linux, with `-Dlime-sdl2` as the way back (#1848) | New port of 8.4's back end. `migration/sdl3` was the reference |
| Unmaintained targets removed, with an error that names a replacement | New |
| API deprecated in 8.x removed | New |
| OpenFL 9.5.2 window scale check removed (#2717) | New |
| Progress counts as `Float` (#2767) | New |
| `Window.onDropFile` dispatched for each file on HTML5, with a URL | `9.0.0-dev`, applied to 8.4's drag and drop |

Commits taken from `9.0.0-dev` keep their authors.

## Compared with `9.0.0-dev`

`9.0.0-dev` has 23 commits, apart from merges, that `develop` doesn't. Everything in them is on this branch, or in 8.4 in the same or another form, except for two things that are different on purpose:

- **`UTF8String`** is a `typedef` for `UnicodeString` there. Here Neko keeps Lime's own version, as `UnicodeString` counts characters only on targets that define `target.unicode`, and Neko doesn't.
- **`lime rebuild android`** builds the `armv7` library here as well, so that a project can still ask for `armv7`. Projects don't build it by default on either branch.

## Tested

On Windows 10, 64-bit, compared with a build of 8.4.0 on the same machine:

| Check | Lime 9 | Lime 8.4 |
|---|---|---|
| Native libraries for C++ and HashLink, with SDL 3 | Build | Build, with SDL 2 |
| Tools tests | 3472 assertions, no failures. Not run again since the last few changes | No failures |
| Unit tests on HashLink, without `app` and `ui` | 28,151 assertions, no failures | No failures |
| `app` and `ui` unit tests on HashLink, which cover windows, input and frame timing | 454 tests, no failures | 452 tests, no failures |
| Unit tests on HTML5, in headless Chrome | 1,234 tests, no failures | Not run |
| Unit tests on Neko, without `app` and `ui` | 28,256 assertions, 7 errors | The same 7 errors |

The 7 errors are certificate tests that need Python, which the machine doesn't have.

OpenFL 9.5.3 compiled for Neko, in the tool that draws icons, once its progress listeners named `Float`. Nothing else in it had to change there.

## Not tested

- The `app` and `ui` unit tests on Neko. A run was stopped part of the way through.
- The unit tests as a C++ build.
- The desktop with `-Dlime-sdl2`. It hasn't been built since the port.
- HTML5 on Electron, in browsers other than Chrome, and with `-minify` or `-final`.
- macOS and Linux with SDL 3. The code is ported, but it has only been compiled on Windows. The Linux configuration has X11 and no Wayland.
- Android, iOS, tvOS and WebAssembly. They stay on SDL 2, but share files that changed.
- Physical gamepads, touch screens, pens, input methods and files dragged in by hand with SDL 3.
- The CI workflow. It now builds the samples with Haxe 4.3.7 only, and has not run.

## Left in the 9.0 cut

| Change | Note |
|---|---|
| Stop shadowing `haxe.Timer`, on one event loop (#1874) | The riskiest. Removing the class alone has been reported to deadlock iOS, tvOS and WebAssembly |
| Touch no longer simulates the mouse (#990) | Needs a switch on each window for OpenFL |
| Sound position and panning off by default (#1557) | |
| HashLink as the default for cross-compiling (#1610), and a warning on Neko builds | |
| `lime.tools` in a class path of its own, and what Lime knows about OpenFL (#2718) | Needs a paired OpenFL release |
| Web fonts without webify, iOS without ios-deploy | About 45 MB is webify |
| 32-bit iOS and 32-bit desktop | CI still builds 32-bit Windows and Linux natives |
| HTML5 audio without `Howl` in `AudioBuffer.src` (#2740), no inline JavaScript (#2013) | |
| `exec()` that may return early, a high-resolution clock that tests can step | |
| mbedtls 4 (#2772), hxp declared and pinned (#2782) | |
| Reference images from 8.4, and checks on native signatures and the public API in CI | The roadmap wants these before behaviour changes |

## Open questions

- **`Future.all()`** gives its results in the order the futures finish, as on `9.0.0-dev`. JavaScript's `Promise.all()` gives them in the order they were passed, which lets each result be matched to its future.
- **MIDI.** `migration/sdl3` builds SDL_sound's TiMidity decoder, which is under the LGPL or the Perl Artistic License. This branch leaves it out unless `SDLSOUND_DECODER_MIDI` is defined, as Lime 8 does.
- **`Dockerfile`** starts from Haxe 3.4.3 and Ubuntu 16.04, so it can't build Lime 9. It could be updated or removed.
- **WinRT** is still here and on SDL 2. The roadmap doesn't plan to finish it.
