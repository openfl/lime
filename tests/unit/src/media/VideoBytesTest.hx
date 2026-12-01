package media;

import haxe.io.Bytes;
import haxe.Timer;
import lime.media.VideoDecoder;
import lime.media.VideoFrame;
import lime.media.VideoSource;
import lime.utils.AssetLibrary;
import lime.utils.Assets;
import utest.Assert;
import utest.Async;
import utest.Test;

/**
	Videos opened from bytes, and from an asset embedded in the application,
	which has no file of its own. Native targets write the bytes to a
	temporary file, as the platform decoders read files, and delete it when
	the video is closed. HTML5 plays them from a `blob:` URL.
**/
class VideoBytesTest extends Test
{
	private static inline var PATH = "assets/video.mp4";

	// The same video, embedded in the application by project.xml. HTML5 serves
	// it from its URL all the same.
	private static inline var EMBEDDED = "embedded/video.mp4";

	// The same video again, from a library that holds it in memory
	private static inline var MEMORY = "memory:video.mp4";

	// Opening can take seconds on a busy or cold machine, such as a CI runner
	private static inline var TIMEOUT = 15000;

	private var decoders:Array<VideoDecoder> = [];
	private var videos:Array<VideoSource> = [];

	public function new()
	{
		super();
	}

	public function setupClass(async:Async):Void
	{
		async.setTimeout(10000);

		// The tests run before the application's preloader has loaded its
		// library, which holds the embedded video
		Assets.loadLibrary("default").onComplete(function(_) async.done()).onError(function(error)
		{
			trace("Assets.loadLibrary(\"default\") failed: " + error);
			async.done();
		});
	}

	public function teardown():Void
	{
		for (decoder in decoders)
		{
			decoder.close();
		}

		for (video in videos)
		{
			video.dispose();
		}

		decoders = [];
		videos = [];

		if (Assets.hasLibrary("memory")) Assets.unloadLibrary("memory");
	}

	// Finishes on the next tick, so a run of only some of the synchronous tests goes on to the next class (#2714), as
	// AssetCacheTest.teardownClass explains
	public function teardownClass(async:Async):Void
	{
		async.setTimeout(10000);
		Timer.delay(function() async.done(), 0);
	}

	#if !(js && html5)
	public function testTheVideoIsEmbedded():Void
	{
		// The tests of embedded videos depend on this
		Assert.isTrue(Assets.exists(EMBEDDED), EMBEDDED + " is not an asset");
		Assert.isNull(Assets.getPath(EMBEDDED), EMBEDDED + " has a path, so it is not embedded");
	}
	#end

	public function testNothingOpensFromNoBytes():Void
	{
		var video = track(new VideoSource());
		Assert.isFalse(video.openBytes(null));
		Assert.isFalse(video.openBytes(Bytes.alloc(0)));
		Assert.isNull(VideoSource.fromBytes(Bytes.alloc(0)));
	}

	#if (sys && lime_cffi && !macro)
	public function testADecoderReadsBytesFromATemporaryFileItDeletes():Void
	{
		if (!VideoDecoder.isSupported)
		{
			Assert.pass();
			return;
		}

		var bytes = readVideo();
		var decoder = VideoDecoder.fromBytes(bytes);

		if (decoder == null)
		{
			didNotOpen();
			return;
		}

		decoders.push(decoder);

		Assert.isNull(decoder.source);
		Assert.equals(640, decoder.width);
		Assert.equals(360, decoder.height);

		var path = temporaryPath(decoder);
		Assert.notNull(path, "no temporary file was written");
		if (path == null) return;

		Assert.isTrue(sys.FileSystem.exists(path), path + " does not exist while the video is open");
		Assert.equals(bytes.length, Std.int(sys.FileSystem.stat(path).size));
		// lime-video, or on Linux a folder of the user's own, lime-video-<uid> (#2568)
		var folder = haxe.io.Path.withoutDirectory(haxe.io.Path.directory(path));
		Assert.isTrue(StringTools.startsWith(folder, "lime-video"), "the copy went to a folder named " + folder);

		var frame = new VideoFrame();
		Assert.isTrue(nextFrame(decoder, frame), "no frame was read");

		decoder.close();
		Assert.isFalse(sys.FileSystem.exists(path), path + " was left behind after closing");
		Assert.isNull(temporaryPath(decoder));
	}

