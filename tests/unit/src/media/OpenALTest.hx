package media;

#if (lime_cffi && lime_openal)
import lime._internal.backend.native.NativeCFFI;
import lime.media.AudioManager;
import lime.media.openal.AL;
import lime.media.openal.ALBuffer;
import lime.media.openal.ALC;
import lime.media.openal.ALSource;
import lime.utils.UInt8Array;
#end
#if (lime_cffi && lime_openal && sys && target.threaded)
import haxe.Timer;
import sys.thread.Deque;
import sys.thread.Lock;
import sys.thread.Thread;
#end
import utest.Assert;
import utest.Test;

#if (lime_cffi && lime_openal)
@:access(lime._internal.backend.native.NativeCFFI)
#end
class OpenALTest extends Test
{
	#if (lime_cffi && lime_openal)
	private static inline var ALC_HRTF_SOFT:Int = 0x1992;

	private var buffers:Array<ALBuffer>;
	#end

	public function new()
	{
		super();
	}

	#if (lime_cffi && lime_openal)
	public function testUnqueueingUnplayedBuffersReturnsNone():Void
	{
		var source = createQueuedSource();
		if (source == null) return;

		// Nothing has played, so OpenAL refuses and no buffer comes back
		Assert.equals(0, AL.sourceUnqueueBuffers(source, 2).length);
		Assert.equals(2, AL.getSourcei(source, AL.BUFFERS_QUEUED));
		AL.getError();

		deleteSource(source);
	}

	public function testRemovingTheBufferClearsTheQueue():Void
	{
		var source = createQueuedSource();
		if (source == null) return;

		AL.sourcePlay(source);
		AL.sourceRewind(source);
		AL.sourcei(source, AL.BUFFER, null);

		Assert.equals(AL.NO_ERROR, AL.getError());
		Assert.equals(AL.INITIAL, AL.getSourcei(source, AL.SOURCE_STATE));
		Assert.equals(0, @:privateAccess AL.__getSourceInt(source, AL.BUFFER), "the source still has a buffer");

		// MojoAL lets the queue go, and goes on counting it
		if (OpenALSandbox.isOpenALSoft("count of a queue cleared by setting no buffer"))
		{
			Assert.equals(0, AL.getSourcei(source, AL.BUFFERS_QUEUED));
		}

		deleteSource(source);
	}

	public function testDeviceListsNameEachDevice():Void
	{
		// Each name ends in a null character, so getString() sees only the first
		for (param in [ALC.DEVICE_SPECIFIER, ALC.ALL_DEVICES_SPECIFIER])
		{
			var names = ALC.getStringList(null, param);
			var first = ALC.getString(null, param);

			if (first == null)
			{
				Assert.same([], names);
				continue;
			}

			Assert.isTrue(names.length > 0);
			Assert.equals(first, names[0]);

			for (name in names)
			{
				Assert.isTrue(name.length > 0);
			}
		}
	}

	public function testDeviceListOfAnOpenDeviceIsItsName():Void
	{
		var context = ALC.getCurrentContext();

		if (context == null)
		{
			trace("There is no audio output here, so no device was open");
			Assert.pass("There is no audio output here, so no device was open");
			return;
		}

		var device = ALC.getContextsDevice(context);
		Assert.same([ALC.getString(device, ALC.DEVICE_SPECIFIER)], ALC.getStringList(device, ALC.DEVICE_SPECIFIER));
	}

	public function testSourceLatencyGivesTheOffsetAndTheLatency():Void
	{
		var source = createQueuedSource();
		if (source == null) return;

		// OpenAL Soft writes both values, however many are asked for
		Assert.equals(2, AL.getSourcedvSOFT(source, AL.SEC_OFFSET_LATENCY_SOFT).length);
		Assert.equals(1, AL.getSourcedvSOFT(source, AL.SEC_OFFSET_LATENCY_SOFT, 1).length);

		var values = AL.getSourcedvSOFT(source, AL.SEC_OFFSET_LATENCY_SOFT, 4);
		Assert.equals(4, values.length);
		Assert.equals(0.0, values[3]);

		deleteSource(source);
	}

