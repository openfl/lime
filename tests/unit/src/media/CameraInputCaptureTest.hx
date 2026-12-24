package media;

import utest.Assert;
import utest.Test;
#if (neko && lime_cffi && !macro)
import haxe.io.Bytes;
import lime.media.CameraInput;
import lime.media.VideoFrame;
#end

/**
	`CameraInput` with a camera that opens, gives frames, fails and is lost, on a machine that has none. The camera stands
	in for the native capture calls, which only Neko lets a test replace.
**/
class CameraInputCaptureTest extends Test
{
	#if (neko && lime_cffi && !macro)
	private var camera:FakeCamera;
	private var disconnects:Int;
	private var errors:Array<String>;
	private var input:CameraInput;

	public function setup():Void
	{
		camera = new FakeCamera();
		disconnects = 0;
		errors = [];
		input = new CameraInput(null, 1000, 700, 25, RGBA);
		input.onDisconnect.add(function() disconnects++);
		input.onError.add(function(message) errors.push(message));
	}

	public function teardown():Void
	{
		input.dispose();
		camera.restore();
	}

	public function testStartingOpensTheDefaultCameraAtItsNearestSize():Void
	{
		Assert.equals("Front", input.device.name);
		Assert.equals("front-id", input.device.id);
		Assert.equals("", camera.log.join(" "), "the camera was used before start()");

		input.start();
		Assert.isTrue(input.running);
		Assert.equals("open:front-id:1000x700@25 start", camera.log.join(" "));
		Assert.equals("4x2@30", input.width + "x" + input.height + "@" + input.frameRate);

		input.start();
		Assert.equals(2, camera.log.length, "a running camera was started again");
	}

	public function testAFrameIsReadOnceWithItsDetails():Void
	{
		input.start();
		var frame = new VideoFrame();
		Assert.isFalse(input.readFrame(frame), "a frame was read before one came");

		camera.frame = 1;
		Assert.isTrue(input.readFrame(frame));
		Assert.equals("4x2", frame.width + "x" + frame.height);
		Assert.equals(32, frame.length);
		Assert.equals(32, frame.data.length);
		Assert.equals(1, frame.data[0]);
		Assert.equals(0.5, frame.time);
		Assert.floatEquals(1 / 30, frame.duration);
		Assert.isFalse(input.readFrame(frame), "a frame was read twice");
	}

	public function testStoppingKeepsTheCameraOpenUntilItIsDisposed():Void
	{
		input.start();
		camera.log = [];
		input.stop();
		camera.frame = 1;
		Assert.isFalse(input.running);
		Assert.isFalse(input.readFrame(new VideoFrame()), "a frame was read while stopped");

		input.start();
		Assert.isTrue(input.running);
		Assert.isTrue(input.readFrame(new VideoFrame()));
		Assert.equals("stop start", camera.log.join(" "));

		camera.log = [];
		input.dispose();
		input.dispose();
		Assert.isFalse(input.running);
		Assert.equals("stop close", camera.log.join(" "));
	}

	public function testALostCameraIsReportedOnceAndOpenedAgain():Void
	{
		input.start();
		camera.connected = false;
		var frame = new VideoFrame();
		Assert.isFalse(input.readFrame(frame));
		Assert.isFalse(input.readFrame(frame));
		Assert.equals(1, disconnects);
		Assert.isFalse(input.running);

		camera.log = [];
		camera.connected = true;
		camera.frame = 1;
		input.start();
		Assert.isTrue(input.running);
		Assert.isTrue(input.readFrame(frame));
		Assert.equals("close open:front-id:4x2@30 start", camera.log.join(" "));
		Assert.equals(1, disconnects);
	}

	public function testACameraThatDoesNotOpenIsAnErrorEachTime():Void
	{
		camera.opens = false;
		input.start();
		input.start();
		Assert.isFalse(input.running);
		Assert.equals(2, errors.length);
	}

	// A camera can open and then not capture, as one another application took, or a GStreamer pipeline that doesn't play
	public function testACameraThatOpensAndDoesNotStartIsAnError():Void
	{
		camera.starts = false;
		input.start();
		Assert.isFalse(input.running);
		Assert.equals(1, errors.length, "onError was dispatched " + errors.length + " times");
		Assert.equals("open:front-id:1000x700@25 start close", camera.log.join(" "));

		camera.starts = true;
		input.start();
		Assert.isTrue(input.running);
		Assert.equals(1, errors.length);
	}
	#else
	public function testTheCameraIsReplacedOnlyOnNeko():Void
	{
		Assert.pass();
	}
	#end
}

#if (neko && lime_cffi && !macro)
private class FakeCamera
{
	private static inline var LENGTH = 32;

	public var connected:Bool = true;
	/** The frame waiting to be read, or 0 for none **/
	public var frame:Int = 0;
	public var log:Array<String> = [];
	public var opens:Bool = true;
	public var starts:Bool = true;

	private var cffi:Class<Dynamic> = Type.resolveClass("lime._internal.backend.native.NativeCFFI");
	private var real:Map<String, Dynamic> = new Map();

	public function new()
	{
		replace("get_devices", function():String return "front-id\x1FFront\x1F1\x1Eback-id\x1FBack\x1F2");
		replace("is_supported", function():Bool return true);
		replace("is_connected", function(handle:Dynamic):Bool return connected);
		replace("open", function(id:String, width:Int, height:Int, rate:Float):Dynamic
		{
			log.push("open:" + id + ":" + width + "x" + height + "@" + rate);
			return opens ? {} : null;
		});
		replace("start", function(handle:Dynamic):Bool
		{
			log.push("start");
			return starts;
		});
		replace("stop", function(handle:Dynamic):Void log.push("stop"));
		replace("close", function(handle:Dynamic):Void log.push("close"));
		// The size and rate of the camera, then the size, length, color matrix, range and time of the frame
		replace("get_property", function(handle:Dynamic, property:Int):Float return [4.0, 2, 30, 4, 2, LENGTH, 0, 0, 0.5][property]);
		replace("read_frame", function(handle:Dynamic, format:Int, buffer:Dynamic, position:Int, length:Int):Int
		{
			if (frame == 0) return 0;
			if (length < LENGTH) return -3;
			(buffer : Bytes).set(position, frame);
			frame = 0;
			return LENGTH;
		});
	}

	public function restore():Void
	{
		for (name in real.keys()) Reflect.setField(cffi, name, real.get(name));
	}

	private function replace(name:String, method:Dynamic):Void
	{
		name = "lime_camera_capture_" + name;
		real.set(name, Reflect.field(cffi, name));
		Reflect.setField(cffi, name, method);
	}
}
#end