	public function testOpeningOtherBytesDeletesTheFirstFile():Void
	{
		if (!VideoDecoder.isSupported)
		{
			Assert.pass();
			return;
		}

		var bytes = readVideo();
		var decoder = new VideoDecoder();
		decoders.push(decoder);

		if (!decoder.openBytes(bytes))
		{
			didNotOpen();
			return;
		}

		var first = temporaryPath(decoder);
		Assert.isTrue(decoder.openBytes(bytes), "the bytes did not open again");
		var second = temporaryPath(decoder);

		Assert.notEquals(first, second);
		Assert.isFalse(sys.FileSystem.exists(first), "the first file was left behind");
		Assert.isTrue(sys.FileSystem.exists(second), "the second file does not exist");

		// Opening a path after bytes deletes their file too
		Assert.isTrue(decoder.open(PATH));
		Assert.isFalse(sys.FileSystem.exists(second), "the file was left behind after opening a path");
		Assert.isNull(temporaryPath(decoder));
	}

	public function testBytesThatAreNotAVideoLeaveNothingBehind():Void
	{
		if (!VideoDecoder.isSupported)
		{
			Assert.pass();
			return;
		}

		var garbage = Bytes.alloc(64 * 1024);
		for (i in 0...garbage.length)
		{
			garbage.set(i, (i * 31 + 7) & 0xFF);
		}

		var before = temporaryFiles();
		var decoder = new VideoDecoder();
		decoders.push(decoder);

		Assert.isFalse(decoder.openBytes(garbage), "bytes that are not a video opened");
		Assert.isNull(temporaryPath(decoder));
		Assert.isNull(VideoDecoder.fromBytes(garbage));
		Assert.isNull(VideoSource.fromBytes(garbage));

		var left = [for (file in temporaryFiles()) if (before.indexOf(file) < 0) file];
		Assert.same([], left, "files were left behind");
	}

	public function testADecoderOpensAnEmbeddedAssetByItsID():Void
	{
		if (!VideoDecoder.isSupported)
		{
			Assert.pass();
			return;
		}

		var decoder = new VideoDecoder();
		decoders.push(decoder);

		if (!decoder.open(EMBEDDED))
		{
			// Only a failure where the same video opens from its file
			if (decoder.open(PATH)) Assert.fail(EMBEDDED + " did not open, where " + PATH + " does");
			else cannotDecode();
			return;
		}

		Assert.equals(EMBEDDED, decoder.source);
		Assert.equals(640, decoder.width);

		var path = temporaryPath(decoder);
		Assert.notNull(path, "the embedded asset was not written to a file");

		var frame = new VideoFrame();
		Assert.isTrue(nextFrame(decoder, frame), "no frame was read");

		decoder.close();
		if (path != null) Assert.isFalse(sys.FileSystem.exists(path), path + " was left behind after closing");
	}

	@:timeout(20000)
	public function testAVideoSourcePlaysBytes(async:Async):Void
	{
		var bytes = readVideo();
		var video = VideoSource.fromBytes(bytes);

		if (video == null)
		{
			didNotOpen();
			async.done();
			return;
		}

		track(video);
		Assert.isNull(video.source);

		var path = temporaryPath(@:privateAccess video.__backend.decoder);
		Assert.notNull(path, "no temporary file was written");

		var ready = false;
		video.onReady.add(function() ready = true);

		waitUntil(function() return ready, TIMEOUT, function(_)
		{
			Assert.isTrue(ready, "onReady was not dispatched");
			Assert.equals(640, video.width);
			Assert.isTrue(Math.abs(video.length - 2000) <= 100, "length " + video.length);
			Assert.equals(bytes.length * 1.0, video.bytesTotal);
			Assert.equals(bytes.length * 1.0, video.bytesLoaded);

			playUntil(video, 500, function(reached)
			{
				Assert.isTrue(reached, "the video did not play, at " + video.currentTime + " ms");

				video.dispose();
				if (path != null) Assert.isFalse(sys.FileSystem.exists(path), path + " was left behind after disposing");
				async.done();
			});
		});
	}

