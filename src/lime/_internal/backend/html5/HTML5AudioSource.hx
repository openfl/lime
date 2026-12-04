package lime._internal.backend.html5;

import lime.math.Vector4;
import lime.media.AudioSource;

@:access(lime.media.AudioBuffer)
@:access(lime.media.AudioSource)
class HTML5AudioSource
{
	// How far ahead of now sources played together start, so the audio thread has every start
	// before the time comes, in seconds
	private static inline var PLAY_TOGETHER_LEAD = 0.02;

	private var completed:Bool;
	private var gain:Float;
	private var id:Int;
	private var length:Int;
	private var loops:Int;
	private var parent:AudioSource;
	private var playing:Bool;
	private var position:Vector4;

	public function new(parent:AudioSource)
	{
		this.parent = parent;

		id = -1;
		gain = 1;
		position = new Vector4();
	}

	public function dispose():Void {}

	/**
		Plays every source, starting them on one Web Audio time, so they begin on the same sample.
		Howler starts each sound as soon as it can, so while the sources are played, the nodes it
		makes are started on a time a little ahead instead, and its end timers wait as much longer.
		Sounds played through an audio element, which have no shared clock, start in turn.
	**/
	public static function playTogether(sources:Array<AudioSource>):Void
	{
		#if lime_howlerjs
		var context:Dynamic = untyped Howler.ctx;

		if (!lime.media.howlerjs.Howler.usingWebAudio || context == null || context.state != "running")
		{
			for (source in sources)
			{
				if (source != null) source.play();
			}
			return;
		}

		var when:Float = context.currentTime + PLAY_TOGETHER_LEAD;
		var window:Dynamic = js.Browser.window;
		var createBufferSource:Dynamic = context.createBufferSource;
		var setTimeout:Dynamic = window.setTimeout;

		context.createBufferSource = function()
		{
			var node:Dynamic = createBufferSource.call(context);
			var start:Dynamic = node.start;
			if (start != null)
			{
				node.start = function(time:Float, ?offset:Float, ?duration:Float)
				{
					var at = time > when ? time : when;
					return duration != null ? start.call(node, at, offset, duration) : start.call(node, at, offset);
				};
			}
			return node;
		};

		// Howler ends a sound with a timer for its length from now, which would cut its end short
		window.setTimeout = function(handler:Dynamic, ?timeout:Float, ?a:Dynamic, ?b:Dynamic)
		{
			if (handler != null && handler.name == "bound _ended" && timeout != null)
			{
				timeout += PLAY_TOGETHER_LEAD * 1000;
			}
			return setTimeout.call(window, handler, timeout, a, b);
		};

		try
		{
			for (source in sources)
			{
				if (source != null) source.play();
			}
		}
		catch (e:Dynamic)
		{
			context.createBufferSource = createBufferSource;
			window.setTimeout = setTimeout;
			throw e;
		}

		context.createBufferSource = createBufferSource;
		window.setTimeout = setTimeout;

		// A sound's position is counted from when it started playing
		for (source in sources)
		{
			if (source == null || source.buffer == null || source.buffer.__srcHowl == null) continue;
			var sound:Dynamic = untyped source.buffer.__srcHowl._soundById(source.__backend.id);
			if (sound != null && sound._node != null && sound._node.bufferSource != null) sound._playStart = when;
		}
		#else
		for (source in sources)
		{
			if (source != null) source.play();
		}
		#end
	}

	public function init():Void
	{
		#if lime_howlerjs
		// Initialize the panner with default values
		parent.buffer.src.pannerAttr(
			{
				coneInnerAngle: 360,
				coneOuterAngle: 360,
				coneOuterGain: 0,
				distanceModel: "inverse",
				maxDistance: 10000,
				refDistance: 1,
				rolloffFactor: 1,
				panningModel: "equalpower" // Default to equalpower for better performance
			});
		#end
	}

	public function play():Void
	{
		#if lime_howlerjs
		if (playing || parent.buffer == null || parent.buffer.__srcHowl == null)
		{
			return;
		}

		playing = true;

		var time = getCurrentTime();

		completed = false;

		var cacheVolume = untyped parent.buffer.__srcHowl._volume;
		untyped parent.buffer.__srcHowl._volume = parent.gain;

		id = parent.buffer.__srcHowl.play();

		untyped parent.buffer.__srcHowl._volume = cacheVolume;
		// setGain (parent.gain);

		setPosition(parent.position);

		parent.buffer.__srcHowl.on("end", howl_onEnd, id);

		// Calling setCurrentTime causes html5 audio to replay from this position on next frame. A
		// sound plays through an audio element with force_html5_audio, or when it is streamed.
		var html5:Bool = untyped parent.buffer.__srcHowl._html5;

		if (!html5 || time == 0)
		{
			setCurrentTime(time);
		}
		#end
	}