	public function testOtherStringsComeBackAlone():Void
	{
		Assert.same([ALC.getString(null, ALC.EXTENSIONS)], ALC.getStringList(null, ALC.EXTENSIONS));
	}

	public function testDroppingASourceAndItsBuffersLeavesNoError():Void
	{
		if (!hasContext()) return;

		release();
		AL.getError();

		// The collector can finalize a buffer before the source that holds it
		var highest = dropSources(64);
		release();
		Assert.equals(AL.NO_ERROR, AL.getError());

		// OpenAL Soft gives out the lowest free ID, so leaked buffers push these up
		var next = dropSources(64);
		release();
		Assert.isTrue(next <= highest + 16, 'buffers reached $next after $highest');
	}

	public function testABufferDroppedWhileInUseWaitsForItsSource():Void
	{
		if (!hasContext()) return;

		release();
		AL.getError();

		var sources = [for (i in 0...8) AL.createSource()];
		var highest = 0;

		for (source in sources)
		{
			highest = Std.int(Math.max(highest, attachDroppedBuffer(source)));
		}

		release();
		Assert.equals(AL.NO_ERROR, AL.getError());

		// Each source still has its buffer, read without giving it a handle again. MojoAL counts only the buffers in
		// a queue as queued.
		var queued = OpenALSandbox.isOpenALSoft("count of a static source's buffer as queued");

		for (source in sources)
		{
			Assert.notEquals(0, @:privateAccess AL.__getSourceInt(source, AL.BUFFER), "a source let go of its dropped buffer");
			if (queued) Assert.equals(1, AL.getSourcei(source, AL.BUFFERS_QUEUED));
		}

		// Trying the release again doesn't lose the application's own error
		AL.getSourcei(sources[0], 0);
		NativeCFFI.lime_al_cleanup();
		Assert.equals(AL.INVALID_ENUM, AL.getError());
		Assert.equals(AL.NO_ERROR, AL.getError());

		// A buffer can still be found through its source, which gives it a handle again
		var buffer:ALBuffer = AL.getSourcei(sources[0], AL.BUFFER);
		Assert.isTrue(AL.isBuffer(buffer));

		for (source in sources)
		{
			AL.sourcei(source, AL.BUFFER, null);
		}

		AL.deleteBuffer(buffer);
		AL.deleteSources(sources);
		release();
		Assert.equals(AL.NO_ERROR, AL.getError());

		// They are all gone, so their IDs come back
		var next = dropSources(sources.length);
		release();
		Assert.isTrue(next <= highest + 2, 'buffers reached $next after $highest');
	}

	public function testBuffersDroppedWhileQueuedComeBackWhenUnqueued():Void
	{
		if (!hasContext()) return;

		release();
		AL.getError();

		var sources = [for (i in 0...8) AL.createSource()];

		for (source in sources)
		{
			queueDroppedBuffers(source, 2);
		}

		// Their handles go while the sources still hold them
		release();
		Assert.equals(AL.NO_ERROR, AL.getError());

		for (source in sources)
		{
			Assert.equals(2, AL.getSourcei(source, AL.BUFFERS_QUEUED));
		}

		AL.sourcePlayv(sources);
		var end = haxe.Timer.stamp() + 5;

		for (source in sources)
		{
			while (AL.getSourcei(source, AL.BUFFERS_PROCESSED) < 2 && haxe.Timer.stamp() < end)
			{
				Sys.sleep(0.01);
			}
		}

		// Each is the application's again, not deleted as the one before it was taken back
		var buffers:Array<ALBuffer> = [];
		var data = new UInt8Array(64);

		for (source in sources)
		{
			var unqueued = AL.sourceUnqueueBuffers(source, 2);
			Assert.equals(2, unqueued.length);

			for (buffer in unqueued)
			{
				Assert.isTrue(AL.isBuffer(buffer));
				AL.bufferData(buffer, AL.FORMAT_MONO16, data, data.length, 44100);
				buffers.push(buffer);
			}
		}

		Assert.equals(AL.NO_ERROR, AL.getError());

		AL.deleteSources(sources);
		AL.deleteBuffers(buffers);
		release();
		Assert.equals(AL.NO_ERROR, AL.getError());
	}