	@:timeout(20000)
	public function testAVideoSourceOpensAnEmbeddedAsset(async:Async):Void
	{
		var video = track(new VideoSource());

		if (!video.open(EMBEDDED))
		{
			if (video.open(PATH)) Assert.fail(EMBEDDED + " did not open, where " + PATH + " does");
			else cannotDecode();
			async.done();
			return;
		}

		Assert.equals(EMBEDDED, video.source);
		var path = temporaryPath(@:privateAccess video.__backend.decoder);

		var ready = false;
		video.onReady.add(function() ready = true);

		waitUntil(function() return ready, TIMEOUT, function(_)
		{
			Assert.isTrue(ready, "onReady was not dispatched");
			Assert.equals(readVideo().length * 1.0, video.bytesTotal);

			playUntil(video, 500, function(reached)
			{
				Assert.isTrue(reached, "the video did not play, at " + video.currentTime + " ms");

				video.dispose();
				if (path != null) Assert.isFalse(sys.FileSystem.exists(path), path + " was left behind after disposing");
				async.done();
			});
		});
	}

	public function testAnAssetWithNoPathOpensFromItsBytes():Void
	{
		var bytes = readVideo();
		Assets.registerLibrary("memory", new MemoryLibrary("video.mp4", bytes));

		var video = track(new VideoSource());

		if (!video.open(MEMORY))
		{
			if (new VideoSource().open(PATH)) Assert.fail(MEMORY + " did not open, where " + PATH + " does");
			else cannotDecode();
			return;
		}

		Assert.equals(MEMORY, video.source);
		var path = temporaryPath(@:privateAccess video.__backend.decoder);
		Assert.notNull(path, "the asset was not written to a file");
		if (path != null) Assert.equals(bytes.length, Std.int(sys.FileSystem.stat(path).size));

		video.dispose();
		if (path != null) Assert.isFalse(sys.FileSystem.exists(path), path + " was left behind after disposing");
	}

	@:timeout(30000)
	public function testABytesVideoLoopsOnItsTemporaryFile(async:Async):Void
	{
		var video = VideoSource.fromBytes(readVideo());

		if (video == null)
		{
			didNotOpen();
			async.done();
			return;
		}

		track(video);

		var path = temporaryPath(@:privateAccess video.__backend.decoder);
		var completed = 0;
		var furthest = 0;
		var wrapped = false;
		video.onComplete.add(function() completed++);
		video.loops = 1;
		video.gain = 0;
		video.play();

		var frame = new VideoFrame();

		waitUntil(function()
		{
			video.readFrame(frame);
			var time = video.currentTime;
			if (time < furthest - 1000) wrapped = true;
			if (time > furthest) furthest = time;
			return completed > 0;
		}, TIMEOUT * 2, function(done)
		{
			Assert.isTrue(done, "the video did not complete, at " + video.currentTime + " ms");
			Assert.isTrue(wrapped, "the video did not play again from the start");

			// Ownership passes to the decoder of the second loop, which still holds it
			var current = temporaryPath(@:privateAccess video.__backend.decoder);
			Assert.equals(path, current, "the second loop did not play the same file");

			Timer.delay(function()
			{
				Assert.equals(1, completed, "onComplete was dispatched " + completed + " times");

				video.dispose();
				if (path != null) Assert.isFalse(sys.FileSystem.exists(path), path + " was left behind after disposing");
				async.done();
			}, 300);
		});
	}

	// A looping video opens its next loop's decoder on the same temporary file ahead of the end. Disposing it then
	// handed that decoder to the loop thread to close later and deleted the file at once, which Windows refuses while
	// a decoder has it open, and nothing tried again, so a full copy of the video was left for good (#2566)
	@:timeout(30000)
	public function testDisposingWhileTheNextLoopIsOpenLeavesNoFileBehind(async:Async):Void
	{
		var video = VideoSource.fromBytes(readVideo());

		if (video == null)
		{
			didNotOpen();
			async.done();
			return;
		}

		track(video);

		var backend = @:privateAccess video.__backend;
		var path = temporaryPath(@:privateAccess backend.decoder);
		var frame = new VideoFrame();
		video.loops = 1;
		video.gain = 0;
		video.play();
		// Within the two seconds before the end, where the next loop is opened
		video.currentTime = video.length - 1500;

		waitUntil(function()
		{
			video.readFrame(frame);
			return @:privateAccess backend.loopDecoder != null;
		}, TIMEOUT, function(opened)
		{
			Assert.isTrue(opened, "the next loop was not opened before the end, at " + video.currentTime + " ms of " + video.length);
			Assert.notNull(path, "the video from bytes had no temporary file");

			video.dispose();

			// The loop thread closes the loop's decoder soon after
			Timer.delay(function()
			{
				if (path != null) Assert.isFalse(sys.FileSystem.exists(path), path + " was left behind after disposing while the next loop was open");
				async.done();
			}, 2000);
		});
	}

