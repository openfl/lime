package media;

#if (sys && lime_cffi && !macro && lime_openal)
import haxe.Timer;
import lime.media.AudioManager;
#end
import utest.Assert;
import utest.Test;

/**
	`AudioManager` opens the output when the application starts, closes it on `shutdown()` and opens it
	again on `init()`, and watches for the output to be lost or replaced. Starting and stopping it leaves
	nothing of the last start behind, and with no output at all it keeps looking for one.
**/
class AudioManagerTest extends Test
{
	public function new()
	{
		super();
	}

	#if (sys && lime_cffi && !macro && lime_openal)
	// init() started a timer to release collected OpenAL objects and kept it nowhere, so shutdown() couldn't stop it,
	// and each init() after a shutdown() started one more (#2548). shutdown() stops it with the recovery timer, and
	// init() after it leaves as many timers running as there were
	public function testRestartingAudioLeavesNoTimerOfTheLastStartRunning():Void
	{
		if (AudioManager.context == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("There is no audio context here, so restarting audio was not tested");
			Assert.pass();
			return;
		}

		var recovering = @:privateAccess AudioManager.outputDeviceTimer != null;
		var before = runningTimers();
		AudioManager.shutdown();
		var stopped = runningTimers();
		AudioManager.init();
		var after = runningTimers();

		var expected = before - 1 - (recovering ? 1 : 0);
		Assert.equals(expected, stopped, stopped + " timers were running after shutdown(), of " + before + " before it"
			+ (recovering ? " with the recovery timer" : "") + ", where " + expected + " should be");
		Assert.equals(before, after, after + " timers were running after shutdown() and init(), of " + before + " before them");
	}

	// With no output at startup, init() made no context, and recovery starts from the current context's device, so it
	// never started, and audio stayed off until the application was restarted, though an output came later (#2552).
	// A copy of the application is started where OpenAL Soft has no backend that can open, and must go on looking.
	// Not on Android or iOS, where an application can't start a process of itself
	#if (lime_openalsoft && !mobile)
	public function testWithNoOutputAtStartupAudioKeepsLookingForOne():Void
	{
		var result = runChild();
		Assert.equals("no context, looking", result, "with no output at startup, audio was left with " + result);
	}
	#end

	private static inline var CHILD = "LIME_TEST_AUDIO_NO_OUTPUT";

	/** Whether this is a copy of the application started with no audio output **/
	public static function isChild():Bool
	{
		var mode = Sys.getEnv(CHILD);
		return mode != null && mode != "";
	}

	/** In the copy, once the application has started audio: whether it has a context, and whether it looks for one **/
	public static function runChildCheck():Void
	{
		var context = AudioManager.context != null && AudioManager.context.openal != null
			&& AudioManager.context.openal.getCurrentContext() != null;
		var looking = @:privateAccess AudioManager.outputDeviceTimer != null #if lime_openalsoft || @:privateAccess AudioManager.outputDeviceEvents != null #end;

		var stdout = Sys.stdout();
		stdout.writeString("audio " + (context ? "a context" : "no context") + ", " + (looking ? "looking" : "not looking") + "\n");
		stdout.flush();
	}

	private static function runChild():String
	{
		// OpenAL Soft reads its backends once, as it loads, so this copy has none that opens
		var drivers = Sys.getEnv("ALSOFT_DRIVERS");
		Sys.putEnv("ALSOFT_DRIVERS", "no-such-backend");
		var result = AudioBufferDecodeTest.runChildProcess(CHILD, "1", "audio ");
		// Haxe can't unset a variable, so one that was unset comes back as "", which the copies that follow take as
		// unset, and this process's OpenAL has read it already
		Sys.putEnv("ALSOFT_DRIVERS", drivers != null ? drivers : "");
		return result;
	}

	/** The application's timers still running **/
	private static function runningTimers():Int
	{
		// With the timers made since the last update, which the main thread moves to the running ones then
		lime._internal.backend.native.NativeTimers.take();
		var count = 0;
		for (timer in @:privateAccess Timer.sRunningTimers)
		{
			if (@:privateAccess timer.mRunning) count++;
		}
		return count;
	}
	#end
}