	public function pause():Void
	{
		#if lime_howlerjs
		playing = false;

		if (parent.buffer != null && parent.buffer.__srcHowl != null)
		{
			parent.buffer.__srcHowl.pause(id);
		}
		#end
	}

	public function stop():Void
	{
		#if lime_howlerjs
		playing = false;

		if (parent.buffer != null && parent.buffer.__srcHowl != null)
		{
			parent.buffer.__srcHowl.stop(id);
			parent.buffer.__srcHowl.off("end", howl_onEnd, id);
		}
		#end
	}

	// Event Handlers
	private function howl_onEnd()
	{
		#if lime_howlerjs
		playing = false;

		if (loops > 0)
		{
			loops--;
			stop();
			// currentTime = 0;
			play();
			return;
		}
		else if (parent.buffer != null && parent.buffer.__srcHowl != null)
		{
			parent.buffer.__srcHowl.stop(id);
			parent.buffer.__srcHowl.off("end", howl_onEnd, id);
		}

		completed = true;
		parent.onComplete.dispatch();
		#end
	}

	// Get & Set Methods
	public function getCurrentTime():Int
	{
		if (id == -1)
		{
			return 0;
		}

		#if lime_howlerjs
		if (completed)
		{
			return getLength();
		}
		else if (parent.buffer != null && parent.buffer.__srcHowl != null)
		{
			var time = Std.int(parent.buffer.__srcHowl.seek(id) * 1000) - parent.offset;
			if (time < 0) return 0;
			return time;
		}
		#end

		return 0;
	}

	public function setCurrentTime(value:Int):Int
	{
		#if lime_howlerjs
		if (parent.buffer != null && parent.buffer.__srcHowl != null)
		{
			// if (playing) buffer.__srcHowl.play (id);
			var pos = (value + parent.offset) / 1000;
			if (pos < 0) pos = 0;
			parent.buffer.__srcHowl.seek(pos, id);
		}
		#end

		return value;
	}

	public function getGain():Float
	{
		return gain;
	}

	public function setGain(value:Float):Float
	{
		#if lime_howlerjs
		// set howler volume only if we have an active id.
		// Passing -1 might create issues in future play()'s.

		if (parent.buffer != null && parent.buffer.__srcHowl != null && id != -1)
		{
			parent.buffer.__srcHowl.volume(value, id);
		}
		#end

		return gain = value;
	}

	public function getLength():Int
	{
		if (length != 0)
		{
			return length;
		}

		#if lime_howlerjs
		if (parent.buffer != null && parent.buffer.__srcHowl != null)
		{
			return Std.int(parent.buffer.__srcHowl.duration() * 1000);
		}
		#end

		return 0;
	}

	public function setLength(value:Int):Int
	{
		return length = value;
	}

	public function getLoops():Int
	{
		return loops;
	}

	public function setLoops(value:Int):Int
	{
		return loops = value;
	}

	public function getPitch():Float
	{
		#if lime_howlerjs
		return parent.buffer.__srcHowl.rate();
		#else
		return 1;
		#end
	}

	public function setPitch(value:Float):Float
	{
		#if lime_howlerjs
		parent.buffer.__srcHowl.rate(value);
		#end

		return getPitch();
	}

	public function getPosition():Vector4
	{
		#if lime_howlerjs
		// This should work, but it returns null (But checking the inside of the howl, the _pos is actually null... so ¯\_(ツ)_/¯)
		/*
			var arr = parent.buffer.__srcHowl.pos())
			position.x = arr[0];
			position.y = arr[1];
			position.z = arr[2];
		 */
		#end

		return position;
	}

	public function setPosition(value:Vector4):Vector4
	{
		position.x = value.x;
		position.y = value.y;
		position.z = value.z;
		position.w = value.w;

		#if lime_howlerjs
		if (parent.buffer != null && parent.buffer.__srcHowl != null && parent.buffer.__srcHowl.pos != null) parent.buffer.__srcHowl.pos(position.x,
			position.y, position.z, id);
		// There are more settings to the position of the sound on the "pannerAttr()" function of howler. Maybe somebody who understands sound should look into it?
		#end

		return position;
	}
}