	// Whatever a crash, a kill or an exit without closing left in lime-video stayed there across runs, a full copy of a
	// video each (#2566). A copy from an earlier run, a day old, is cleared when a video next opens from bytes, and one
	// of today's, which another running application may be playing, is left
	public function testOpeningFromBytesClearsCopiesLeftByEarlierRuns():Void
	{
		var directory = @:privateAccess VideoDecoder.__getTemporaryDirectory();
		Assert.notNull(directory, "there is no temporary directory");
		if (directory == null) return;
		if (!sys.FileSystem.exists(directory)) sys.FileSystem.createDirectory(directory);

		// Named as the decoder names its copies, after the time in seconds they were made, so a fix that goes by the
		// name rather than the file's time agrees with the test too
		var now = Std.int(Date.now().getTime() / 1000);
		var stale = haxe.io.Path.join([directory, "video-" + StringTools.hex((now - 2 * 24 * 3600) & 0xFFFFFF, 6) + "-01234567.mp4"]);
		var fresh = haxe.io.Path.join([directory, "video-" + StringTools.hex(now & 0xFFFFFF, 6) + "-fedcba98.mp4"]);
		sys.io.File.saveContent(stale, "left by an earlier run");
		sys.io.File.saveContent(fresh, "in use by another application");

		if (!makeOld(stale, 2))
		{
			Assert.fail("the stale copy's time could not be set");
			sys.FileSystem.deleteFile(stale);
			sys.FileSystem.deleteFile(fresh);
			return;
		}

		var decoder = VideoDecoder.fromBytes(readVideo());
		if (decoder != null) decoders.push(decoder);

		var staleLeft = sys.FileSystem.exists(stale);
		var freshLeft = sys.FileSystem.exists(fresh);
		if (staleLeft) sys.FileSystem.deleteFile(stale);
		if (freshLeft) sys.FileSystem.deleteFile(fresh);

		if (decoder == null)
		{
			didNotOpen();
			return;
		}

		Assert.isFalse(staleLeft, "a copy two days old was left in " + directory + " when a video opened from bytes");
		Assert.isTrue(freshLeft, "a copy made today, which another application may be playing, was deleted");
	}

	#if linux
	// Linux desktops set neither TEMP nor TMPDIR, so every user's copies went to /tmp/lime-video, made by whoever came
	// first with the default mode and used whatever its owner or mode (#2568). These point TMPDIR at a folder of the
	// test's own, which stands in for /tmp
	public function testBytesOpenWhereAnotherUserMadeTheVideoDirectory():Void
	{
		withSharedTemporaryDirectory(function(base)
		{
			// A directory of another user's, with the default 0755, is one this user can't write into
			for (shared in sharedNames(base))
			{
				sys.FileSystem.createDirectory(shared);

				if (!run("chmod", ["555", shared]))
				{
					Assert.fail("the mode of " + shared + " could not be set");
					return;
				}

				if (canWriteInto(shared))
				{
					// As root, as in some containers, a directory's mode doesn't stop writing into it
					trace("Running as root, so a video directory of another user's could not be stood in for");
					Assert.pass();
					return;
				}
			}

			var decoder = VideoDecoder.fromBytes(readVideo());
			if (decoder != null) decoders.push(decoder);

			if (decoder == null)
			{
				var file = new VideoDecoder();

				if (file.open(PATH))
				{
					Assert.fail("the bytes of " + PATH + " did not open where another user's lime-video directory was in the way");
					file.close();
				}
				else
				{
					cannotDecode();
				}
				return;
			}

			Assert.notNull(temporaryPath(decoder), "no temporary file was written");
		});
	}

