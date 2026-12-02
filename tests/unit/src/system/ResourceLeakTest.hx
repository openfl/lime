package system;

import lime.app.Application;
import lime.graphics.Image;
import lime.ui.MouseCursor;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	What the native features keep of the system after they are made and let go of many times: handles (open files on
	Linux), threads, memory and, on Windows, USER and GDI objects, which windows, cursors, icons and menus take and
	which run out at 10,000 a process, after which no window can be made. An application that opens a dialog window,
	plays a video or a streamed sound, or loads a URL each time the user asks does each many times in a session.

	Each test does a thing a few times first, as the first use starts subsystems that stay (Media Foundation, COM,
	the WebView engine, OpenAL), then does it many times, and then twice as many, sampling the process before and
	after each once the application has updated and collected. What the second kept beyond the first is what each
	time keeps, which a constant the system keeps for each run of work doesn't change. Each time is done from an
	update, as an application would, so what is let go of at the next update is. A count that grows with every time
	is a leak. Windows and Linux, where the process's resources can be read; elsewhere each test says so and passes.
**/
#if (lime_cffi && !macro)
@:access(lime._internal.backend.native.NativeApplication)
@:access(lime._internal.backend.native.NativeCFFI)
#end
class ResourceLeakTest extends Test
{
	#if (lime_cffi && sys && target.threaded && !macro && (windows || linux))
	private static inline var TONE = "assets/tone.ogg";
	private static inline var VIDEO = "assets/video.mp4";
	private static inline var FONT = "assets/mono.ttf";

	// How many times the primary display's ICC profile is read, as SDL reads it for each window
	private static inline var ICC_READS = 20;

	// Rounds of videos, each ending with all of them let go of, and what a count may rise by from the second to the last
	private static inline var VIDEO_ROUNDS = 5;
	private static inline var ROUND_SLACK = 12;

	public function new()
	{
		super();
	}

	public function setupClass(async:Async):Void
	{
		// A test that needs the application's window waits for it, as the run starts before it is made
		async.setTimeout(10000);
		var timer = new haxe.Timer(20);
		timer.run = function()
		{
			if (Application.current != null && Application.current.window != null)
			{
				timer.stop();
				async.done();
			}
		};
	}

	public function teardownClass(async:Async):Void
	{
		// A class whose setupClass is async needs an async teardownClass, or a narrowed run never moves on (#2714)
		async.setTimeout(10000);
		haxe.Timer.delay(function() async.done(), 0);
	}

