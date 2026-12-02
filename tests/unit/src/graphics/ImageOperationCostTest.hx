package graphics;

#if (cpp && !cppia && lime_cffi && !macro)
import haxe.io.Bytes;
import lime._internal.backend.native.NativeCFFI;
import lime._internal.graphics.ImageDataUtil;
import lime.graphics.Image;
import lime.graphics.ImageChannel;
import lime.graphics.PixelFormat;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.utils.BytePointer;
#end
import utest.Assert;
import utest.Test;

/**
	Traces what small image operations cost on hxcpp, in nanoseconds a call: through
	`ImageDataUtil`, as `Image` calls them, and through the prims that take the images
	themselves, called directly, which is what `ImageDataUtil` called before the flat prims.
	A few go through `Image` too, which clips its arguments first. Each is the median of
	seven runs of 10,000 calls.

	The times depend on the machine and what else it runs, so only the one comparison the flat
	prims were made for is asserted, with room for a busy runner: an `ImageDataUtil` call is no
	slower than the object prim's. Each line starts with "ImageOperationCost", for finding
	them in a log.
**/
@:access(lime._internal.backend.native.NativeCFFI)
class ImageOperationCostTest extends Test
{
	#if (cpp && !cppia && lime_cffi && !macro)
	private static inline var CALLS = 10000;
	private static inline var RUNS = 7;

	private var alpha:Image;
	private var bytes:Bytes;
	private var colorMatrix:ColorMatrix;
	private var dest:Image;
	private var point:Vector2;
	private var rect1:Rectangle;
	private var rect4:Rectangle;
	private var rect16:Rectangle;
	private var small:Image;
	private var source:Image;
	#end

	public function new()
	{
		super();
	}