	public function testTheVideoDirectoryIsPrivateToTheUser():Void
	{
		withSharedTemporaryDirectory(function(base)
		{
			var decoder = VideoDecoder.fromBytes(readVideo());
			if (decoder != null) decoders.push(decoder);

			if (decoder == null)
			{
				didNotOpen();
				return;
			}

			var path = temporaryPath(decoder);
			Assert.notNull(path, "no temporary file was written");
			if (path == null) return;

			// It is this user's, as a file the test makes is, and group and others can do nothing with it or with a
			// folder of this user's that holds it, which is as private
			var mine = haxe.io.Path.join([base, "mine"]);
			sys.io.File.saveContent(mine, "");
			var uid = sys.FileSystem.stat(mine).uid;

			var directory = haxe.io.Path.directory(path);
			var stat = sys.FileSystem.stat(directory);
			Assert.equals(uid, stat.uid, directory + " is not owned by the user that wrote into it");

			var privateFolder:String = null;
			var folder = directory;

			while (folder != null && folder != "" && folder != "/")
			{
				var folderStat = sys.FileSystem.stat(folder);
				if (folderStat.uid != uid) break;
				if ((folderStat.mode & 63) == 0)
				{
					privateFolder = folder;
					break;
				}
				folder = haxe.io.Path.directory(folder);
			}

			Assert.notNull(privateFolder, directory + " has mode " + octal(stat.mode & 511) + ", and no folder of the user's that holds it is private");
		});
	}

	public function testALinkPlacedAsTheVideoDirectoryIsNotFollowed():Void
	{
		withSharedTemporaryDirectory(function(base)
		{
			// Another user makes the link first, to a directory they can read
			var elsewhere = haxe.io.Path.join([base, "elsewhere"]);
			sys.FileSystem.createDirectory(elsewhere);
			for (shared in sharedNames(base))
			{
				if (!run("ln", ["-s", elsewhere, shared]))
				{
					Assert.fail("the link " + shared + " could not be made");
					return;
				}
			}

			var decoder = VideoDecoder.fromBytes(readVideo());
			if (decoder != null) decoders.push(decoder);

			var copied = sys.FileSystem.readDirectory(elsewhere);

			if (decoder == null && copied.length == 0)
			{
				didNotOpen();
				return;
			}

			Assert.equals(0, copied.length, "the copy of the video went where a link of another user's pointed: " + copied.join(", "));
		});
	}

	/**
		Calls `test` with TMPDIR, and TEMP, set to a new folder in the system's temporary folder, as /tmp is to every user,
		and removes the folder after
	**/
	private function withSharedTemporaryDirectory(test:String->Void):Void
	{
		var base = haxe.io.Path.join(["/tmp", "lime-video-test-" + StringTools.hex(Std.random(0x1000000), 6)]);
		sys.FileSystem.createDirectory(base);

		// The XDG folders, which a fix may prefer and most desktops and CI's runners set, are cleared, so it is the
		// shared folder, the one left where they aren't set, that is tested
		var saved = [for (name in ENVIRONMENT) name => Sys.getEnv(name)];
		for (name in ENVIRONMENT) Sys.putEnv(name, "");
		Sys.putEnv("TMPDIR", base);

		try
		{
			test(base);
		}
		catch (e:Dynamic)
		{
			Assert.fail("threw " + Std.string(e));
		}

		// Closing deletes the copies, which it must do before the folder goes
		for (decoder in decoders)
		{
			decoder.close();
		}
		decoders = [];

		// One that wasn't set comes back as "", which the decoder and the platform take as unset
		for (name in ENVIRONMENT) Sys.putEnv(name, saved.get(name) != null ? saved.get(name) : "");
		run("chmod", ["-R", "u+rwx", base]);
		run("rm", ["-rf", base]);
	}

	private static var ENVIRONMENT = ["TEMP", "TMPDIR", "XDG_RUNTIME_DIR", "XDG_CACHE_HOME"];