	public function testDroppedEffectsLeaveNoError():Void
	{
		if (!hasContext()) return;

		if (AL.createAux() == null)
		{
			trace("This OpenAL has no effects");
			Assert.pass("This OpenAL has no effects");
			return;
		}

		release();
		AL.getError();

		dropEffects(32);
		release();

		Assert.equals(AL.NO_ERROR, AL.getError());
	}

	public function testDeletingNullDoesNothing():Void
	{
		if (!hasContext()) return;

		// What the create functions give where OpenAL has no effects
		AL.getError();
		AL.deleteAux(null);
		AL.deleteEffect(null);
		AL.deleteFilter(null);

		Assert.equals(AL.NO_ERROR, AL.getError());
	}

	public function testDeletedFilterIsNoLongerAFilter():Void
	{
		if (!hasEffects()) return;

		var filter = AL.createFilter();
		Assert.isTrue(AL.isFilter(filter));

		AL.deleteFilter(filter);

		Assert.equals(AL.NO_ERROR, AL.getError());
		Assert.isFalse(AL.isFilter(filter));
	}

	public function testDeletedFilterNoLongerHasAType():Void
	{
		if (!hasEffects()) return;

		var filter = AL.createFilter();
		AL.filteri(filter, AL.FILTER_TYPE, AL.FILTER_LOWPASS);

		Assert.equals(AL.FILTER_LOWPASS, AL.getFilteri(filter, AL.FILTER_TYPE));
		Assert.equals(AL.NO_ERROR, AL.getError());

		AL.deleteFilter(filter);
		Assert.equals(AL.NO_ERROR, AL.getError());

		// Its name is no longer known
		AL.getFilteri(filter, AL.FILTER_TYPE);
		Assert.equals(AL.INVALID_NAME, AL.getError());
	}

	public function testDeletedEffectIsNoLongerAnEffect():Void
	{
		if (!hasEffects()) return;

		var effect = AL.createEffect();
		Assert.isTrue(AL.isEffect(effect));

		AL.deleteEffect(effect);

		Assert.equals(AL.NO_ERROR, AL.getError());
		Assert.isFalse(AL.isEffect(effect));
	}

	public function testDeletedEffectSlotIsNoLongerAnEffectSlot():Void
	{
		if (!hasEffects()) return;

		var aux = AL.createAux();
		Assert.isTrue(AL.isAux(aux));

		AL.deleteAux(aux);

		Assert.equals(AL.NO_ERROR, AL.getError());
		Assert.isFalse(AL.isAux(aux));
	}

	public function testEffectSlotASourceSendsToIsNotDeleted():Void
	{
		if (!hasEffects()) return;

		var source = AL.createSource();
		var aux = AL.createAux();

		AL.source3i(source, AL.AUXILIARY_SEND_FILTER, aux, 0, AL.FILTER_NULL);
		Assert.equals(AL.NO_ERROR, AL.getError());

		// A slot being fed can't be deleted at this time, so the deletion fails
		AL.deleteAux(aux);

		Assert.equals(AL.INVALID_OPERATION, AL.getError());
		Assert.isTrue(AL.isAux(aux));

		// Nothing feeds it once the send is taken off
		AL.removeSend(source, 0);
		AL.deleteAux(aux);

		Assert.equals(AL.NO_ERROR, AL.getError());
		Assert.isFalse(AL.isAux(aux));

		AL.deleteSource(source);
	}

