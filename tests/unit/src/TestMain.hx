import utest.Runner;
import utest.ui.Report;
import lime.app.Application;

#if (ios && cpp)
// A Haxe exception thrown from a callback the iOS frame loop runs ends the application through std::terminate, which
// only says it was "of type Dynamic", so what it was is written to the run's log first
@:cppFileCode('
#include <exception>
#include <stdio.h>
#include <stdlib.h>
static void LimeTestTerminate () {
	try {
		std::exception_ptr current = std::current_exception ();
		if (current) std::rethrow_exception (current);
	} catch (Dynamic& error) {
		printf ("Uncaught exception: %s\\n", error.mPtr ? error->toString ().utf8_str () : "null");
	} catch (std::exception& error) {
		printf ("Uncaught exception: %s\\n", error.what ());
	} catch (...) {}
	fflush (stdout);
	abort ();
}
')
#end
class TestMain extends Application
{
	public function new()
	{
		#if (ios && cpp)
		untyped __cpp__('std::set_terminate (LimeTestTerminate)');
		#end

		#if (lime_cffi && sys && !macro)
		// AudioBufferDecodeTest decodes a file in a copy of the application before it starts SDL_sound
		if (media.AudioBufferDecodeTest.isChildBeforeApplication())
		{
			media.AudioBufferDecodeTest.runChildBeforeApplication();
			Sys.exit(0);
		}
		#end

		#if (lime_cffi && sys && !macro && (lime_opengl || lime_opengles))
		// VideoTextureOpenGLTest reads texture frames in a copy of the application, before it has any OpenGL context
		if (media.VideoTextureOpenGLTest.isChildWithoutContext())
		{
			media.VideoTextureOpenGLTest.runChildWithoutContext();
			Sys.exit(0);
		}
		#end

		super();

		#if ios
		// The tests open assets/ by relative path, as the other targets run from the folder that holds it, and write
		// files beside it. An iOS app's bundle can't be written to, and holds each asset under its own assets/
		// folder, as assets/assets/, so the tests run from the app's own storage, with the assets copied out to
		// assets/ there, where from the bundle every file read gave null and the first unchecked one ended the run
		// The asset libraries were registered at paths relative to the bundle, which the preloader reads once this
		// returns, so they are made whole first, where from storage the default library's manifest wasn't found
		var bundle = lime.system.System.applicationDirectory;
		for (paths in [@:privateAccess lime.utils.Assets.libraryPaths, @:privateAccess lime.utils.Assets.bundlePaths])
		{
			for (id in [for (id in paths.keys()) id])
			{
				var path = paths.get(id);
				if (path != null && !haxe.io.Path.isAbsolute(path)) paths.set(id, haxe.io.Path.join([bundle, path]));
			}
		}
		var storage = lime.system.System.applicationStorageDirectory;
		sys.FileSystem.createDirectory(storage);
		Sys.setCwd(storage);
		copyFolder(haxe.io.Path.join([bundle, "assets", "assets"]), "assets");
		#elseif android
		// On Android the assets are in the package, which isn't a folder, and the process starts in /, where nothing
		// can be written. The tests run from the app's own storage, with the assets copied out to assets/ there,
		// as the files the other targets run beside. The tests start before the preloader registers the asset
		// library, so its manifest says what there is. SDL reads a relative path from the app's storage before
		// the package, so what an earlier install copied out is deleted first, or it would be read again
		var storage = lime.system.System.applicationStorageDirectory;
		sys.FileSystem.createDirectory(storage);
		Sys.setCwd(storage);
		// Nor is there a /tmp, which the tests fall back on where the system names no temporary folder
		var temporary = haxe.io.Path.join([storage, "tmp"]);
		sys.FileSystem.createDirectory(temporary);
		Sys.putEnv("TMPDIR", temporary);
		var manifest = lime.utils.AssetManifest.fromFile("manifest/default.json", "manifest");
		if (manifest != null)
		{
			for (asset in manifest.assets)
			{
				var id:String = asset.id;
				if (id == null || !StringTools.startsWith(id, "assets/")) continue;
				if (sys.FileSystem.exists(id)) sys.FileSystem.deleteFile(id);
				var bytes = lime.utils.Bytes.fromFile(id);
				if (bytes == null) continue;
				sys.FileSystem.createDirectory(haxe.io.Path.directory(id));
				sys.io.File.saveBytes(id, bytes);
			}
		}
		#end

		#if cpp
		if (Sys.systemName() == "Windows")
		{
			// hxcpp attaches a windowed program to the console of the process that started it, and
			// trace then writes to that console instead of the output it was given, which Sys.stdout
			// still writes to. CI reads that output, so it never showed the report.
			haxe.Log.trace = function(v:Dynamic, ?infos:haxe.PosInfos)
			{
				var stdout = Sys.stdout();
				stdout.writeString(haxe.Log.formatOutput(v, infos) + "\n");
				stdout.flush();
			};
		}
		#end

		#if android
		// Android's log keeps about 4 KB of a message, and utest's report is one trace, so the failures after the
		// first few were lost, from the log CI reads and from what mobile_run.py prints. Each line is a message
		haxe.Log.trace = function(v:Dynamic, ?infos:haxe.PosInfos)
		{
			for (line in haxe.Log.formatOutput(v, infos).split("\n"))
				Sys.println(line);
		};
		#end

		#if (lime_cffi && sys && !macro)
		// AudioBufferDecodeTest decodes damaged sounds in a copy of the application, which may crash or hang
		if (media.AudioBufferDecodeTest.isChild())
		{
			media.AudioBufferDecodeTest.runChild();
			Sys.exit(0);
		}
		#end

		#if (lime_cffi && sys && !macro && lime_openal)
		// AudioManagerTest starts a copy of the application with no audio output to open
		if (media.AudioManagerTest.isChild())
		{
			media.AudioManagerTest.runChildCheck();
			Sys.exit(0);
		}
		#end

		#if (lime_cffi && lime_curl && sys && target.threaded && !macro)
		// CURLEasyTest makes transfers that may crash in a copy of the application
		if (net.CURLEasyTest.isChild())
		{
			net.CURLEasyTest.runChild();
			Sys.exit(0);
		}
		#end

		#if (lime_cffi && !macro && linux && !android)
		// UserDirectoryTest reads a folder name that may end the process in a copy of the application
		if (system.UserDirectoryTest.isChild())
		{
			system.UserDirectoryTest.runChild();
			Sys.exit(0);
		}
		#end

		#if (lime_cffi && sys && !macro)
		// FontRenderTest makes calls that may crash in a copy of the application
		if (text.FontRenderTest.isChild())
		{
			text.FontRenderTest.runChild();
			Sys.exit(0);
		}
		#end

		#if (lime_cffi && linux && software_gl && !macro)
		// OpenGLTest starts a copy of the application on Wayland without an X11 display
		if (graphics.OpenGLTest.isSoftwareChild())
		{
			graphics.OpenGLTest.runSoftwareChild();
			Sys.exit(0);
		}
		#end

		#if (lime_cffi && cpp && windows && !macro)
		// QuitRequestTest starts a copy of the application to ask it to quit
		if (app.QuitRequestTest.isChild())
		{
			app.QuitRequestTest.startChild(this);
			return;
		}
		#end

		#if (lime_cffi && !macro && desktop && (cpp || hl || neko))
		// TimerThreadTest makes timers on other threads in a copy of the application
		if (app.TimerThreadTest.isChild())
		{
			app.TimerThreadTest.startChild(this);
			return;
		}
		#end

		#if (lime_cffi && !macro && (windows || mac || linux) && !rpi)
		// WindowStateTest tries windows in a copy of the application
		if (ui.WindowStateTest.isChild())
		{
			ui.WindowStateTest.runChild();
			Sys.exit(0);
		}
		#end

		var runner = new Runner();

		// A copy of the application started by TestChild runs only the test it was started for
		if (TestChild.isChild())
		{
			runner.globalPattern = new EReg("\\." + TestChild.name() + "$", "");
		}
		#if (sys && !macro)
		// UTEST_PATTERN as an environment variable, so one build can run in parts, side by side. A test's name starts
		// with its package, as in ^(math|utils)\\.
		else if (Sys.getEnv("LIME_TEST_PATTERN") != null)
		{
			runner.globalPattern = new EReg(Sys.getEnv("LIME_TEST_PATTERN"), "");
		}
		#end
		runner.addCase(new app.ApplicationBackgroundTest());
		runner.addCase(new app.ApplicationEventTest());
		runner.addCase(new app.ApplicationTest());
		runner.addCase(new app.EventEditTest());
		runner.addCase(new app.EventTest());
		runner.addCase(new app.FrameConfigurationTest());
		runner.addCase(new app.FrameLoopTest());
		runner.addCase(new app.FrameOptionsTest());
		runner.addCase(new app.FrameSwapCollectorTest());
		runner.addCase(new app.FutureTest());
		runner.addCase(new app.HTML5FrameTest());
		runner.addCase(new app.HTML5FrameRateTest());
		#if lime_test_harness_exit
		// Ends the run early, for the CI step that checks such a run fails
		runner.addCase(new app.HarnessExitTest());
		#end
		runner.addCase(new app.PromiseTest());
		runner.addCase(new app.QuitRequestTest());
		runner.addCase(new app.TimerThreadTest());
		runner.addCase(new app.WorkerPromiseTest());
		runner.addCase(new graphics.CairoArgumentTest());
		runner.addCase(new graphics.GIFDecodeTest());
		runner.addCase(new graphics.CairoCompositeTest());
		runner.addCase(new graphics.CairoDrawTest());
		runner.addCase(new graphics.CairoPathTest());
		runner.addCase(new graphics.CairoPatternTest());
		runner.addCase(new graphics.CairoSurfaceTest());
		runner.addCase(new graphics.CairoTest());
		runner.addCase(new graphics.CairoTextTest());
		runner.addCase(new graphics.CairoTransformTest());
		runner.addCase(new graphics.CairoWorkerTest());
		runner.addCase(new graphics.ImageBlurTest());
		runner.addCase(new graphics.ImageBufferViewTest());
		runner.addCase(new graphics.ImageBlurNativeTest());
		runner.addCase(new graphics.ImageBlurBoundsTest());
		runner.addCase(new graphics.ImageAllocationTest());
		runner.addCase(new graphics.ImageArgumentTest());
		runner.addCase(new graphics.ImageCodecTest());
		runner.addCase(new graphics.ImageCopyTest());
		runner.addCase(new graphics.ImageDataUtilTest());
		runner.addCase(new graphics.ImageDecodeBufferTest());
		runner.addCase(new graphics.ImageDecodeOutputTest());
		runner.addCase(new graphics.ImageEdgeCaseTest());
		runner.addCase(new graphics.ImageEncodeOutputTest());
		runner.addCase(new graphics.ImageFillTest());
		runner.addCase(new graphics.ImageFlatPrimTest());
		runner.addCase(new graphics.ImageOperationCostTest());
		runner.addCase(new graphics.ImageOperationOutputTest());
		runner.addCase(new graphics.ImagePathAgreementTest());
		runner.addCase(new graphics.ImagePixelTest());
		runner.addCase(new graphics.ImageRegionTest());
		runner.addCase(new graphics.ImageWorkerTest());
		runner.addCase(new graphics.OpenGLTest());
		runner.addCase(new math.ARGBTest());
		runner.addCase(new math.BGRATest());
		runner.addCase(new math.ColorMatrixTest());
		runner.addCase(new math.Matrix3Test());
		runner.addCase(new math.Matrix4Test());
		runner.addCase(new math.RectangleTest());
		runner.addCase(new math.RGBATest());
		runner.addCase(new math.Vector2Test());
		runner.addCase(new math.Vector4Test());
		runner.addCase(new media.AudioBufferDurationTest());
		runner.addCase(new media.AudioBufferTest());
		runner.addCase(new media.AudioBufferFormatTest());
		runner.addCase(new media.AudioManagerTest());
		runner.addCase(new media.AudioOutputChangeTest());
		runner.addCase(new media.AudioOutputDeviceTest());
		runner.addCase(new media.AudioBufferLoadTest());
		runner.addCase(new media.AudioBufferStreamLoadTest());
		runner.addCase(new media.AudioBufferDecodeTest());
		runner.addCase(new media.AudioBufferReadSamplesTest());
		runner.addCase(new media.AudioInputCaptureTest());
		runner.addCase(new media.AudioInputTest());
		runner.addCase(new media.AudioInputOptionsTest());
		runner.addCase(new media.AudioSourceTest());
		runner.addCase(new media.AudioStreamDownloadTest());
		runner.addCase(new media.AudioStreamQueueTest());
		runner.addCase(new media.AudioStreamVorbisFileTest());
		runner.addCase(new media.CameraInputCaptureTest());
		runner.addCase(new media.CameraInputTest());
		runner.addCase(new media.MediaMisuseTest());
		runner.addCase(new media.OpenALSourceTest());
		runner.addCase(new media.OpenALStateTest());
		runner.addCase(new media.OpenALTest());
		runner.addCase(new media.ALCCaptureTest());
		runner.addCase(new media.VideoBytesTest());
		runner.addCase(new media.VideoConversionTest());
		runner.addCase(new media.VideoDecoderTest());
		runner.addCase(new media.VideoDecoderStateTest());
		runner.addCase(new media.VideoTextureOpenGLTest());
		runner.addCase(new media.VideoInputTest());
		runner.addCase(new media.VideoNetworkTest());
		runner.addCase(new media.VideoFrameTest());
		runner.addCase(new media.VideoSourceEventTest());
		runner.addCase(new media.VideoSourceLoopTest());
		runner.addCase(new media.VideoSourceTest());
		runner.addCase(new media.VorbisFileTest());
		runner.addCase(new net.CURLEasyTest());
		runner.addCase(new net.CURLMultiTest());
		runner.addCase(new net.CURLTest());
		runner.addCase(new net.HTTPRequestMethodsTest());
		runner.addCase(new net.HTTPRequestRedirectTest());
		runner.addCase(new net.HTTPRequestResponseTest());
		runner.addCase(new net.HTTPRequestTest());
		runner.addCase(new net.HTTPRequestTransferTest());
		runner.addCase(new net.HTTPSTest());
		runner.addCase(new net.HTML5HTTPRequestTest());
		runner.addCase(new net.LocalSocketTest());
		runner.addCase(new net.NetworkInterfaceTest());
		runner.addCase(new net.URIParserTest());
		runner.addCase(new net.HTML5WebSocketTest());
		runner.addCase(new net.WebSocketTest());
		runner.addCase(new system.BackgroundWorkerTest());
		runner.addCase(new system.CacheDirectoryTest());
		runner.addCase(new system.ClipboardFormatTest());
		runner.addCase(new system.DisplayTest());
		runner.addCase(new system.FileSystemInfoTest());
		runner.addCase(new system.FileWatcherTest());
		runner.addCase(new system.FinalizerTest());
		runner.addCase(new system.FullPathTest());
		runner.addCase(new system.GeolocationTest());
		runner.addCase(new system.HTML5ThreadPoolTest());
		runner.addCase(new system.JNITest());
		runner.addCase(new system.LocaleTest());
		runner.addCase(new system.NativeBytesThreadTest());
		runner.addCase(new system.PrivateMemoryTest());
		runner.addCase(new system.ProcessTest());
		runner.addCase(new system.ResourceLeakTest());
		runner.addCase(new system.SecureStorageTest());
		runner.addCase(new system.SensorTest());
		runner.addCase(new system.TrashTest());
		runner.addCase(new system.StorageVolumeTest());
		runner.addCase(new system.NativeStringTest());
		runner.addCase(new system.SystemOpenTest());
		runner.addCase(new system.TestChildTest());
		runner.addCase(new system.TimerTest());
		runner.addCase(new system.UserDirectoryTest());
		runner.addCase(new ui.DesktopMisuseTest());
		runner.addCase(new system.UserIdleTimeTest());
		runner.addCase(new ui.DragDropTest());
		runner.addCase(new ui.PlatformFallbackTest());
		runner.addCase(new ui.FileDialogTest());
		runner.addCase(new ui.GamepadTest());
		runner.addCase(new ui.HighDPITest());
		runner.addCase(new ui.HTML5KeyEventTest());
		runner.addCase(new ui.HTML5TouchEventTest());
		runner.addCase(new ui.HTML5WindowScaleTest());
		runner.addCase(new ui.InputEventTest());
		runner.addCase(new ui.KeyCodeTest());
		runner.addCase(new ui.KeyModifierTest());
		runner.addCase(new ui.MenuTest());
		runner.addCase(new ui.MenuOpenCloseTest());
		runner.addCase(new ui.MouseLockTest());
		runner.addCase(new ui.ScreenKeyboardTest());
		runner.addCase(new ui.TextInputTypeTest());
		runner.addCase(new ui.TrayIconTest());
		runner.addCase(new ui.WebViewTest());
		runner.addCase(new ui.WindowAttributesTest());
		runner.addCase(new ui.WindowCompositorTest());
		runner.addCase(new ui.WindowDisplayTest());
		runner.addCase(new ui.WindowEventTest());
		runner.addCase(new ui.WindowFullscreenTest());
		runner.addCase(new ui.WindowFullscreenStateTest());
		runner.addCase(new ui.WindowOrderTest());
		runner.addCase(new ui.WindowTest());
		runner.addCase(new ui.WindowStateTest());
		runner.addCase(new utils.ArrayBufferTest());
		runner.addCase(new utils.AssetAccessTest());
		runner.addCase(new utils.AssetBundleTest());
		runner.addCase(new utils.AssetCacheTest());
		runner.addCase(new utils.AssetLibraryTest());
		runner.addCase(new utils.AssetManifestTest());
		runner.addCase(new utils.HashLinkBytesTest());
		runner.addCase(new utils.AssetsTest());
		runner.addCase(new utils.AssetsLoadCacheTest());
		runner.addCase(new utils.Base64Test());
		runner.addCase(new utils.BytePointerTest());
		runner.addCase(new utils.BytesTest());
		runner.addCase(new utils.CompressionTest());
		runner.addCase(new utils.CompressionOutputTest());
		runner.addCase(new utils.DataPointerTest());
		runner.addCase(new utils.Float32ArrayTest());
		runner.addCase(new utils.HTML5BytesTest());
		runner.addCase(new utils.Float64ArrayTest());
		runner.addCase(new utils.Int8ArrayTest());
		runner.addCase(new utils.Int16ArrayTest());
		runner.addCase(new utils.Int32ArrayTest());
		runner.addCase(new utils.ObjectPoolTest());
		runner.addCase(new utils.TypedArrayAllocationTest());
		runner.addCase(new utils.PackedAssetLibraryTest());
		runner.addCase(new utils.PreloaderTest());
		runner.addCase(new utils.UInt8ArrayTest());
		runner.addCase(new utils.UInt8ClampedArrayTest());
		runner.addCase(new utils.UInt16ArrayTest());
		runner.addCase(new utils.UInt32ArrayTest());
		runner.addCase(new utils.DataViewTest());
		runner.addCase(new system.ThreadPoolTest());
		runner.addCase(new text.AndroidFontListTest());
		runner.addCase(new text.FontCharacterTest());
		runner.addCase(new text.SystemFontTest());
		runner.addCase(new text.FontGlyphOutputTest());
		runner.addCase(new text.FontTest());
		runner.addCase(new text.FontRenderTest());
		runner.addCase(new text.FontReleasedDuringACallTest());
		runner.addCase(new text.HarfBuzzBufferTest());
		runner.addCase(new text.HarfBuzzFontTest());
		runner.addCase(new text.HarfBuzzSetTest());
		runner.addCase(new text.UTF8StringTest());
		runner.addCase(new tools.ImageHelperTest());
		runner.addCase(new tools.IconHelperTest());
		#if sys
		// Each test is named as it starts, so a run that hangs shows where
		runner.onTestStart.add(function(handler)
		{
			Sys.println("Running " + Type.getClassName(Type.getClass(handler.fixture.target)) + "." + handler.fixture.method);
			Sys.stdout().flush();
		});
		#elseif (js && html5)
		// The same in the browser's console, which is all a headless browser's run can be read from.
		// Built with -Dtravis, utest's report goes there too, rather than into the page
		runner.onTestStart.add(function(handler)
		{
			js.Browser.console.log("Running " + Type.getClassName(Type.getClass(handler.fixture.target)) + "." + handler.fixture.method);
		});
		#end

		#if (lime_cffi && !macro)
		// The window tests leave their windows open, hidden, for the other tests of their class, and
		// dozens of them make every frame after take longer: on the macOS runner, 34 made a frame take
		// 51 ms by ImageWorkerTest. Once a class is done, the hidden windows it left are closed, other
		// than the application's own, as closing the last window of the application ends it
		var lastClass:String = null;
		var leftOpen:Array<lime.ui.Window> = [];
		runner.onTestComplete.add(function(handler)
		{
			leftOpen = Application.current.windows.copy();
		});
		runner.onTestStart.add(function(handler)
		{
			var testClass = Type.getClassName(Type.getClass(handler.fixture.target));

			if (lastClass != null && testClass != lastClass)
			{
				var application = Application.current;

				for (window in leftOpen)
				{
					if (window.hidden && window != application.window && application.windows.length > 1 && application.windows.indexOf(window) > -1)
					{
						window.close();
					}
				}

				leftOpen = [];
			}

			lastClass = testClass;
		});
		#end

		// A run narrowed by CI's tests input can match no test on a target that has none of them, as
		// WebSocketTest on AIR, and utest fails a run with no tests. The input says so with
		// lime_test_narrowed_by_input. A pattern a step gives itself must match, so a renamed test class
		// fails its step rather than passing with nothing tested (#2703)
		#if lime_test_narrowed_by_input
		if (runner.length == 0 && runner.globalPattern != null)
		{
			runner.globalPattern = null;
			runner.addCase(new NoTestMatchesThePattern());
		}
		#end

		#if sys
		// Closing the application's last window ends it through System.exit(0), which a test can do by
		// mistake, or through a bug in the window code it tests, before the report is printed. Such a run
		// fails and names the test that was running, where it passed with every test after it skipped. The
		// report itself ends the run through Sys.exit, which onExit doesn't hear. Ahead of the application's own
		// listener at -1000, which takes the rest off onExit as it runs (#2700)
		var running:String = null;
		var completed = false;
		runner.onTestStart.add(function(handler)
		{
			running = Type.getClassName(Type.getClass(handler.fixture.target)) + "." + handler.fixture.method;
		});
		runner.onComplete.add(function(_)
		{
			completed = true;
		});
		onExit.add(function(_:Int)
		{
			if (completed || onExit.canceled) return;

			Sys.println("The application ended " + (running != null ? "during " + running : "before any test started") + ", before the run's report");
			Sys.stdout().flush();
			Sys.exit(1);
		}, false, -900);
		#end

		Report.create(runner);
		runner.run();
	}

	#if (cpp && windows && !macro)
	// hxcpp shows an exception that leaves a windowed program in a message box, which no one closes on
	// CI, so the run hangs until its step times out. It is written to the output instead, and the run
	// fails, as on the other targets (and TestChild reads it from a copy of the application)
	public override function exec():Int
	{
		try
		{
			return super.exec();
		}
		catch (e:Dynamic)
		{
			Sys.println("Uncaught exception - " + Std.string(e));
			Sys.println(haxe.CallStack.toString(haxe.CallStack.exceptionStack()));
			Sys.stdout().flush();
			Sys.exit(1);
			return 1;
		}
	}
	#end

	#if ios
	/** Copies every file under `from` to `to`, replacing what an earlier install copied **/
	private static function copyFolder(from:String, to:String):Void
	{
		if (!sys.FileSystem.exists(from) || !sys.FileSystem.isDirectory(from)) return;
		sys.FileSystem.createDirectory(to);

		for (name in sys.FileSystem.readDirectory(from))
		{
			var source = haxe.io.Path.join([from, name]);
			var target = haxe.io.Path.join([to, name]);
			if (sys.FileSystem.isDirectory(source)) copyFolder(source, target);
			else sys.io.File.copy(source, target);
		}
	}
	#end
}

private class NoTestMatchesThePattern extends utest.Test
{
	public function testNoTestMatchesThePattern():Void
	{
		trace("UTEST_PATTERN matches no test on this target; if it should, check its spelling");
		utest.Assert.pass("UTEST_PATTERN matches no test on this target; if it should, check its spelling");
	}
}