	#if (cpp && !cppia && lime_cffi && !macro)
	public function testSmallOperationsCost():Void
	{
		dest = ImageFixture.create(64, 64, 0x80402010);
		source = ImageFixture.create(64, 64, 0xC0804020);
		alpha = ImageFixture.create(64, 64, 0x80FFFFFF);
		bytes = Bytes.alloc(16 * 16 * 4);
		colorMatrix = new ColorMatrix();
		colorMatrix.redMultiplier = 0.5;
		colorMatrix.alphaOffset = 16;
		point = new Vector2(7, 9);
		rect1 = new Rectangle(3, 3, 1, 1);
		rect4 = new Rectangle(3, 3, 4, 4);
		rect16 = new Rectangle(5, 5, 16, 16);
		small = ImageFixture.create(16, 16, 0x80FFFFFF);

		trace("ImageOperationCost: ImageDataUtil calls the " + #if lime_disable_flat_cffi "object" #else "flat" #end + " prims, and times are in ns a call");
		report("fillRect 1x1", 0, 1, 2);
		report("fillRect 4x4", 3, 4, -1);
		report("copyPixels 16x16", 5, 6, 7);
		report("copyPixels 16x16 mergeAlpha", 8, 9, -1);
		report("copyPixels 1x1 mergeAlpha", 10, 11, -1);
		report("copyPixels 16x16 alphaImage", 12, 13, -1);
		report("colorTransform 4x4", 14, 15, -1);
		report("copyChannel 4x4", 16, 17, -1);
		report("merge 4x4", 18, 19, -1);
		report("getPixels 4x4", 20, 21, -1);
		report("setPixels 4x4", 22, 23, -1);
		report("threshold 4x4", 24, 25, -1);
		report("unmultiplyAlpha 16x16", 26, 27, -1);
	}

	// The times were only traced, and the test ended with Assert.pass(), so flat prims slower than the object ones
	// passed (#2665). Each ImageDataUtil call, through the flat prims, is no slower than the object prim's, with room
	// for a busy runner: twice the time, as the flat prims are 1.2 to 12 times faster here. The two are timed in turns,
	// a run of each, so that a burst of load on a shared runner falls on both rather than on one, and each time is the
	// median of its runs
	private function report(name:String, util:Int, objectPrim:Int, image:Int):Void
	{
		var times = timeInTurns([util, objectPrim]);
		var utilTime = times[0];
		var objectTime = times[1];
		var line = 'ImageOperationCost $name: ImageDataUtil ${format(utilTime)} ns, object prim ${format(objectTime)} ns';
		if (image != -1) line += ', Image ${format(timeInTurns([image])[0])} ns';
		trace(line);

		Assert.isTrue(utilTime <= objectTime * 2 + 100, '$name through ImageDataUtil took ${format(utilTime)} ns a call, where the object prim took ${format(objectTime)} ns');
	}

	/** The median time a call of each of `operations`, which take turns, a run of each at a time **/
	private function timeInTurns(operations:Array<Int>):Array<Float>
	{
		// Each once first, so that nothing is set up while timing
		for (operation in operations) run(operation, 1);

		var times = [for (operation in operations) []];

		for (i in 0...RUNS)
		{
			for (index in 0...operations.length)
			{
				var start:Float = untyped __global__.__time_stamp();
				run(operations[index], CALLS);
				var end:Float = untyped __global__.__time_stamp();
				times[index].push((end - start) / CALLS * 1e9);
			}
		}

		return [
			for (runs in times)
			{
				runs.sort(Reflect.compare);
				runs[RUNS >> 1];
			}
		];
	}

	private function run(operation:Int, calls:Int):Void
	{
		// Each loop calls one operation, so that nothing but the call is timed
		switch (operation)
		{
			case 0:
				for (i in 0...calls) ImageDataUtil.fillRect(dest, rect1, 0xFF336699, ARGB32);
			case 1:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_fill_rect(dest, rect1, 0x3366, 0x99FF);
			case 2:
				for (i in 0...calls) dest.fillRect(rect1, 0xFF336699, ARGB32);
			case 3:
				for (i in 0...calls) ImageDataUtil.fillRect(dest, rect4, 0xFF336699, ARGB32);
			case 4:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_fill_rect(dest, rect4, 0x3366, 0x99FF);
			case 5:
				for (i in 0...calls) ImageDataUtil.copyPixels(dest, source, rect16, point);
			case 6:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_copy_pixels(dest, source, rect16, point, null, null, false);
			case 7:
				for (i in 0...calls) dest.copyPixels(source, rect16, point);
			case 8:
				for (i in 0...calls) ImageDataUtil.copyPixels(dest, source, rect16, point, null, null, true);
			case 9:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_copy_pixels(dest, source, rect16, point, null, null, true);
			case 10:
				for (i in 0...calls) ImageDataUtil.copyPixels(dest, source, rect1, point, null, null, true);
			case 11:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_copy_pixels(dest, source, rect1, point, null, null, true);
			case 12:
				for (i in 0...calls) ImageDataUtil.copyPixels(dest, source, rect16, point, alpha, point, false);
			case 13:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_copy_pixels(dest, source, rect16, point, alpha, point, false);
			case 14:
				for (i in 0...calls) ImageDataUtil.colorTransform(dest, rect4, colorMatrix);
			case 15:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_color_transform(dest, rect4, colorMatrix);
			case 16:
				for (i in 0...calls) ImageDataUtil.copyChannel(dest, source, rect4, point, ImageChannel.RED, ImageChannel.BLUE);
			case 17:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_copy_channel(dest, source, rect4, point, 0, 2);
			case 18:
				for (i in 0...calls) ImageDataUtil.merge(dest, source, rect4, point, 128, 128, 128, 128);
			case 19:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_merge(dest, source, rect4, point, 128, 128, 128, 128);
			case 20:
				// Which allocates the Bytes it returns, as Image.getPixels does
				for (i in 0...calls) ImageDataUtil.getPixels(dest, rect4, ARGB32);
			case 21:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_get_pixels_endian(dest, rect4, ARGB32, Bytes.alloc(4 * 4 * 4), 1);
			case 22:
				var pointer = new BytePointer(bytes, 0);
				for (i in 0...calls) ImageDataUtil.setPixels(dest, rect4, pointer, ARGB32, BIG_ENDIAN);
			case 23:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_set_pixels(dest, rect4, bytes, 0, ARGB32, 1);
			case 24:
				for (i in 0...calls) ImageDataUtil.threshold(dest, source, rect4, point, ">", 0x80000000, 0xFF00FF00, 0xFF000000, false, ARGB32);
			case 25:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_threshold(dest, source, rect4, point, 4, 0, 0x80, 0x00FF, 0x00FF, 0, 0xFF, false);
			case 26:
				for (i in 0...calls) ImageDataUtil.unmultiplyAlpha(small);
			case 27:
				for (i in 0...calls) NativeCFFI.lime_image_data_util_unmultiply_alpha(small);
			default:
		}
	}

	private static function format(value:Float):String
	{
		return Std.string(Math.round(value * 10) / 10);
	}
	#end
}