	public function testEffectsAndFiltersInUseCanBeDeleted():Void
	{
		if (!hasEffects()) return;

		var source = AL.createSource();
		var aux = AL.createAux();
		var effect = AL.createEffect();
		var filter = AL.createFilter();

		AL.effecti(effect, AL.EFFECT_TYPE, AL.EFFECT_REVERB);
		AL.auxi(aux, AL.EFFECTSLOT_EFFECT, effect);
		AL.filteri(filter, AL.FILTER_TYPE, AL.FILTER_LOWPASS);
		AL.sourcei(source, AL.DIRECT_FILTER, filter);
		Assert.equals(AL.NO_ERROR, AL.getError());

		// The slot has the settings of the effect and the source those of the
		// filter, so changing or deleting either leaves them as they are
		AL.deleteEffect(effect);
		AL.deleteFilter(filter);

		Assert.equals(AL.NO_ERROR, AL.getError());
		Assert.isFalse(AL.isEffect(effect));
		Assert.isFalse(AL.isFilter(filter));
		Assert.isTrue(AL.isAux(aux));
		Assert.isTrue(AL.isSource(source));

		AL.deleteSource(source);
		AL.deleteAux(aux);
		Assert.equals(AL.NO_ERROR, AL.getError());
	}

	public function testDeletingAgainLeavesTheNextObjectsAlone():Void
	{
		if (!hasEffects()) return;

		var filter = AL.createFilter();
		var effect = AL.createEffect();
		var aux = AL.createAux();

		AL.deleteFilter(filter);
		AL.deleteEffect(effect);
		AL.deleteAux(aux);

		// OpenAL can give the next objects the names the deleted ones had
		var nextFilter = AL.createFilter();
		var nextEffect = AL.createEffect();
		var nextAux = AL.createAux();

		AL.deleteFilter(filter);
		AL.deleteEffect(effect);
		AL.deleteAux(aux);
		AL.getError();

		Assert.isTrue(AL.isFilter(nextFilter));
		Assert.isTrue(AL.isEffect(nextEffect));
		Assert.isTrue(AL.isAux(nextAux));

		AL.deleteFilter(nextFilter);
		AL.deleteEffect(nextEffect);
		AL.deleteAux(nextAux);
	}

	public function testDeletedObjectsCollectedLaterLeaveTheNextObjectsAlone():Void
	{
		if (!hasEffects()) return;

		deleteEffects(32);

		// They may have the names of the deleted objects, whose handles are
		// collected after them
		var filters = [for (i in 0...32) AL.createFilter()];
		var effects = [for (i in 0...32) AL.createEffect()];
		var slots = [for (i in 0...32) AL.createAux()];

		release();
		Assert.equals(AL.NO_ERROR, AL.getError());

		for (i in 0...32)
		{
			Assert.isTrue(AL.isFilter(filters[i]));
			Assert.isTrue(AL.isEffect(effects[i]));
			Assert.isTrue(AL.isAux(slots[i]));

		}

		for (i in 0...32)
		{
			AL.deleteFilter(filters[i]);
			AL.deleteEffect(effects[i]);
			AL.deleteAux(slots[i]);
		}

		Assert.equals(AL.NO_ERROR, AL.getError());
	}

	public function testDroppedObjectsOfAClosedDeviceLeaveItsReplacementAlone():Void
	{
		if (!hasContext()) return;

		var context = ALC.getCurrentContext();
		var device = ALC.openDevice();
		var replaced = device != null ? ALC.createContext(device) : null;

		// SDL plays through only one output at a time with its dummy and disk drivers, and MojoAL opens its output when
		// a device's first context is made, so there the device opens and its context doesn't (#2751)
		if (replaced == null)
		{
			if (device != null) ALC.closeDevice(device);
			trace("A second output can't be opened here, so the dropped objects of a closed device were not tested");
			Assert.pass();
			return;
		}

		ALC.makeContextCurrent(replaced);

		dropSources(32);

		ALC.makeContextCurrent(null);
		ALC.destroyContext(replaced);
		ALC.closeDevice(device);

		// A new device numbers its objects from the start, as the old one did
		device = ALC.openDevice();
		var replacement = device != null ? ALC.createContext(device) : null;

		if (replacement == null)
		{
			if (device != null) ALC.closeDevice(device);
			ALC.makeContextCurrent(context);
			Assert.fail("the output could not be opened again once it was closed");
			return;
		}

		ALC.makeContextCurrent(replacement);

		var sources = [for (i in 0...32) AL.createSource()];
		var buffers = AL.genBuffers(32);

		release();
		Assert.equals(AL.NO_ERROR, AL.getError());

		for (source in sources)
		{
			Assert.isTrue(AL.isSource(source));
		}

		for (buffer in buffers)
		{
			Assert.isTrue(AL.isBuffer(buffer));
		}

		AL.deleteSources(sources);
		AL.deleteBuffers(buffers);

		ALC.makeContextCurrent(context);
		ALC.destroyContext(replacement);
		ALC.closeDevice(device);
	}