	// Where XDG_RUNTIME_DIR is set, it is the user's own folder, made private by the system, and the copies go there
	// rather than to the folder every user shares (#2568)
	public function testCopiesGoUnderTheUsersRuntimeFolder():Void
	{
		withSharedTemporaryDirectory(function(base)
		{
			var runtime = haxe.io.Path.join([base, "run"]);
			sys.FileSystem.createDirectory(runtime);
			run("chmod", ["700", runtime]);
			Sys.putEnv("XDG_RUNTIME_DIR", runtime);

			var decoder = VideoDecoder.fromBytes(readVideo());
			if (decoder != null) decoders.push(decoder);

			if (decoder == null)
			{
				didNotOpen();
				return;
			}

			var path = temporaryPath(decoder);
			Assert.notNull(path, "no temporary file was written");
			if (path != null) Assert.isTrue(StringTools.startsWith(path, runtime + "/"), "the copy went to " + path + ", not under XDG_RUNTIME_DIR " + runtime);
		});
	}

	/** The names in `base` another user could take first: lime-video, and lime-video-<uid>, which #2568 suggests **/
	private static function sharedNames(base:String):Array<String>
	{
		var mine = haxe.io.Path.join([base, "uid"]);
		sys.io.File.saveContent(mine, "");
		var uid = sys.FileSystem.stat(mine).uid;
		sys.FileSystem.deleteFile(mine);

		return [haxe.io.Path.join([base, "lime-video"]), haxe.io.Path.join([base, "lime-video-" + uid])];
	}

	private static function octal(value:Int):String
	{
		var digits = "";
		do
		{
			digits = (value & 7) + digits;
			value >>= 3;
		}
		while (value > 0);
		return digits;
	}

	private static function canWriteInto(directory:String):Bool
	{
		var probe = haxe.io.Path.join([directory, "probe"]);

		try
		{
			sys.io.File.saveContent(probe, "");
			sys.FileSystem.deleteFile(probe);
			return true;
		}
		catch (e:Dynamic)
		{
			return false;
		}
	}

	private static function run(command:String, arguments:Array<String>):Bool
	{
		var process = new sys.io.Process(command, arguments);
		var code = process.exitCode();
		process.close();
		return code == 0;
	}
	#end

	/** Sets the file's modification time `days` days back, with the system's own tools, as Haxe has no call for it **/
	private static function makeOld(path:String, days:Int):Bool
	{
		var process = if (Sys.systemName() == "Windows")
		{
			new sys.io.Process("powershell", [
				"-NoProfile",
				"-NonInteractive",
				"-Command",
				"(Get-Item -LiteralPath '" + StringTools.replace(path, "'", "''") + "').LastWriteTime = (Get-Date).AddDays(-" + days + ")"
			]);
		}
		else
		{
			// touch -t takes [[CC]YY]MMDDhhmm on both GNU and BSD
			new sys.io.Process("touch", ["-t", DateTools.format(DateTools.delta(Date.now(), -days * 24 * 3600 * 1000), "%Y%m%d%H%M"), path]);
		}

		var code = process.exitCode();
		process.close();
		return code == 0 && Date.now().getTime() - sys.FileSystem.stat(path).mtime.getTime() > (days - 0.5) * 24 * 3600 * 1000;
	}

	private static function nextFrame(decoder:VideoDecoder, frame:VideoFrame):Bool
	{
		var end = Timer.stamp() + TIMEOUT / 1000;

		while (!decoder.readFrame(frame))
		{
			if (decoder.videoComplete || Timer.stamp() > end) return false;
			Sys.sleep(0.001);
		}

		return true;
	}

	private static function didNotOpen():Void
	{
		// A failure where the same video opens from its file, or where a decoder is known to be there, so a break
		// that stops both opening isn't taken for a missing decoder (#2689)
		var decoder = new VideoDecoder();
		var opens = decoder.open(PATH);
		if (opens) decoder.close();

		if (opens || VideoSupport.decoderExpected())
		{
			Assert.fail("the bytes of " + PATH + " did not open, where " + (opens ? "the file does" : "an H.264 and AAC decoder is known to be there"));
		}
		else
		{
			cannotDecode();
		}
	}

	private static function readVideo():Bytes
	{
		#if android
		// The assets are in the package, which isn't a folder to read files from: the read threw, from inside a
		// timer in one test, where it ended the application's main function and left the run without a report
		return lime.utils.Assets.getBytes(PATH);
		#else
		return sys.io.File.getBytes(@:privateAccess VideoDecoder.__resolvePath(PATH));
		#end
	}

	private static function temporaryFiles():Array<String>
	{
		var directory = @:privateAccess VideoDecoder.__getTemporaryDirectory();
		return directory != null && sys.FileSystem.exists(directory) ? sys.FileSystem.readDirectory(directory) : [];
	}

