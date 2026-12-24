package media;

#if (lime_cffi && !macro && lime_sdl_sound)
import haxe.Timer;
import lime.media.AudioBuffer;
import lime.media.AudioManager;
import lime.media.AudioSource;
import lime.media.openal.AL;
import lime.media.openal.ALC;
import lime.media.openal.ALSource;
import lime.math.Vector4;
import lime.utils.AssetLibrary;
import lime.utils.Assets;
#end
import utest.Assert;
import utest.Test;

class AudioSourceTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && lime_sdl_sound)
	// A stream that loops queues its next loop as it runs out, and counts it then. A completion
	// timer would count the loop again, and start the sound over.
	public function testAStreamThatLoopsKeepsNoTimerWhenItsPitchChanges():Void
	{
		var source = playStream(2);
		if (source == null) return;

		Assert.isNull(timerOf(source));
		source.pitch = 1.5;
		Assert.isNull(timerOf(source), "changing the pitch started a completion timer");

		source.dispose();
	}

	public function testAStreamMadeToLoopWhilePlayingDropsItsTimer():Void
	{
		var source = playStream(0);
		if (source == null) return;

		// Without loops, the timer completes the sound at its end
		Assert.notNull(timerOf(source));
		source.loops = 2;
		Assert.isNull(timerOf(source), "the completion timer was kept for a stream that loops");

		source.dispose();
	}

	public function testAStreamedAssetLeavesTheDecodedOneToGetAudioBuffer():Void
	{
		// The tests run before the application loads its own library
		if (Assets.getLibrary("audiotest") == null)
		{
			Assets.registerLibrary("audiotest", AssetLibrary.fromFile("manifest/default.json"));
		}

		var stream = Assets.getAudioBufferStream("audiotest:assets/tone.wav");
		Assert.notNull(stream);

		// A streamed sound has no data of its own to play from
		var decoded = Assets.getAudioBuffer("audiotest:assets/tone.wav");
		Assert.notNull(decoded);
		if (decoded == null) return;
		Assert.notNull(decoded.data, "getAudioBuffer gave the streamed sound");
		Assert.equals(2205 * 2, decoded.data.length);

		// The decoded sound is cached, and plays as well streamed
		Assert.equals(decoded, Assets.getAudioBufferStream("audiotest:assets/tone.wav"));
	}

	public function testSoundRecoveredWhileSuspendedStaysPaused():Void
	{
		if (ALC.getCurrentContext() == null)
		{
			trace("There is no audio output here, so recovery was not tested");
			Assert.pass();
			return;
		}

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2))), 0, null, 10);
		source.play();
		AudioManager.suspend();

		// As when the output device is lost while the window is in the background
		if (!recovered(recoverOutput(), "a sound recovered while suspended"))
		{
			AudioManager.resume();
			source.dispose();
			return;
		}

		Assert.notNull(handleOf(source), "the sound has no OpenAL source once the output was recovered");
		var before = source.currentTime;
		Sys.sleep(0.3);
		Assert.equals(before, source.currentTime, "the sound played on while the application was suspended");

		AudioManager.resume();
		source.dispose();
	}

	// OpenAL Soft here can reopen a lost output in place, which the test above takes, so the fallback that closes the
	// context and makes a new one, where the recovered output has to be suspended again, was never run (#2664)
	public function testSoundRecoveredOnANewContextWhileSuspendedStaysPaused():Void
	{
		if (ALC.getCurrentContext() == null)
		{
			trace("There is no audio output here, so recovery was not tested");
			Assert.pass();
			return;
		}

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2))), 0, null, 10);
		source.play();
		AudioManager.suspend();

		var canReopen = @:privateAccess AudioManager.outputDeviceCanReopen;
		@:privateAccess AudioManager.outputDeviceCanReopen = false;

		// The flag is put back whatever happens, as the tests after this one need it
		var restored = false;

		try
		{
			restored = recoverOutput();
		}
		catch (e:Dynamic)
		{
			@:privateAccess AudioManager.outputDeviceCanReopen = canReopen;
			Assert.fail("recovering the output on a new context threw " + Std.string(e));
			AudioManager.resume();
			source.dispose();
			return;
		}

		@:privateAccess AudioManager.outputDeviceCanReopen = canReopen;

		if (!recovered(restored, "a sound recovered on a new context while suspended"))
		{
			AudioManager.resume();
			source.dispose();
			return;
		}

		Assert.notNull(handleOf(source), "the sound has no OpenAL source once the output was recovered on a new context");
		var before = source.currentTime;
		Sys.sleep(0.3);
		Assert.equals(before, source.currentTime, "the sound played on while suspended, once the output was recovered on a new context");

		// Holding sources when the output is lost is a setting of the context, so the new one is given it as the first
		// was, where it went back to stopping every source when its output was lost
		var current = ALC.getCurrentContext();
		if (current != null && AL.isExtensionPresent("AL_SOFTX_hold_on_disconnect")
			&& ALC.isExtensionPresent(ALC.getContextsDevice(current), "ALC_SOFT_reopen_device"))
		{
			Assert.isFalse(AL.isEnabled(0x19AB), "the context the output was recovered on stops its sources when the output is lost");
		}

		AudioManager.resume();
		source.dispose();
	}

	// A sound that isn't streamed plays from the time it was set to, and reports how far it has played. Lime sets and
	// reads AL_BYTE_OFFSET against the length of the data it gave OpenAL, which OpenAL Soft counts in the data's own
	// format and MojoAL in the 32-bit floats it mixes in, so there a 16-bit sound started at half the time set and
	// reported twice as far as it had played
	public function testASoundThatIsNotStreamedPlaysFromTheTimeSetAndReportsHowFarItHasPlayed():Void
	{
		if (!hasOutput("the times of a sound that isn't streamed")) return;

		// 4 s of 16-bit mono at 22050 Hz
		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 4))));
		source.currentTime = 500;
		var set = source.currentTime;

		var started = Timer.stamp();
		source.play();
		Sys.sleep(0.5);
		var time = source.currentTime;
		var played = Std.int((Timer.stamp() - started) * 1000);
		source.dispose();

		Assert.equals(500, set, "a time set to 500 ms read back as " + set + " ms");

		// As far again as it played, give or take how far ahead the output mixes and how late it started
		var low = 500 + played - 250;
		var high = 500 + played + 150;
		Assert.isTrue(time >= low && time <= high, "a sound played from 500 ms for " + played + " ms is at " + time + " ms");
	}

	// Recovering the output while a sound plays leaves a context current, on the path MojoAL and Apple's OpenAL take,
	// where the old output is closed and a new one opened. MojoAL keeps an output open while a buffer is on it, and Lime
	// went on to open a second, which SDL's dummy and disk drivers can't, so none was left (#2755)
	public function testRecoveringTheOutputWhileASoundPlaysLeavesAContextCurrent():Void
	{
		if (!hasOutput("recoveries while a sound plays")) return;

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2))), 0, null, 10);
		source.play();

		var canReopen = @:privateAccess AudioManager.outputDeviceCanReopen;
		@:privateAccess AudioManager.outputDeviceCanReopen = false;
		var current = false;

		try
		{
			current = recoverOutput();
		}
		catch (e:Dynamic)
		{
			@:privateAccess AudioManager.outputDeviceCanReopen = canReopen;
			Assert.fail("recovering the output on a new context threw " + Std.string(e));
			source.dispose();
			return;
		}

		@:privateAccess AudioManager.outputDeviceCanReopen = canReopen;

		Assert.isTrue(current, "recovering the output while a sound played left no context current");
		if (current) Assert.notNull(handleOf(source), "the sound has no OpenAL source once the output was recovered");
		source.dispose();
	}

	// A source whose length ends before its sound does, as part of a sound or an audio sprite plays, stops and
	// completes at that length on the clock, as OpenAL would play on to the end of the sound. Waiting for OpenAL to
	// stop it, as a sound that plays to its end is waited for (#838), played it on past its length for up to a second
	@:timeout(10000)
	public function testASourceWithALengthStopsAndCompletesAtItsLength(async:utest.Async):Void
	{
		completesAtItsLength(async, "a 2 s sound with a length of 500 ms", function(buffer) return new AudioSource(buffer, 0, 500), null);
	}

	@:timeout(10000)
	public function testASourceWithAnOffsetAndALengthStopsAndCompletesAtItsLength(async:utest.Async):Void
	{
		completesAtItsLength(async, "a 2 s sound played from 500 ms for 500 ms", function(buffer) return new AudioSource(buffer, 500, 500), null);
	}

	@:timeout(10000)
	public function testALengthSetWhileASourcePlaysStopsAndCompletesItThere(async:utest.Async):Void
	{
		completesAtItsLength(async, "a 2 s sound given a length of 500 ms as it played", function(buffer) return new AudioSource(buffer),
			function(source)
			{
				source.length = 500;
			});
	}

	// A sound with no length completes once OpenAL has played all of it and stopped it, not on the clock, which keeps
	// ahead of what the output has played and cut off its last milliseconds (#838)
	@:timeout(10000)
	public function testASoundWithNoLengthCompletesOnceOpenALHasStoppedIt(async:utest.Async):Void
	{
		if (!hasOutput("sounds played to their end"))
		{
			async.done();
			return;
		}

		// 500 ms
		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(11025))));
		var completedAt = -1.0;
		var playingAt = false;
		var started = Timer.stamp();
		source.onComplete.add(function()
		{
			if (completedAt >= 0) return;
			completedAt = (Timer.stamp() - started) * 1000;
			playingAt = stateOf(source) == AL.PLAYING;
		});
		source.play();

		var timer = new Timer(20);
		timer.run = function()
		{
			if (completedAt < 0 && Timer.stamp() - started < 4) return;
			timer.stop();
			source.dispose();

			Assert.isTrue(completedAt >= 0, "a 500 ms sound never completed");
			if (completedAt >= 0)
			{
				Assert.isFalse(playingAt, "a 500 ms sound completed while OpenAL still played it, after " + Math.round(completedAt) + " ms");
				Assert.isTrue(completedAt >= StrictTiming.atLeast(490, 450), "a 500 ms sound completed after " + Math.round(completedAt) + " ms");
			}
			async.done();
		};
	}

	// A length set while a source plays, to a time it has already played past, stops and completes it on the next
	// update. The completion timer was dropped instead, so a sound played on to its end and never completed, and a
	// stream completed only at its end (#2762)
	@:timeout(10000)
	public function testALengthSetToATimeASourceHasPassedStopsAndCompletesIt(async:utest.Async):Void
	{
		completesAt(async, "a 2 s sound given a length of 100 ms 300 ms in", false, function(buffer) return new AudioSource(buffer), 300,
			function(source)
			{
				source.length = 100;
			}, 300);
	}

	@:timeout(10000)
	public function testALengthSetToATimeAStreamHasPassedStopsAndCompletesIt(async:utest.Async):Void
	{
		completesAt(async, "a 2 s stream given a length of 100 ms 300 ms in", true, function(buffer) return new AudioSource(buffer), 300,
			function(source)
			{
				source.length = 100;
			}, 300);
	}

	// A source that loops plays its next loop from there, to its new length
	@:timeout(10000)
	public function testALengthSetToATimeASourceThatLoopsHasPassedPlaysItsNextLoop(async:utest.Async):Void
	{
		completesAt(async, "a 2 s sound that loops once, given a length of 100 ms 300 ms in", false,
			function(buffer) return new AudioSource(buffer, 0, null, 1), 300, function(source)
			{
				source.length = 100;
			}, 400);
	}

	// A pitch set once OpenAL has played a sound to its end, while its timer waits for that (#838), has no time left to
	// time, and dropped the timer the same way
	@:timeout(10000)
	public function testAPitchSetOnceASoundHasEndedCompletesIt(async:utest.Async):Void
	{
		completesAt(async, "a 2 s sound OpenAL ended 100 ms in, given a pitch then", false, function(buffer) return new AudioSource(buffer), 100,
			function(source)
			{
				AL.sourceStop(handleOf(source));
				source.pitch = 1.5;
			}, 100);
	}

	// A source sought to its end while it plays has ended, so it stops and completes on the next update, as a video and
	// a sound on HTML5 do. OpenAL takes no offset at the end of its data, so it played the whole sound again from the
	// start, and as Lime took the source as ended without saying so, it never completed
	@:timeout(10000)
	public function testSeekingASourceToItsEndStopsAndCompletesIt(async:utest.Async):Void
	{
		seeksToTheEnd(async, "a 2 s sound sought to its end 300 ms in", false, function(buffer) return new AudioSource(buffer), 2000);
	}

	@:timeout(10000)
	public function testSeekingAStreamPastItsEndStopsAndCompletesIt(async:utest.Async):Void
	{
		seeksToTheEnd(async, "a 2 s stream sought to 3 s 300 ms in", true, function(buffer) return new AudioSource(buffer), 3000);
	}

	// The end is where the length set is, though the sound goes on past it
	@:timeout(10000)
	public function testSeekingASourcePastTheLengthSetStopsAndCompletesIt(async:utest.Async):Void
	{
		seeksToTheEnd(async, "a 2 s sound with a length of 1 s sought to 1.5 s 300 ms in", false,
			function(buffer) return new AudioSource(buffer, 0, 1000), 1500);
	}

	@:timeout(10000)
	public function testSeekingASourceThatLoopsToItsEndPlaysItsNextLoop(async:utest.Async):Void
	{
		completesAt(async, "a 2 s sound that loops once, sought to its end 300 ms in", false, function(buffer) return new AudioSource(buffer, 0, null, 1),
			300, function(source) source.currentTime = 2000, 2300);
	}

	@:timeout(10000)
	public function testSeekingAStreamThatLoopsToItsEndPlaysItsNextLoop(async:utest.Async):Void
	{
		completesAt(async, "a 2 s stream that loops once, sought to its end 300 ms in", true, function(buffer) return new AudioSource(buffer, 0, null, 1),
			300, function(source) source.currentTime = 2000, 2300);
	}

	// A source moved to another part of its sound can be given the time before the length, as an audio sprite's can
	@:timeout(10000)
	public function testASourceSoughtPastItsLengthPlaysOnceItIsGivenALongerOne(async:utest.Async):Void
	{
		completesAt(async, "a 2 s sound with a length of 500 ms, sought to 1 s 300 ms in and then given a length of 1.5 s", false,
			function(buffer) return new AudioSource(buffer, 0, 500), 300, function(source)
			{
				source.currentTime = 1000;
				source.length = 1500;
				Assert.equals(AL.PLAYING, stateOf(source), "the source did not play from the time set");
				Assert.isTrue(source.currentTime >= 1000 && source.currentTime < 1400, "the source is at " + source.currentTime + " ms");
			}, 800);
	}

	// A source that starts past the end of its sound has nothing to play
	@:timeout(10000)
	public function testASourceWithAnOffsetPastItsSoundCompletesWithoutPlaying(async:utest.Async):Void
	{
		completesAt(async, "a 2 s sound played from 3 s", false, function(buffer) return new AudioSource(buffer, 3000), 0, null, 0);
	}

	@:timeout(10000)
	public function testAStreamWithAnOffsetPastItsSoundCompletesWithoutPlaying(async:utest.Async):Void
	{
		completesAt(async, "a 2 s stream played from 3 s", true, function(buffer) return new AudioSource(buffer, 3000), 0, null, 0);
	}

	// A source that has completed is at its end until it is moved, by its time or by stop(), and plays from where it was
	// moved to. The time read back as the end whatever it was set to, and the source played from the start
	@:timeout(10000)
	public function testASoundMovedOnceItHasCompletedPlaysFromThere(async:utest.Async):Void
	{
		movesOnceCompleted(async, "a sound", false);
	}

	@:timeout(10000)
	public function testAStreamMovedOnceItHasCompletedPlaysFromThere(async:utest.Async):Void
	{
		movesOnceCompleted(async, "a stream", true);
	}

	/** Plays the first 300 ms of a 2 s sound, then moves it **/
	private static function movesOnceCompleted(async:utest.Async, what:String, stream:Bool):Void
	{
		if (!hasOutput("sources moved once completed"))
		{
			async.done();
			return;
		}

		var bytes = AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2));
		var source = new AudioSource(stream ? AudioBuffer.fromBytesStream(bytes) : AudioBuffer.fromBytes(bytes), 0, 300);
		var completions = 0;
		var completedTime = -1;
		source.onComplete.add(function()
		{
			completions++;
			completedTime = source.currentTime;
		});
		source.play();

		var started = Timer.stamp();
		var timer = new Timer(20);
		timer.run = function()
		{
			if (completions == 0 && Timer.stamp() - started < 4) return;
			timer.stop();

			Assert.equals(1, completions, what + " completed " + completions + " times");
			Assert.equals(300, completedTime, what + " was not at its end as it completed");

			source.stop();
			Assert.equals(0, source.currentTime, what + " stopped once it had completed is not at its start");

			source.length = 2000;
			source.currentTime = 1000;
			Assert.equals(1000, source.currentTime, what + " that had completed did not take the time set");

			source.play();
			Sys.sleep(0.1);
			var time = source.currentTime;
			Assert.equals(AL.PLAYING, stateOf(source), what + " moved once it had completed did not play");
			Assert.isTrue(time >= 1000 && time < 1500, what + " moved to 1000 ms once it had completed played from elsewhere, and is at " + time + " ms");

			source.dispose();
			async.done();
		};
	}

	// A paused source only moves, and completes once it is played again
	@:timeout(10000)
	public function testASoundPausedAndMovedPastItsEndCompletesOnceItPlays(async:utest.Async):Void
	{
		pausedPastItsEnd(async, "a paused sound", false);
	}

	@:timeout(10000)
	public function testAStreamPausedAndMovedPastItsEndCompletesOnceItPlays(async:utest.Async):Void
	{
		pausedPastItsEnd(async, "a paused stream", true);
	}

	private static function pausedPastItsEnd(async:utest.Async, what:String, stream:Bool):Void
	{
		if (!hasOutput("sources paused and moved past their end"))
		{
			async.done();
			return;
		}

		var bytes = AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2));
		var source = new AudioSource(stream ? AudioBuffer.fromBytesStream(bytes) : AudioBuffer.fromBytes(bytes));
		var completions = 0;
		source.onComplete.add(function() completions++);
		source.play();

		Timer.delay(function()
		{
			source.pause();
			source.currentTime = 3000;

			Timer.delay(function()
			{
				Assert.equals(0, completions, what + " moved past its end completed before it played");
				source.play();
				Assert.equals(0, completions, what + " completed inside play()");
				Assert.notEquals(AL.PLAYING, stateOf(source), what + " moved past its end plays in OpenAL");

				Timer.delay(function()
				{
					Assert.equals(1, completions, what + " moved past its end and played completed " + completions + " times");
					source.dispose();
					async.done();
				}, 500);
			}, 200);
		}, 200);
	}

	// An application can play a sound again from its onComplete handler, from any time, its end included
	@:timeout(10000)
	public function testASoundMovedAndPlayedAsItCompletesPlaysFromThere(async:utest.Async):Void
	{
		movedAsItCompletes(async, "a sound", false);
	}

	@:timeout(10000)
	public function testAStreamMovedAndPlayedAsItCompletesPlaysFromThere(async:utest.Async):Void
	{
		movedAsItCompletes(async, "a stream", true);
	}

	private static function movedAsItCompletes(async:utest.Async, what:String, stream:Bool):Void
	{
		if (!hasOutput("sources moved as they complete"))
		{
			async.done();
			return;
		}

		var bytes = AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2));
		var source = new AudioSource(stream ? AudioBuffer.fromBytesStream(bytes) : AudioBuffer.fromBytes(bytes));
		var completions = 0;
		var inside = false;
		var nested = false;
		var time = -1;
		source.onComplete.add(function()
		{
			completions++;
			if (inside) nested = true;
			inside = true;
			if (completions == 1)
			{
				source.currentTime = 1500;
				source.play();
				time = source.currentTime;
			}
			else if (completions == 2)
			{
				source.currentTime = 2000;
				source.play();
			}
			inside = false;
		});
		source.play();
		source.currentTime = 1700;

		var started = Timer.stamp();
		var timer = new Timer(20);
		timer.run = function()
		{
			if (completions < 3 && Timer.stamp() - started < 5) return;
			timer.stop();

			Assert.isTrue(time >= 1500 && time < 1800, what + " moved to 1500 ms as it completed is at " + time + " ms");
			Assert.equals(3, completions, what + " played twice more as it completed did so " + completions + " times");
			Assert.isFalse(nested, what + " completed inside its own onComplete handler");
			source.dispose();
			async.done();
		};
	}

	/** Seeks a 2 s sound to `time`, its end or past it, 300 ms in, and checks that it completes then **/
	private static function seeksToTheEnd(async:utest.Async, what:String, stream:Bool, make:AudioBuffer->AudioSource, time:Int):Void
	{
		completesAt(async, what, stream, make, 300, function(source)
		{
			source.currentTime = time;
			Assert.notEquals(AL.PLAYING, stateOf(source), what + " plays on in OpenAL");
			Assert.equals(source.length, source.currentTime, what + " is not at its end");
		}, 300);
	}

	/**
		Plays a 2 s sound through the source `make` gives, `change` made to it 100 ms in, and checks that it completes
		about 500 ms after it started, stopped by Lime rather than still playing
	**/
	private static function completesAtItsLength(async:utest.Async, what:String, make:AudioBuffer->AudioSource, change:AudioSource->Void):Void
	{
		completesAt(async, what, false, make, 100, change, 500);
	}

	/**
		Plays a 2 s sound, streamed or not, through the source `make` gives, `change` made to it `changeAt` ms in, and
		checks that it completes about `at` ms after it started, stopped by Lime rather than still playing
	**/
	private static function completesAt(async:utest.Async, what:String, stream:Bool, make:AudioBuffer->AudioSource, changeAt:Int,
			change:AudioSource->Void, at:Int):Void
	{
		if (!hasOutput("sources that end before their sound"))
		{
			async.done();
			return;
		}

		var bytes = AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2));
		var source = make(stream ? AudioBuffer.fromBytesStream(bytes) : AudioBuffer.fromBytes(bytes));
		var completedAt = -1.0;
		var playingAt = false;
		var started = Timer.stamp();
		source.onComplete.add(function()
		{
			if (completedAt >= 0) return;
			completedAt = (Timer.stamp() - started) * 1000;
			playingAt = stateOf(source) == AL.PLAYING;
		});
		source.play();
		if (change != null) Timer.delay(function() change(source), changeAt);

		var timer = new Timer(20);
		timer.run = function()
		{
			if (completedAt < 0 && Timer.stamp() - started < 4) return;
			timer.stop();
			source.dispose();

			Assert.isTrue(completedAt >= 0, what + " never completed");
			if (completedAt >= 0)
			{
				var took = Math.round(completedAt);
				Assert.isTrue(completedAt >= StrictTiming.atLeast(at - 20, at - 100), what + " completed after " + took + " ms");
				Assert.isTrue(completedAt <= StrictTiming.atMost(at + 150, at + 300), what + " completed after " + took + " ms, playing on past its length");
				Assert.isFalse(playingAt, what + " was still playing as it completed, after " + took + " ms");
			}
			async.done();
		};
	}

	public function testPlayTogetherStartsTheSourcesInTheSameMixerUpdate():Void
	{
		if (ALC.getCurrentContext() == null)
		{
			trace("There is no audio output here, so playTogether was not tested");
			Assert.pass();
			return;
		}

		var bytes = AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2));
		var instrumental = new AudioSource(AudioBuffer.fromBytes(bytes));
		var vocals = new AudioSource(AudioBuffer.fromBytes(bytes));
		var other = new AudioSource(AudioBuffer.fromBytes(bytes));

		// How each source is started. Two alSourcePlay calls in a row nearly always land in one mixer update as well,
		// so the offsets alone would pass for sources started one by one (#2674)
		#if lime_audio_test_hooks
		var starts = [];
		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestStart = function(source:AudioSource, how:String)
		{
			// Only these three: a stream left by an earlier test can restart from its own feeding thread
			if (source == instrumental || source == vocals || source == other) starts.push((source == instrumental ? "instrumental" : source == vocals ? "vocals" : "other") + " " + how);
		};
		#end

		// Missing and repeated sources are passed over
		AudioSource.playTogether([instrumental, null, vocals, instrumental]);

		#if lime_audio_test_hooks
		@:privateAccess lime._internal.backend.native.NativeAudioSource.onTestStart = null;
		starts.sort(Reflect.compare);
		Assert.equals("instrumental together,vocals together", starts.join(","), "how playTogether started its sources");
		#end

		Assert.equals(AL.PLAYING, stateOf(instrumental));
		Assert.equals(AL.PLAYING, stateOf(vocals));
		Assert.equals(AL.INITIAL, stateOf(other), "a source that was not listed was started");

		// Started in the same mixer update, the two have mixed the same number of
		// samples. They play until the output has mixed some of them, however long
		// a busy machine takes to get to that.
		var end = Timer.stamp() + 5;
		while (AL.getSourcei(handleOf(instrumental), AL.SAMPLE_OFFSET) == 0 && Timer.stamp() < end)
		{
			Sys.sleep(0.005);
		}

		// Read while playing, a mix could land between the two reads. Paused in one
		// call, the two stop in the same mixer update, and OpenAL Soft no longer
		// moves a voice it is pausing, so both offsets are final once
		// alSourcePausev returns.
		AL.sourcePausev([handleOf(instrumental), handleOf(vocals)]);
		Assert.equals(AL.PAUSED, stateOf(instrumental));
		Assert.equals(AL.PAUSED, stateOf(vocals));
		var instrumentalOffset = AL.getSourcei(handleOf(instrumental), AL.SAMPLE_OFFSET);
		var vocalsOffset = AL.getSourcei(handleOf(vocals), AL.SAMPLE_OFFSET);
		Assert.isTrue(instrumentalOffset > 0, "the sound did not play");
		Assert.equals(instrumentalOffset, vocalsOffset);

		// A source played on its own afterwards starts at once
		other.play();
		Assert.equals(AL.PLAYING, stateOf(other));

		instrumental.dispose();
		vocals.dispose();
		other.dispose();
	}

	public function testAPositionReadsBackAsItWasSet():Void
	{
		if (!hasOutput("positions")) return;

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(2205))));

		source.position = new Vector4(1.5, -2.25, 3.125, 1);
		var position = source.position;
		Assert.equals(1.5, position.x);
		Assert.equals(-2.25, position.y);
		Assert.equals(3.125, position.z);

		// OpenAL holds the same position
		var values = AL.getSource3f(handleOf(source), AL.POSITION);
		Assert.equals("1.5,-2.25,3.125", values.join(","));

		source.position = new Vector4(-4, 0.5, 0);
		Assert.equals("-4,0.5,0", [source.position.x, source.position.y, source.position.z].join(","));

		source.dispose();
	}

	public function testAPositionedSourceIsNotAttenuatedByDistance():Void
	{
		if (!hasOutput("positions")) return;

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(2205))));
		source.position = new Vector4(100, 0, -100);

		// Lime places sounds by position for panning, without the fall-off that OpenAL applies by default
		Assert.equals(AL.NONE, AL.getInteger(AL.DISTANCE_MODEL));

		source.dispose();
	}

	public function testSettingAPositionLeavesTheDistanceModelAsTheApplicationSetIt():Void
	{
		if (!hasOutput("positions")) return;

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(2205))));
		var before = AL.getInteger(AL.DISTANCE_MODEL);

		// The distance model belongs to the context, and is set once, so an application's own choice stays
		AL.distanceModel(AL.INVERSE_DISTANCE_CLAMPED);
		source.position = new Vector4(1, 2, 3);
		var after = AL.getInteger(AL.DISTANCE_MODEL);
		AL.distanceModel(before);

		Assert.equals(AL.INVERSE_DISTANCE_CLAMPED, after, "setting the position changed the distance model to " + after);
		source.dispose();
	}

	#if hl
	public function testReadingAPositionAllocatesNothing():Void
	{
		// The position is only ever set through setPosition, so it needn't be asked of OpenAL
		if (!hasOutput("positions")) return;

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(2205))));
		source.position = new Vector4(1, 2, 3);
		var x = 0.0;

		var total = 0.0, count = 0.0, memory = 0.0;
		@:privateAccess hl.Gc._stats(total, count, memory);
		var before = count;

		for (i in 0...100)
		{
			x += source.position.x;
		}

		@:privateAccess hl.Gc._stats(total, count, memory);
		Assert.equals(0.0, count - before, "reading the position 100 times allocated " + (count - before) + " times");
		Assert.equals(100.0, x);

		source.dispose();
	}
	#end

	// Every native source joined a static list for device recovery, which only dispose() left, so a source that was
	// dropped undisposed was never collected and kept its OpenAL source, and once OpenAL Soft's 256 were held new
	// sounds got none (#2537). More sources than that, each dropped as it's made, all get one
	public function testUndisposedSourcesAreCollectedWithTheirOpenALSources():Void
	{
		if (!hasOutput("undisposed sources")) return;

		var buffer = AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(100)));
		var failed:String = null;

		for (i in 0...300)
		{
			try
			{
				var source = new AudioSource(buffer);
				if (handleOf(source) == null) failed = "source " + i + " got no OpenAL source";
			}
			catch (e:Dynamic)
			{
				failed = "source " + i + " threw " + e;
			}

			if (failed != null) break;
			if (i % 32 == 31) collect();
		}

		disposeSourcesOf(buffer);
		Assert.isNull(failed, "making 300 sources, each dropped undisposed: " + failed);
	}

	// Playing and disposing a source, or a stream, which deletes its OpenAL source and the stream's buffers, leaves no
	// OpenAL error for the application to read. On MojoAL each delete left INVALID_NAME (#2752)
	public function testDisposingASourceLeavesNoOpenALError():Void
	{
		if (!hasOutput("the errors a disposed source leaves")) return;

		AL.getError();

		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(2205))));
		source.play();
		source.dispose();
		var error = AL.getError();
		Assert.equals(AL.NO_ERROR, error, "OpenAL error " + error + " after a source was played and disposed");

		var stream = new AudioSource(AudioBuffer.fromBytesStream(AudioBufferTest.createWAV(AudioBufferTest.tone(22050))));
		stream.play();
		Assert.notNull(handleOf(stream), "the stream was given no OpenAL source");
		stream.dispose();
		error = AL.getError();
		Assert.equals(AL.NO_ERROR, error, "OpenAL error " + error + " after a stream was played and disposed");
	}

	// With every OpenAL source held, AL.createSource() gives null, which went on to AL.sourcei() unchecked, and
	// HashLink's binding read through it (#2537). A source made then has no OpenAL source, and nothing throws
	public function testASourceMadeWhenOpenALHasNoneLeftDoesNotThrow():Void
	{
		if (!hasOutput("sources beyond OpenAL's")) return;

		#if sys
		// On HashLink the bug is a crash, which ends the run with no message of its own
		Sys.println("AudioSourceTest: a crash from here on is #2537's null source reaching AL.sourcei()");
		Sys.stdout().flush();
		#end

		var buffer = AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(100)));
		var held = [];
		var thrown:String = null;
		var withoutHandle = 0;

		for (i in 0...300)
		{
			try
			{
				var source = new AudioSource(buffer);
				held.push(source);
				if (handleOf(source) == null) withoutHandle++;
			}
			catch (e:Dynamic)
			{
				thrown = "source " + i + " threw " + e;
				break;
			}

			if (withoutHandle >= 4) break;
		}

		for (source in held) source.dispose();
		disposeSourcesOf(buffer);

		Assert.isNull(thrown, "making sources until OpenAL had none left: " + thrown);

		// OpenAL Soft makes 256 sources, and MojoAL as many as it is asked for
		#if lime_openalsoft
		Assert.isTrue(withoutHandle > 0 || thrown != null, "300 sources were all given an OpenAL source, so none was made without one");
		#else
		if (withoutHandle == 0 && thrown == null)
		{
			trace("This OpenAL gave each of 300 sources one of its own, so a source made without one was not tested");
		}
		#end

		var after = new AudioSource(buffer);
		Assert.notNull(handleOf(after), "a source made once the others were disposed got no OpenAL source");
		after.dispose();
	}

	// AudioManager.shutdown() and init() make a new context too, which gave the ids of the sources made before to those
	// made after, so moving or disposing an old one stopped a new one that was playing
	public function testASourceFromBeforeAudioWasStartedAgainLeavesThoseMadeSinceAlone():Void
	{
		if (!hasOutput("sources through a restart of audio")) return;

		var buffer = AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2)));
		var old = [for (i in 0...4) new AudioSource(buffer)];
		old[3].gain = 0.5;
		// Playing as audio is closed, which stops them
		var playing = [new AudioSource(buffer), new AudioSource(AudioBuffer.fromFileStream("assets/tone.wav"), 0, null, 100)];
		for (source in playing) source.play();
		AudioManager.shutdown();
		AudioManager.init();

		var made = [for (i in 0...8) new AudioSource(buffer, 0, null, 10)];
		for (source in made) source.play();
		old[0].currentTime = 0;
		old[1].dispose();
		old[2].stop();
		playing[1].currentTime;
		Sys.sleep(0.1);
		for (source in playing) source.stop();

		for (i in 0...made.length)
		{
			Assert.equals(AL.PLAYING, stateOf(made[i]), "sound " + i + " stopped");
		}

		// It plays again, as it was set
		old[3].play();
		Assert.equals(AL.PLAYING, stateOf(old[3]));
		Assert.floatEquals(0.5, old[3].gain);

		for (source in playing)
		{
			source.play();
			Assert.equals(AL.PLAYING, stateOf(source));
		}

		for (source in made.concat(old).concat(playing)) source.dispose();
	}

	// Since only playing sources are listed for recovery (#2537), one that isn't playing when a lost output is
	// recovered on a new context keeps the OpenAL source of the old one, whose id the new context gives to a source of
	// its own. Its play() and gain and pitch make it a new one, but setting its time rewound, and setting its position
	// moved, whichever source of the new context has that id, so a sound playing there stopped
	public function testASourceNotPlayingWhenTheOutputIsRecoveredLeavesTheNewContextsSourcesAlone():Void
	{
		if (!hasOutput("sources not playing through a recovery")) return;

		var buffer = AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(22050 * 2)));
		// Several, as a source recovered with the context can already have one's id
		var idle = [for (i in 0...4) new AudioSource(buffer)];
		var stale = [for (source in idle) handleOf(source)];

		var canReopen = @:privateAccess AudioManager.outputDeviceCanReopen;
		@:privateAccess AudioManager.outputDeviceCanReopen = false;

		var restored = false;

		try
		{
			restored = recoverOutput();
		}
		catch (e:Dynamic)
		{
			@:privateAccess AudioManager.outputDeviceCanReopen = canReopen;
			for (source in idle) source.dispose();
			Assert.fail("recovering the output on a new context threw " + Std.string(e));
			return;
		}

		@:privateAccess AudioManager.outputDeviceCanReopen = canReopen;

		if (!recovered(restored, "sources not playing through a recovery"))
		{
			for (source in idle) source.dispose();
			return;
		}

		// An idle source whose old id no source of the new context has yet, and the new source that is given it, as
		// sources the application makes or plays next are
		var index = -1;
		for (i in 0...stale.length)
		{
			if (stale[i] != null && !AL.isSource(stale[i]))
			{
				index = i;
				break;
			}
		}

		var made = [];
		var other:AudioSource = null;

		if (index > -1)
		{
			while (other == null && made.length < 300)
			{
				var source = new AudioSource(buffer, 0, null, 10);
				if (handleOf(source) == null) break;
				made.push(source);
				if (AL.isSource(stale[index])) other = source;
			}
		}

		if (other == null)
		{
			for (source in made) source.dispose();
			for (source in idle) source.dispose();
			disposeSourcesOf(buffer);
			trace("No source of the new context was given an idle source's old id, so the idle sources were not tested");
			Assert.pass();
			return;
		}

		other.play();
		var playingBefore = stateOf(other);

		idle[index].currentTime = 0;
		var stateAfterTime = stateOf(other);

		idle[index].position = new Vector4(5, 0, 0);
		var position = AL.getSource3f(handleOf(other), AL.POSITION);

		for (source in made) source.dispose();
		for (source in idle) source.dispose();
		disposeSourcesOf(buffer);

		Assert.equals(AL.PLAYING, playingBefore, "the other source didn't start playing");
		Assert.equals(AL.PLAYING, stateAfterTime, "setting the time of a source that wasn't playing through the recovery stopped another one");
		Assert.equals(0.0, position[0], "setting the position of a source that wasn't playing through the recovery moved another one");
	}

	/** Disposes of the sources still listed for device recovery that play `buffer`, which a failed test can leave **/
	private static function disposeSourcesOf(buffer:AudioBuffer):Void
	{
		var sources:Array<Dynamic> = @:privateAccess lime._internal.backend.native.NativeAudioSource.activeSources;
		for (source in sources.copy())
		{
			var parent:AudioSource = source.parent;
			if (parent != null && parent.buffer == buffer) parent.dispose();
		}
	}

	private static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif neko
		neko.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}

	// The completion timer keeps to the clock, which is ahead of what the output has played, and stopped a sound
	// OpenAL still played when it ran, cutting off its end and completing it early (#838)
	@:timeout(5000)
	public function testASoundStillPlayingWhenItsTimerRunsCompletesOnceOpenALHasStoppedIt(async:utest.Async):Void
	{
		if (!hasOutput("completions"))
		{
			async.done();
			return;
		}

		// Half a second long
		var source = new AudioSource(AudioBuffer.fromBytes(AudioBufferTest.createWAV(AudioBufferTest.tone(22050))));
		source.play();
		assertCompletesOnceOpenALHasStopped(source, "sound", async);
	}

	// Music is usually streamed, and a stream of known length that doesn't loop completes on the same timer (#838)
	@:timeout(5000)
	public function testAStreamStillPlayingWhenItsTimerRunsCompletesOnceOpenALHasStoppedIt(async:utest.Async):Void
	{
		// Half a second long
		var source = playStream(0);
		if (source == null)
		{
			async.done();
			return;
		}

		Assert.notNull(timerOf(source), "the stream has no completion timer");
		assertCompletesOnceOpenALHasStopped(source, "stream", async);
	}

	/**
		Runs the completion timer of `source`, half a second long and just played, as the timer runs when the
		clock is ahead of the output, and again while OpenAL still plays it, then waits for it to complete
	**/
	private static function assertCompletesOnceOpenALHasStopped(source:AudioSource, what:String, async:utest.Async):Void
	{
		var completed = false;
		source.onComplete.add(function() completed = true);

		@:privateAccess source.__backend.timer_onRun();
		Assert.isFalse(completed, 'the $what completed while OpenAL still played it');
		Assert.equals(AL.PLAYING, stateOf(source), 'OpenAL plays the $what on');

		var started = Timer.stamp();
		var ranAgain = false;
		var poll = new Timer(10);
		poll.run = function()
		{
			// A fifth of a second in, about 0.3 s of it is left by the clock, so OpenAL surely plays it still
			if (!ranAgain && !completed && Timer.stamp() - started >= 0.2 && stateOf(source) == AL.PLAYING)
			{
				ranAgain = true;
				@:privateAccess source.__backend.timer_onRun();
				Assert.isFalse(completed, 'the $what completed when its timer ran again while OpenAL still played it');
			}

			if (!completed && Timer.stamp() - started < 3) return;

			poll.stop();
			Assert.isTrue(completed, 'the $what never completed');
			source.dispose();
			async.done();
		};
	}

	/**
		Recovers the output, as when it is lost, and gives whether the recovery left a context current. MojoAL keeps an
		output open while a buffer is on it, as a sound's is, so the recovery's new context is made on a second output,
		which SDL's dummy and disk drivers can't open, and none is left current (#2755). There a context is made again on
		the output still open, so the tests after have one. It is made as Lime makes its own, without the attributes
		AudioManager gives OpenAL Soft, which MojoAL doesn't take.
	**/
	private static function recoverOutput():Bool
	{
		#if lime_mojoal
		var device = ALC.getContextsDevice(ALC.getCurrentContext());
		#end

		@:privateAccess AudioManager.recoverOutputDevice();
		var current = ALC.getCurrentContext() != null;

		#if lime_mojoal
		if (device != null && !current)
		{
			var restored = ALC.createContext(device);
			ALC.makeContextCurrent(restored);
			ALC.processContext(restored);
			AL.distanceModel(AL.NONE);
		}
		#end

		return current;
	}

	/**
		Whether a recovery left a context current, for a test to go on. Where it didn't on MojoAL, which can't recover onto
		a second output here (#2755), the test passes saying so, and anywhere else it fails.
	**/
	private static function recovered(current:Bool, what:String, ?pos:haxe.PosInfos):Bool
	{
		if (current) return true;

		#if lime_mojoal
		haxe.Log.trace("The recovery could open no second output here, as MojoAL kept the first open (#2755), so " + what
			+ " was not tested", pos);
		Assert.pass(null, pos);
		#else
		Assert.fail("recovering the output left no context current", pos);
		#end
		return false;
	}

	private static function hasOutput(what:String):Bool
	{
		if (ALC.getCurrentContext() == null)
		{
			trace("There is no audio output here, so " + what + " were not tested");
			Assert.pass();
			return false;
		}

		return true;
	}

	private static function handleOf(source:AudioSource):ALSource
	{
		return @:privateAccess source.__backend.handle;
	}

	private static function stateOf(source:AudioSource):Int
	{
		return AL.getSourcei(handleOf(source), AL.SOURCE_STATE);
	}

	private static function playStream(loops:Int):AudioSource
	{
		if (ALC.getCurrentContext() == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("There is no audio output here, so streams were not played");
			Assert.pass();
			return null;
		}

		var buffer = AudioBuffer.fromBytesStream(AudioBufferTest.createWAV(AudioBufferTest.tone(22050)));
		var source = new AudioSource(buffer, 0, null, loops);
		source.play();
		return source;
	}

	private static function timerOf(source:AudioSource):Dynamic
	{
		return @:privateAccess source.__backend.timer;
	}
	#end

	#if (js && html5 && lime_howlerjs)
	/** `loops` is "the number of times to loop the audio": played that many times more, then `onComplete`, once **/
	@:timeout(10000)
	public function testASourceThatLoopsCompletesOnceAfterItsLoops(async:utest.Async):Void
	{
		lime.media.AudioBuffer.loadFromFile("assets/tone.wav").onComplete(function(buffer)
		{
			var context:Dynamic = js.Syntax.code("(typeof Howler != 'undefined' && Howler.usingWebAudio) ? Howler.ctx : null");
			if (context == null || context.state != "running")
			{
				trace("No running AudioContext here, which a browser starts only from a user gesture, so playing was not tested");
				Assert.pass();
				async.done();
				return;
			}

			// The tone is 100 ms long, so it and two loops take 300 ms
			var source = new lime.media.AudioSource(buffer, 0, null, 2);
			var completed:Array<Float> = [];
			var started = haxe.Timer.stamp();
			source.onComplete.add(function() completed.push((haxe.Timer.stamp() - started) * 1000));
			source.play();

			haxe.Timer.delay(function()
			{
				Assert.equals(1, completed.length, "onComplete was dispatched " + completed.length + " times");
				if (completed.length > 0) Assert.isTrue(completed[0] >= 250, "a 100 ms sound that loops twice completed after " + Math.round(completed[0]) + " ms");
				source.dispose();
				async.done();
			}, 1500);
		}).onError(function(error)
		{
			Assert.fail("assets/tone.wav did not load: " + error);
			async.done();
		});
	}

	@:timeout(15000)
	public function testSourcesPlayedTogetherStartOnOneWebAudioTime(async:utest.Async):Void
	{
		// With Web Audio, every node of sources played together starts on one AudioContext time a moment
		// ahead, so they begin on the same sample (#2117). Played in turn, as before, each node starts at 0,
		// which is as soon as the audio thread gets to it.
		lime.media.AudioBuffer.loadFromFile("assets/tone.ogg").onComplete(function(buffer)
		{
			var context:Dynamic = js.Syntax.code("(typeof Howler != 'undefined' && Howler.usingWebAudio) ? Howler.ctx : null");
			if (context == null || context.state != "running")
			{
				// utest takes a warning as a failure, so the test passes, saying why
				trace("No running AudioContext here, which a browser starts only from a user gesture, so playTogether was not tested");
				Assert.pass();
				async.done();
				return;
			}

			var sources = [for (i in 0...3) new lime.media.AudioSource(buffer)];
			var starts:Array<Float> = [];
			var record = function(when:Float) starts.push(when);
			js.Syntax.code("window.__limeTestStart = AudioBufferSourceNode.prototype.start;
				AudioBufferSourceNode.prototype.start = function (when) { {0}(when === undefined ? 0 : when); return window.__limeTestStart.apply(this, arguments); };", record);

			var now:Float = context.currentTime;

			try
			{
				lime.media.AudioSource.playTogether(sources);
			}
			catch (e:Dynamic)
			{
				Assert.fail("playTogether threw " + e);
			}

			js.Syntax.code("AudioBufferSourceNode.prototype.start = window.__limeTestStart; delete window.__limeTestStart;");
			for (source in sources)
			{
				source.stop();
			}

			var distinct = [];
			for (when in starts)
			{
				if (distinct.indexOf(when) == -1) distinct.push(when);
			}

			Assert.isTrue(starts.length >= sources.length, "nodes started: " + starts.length);
			Assert.equals(1, distinct.length, "the times the nodes started on: " + distinct.join(", "));
			Assert.isTrue(distinct.length > 0 && distinct[0] > 0 && distinct[0] >= now,
				"the nodes started on " + distinct.join(", ") + ", where the context's time was " + now);
			async.done();
		}).onError(function(error)
		{
			Assert.fail("assets/tone.ogg did not load: " + error);
			async.done();
		});
	}
	#end
}