	#if (sys && target.threaded)
	public function testCollectingWhileObjectsAreMadeOnAnotherThread():Void
	{
		if (!hasContext()) return;

		// Objects are made under the lock that the finalizers of dropped objects
		// waited for, while the collector held up the thread that had it
		var made = new Deque<Bool>();
		var collected = new Lock();

		Thread.create(function()
		{
			for (i in 0...1000)
			{
				AL.deleteBuffer(AL.createBuffer());
			}

			made.add(true);

			// Neko's collector can abort if a thread ends while it collects
			collected.wait();
		});

		var finished = false;
		var end = Timer.stamp() + 10;

		while (!finished && Timer.stamp() < end)
		{
			// Objects for the collector to finalize
			for (i in 0...8)
			{
				AL.createBuffer();
			}

			collect();

			finished = made.pop(false) != null;
		}

		collected.release();
		Sys.sleep(0.1);

		Assert.isTrue(finished, "the other thread did not finish making objects");
	}
	#end

	private function attachDroppedBuffer(source:ALSource):Int
	{
		var buffer = AL.createBuffer();
		var data = new UInt8Array(64);

		AL.bufferData(buffer, AL.FORMAT_MONO16, data, data.length, 44100);
		AL.sourcei(source, AL.BUFFER, buffer);

		return AL.getSourceiv(source, AL.BUFFER)[0];
	}

	private function dropEffects(count:Int):Void
	{
		for (i in 0...count)
		{
			AL.createAux();
			AL.createEffect();
			AL.createFilter();
		}
	}

	private function deleteEffects(count:Int):Void
	{
		for (i in 0...count)
		{
			AL.deleteAux(AL.createAux());
			AL.deleteEffect(AL.createEffect());
			AL.deleteFilter(AL.createFilter());
		}
	}

	private function hasEffects():Bool
	{
		if (!hasContext()) return false;

		if (AL.createAux() == null)
		{
			trace("This OpenAL has no effects");
			Assert.pass("This OpenAL has no effects");
			return false;
		}

		// Leaves no object dropped by an earlier test to be released during this one
		release();
		AL.getError();
		return true;
	}

	private function queueDroppedBuffers(source:ALSource, count:Int):Void
	{
		var buffers = AL.genBuffers(count);
		var data = new UInt8Array(64);

		for (buffer in buffers)
		{
			AL.bufferData(buffer, AL.FORMAT_MONO16, data, data.length, 44100);
		}

		AL.sourceQueueBuffers(source, buffers.length, buffers);
	}

	private function dropSources(count:Int):Int
	{
		var highest = 0;

		for (i in 0...count)
		{
			highest = Std.int(Math.max(highest, attachDroppedBuffer(AL.createSource())));
		}

		return highest;
	}

	public function testReopeningTheDeviceKeepsItsSourcesPlaying():Void
	{
		var source = createQueuedSource();
		if (source == null) return;

		var context = ALC.getCurrentContext();
		var device = ALC.getContextsDevice(context);

		// MojoAL can't
		if (!ALC.isExtensionPresent(device, "ALC_SOFT_reopen_device"))
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("This OpenAL can't reopen a device, so it was not tested");
			Assert.pass();
			deleteSource(source);
			return;
		}

		AL.sourcePlay(source);
		Assert.isTrue(ALC.reopenDevice(device));