	private static function temporaryPath(decoder:VideoDecoder):String
	{
		return decoder != null ? @:privateAccess decoder.__temporaryPath : null;
	}
	#end

	#if (js && html5)
	@:timeout(20000)
	public function testBytesPlayFromABlobURLThatIsRevoked(async:Async):Void
	{
		Assets.loadBytes(PATH).onComplete(function(bytes)
		{
			var video = track(new VideoSource());
			Assert.isTrue(video.openBytes(bytes), "the bytes did not open");
			Assert.isNull(video.source);

			var element:js.html.VideoElement = @:privateAccess video.__backend.element;
			var url = element.src;
			Assert.isTrue(StringTools.startsWith(url, "blob:"), "the video plays from " + url);

			var ready = false;
			var failed = null;
			video.onReady.add(function() ready = true);
			video.onError.add(function(message) failed = message);

			waitUntil(function() return ready || failed != null, TIMEOUT, function(_)
			{
				if (failed != null)
				{
					// utest takes a warning as a failure, so the test passes, saying why
					trace("This browser cannot play " + PATH + " (" + failed + "), so only opening was tested");
					Assert.pass();
				}
				else
				{
					Assert.isTrue(ready, "onReady was not dispatched");
					Assert.equals(640, video.width);
				}

				video.dispose();

				// A revoked URL can no longer be read
				js.Browser.window.fetch(url).then(function(_)
				{
					Assert.fail(url + " was not revoked");
					async.done();
				}, function(_)
				{
					Assert.pass();
					async.done();
				});
			});
		}).onError(function(error)
		{
			Assert.fail("cannot load " + PATH + ": " + error);
			async.done();
		});
	}

	@:timeout(20000)
	public function testAnAssetWithNoPathPlaysFromABlobURL(async:Async):Void
	{
		Assets.loadBytes(PATH).onComplete(function(bytes)
		{
			Assets.registerLibrary("memory", new MemoryLibrary("video.mp4", bytes));

			var video = track(new VideoSource());
			Assert.isTrue(video.open(MEMORY), MEMORY + " did not open");
			Assert.equals(MEMORY, video.source);

			var element:js.html.VideoElement = @:privateAccess video.__backend.element;
			Assert.isTrue(element != null && StringTools.startsWith(element.src, "blob:"), "the video plays from " + (element != null ? element.src : null));
			async.done();
		}).onError(function(error)
		{
			Assert.fail("cannot load " + PATH + ": " + error);
			async.done();
		});
	}
	#end

	#if (sys || (js && html5))
	private static function cannotDecode():Void
	{
		// utest takes a warning as a failure, so the test passes, saying why
		trace("Cannot decode H.264 and AAC here, so videos from bytes were not tested");
		Assert.pass();
	}

	private static function playUntil(video:VideoSource, time:Int, then:Bool->Void):Void
	{
		var frame = new VideoFrame();
		video.gain = 0;
		video.play();

		waitUntil(function()
		{
			video.readFrame(frame);
			return video.currentTime >= time;
		}, TIMEOUT, then);
	}

	private static function waitUntil(condition:Void->Bool, timeout:Int, then:Bool->Void):Void
	{
		var end = Timer.stamp() + timeout / 1000;
		var timer = new Timer(10);
		timer.run = function()
		{
			var met = condition();

			if (met || Timer.stamp() > end)
			{
				timer.stop();
				then(met);
			}
		};
	}
	#end

	private function track(video:VideoSource):VideoSource
	{
		videos.push(video);
		return video;
	}
}

/**
	Holds one asset in memory, with no path, as an embedded asset is.
**/
private class MemoryLibrary extends AssetLibrary
{
	private var bytes:Bytes;
	private var name:String;

	public function new(name:String, bytes:Bytes)
	{
		super();
		this.name = name;
		this.bytes = bytes;
	}

	public override function exists(id:String, type:String):Bool
	{
		return id == name;
	}

	public override function getBytes(id:String):Bytes
	{
		return id == name ? bytes : null;
	}

	public override function getPath(id:String):String
	{
		return null;
	}

	public override function isLocal(id:String, type:String):Bool
	{
		return id == name;
	}
}