	// A window that is opened and closed again, as a dialog or a tool window is, gives back its handles and its USER
	// and GDI objects.
	//
	// SDL reads the ICC profile of each new window's display, and Windows' color management keeps registry keys of the
	// Monitor device class from each read and never closes them: 3 a window on a machine with three monitors, and
	// none on CI's runners, which have no monitor (#2757). The handles that read alone keeps are measured first, with
	// the read made through a test-only hook, and that many are allowed for each window, so a handle Lime keeps still
	// fails the test wherever it runs.
	public function testWindowsOpenedAndClosedKeepNothing(async:Async):Void
	{
		var each = handlesKeptByAnICCProfileRead();
		if (each > 0) trace("Reading a display's ICC profile keeps " + each + " handles here (#2757), which are allowed for each window");

		measure(async, [
			{
				what: "opening and closing a window, allowing the " + each + " handles reading a display's ICC profile keeps (#2757)",
				warmup: 3,
				count: 20,
				handlesEach: each,
				action: function(i)
				{
					var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "ResourceLeakTest"});
					window.close();
				}
			}
		]);
	}

	// Setting a custom cursor makes an SDL cursor, an HCURSOR on Windows, and setting another, or a system cursor,
	// should free the one before. An application that animates its cursor sets one every few frames
	public function testCustomCursorsSetAgainAndAgainKeepNothing(async:Async):Void
	{
		var window = Application.current.window;
		var images = [for (i in 0...4) new Image(null, 0, 0, 32, 32, 0xFF000000 | (i * 0x3F3F3F))];

		measure(async, [
			{
				what: "setting a custom cursor",
				warmup: 4,
				count: 200,
				action: function(i) window.setCustomCursor(images[i % images.length], 0, 0)
			}
		], function() window.cursor = MouseCursor.DEFAULT);
	}

	// Each system cursor shown makes an SDL cursor too, and the one shown before should go
	public function testSystemCursorsSetAgainAndAgainKeepNothing(async:Async):Void
	{
		var window = Application.current.window;
		var cursors = [MouseCursor.ARROW, MouseCursor.CROSSHAIR, MouseCursor.MOVE, MouseCursor.POINTER, MouseCursor.TEXT, MouseCursor.WAIT];

		measure(async, [
			{
				what: "setting a system cursor",
				warmup: 6,
				count: 300,
				action: function(i) window.cursor = cursors[i % cursors.length]
			}
		], function() window.cursor = MouseCursor.DEFAULT);
	}

	// A window's icon is an HICON on Windows, and setting another should free the one it replaces, as an application
	// that shows a count or a state in its icon sets it often. Each was kept, one USER and three GDI objects a time,
	// so after about 2,500 icons the process could make no more windows, cursors or icons (#2730)
	public function testWindowIconsSetAgainAndAgainKeepNothing(async:Async):Void
	{
		var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "ResourceLeakTest icon"});
		var images = [for (i in 0...4) new Image(null, 0, 0, 32, 32, 0xFF0000FF | (i * 0x3F3F3F00))];

		measure(async, [
			{
				what: "setting a window's icon",
				warmup: 4,
				count: 100,
				action: function(i) window.setIcon(images[i % images.length])
			}
		], function() window.close());
	}

	// A window's menu bar is an HMENU on Windows, made from the Menu each time it is set, and setting another, or
	// none, should destroy it. Applications rebuild their menu bar as their state changes
	public function testMenuBarsSetAgainAndAgainKeepNothing(async:Async):Void
	{
		if (!lime.ui.Menu.isSupported)
		{
			trace("Menus are not supported here, so what they keep was not measured");
			Assert.pass();
			async.done();
			return;
		}

		var window = Application.current.createWindow({width: 200, height: 100, hidden: true, title: "ResourceLeakTest menu"});

		measure(async, [
			{
				what: "setting a window's menu bar",
				warmup: 3,
				count: 60,
				action: function(i)
				{
					var menu = new lime.ui.Menu();
					var file = new lime.ui.Menu();
					file.add(new lime.ui.MenuItem("Open " + i));
					file.addSeparator();
					file.add(new lime.ui.MenuItem("Quit"));
					menu.addSubmenu("File", file);
					menu.add(new lime.ui.MenuItem("Help"));
					window.menu = menu;
					window.menu = null;
				}
			}
		], function() window.close());
	}

	// A tray icon that is closed takes its icon out of the tray and frees the HICON it showed
	public function testTrayIconsMadeAndClosedKeepNothing(async:Async):Void
	{
		if (!lime.ui.TrayIcon.isSupported)
		{
			trace("Tray icons are not supported here, so what they keep was not measured");
			Assert.pass();
			async.done();
			return;
		}

		var image = new Image(null, 0, 0, 16, 16, 0xFF00FF00);

		measure(async, [
			{
				what: "making and closing a tray icon",
				warmup: 2,
				count: 30,
				action: function(i)
				{
					var tray = new lime.ui.TrayIcon(image, "ResourceLeakTest");
					tray.icon = image;
					tray.tooltip = "ResourceLeakTest " + i;
					tray.close();
				}
			}
		]);
	}

	// A web view that is opened on a page and closed gives back what its engine took in this process, as an
	// application that shows a help page or a sign-in page each time it is asked does. Each view is closed the
	// update after the next is opened, once it has loaded or after a second
	public function testWebViewsOpenedAndClosedKeepNothing(async:Async):Void
	{
		if (!lime.ui.WebView.isSupported)
		{
			trace("Web views are not supported here, so what they keep was not measured");
			Assert.pass();
			async.done();
			return;
		}

		#if windows
		// On GitHub's Windows runner each web view keeps a handle in StageWebView's engine, with that runner's WebView2
		// runtime, until DimensionscapeOrg/stagewebview#6 is fixed. It runs everywhere else
		if (Sys.getEnv("GITHUB_ACTIONS") == "true")
		{
			trace("Skipped on GitHub's Windows runner, where a web view keeps a handle (DimensionscapeOrg/stagewebview#6)");
			Assert.pass();
			async.done();
			return;
		}
		#end

		var window = Application.current.window;
		var loads = 0;

		measure(async, [
			{
				what: "opening a web view on a page and closing it",
				warmup: 2,
				count: 6,
				settle: 2,
				action: function(i)
				{
					var view = new lime.ui.WebView(window, {width: 120, height: 80});
					var loaded = false;
					view.onLoad.add(function() loaded = true);
					view.loadHTML("<p>ResourceLeakTest " + i + "</p>");
					var end = haxe.Timer.stamp() + 5;
					while (!loaded && haxe.Timer.stamp() < end)
					{
						// The engine's events come through the application's loop, which this update holds, so it is
						// pumped as the WebView tests do
						lime._internal.backend.native.NativeCFFI.lime_web_view_process_events();
						var update = lime._internal.backend.native.NativeApplication.__updateWebViews;
						if (update != null) update();
						Sys.sleep(0.005);
					}
					if (loaded) loads++;
					view.close();
				}
			}
		], function() Assert.isTrue(loads > 0, "no web view loaded its page, so what a loaded one keeps was not measured"));
	}

	// A video that is opened, played and let go of ends its decoding and sound threads and closes its reader, as an
	// application that plays a clip between levels does each time. Each round ends with every video let go of, so the
	// media framework the last one started may be shut down; one that keeps something each time it starts again, as
	// Media Foundation on Windows kept a thread pool, about 22 handles, rises round after round (#2760)
	public function testVideosOpenedAndDisposedKeepNothing(async:Async):Void
	{
		if (!lime.media.VideoSource.isSupported || !canDecode())
		{
			trace("Videos can't be decoded here, so what they keep was not measured");
			Assert.pass();
			async.done();
			return;
		}

		var frame = new lime.media.VideoFrame();

		measureRounds(async, {
			what: "opening, playing and disposing of videos",
			warmup: 4,
			rounds: VIDEO_ROUNDS,
			perRound: 3,
			megabytes: 48,
			settle: 2,
			action: function(i)
			{
				var video = new lime.media.VideoSource(VIDEO);
				video.play();
				var end = haxe.Timer.stamp() + 0.5;
				while (!video.readFrame(frame) && haxe.Timer.stamp() < end)
				{
					Sys.sleep(0.005);
				}
				video.dispose();
			}
		});
	}

	// A decoder that is opened and closed again ends its thread and closes its file, and with the last one closed, the
	// media framework it started can be started again without keeping anything (#2760)
	public function testVideoDecodersOpenedAndClosedKeepNothing(async:Async):Void
	{
		if (!canDecode())
		{
			trace("Videos can't be decoded here, so what decoders keep was not measured");
			Assert.pass();
			async.done();
			return;
		}

		var frame = new lime.media.VideoFrame();

		measureRounds(async, {
			what: "opening, reading and closing video decoders",
			warmup: 4,
			rounds: VIDEO_ROUNDS,
			perRound: 3,
			megabytes: 48,
			settle: 2,
			action: function(i)
			{
				var decoder = lime.media.VideoDecoder.fromFile(VIDEO);
				if (decoder == null) return;
				var end = haxe.Timer.stamp() + 0.5;
				while (!decoder.readFrame(frame) && haxe.Timer.stamp() < end)
				{
					Sys.sleep(0.005);
				}
				decoder.close();
			}
		});
	}

	// A camera that is started, read and let go of stops its capture, and the media framework each capture starts and
	// shuts down keeps nothing from one to the next, as Media Foundation on Windows did for videos (#2760). It opens the
	// camera, so it runs only where LIME_TEST_CAMERA is 1, as CameraInputTest's do
	public function testCamerasStartedAndDisposedKeepNothing(async:Async):Void
	{
		if (Sys.getEnv("LIME_TEST_CAMERA") != "1" || !lime.media.CameraInput.isSupported || lime.media.CameraInput.devices.length == 0)
		{
			trace("LIME_TEST_CAMERA is not 1, or there is no camera here, so what a capture keeps was not measured");
			Assert.pass();
			async.done();
			return;
		}

		var frame = new lime.media.VideoFrame();

		measureRounds(async, {
			what: "starting, reading and disposing of a camera",
			warmup: 2,
			rounds: VIDEO_ROUNDS,
			perRound: 2,
			megabytes: 48,
			settle: 2,
			action: function(i)
			{
				var camera = new lime.media.CameraInput();
				camera.start();
				var end = haxe.Timer.stamp() + 2;
				while (!camera.readFrame(frame) && haxe.Timer.stamp() < end)
				{
					Sys.sleep(0.005);
				}
				camera.stop();
				camera.dispose();
			}
		});
	}

	// A streamed sound that is played and let go of closes its file and decoder, and the thread that refills streams
	// is not one more for each, as OpenFL streams music and long sounds and an application plays them again and again
	public function testStreamedSoundsPlayedAndDisposedKeepNothing(async:Async):Void
	{
		measure(async, [
			{
				what: "streaming, playing and disposing of a sound",
				warmup: 3,
				count: 40,
				megabytes: 24,
				action: function(i)
				{
					var buffer = lime.media.AudioBuffer.fromFileStream(TONE);
					if (buffer == null) return;
					var source = new lime.media.AudioSource(buffer);
					source.play();
					source.dispose();
					buffer.dispose();
				}
			}
		]);
	}

	// A decoded sound that is played and let go of deletes its OpenAL source and buffer
	public function testSoundsPlayedAndDisposedKeepNothing(async:Async):Void
	{
		measure(async, [
			{
				what: "decoding, playing and disposing of a sound",
				warmup: 3,
				count: 60,
				megabytes: 24,
				action: function(i)
				{
					var buffer = lime.media.AudioBuffer.fromFile(TONE);
					if (buffer == null) return;
					var source = new lime.media.AudioSource(buffer);
					source.play();
					source.dispose();
					buffer.dispose();
				}
			}
		]);
	}

	// On HashLink the native watcher was never made: hl_file_watcher_create gave null, its body commented out since
	// 2018, and addDirectory() then read through the null handle and ended the process. Checked without calling it (#2729)
	public function testAFileWatcherHasANativeWatcherToWatchWith():Void
	{
		var watcher = new lime.system.FileWatcher();
		Assert.notNull(@:privateAccess watcher.handle, "a FileWatcher has no native watcher, so addDirectory() would end the process");
	}

	// A file watcher that stops watching every folder and is let go of, or is disposed of, ends its thread and closes
	// the folders it had open, as one an editor makes for each project it opens. Its native watcher kept its callback,
	// a method of the watcher, as a GC root, so neither was ever freed. On HashLink, watching ended the process (#2729)
	public function testFileWatchersLetGoOfKeepNothing(async:Async):Void
	{
		var folder = haxe.io.Path.join([temporaryFolder(), "lime-leak-watch"]);
		sys.FileSystem.createDirectory(folder);

		measure(async, [
			{
				what: "watching a folder and stopping",
				warmup: 2,
				count: 20,
				action: function(i)
				{
					var watcher = new lime.system.FileWatcher();
					watcher.addDirectory(folder, false);
					watcher.removeDirectory(folder);
				}
			},
			{
				what: "watching a folder and disposing of the watcher",
				warmup: 2,
				count: 20,
				action: function(i)
				{
					var watcher = new lime.system.FileWatcher();
					watcher.addDirectory(folder, false);
					watcher.dispose();
				}
			}
		], function() sys.FileSystem.deleteDirectory(folder));
	}

	// A local socket connection that both ends close gives back its pipe or socket
	public function testLocalConnectionsClosedKeepNothing(async:Async):Void
	{
		if (!lime.net.LocalSocket.isSupported)
		{
			trace("Local sockets are not supported here, so what they keep was not measured");
			Assert.pass();
			async.done();
			return;
		}

		var update = function() lime._internal.backend.native.NativeCFFI.lime_local_socket_update();

		measure(async, [
			{
				what: "connecting and closing a local socket",
				warmup: 2,
				count: 30,
				action: function(i)
				{
					var name = "lime-leak-" + Std.random(1000000) + "-" + i;
					var server = new lime.net.LocalServer();
					var taken:lime.net.LocalSocket = null;
					server.onConnect.add(function(socket) taken = socket);
					if (!server.listen(name)) return;

					var client = new lime.net.LocalSocket();
					client.connect(name, 3000);
					client.send(haxe.io.Bytes.ofString("hello"));
					pump(function() return taken != null && client.connected, 3, update);

					client.close();
					if (taken != null) taken.close();
					server.close();
					pump(function() return false, 0.02, update);
				}
			}
		]);
	}

	// A WebSocket that connects and closes gives back its socket, and the server's side of it is let go of too
	#if (haxe_ver >= 4.0)
	public function testWebSocketsConnectedAndClosedKeepNothing(async:Async):Void
	{
		var server = new lime.net.WebSocketServer();
		var taken:Array<lime.net.WebSocket> = [];
		server.onConnect.add(function(socket) taken.push(socket));
		if (!server.listen(0, "127.0.0.1"))
		{
			Assert.fail("the WebSocket server could not listen");
			async.done();
			return;
		}

		var update = function()
		{
			var update = lime._internal.backend.native.NativeApplication.__updateWebSockets;
			if (update != null) update();
		};

		measure(async, [
			{
				what: "connecting and closing a WebSocket",
				warmup: 2,
				count: 20,
				action: function(i)
				{
					var client = new lime.net.WebSocket();
					var connected = false;
					var closed = false;
					client.onConnect.add(function() connected = true);
					client.onClose.add(function(_, _) closed = true);
					client.connect("ws://127.0.0.1:" + server.localPort + "/");
					pump(function() return connected && taken.length > 0, 5, update);
					client.close();
					pump(function() return closed, 5, update);
					for (socket in taken) socket.close();
					taken = [];
					pump(function() return false, 0.05, update);
				}
			}
		], function() server.close());
	}
	#end

	// A thread pool whose jobs are done and that is cancelled ends its threads, and is let go of once the application
	// has updated, as an application that makes one for each task does
	public function testThreadPoolsCancelledKeepNothing(async:Async):Void
	{
		measure(async, [
			{
				what: "running two jobs on a thread pool and cancelling it",
				warmup: 2,
				count: 20,
				settle: 2.5,
				action: function(i)
				{
					var pool = new lime.system.ThreadPool(0, 2, lime.system.WorkOutput.ThreadMode.MULTI_THREADED);
					var done = 0;
					pool.onComplete.add(function(_)
					{
						if (++done == 2) pool.cancel();
					});
					for (j in 0...2)
					{
						pool.run(function(state:Dynamic, output:lime.system.WorkOutput) output.sendComplete(state), j);
					}
				}
			}
		]);
	}

	// Fonts loaded from a file and drawn are freed with their FreeType face when collected, as text renderers that
	// load a font for each size or style do
	public function testFontsLoadedAndRenderedKeepNothing(async:Async):Void
	{
		measure(async, [
			{
				what: "loading a font and rendering a glyph",
				warmup: 3,
				count: 200,
				megabytes: 16,
				action: function(i)
				{
					var font = lime.text.Font.fromFile(FONT);
					if (font == null) return;
					var glyph = font.getGlyph("A");
					font.renderGlyphWithLoadFlags(glyph, 24 + (i % 8), 96 + (i % 2) * 48);
					font.renderGlyph(glyph, 16);
				}
			}
		]);
	}

	// Listing what the system has asks it each time, and gives nothing back to keep
	public function testListingTheSystemsDevicesKeepsNothing(async:Async):Void
	{
		measure(async, [
			{what: "listing the network interfaces", warmup: 3, count: 200, action: function(i) lime.net.NetworkInterface.getInterfaces()},
			{what: "listing the storage volumes", warmup: 3, count: 100, action: function(i) lime.system.StorageVolume.getVolumes()},
			{
				what: "listing the displays",
				warmup: 3,
				count: 200,
				action: function(i)
				{
					for (j in 0...lime.system.System.numDisplays)
					{
						var display = lime.system.System.getDisplay(j);
						if (display != null) display.supportedModes;
					}
				}
			},
			{what: "listing the audio inputs", warmup: 3, count: 50, action: function(i) lime.media.AudioInput.devices},
			{what: "listing the cameras", warmup: 2, count: 20, action: function(i) lime.media.CameraInput.devices},
			{
				what: "reading the free space and whether a path is hidden or a link",
				warmup: 3,
				count: 300,
				action: function(i)
				{
					lime.system.System.getFreeSpace(temporaryFolder());
					lime.system.System.isHidden(temporaryFolder());
					lime.system.System.isSymbolicLink(temporaryFolder());
				}
			},
			{what: "reading the preferred locales", warmup: 3, count: 200, action: function(i) lime.system.Locale.preferredLocales}
		]);
	}

	// Reading the clipboard opens it and locks its data, which should both be given back. Its text is put back after
	public function testReadingTheClipboardKeepsNothing(async:Async):Void
	{
		var text = lime.system.Clipboard.text;
		var image = new Image(null, 0, 0, 64, 64, 0xFF336699);

		measure(async, [
			{
				what: "reading the clipboard's text and formats",
				warmup: 3,
				count: 200,
				action: function(i)
				{
					lime.system.Clipboard.text;
					lime.system.Clipboard.hasFormat(lime.system.ClipboardFormat.HTML);
					lime.system.Clipboard.getData(lime.system.ClipboardFormat.FILE_LIST);
				}
			},
			{
				what: "setting and reading an image on the clipboard",
				warmup: 2,
				count: 30,
				megabytes: 32,
				action: function(i)
				{
					lime.system.Clipboard.setData(lime.system.ClipboardFormat.IMAGE, image);
					lime.system.Clipboard.getData(lime.system.ClipboardFormat.IMAGE);
				}
			}
		], function()
		{
			if (text != null) lime.system.Clipboard.text = text;
		});
	}

	// Reading a window's pixels makes an image each time, which is freed with it
	public function testReadingAWindowsPixelsKeepsNothing(async:Async):Void
	{
		var window = Application.current.window;

		measure(async, [
			{
				what: "reading the window's pixels",
				warmup: 3,
				count: 60,
				megabytes: 32,
				action: function(i) window.readPixels()
			}
		]);
	}

	// Helpers

	/**
		What grew from `from` to `to` beyond what the first `count` kept, from `first` to `before`, and what may grow
		besides: a quarter of `count` more handles and USER and GDI objects, as the system keeps some for reuse, two
		more threads, and `megabytes` more private memory where it is given. Where the first `count` let go of more
		than they kept, as of what earlier tests left, that counts as nothing kept, where it made the next grow.
	**/
	private static function grewBeyond(first:ProcessResources, before:ProcessResources, from:ProcessResources, to:ProcessResources,
			m:Measurement):Array<String>
	{
		var slack = Std.int(m.count / 4) + 4;
		var grew = [];

		function check(name:String, kept:Float, keptFirst:Float, allowed:Float):Void
		{
			if (kept - (keptFirst > 0 ? keptFirst : 0) > allowed) grew.push(name);
		}

		// What the system keeps each time is kept by the second `count` beyond the first as well
		var systemHandles = m.handlesEach != null ? m.handlesEach * m.count : 0;
		check("handles", to.handles - from.handles, before.handles - first.handles, slack + systemHandles);
		check("threads", to.threads - from.threads, before.threads - first.threads, 2);
		check("USER objects", to.userObjects - from.userObjects, before.userObjects - first.userObjects, slack);
		check("GDI objects", to.gdiObjects - from.gdiObjects, before.gdiObjects - first.gdiObjects, slack);
		if (m.megabytes != null) check("private memory", to.privateBytes - from.privateBytes, before.privateBytes - first.privateBytes, m.megabytes * 1048576);

		return grew;
	}

	/**
		For each measurement, does `action` `warmup` times, then `count` times, then twice `count` times, taking a
		sample before and after each, then the next. What is kept each time is what the second kept beyond the first,
		as the system can keep a few things for each run of work that don't grow with it, such as the Windows thread
		pool's wait packets each time Media Foundation's work queues wake. The actions are done from the application's
		updates, a few each, and each sample is taken `settle` seconds after the last, a quarter of a second by
		default, so what is let go of on an update has been. Handles and USER and GDI objects may grow by a quarter of
		`count` more, as the system keeps some for reuse, and threads by two. Where `megabytes` is given, private
		memory may grow by that many more. What grew past that is measured over twice `count` once more, and fails
		only if it grows there as well, as a pool the system starts on demand, such as GLib's threads, grows once.
		Then `cleanUp`, and the test is done.
	**/
	private static function measure(async:Async, measurements:Array<Measurement>, cleanUp:Void->Void = null):Void
	{
		async.setTimeout(120000);

		var finish = function()
		{
			if (cleanUp != null) cleanUp();
			async.done();
		};

		if (!ProcessResources.supported)
		{
			trace("The process's resources can't be read here, so what " + measurements[0].what + " keeps was not measured");
			Assert.pass();
			finish();
			return;
		}

		var index = 0;
		function next():Void
		{
			if (index >= measurements.length)
			{
				finish();
				return;
			}

			var m = measurements[index++];
			var settle = m.settle != null ? m.settle : 0.25;
			repeat(m.action, 0, m.warmup, settle, function()
			{
				var first = ProcessResources.sample();
				repeat(m.action, m.warmup, m.count, settle, function()
				{
					var before = ProcessResources.sample();
					repeat(m.action, m.warmup + m.count, m.count * 2, settle, function()
					{
						var after = ProcessResources.sample();
						var grew = grewBeyond(first, before, before, after, m);

						if (grew.length == 0)
						{
							Assert.pass();
							next();
							return;
						}

						// A pool the system starts as it is needed, or a collection that comes late, grows once, where what keeps
						// something each time grows again
						repeat(m.action, m.warmup + m.count * 3, m.count * 2, settle, function()
						{
							var again = ProcessResources.sample();
							var still = grewBeyond(first, before, after, again, m);
							var message = m.what + " kept something each time: " + (m.count * 2) + " times, " + after.since(before) + ", and "
								+ (m.count * 2) + " more, " + again.since(after) + ", where " + m.count + " times kept " + before.since(first);

							for (name in grew)
							{
								Assert.isFalse(still.indexOf(name) > -1, name + ": " + message);
							}

							next();
						});
					});
				});
			});
		}

		next();
	}

	/**
		Does `action` `warmup` times, then `rounds` rounds of `perRound` times, each followed by `settle` seconds and a
		sample, and fails where a count rose from the second round's sample to the last's: what is kept once a round, as
		by a subsystem that is shut down when the last thing using it goes and started again by the next, which
		`measure()` takes for a constant and cancels (#2760). Handles and USER and GDI objects may rise by `ROUND_SLACK`,
		threads by two, and private memory by `megabytes` where given.
	**/
	private static function measureRounds(async:Async, m:RoundsMeasurement):Void
	{
		async.setTimeout(120000);

		if (!ProcessResources.supported)
		{
			trace("The process's resources can't be read here, so what " + m.what + " keeps was not measured");
			Assert.pass();
			async.done();
			return;
		}

		var settle = m.settle != null ? m.settle : 0.25;
		var samples:Array<ProcessResources> = [];
		var done = m.warmup;

		function round():Void
		{
			repeat(m.action, done, m.perRound, settle, function()
			{
				done += m.perRound;
				samples.push(ProcessResources.sample());

				if (samples.length < m.rounds)
				{
					round();
					return;
				}

				var second = samples[1];
				var last = samples[samples.length - 1];
				var rose = [];
				if (last.handles - second.handles > ROUND_SLACK) rose.push("handles");
				if (last.threads - second.threads > 2) rose.push("threads");
				if (last.userObjects - second.userObjects > ROUND_SLACK) rose.push("USER objects");
				if (last.gdiObjects - second.gdiObjects > ROUND_SLACK) rose.push("GDI objects");
				if (m.megabytes != null && last.privateBytes - second.privateBytes > m.megabytes * 1048576) rose.push("private memory");

				var message = m.what + ", " + m.perRound + " a round, kept something each round: handles after each round "
					+ [for (sample in samples) sample.handles].join(", ") + ", threads " + [for (sample in samples) sample.threads].join(", ")
					+ ", and from the second round to the last " + last.since(second);

				for (name in rose)
				{
					Assert.fail(name + ": " + message);
				}

				if (rose.length == 0) Assert.pass();
				async.done();
			});
		}

		repeat(m.action, 0, m.warmup, settle, round);
	}

	/** Calls `action` `count` times from the application's updates, then `done` `settle` seconds after the last **/
	private static function repeat(action:Int->Void, first:Int, count:Int, settle:Float, done:Void->Void):Void
	{
		var application = Application.current;
		var perUpdate = Std.int(Math.max(1, Math.ceil(count / 40)));
		var i = 0;

		function finished():Void
		{
			var end = haxe.Timer.stamp() + settle;
			function wait(_:Int):Void
			{
				if (haxe.Timer.stamp() < end) return;
				application.onUpdate.remove(wait);
				done();
			}
			application.onUpdate.add(wait);
		}

		if (count <= 0)
		{
			finished();
			return;
		}

		function step(_:Int):Void
		{
			for (j in 0...perUpdate)
			{
				if (i >= count) break;
				action(first + i);
				i++;
			}

			if (i >= count)
			{
				application.onUpdate.remove(step);
				finished();
			}
		}
		application.onUpdate.add(step);
	}

	/**
		How many handles reading a display's ICC profile keeps, as SDL reads it for each window it makes: on Windows,
		registry keys of the Monitor device class that the color management keeps from each read (#2757). The read is
		made, after one to start what it starts, `ICC_READS` times through the test-only hook
		`lime_system_test_read_icc_profile`, which does what SDL does: `CreateDCW` on the display's device name,
		`GetICMProfileW` and `DeleteDC`. 0 where nothing is read.
	**/
	private static function handlesKeptByAnICCProfileRead():Int
	{
		if (Sys.systemName() != "Windows" || !ProcessResources.supported) return 0;

		@:privateAccess lime._internal.backend.native.NativeCFFI.lime_system_test_read_icc_profile();

		var before = ProcessResources.sample();
		for (i in 0...ICC_READS)
		{
			@:privateAccess lime._internal.backend.native.NativeCFFI.lime_system_test_read_icc_profile();
		}
		var after = ProcessResources.sample();

		return Std.int(Math.max(0, Math.round((after.handles - before.handles) / ICC_READS)));
	}

	private static function canDecode():Bool
	{
		var decoder = lime.media.VideoDecoder.fromFile(VIDEO);
		if (decoder == null) return false;
		decoder.close();
		return true;
	}

	private static function pump(done:Void->Bool, seconds:Float, update:Void->Void):Bool
	{
		var end = haxe.Timer.stamp() + seconds;
		while (!done())
		{
			if (haxe.Timer.stamp() >= end) return false;
			update();
			Sys.sleep(0.001);
		}
		return true;
	}

	private static function temporaryFolder():String
	{
		var folder = Sys.getEnv("TEMP");
		if (folder == null || folder == "") folder = Sys.getEnv("TMPDIR");
		if (folder == null || folder == "") folder = "/tmp";
		return folder;
	}
	#else
	public function new()
	{
		super();
	}

	public function testWhatIsKeptIsMeasuredOnlyOnWindowsAndLinux():Void
	{
		Assert.pass();
	}
	#end
}

#if (lime_cffi && sys && target.threaded && !macro && (windows || linux))
private typedef Measurement =
{
	var what:String;
	var warmup:Int;
	var count:Int;
	var action:Int->Void;
	@:optional var megabytes:Null<Float>;
	@:optional var settle:Null<Float>;

	// Handles the system keeps each time, which are allowed beyond the slack
	@:optional var handlesEach:Null<Int>;
}

private typedef RoundsMeasurement =
{
	var what:String;
	var warmup:Int;
	var rounds:Int;
	var perRound:Int;
	var action:Int->Void;
	@:optional var megabytes:Null<Float>;
	@:optional var settle:Null<Float>;
}
#end