		// The same context, source and buffers carry on, on the new output
		Assert.equals(AL.NO_ERROR, AL.getError());
		Assert.isTrue(AL.isSource(source));
		Assert.equals(AL.PLAYING, AL.getSourcei(source, AL.SOURCE_STATE));
		Assert.equals(2, AL.getSourcei(source, AL.BUFFERS_QUEUED));
		Assert.equals(ALC.TRUE, ALC.getIntegerv(device, ALC.CONNECTED, 1)[0]);

		deleteSource(source);
	}

	/**
		With no context made current, `ALC.getCurrentContext()` gives null,
		and the context that was current can be made current again. On Neko
		the binding read a context out of null, which OpenAL refused, keeping
		the one it had (#2754)
	**/
	public function testNoContextCanBeMadeCurrentAndTheLastOneAgain():Void
	{
		if (!hasContext()) return;

		var context = ALC.getCurrentContext();
		var cleared = ALC.makeContextCurrent(null);
		var none = ALC.getCurrentContext();
		var restored = ALC.makeContextCurrent(context);

		Assert.isTrue(cleared, "ALC.makeContextCurrent(null) gave false");
		Assert.isNull(none, "a context was still current after ALC.makeContextCurrent(null)");
		Assert.isTrue(restored, "the context could not be made current again");
		Assert.isTrue(ALC.getCurrentContext() == context, "the context current again is not the one that was");
	}

	/**
		A device `ALC.closeDevice` couldn't close, as MojoAL won't while a
		context or a buffer is on it, is still open and Lime still knows it: its
		context's device is the handle Lime gave, the context can be made
		current again, and its buffer can be deleted. Lime forgot the device
		before asking OpenAL to close it (#2755). OpenAL Soft closes a device
		whatever is on it, so there the test says so and passes.
	**/
	public function testADeviceThatWasNotClosedIsStillUsable():Void
	{
		if (!hasContext()) return;

		var previous = ALC.getCurrentContext();
		var device = ALC.openDevice();
		var context = device != null ? ALC.createContext(device) : null;
		var own = context != null;

		if (!own)
		{
			if (device != null) ALC.closeDevice(device);

			#if (lime_mojoal && sys && target.threaded && !mobile)
			// SDL's dummy and disk drivers open one output, so the application's own is asked to close, which MojoAL
			// refuses while a context is on it. Where Lime forgets it, the rest of the run would lose it, so that is done
			// in a copy of the application.
			if (!TestChild.isChild())
			{
				// SDL's disk driver opens its file for writing, shared with no one, so the copy writes a file of its own
				// while this run holds its own, which is put back for the devices this run opens after
				var file = Sys.getEnv("SDL_DISKAUDIOFILE");
				var mine = file != null && file != "" ? file : "sdlaudio.raw";
				var copy = haxe.io.Path.withoutExtension(mine) + "-copy.raw";
				Sys.putEnv("SDL_DISKAUDIOFILE", copy);
				var result = TestChild.run("testADeviceThatWasNotClosedIsStillUsable");
				Sys.putEnv("SDL_DISKAUDIOFILE", mine);
				try
				{
					if (sys.FileSystem.exists(copy)) sys.FileSystem.deleteFile(copy);
				}
				catch (_:Dynamic) {}

				Assert.equals("ok", result, "in a copy of the application, " + result);
				return;
			}

			device = ALC.getContextsDevice(previous);
			context = ALC.createContext(device);
			#else
			trace("A second output can't be opened here, so a device that wasn't closed was not tested");
			Assert.pass();
			return;
			#end
		}

		ALC.makeContextCurrent(context);
		var buffer = AL.createBuffer();
		var data = new UInt8Array(64);
		AL.bufferData(buffer, AL.FORMAT_MONO16, data, data.length, 44100);
		ALC.makeContextCurrent(previous);

		if (ALC.closeDevice(device))
		{
			trace("This OpenAL closed a device with a context and a buffer on it, so one it couldn't close was not tested");
			Assert.pass();
			return;
		}

		Assert.isTrue(ALC.getContextsDevice(context) == device, "the device's context gives a device Lime doesn't know");
		Assert.isTrue(ALC.makeContextCurrent(context), "the device's context could not be made current again");
		AL.deleteBuffer(buffer);
		Assert.isFalse(AL.isBuffer(buffer), "the device's buffer was not deleted");
		AL.getError();

		ALC.makeContextCurrent(previous);
		ALC.destroyContext(context);
		if (own) Assert.isTrue(ALC.closeDevice(device), "the device didn't close once its context and buffer were gone");
	}

	public function testReopeningNoDeviceFails():Void
	{
		Assert.isFalse(ALC.reopenDevice(null));
	}

	public function testEachDeviceEventIsSupportedOrNot():Void
	{
		for (deviceType in [ALC.PLAYBACK_DEVICE_SOFT, ALC.CAPTURE_DEVICE_SOFT])
		{
			for (eventType in [
				ALC.EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT,
				ALC.EVENT_TYPE_DEVICE_ADDED_SOFT,
				ALC.EVENT_TYPE_DEVICE_REMOVED_SOFT
			])
			{
				var support = ALC.eventIsSupported(eventType, deviceType);
				Assert.isTrue(support == ALC.EVENT_SUPPORTED_SOFT || support == ALC.EVENT_NOT_SUPPORTED_SOFT);
			}
		}
	}

	public function testSourcesAreHeldWhenTheOutputIsLost():Void
	{
		var context = ALC.getCurrentContext();

		if (context == null || !AL.isExtensionPresent("AL_SOFTX_hold_on_disconnect")
			|| !ALC.isExtensionPresent(ALC.getContextsDevice(context), "ALC_SOFT_reopen_device"))
		{
			trace("This OpenAL stops its sources when the output is lost");
			Assert.pass("This OpenAL stops its sources when the output is lost");
			return;
		}

		// Held sources carry on from where they were once the device is reopened,
		// rather than stopping with the output (AL_STOP_SOURCES_ON_DISCONNECT_SOFT)
		Assert.isFalse(AL.isEnabled(0x19AB));
		Assert.equals(AL.NO_ERROR, AL.getError());
	}

	public function testRecoveringTheOutputKeepsTheOpenALObjects():Void
	{
		var source = createQueuedSource();
		if (source == null) return;

		var device = ALC.getContextsDevice(ALC.getCurrentContext());

		if (!ALC.isExtensionPresent(device, "ALC_SOFT_reopen_device"))
		{
			trace("This OpenAL can't reopen a device, so Lime makes a new context instead, which was not tested here");
			Assert.pass();
			deleteSource(source);
			return;
		}

		// With OpenAL Soft the device is reopened in place, so nothing Lime made
		// for the old output has to be made again
		var generation = AudioManager.__contextGeneration;
		AL.sourcePlay(source);
		@:privateAccess AudioManager.recoverOutputDevice();

		Assert.equals(generation, AudioManager.__contextGeneration);
		Assert.isTrue(AL.isSource(source));
		Assert.equals(AL.PLAYING, AL.getSourcei(source, AL.SOURCE_STATE));
		Assert.equals(AL.NO_ERROR, AL.getError());

		deleteSource(source);
	}

	/**
		CHANGELOG 8.4.0: "Changed OpenAL Soft HRTF to be disabled by default". OpenAL Soft turns
		HRTF on for headphones unless the context asks it not to (ALC_SOFT_HRTF), so the output
		Lime opens has none, nor once Lime has moved it to a new output. This box has no headphones:
		an OpenAL Soft configuration with `stereo-mode = headphones`, in a file `ALSOFT_CONF` names,
		makes OpenAL Soft treat the output as headphones.
	**/
	public function testLimesOutputHasNoHRTF():Void
	{
		if (!hasContext()) return;

		var device = ALC.getContextsDevice(ALC.getCurrentContext());

		if (!ALC.isExtensionPresent(device, "ALC_SOFT_HRTF"))
		{
			trace("This OpenAL has no HRTF");
			Assert.pass("This OpenAL has no HRTF");
			return;
		}

		#if (lime_openalsoft && sys)
		if (@:privateAccess AudioManager.openALSoftConfigSetsHRTF())
		{
			trace("An OpenAL Soft configuration file here chooses HRTF, so it decides");
			Assert.pass("An OpenAL Soft configuration file here chooses HRTF, so it decides");
			return;
		}
		#end

		// As when the output changes, and after any test that reopened it with OpenAL Soft's defaults
		if (ALC.isExtensionPresent(device, "ALC_SOFT_reopen_device"))
		{
			@:privateAccess AudioManager.recoverOutputDevice();
		}

		Assert.equals(ALC.FALSE, ALC.getIntegerv(device, ALC_HRTF_SOFT, 1)[0], "HRTF is on");
	}

	#if (lime_openalsoft && sys)
	// The context Lime makes itself asks for no HRTF, unless a configuration file chooses it
	public function testLimesContextAsksForNoHRTF():Void
	{
		if (!hasContext()) return;

		var device = ALC.getContextsDevice(ALC.getCurrentContext());
		var expected = ALC.isExtensionPresent(device, "ALC_SOFT_HRTF")
			&& !(@:privateAccess AudioManager.openALSoftConfigSetsHRTF()) ? [ALC_HRTF_SOFT, ALC.FALSE, 0] : null;

		Assert.same(expected, @:privateAccess AudioManager.contextAttributes);
		Assert.same(expected, @:privateAccess AudioManager.getContextAttributes(device));
	}

	// OpenAL Soft takes a context's attributes over its configuration, so a file that chooses HRTF,
	// with hrtf or stereo-encoding, is left to decide, as one named by ALSOFT_CONF is here
	public function testAnOpenALSoftConfigThatChoosesHRTFDecides():Void
	{
		var previous = Sys.getEnv("ALSOFT_CONF");
		Sys.putEnv("ALSOFT_CONF", "");
		var elsewhere = @:privateAccess AudioManager.openALSoftConfigSetsHRTF();

		var path = Sys.getCwd() + "/OpenALTest-alsoft.conf";
		Sys.putEnv("ALSOFT_CONF", path);

		for (content in ["stereo-encoding = hrtf", "[general]\nhrtf = true", "frequency = 48000\r\n[Some Output]\nhrtf=false\r\n"])
		{
			sys.io.File.saveContent(path, content);
			Assert.isTrue(@:privateAccess AudioManager.openALSoftConfigSetsHRTF(), content);
		}

		// What OpenAL Soft reads as no value, or no option
		for (content in ["# hrtf = true", "hrtf =", "hrtf = # true", "  hrtf = true", "hrtf-size = 32\nstereo-mode = headphones"])
		{
			sys.io.File.saveContent(path, content);
			if (!elsewhere) Assert.isFalse(@:privateAccess AudioManager.openALSoftConfigSetsHRTF(), content);
		}

		sys.FileSystem.deleteFile(path);
		Sys.putEnv("ALSOFT_CONF", previous != null ? previous : "");
	}
	#end

	private function hasContext():Bool
	{
		if (ALC.getCurrentContext() == null)
		{
			Assert.warn("There is no audio output here, so OpenAL was not tested");
			return false;
		}

		return true;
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

	private static function release():Void
	{
		collect();
		collect();
		NativeCFFI.lime_al_cleanup();
	}

	private function createQueuedSource():ALSource
	{
		if (!hasContext()) return null;

		var source = AL.createSource();
		buffers = AL.genBuffers(2);
		var data = new UInt8Array(4410 * 2);

		for (buffer in buffers)
		{
			AL.bufferData(buffer, AL.FORMAT_MONO16, data, data.length, 44100);
		}

		AL.sourceQueueBuffers(source, buffers.length, buffers);
		return source;
	}

	private function deleteSource(source:ALSource):Void
	{
		// Deleting the source releases its queue, so the buffers can go too
		AL.deleteSource(source);
		AL.deleteBuffers(buffers);
		buffers = null;
	}
	#end
}
