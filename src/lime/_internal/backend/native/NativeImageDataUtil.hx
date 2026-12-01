package lime._internal.backend.native;

#if (lime_cffi && !macro && cpp && !cppia)
import cpp.Pointer;
import cpp.RawPointer;
import haxe.io.Bytes;
import lime.graphics.Image;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.utils.ArrayBufferView;
import lime.utils.DataPointer;
import lime.utils.Float32Array;

/**
	Runs the native image operations on hxcpp through the flat prims, which take
	each image's fields as ints and the address of its data, rather than the image
	itself, from which the native side would read each field by name and build C++
	objects on every call. Each function takes what the `NativeCFFI` prim of the
	same name takes, other than the color and the threshold and mask, which come
	whole rather than in halves, and gives the same result.

	The fields are written to an array in the caller's stack frame. The addresses
	are of memory the caller keeps alive until the prim returns, and nothing between
	reading them and the call allocates, so the collector can't move or free that
	memory meanwhile, and the prims neither allocate on the Haxe heap nor let the
	collector run while they use it.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
class NativeImageDataUtil
{
	// One image's fields, in the order of ImagePixelsField in
	// project/include/graphics/utils/ImageDataUtil.h
	private static inline var FIELD_COUNT:Int = 12;

	public static function colorTransform(image:Image, rect:Rectangle, colorMatrix:ColorMatrix):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		// From the first byte of the matrix's buffer, as ColorMatrix (value) reads it
		var matrix:Float32Array = colorMatrix;

		NativeCFFI.lime_image_data_util_color_transform_flat(__address(fields), __imageData(image), rect.x, rect.y, rect.width, rect.height,
			__bytesData(matrix.buffer));
	}

	public static function copyChannel(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, srcChannel:Int, destChannel:Int):Void
	{
		untyped __cpp__("int lime_image_fields[24]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);
		__writeFields(fields, FIELD_COUNT, sourceImage);

		NativeCFFI.lime_image_data_util_copy_channel_flat(__address(fields), __imageData(image), __imageData(sourceImage), sourceRect.x, sourceRect.y,
			sourceRect.width, sourceRect.height, destPoint == null ? 0 : destPoint.x, destPoint == null ? 0 : destPoint.y, srcChannel, destChannel);
	}

	public static function copyPixels(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, alphaImage:Image, alphaPoint:Vector2,
			mergeAlpha:Bool):Void
	{
		untyped __cpp__("int lime_image_fields[36]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);
		__writeFields(fields, FIELD_COUNT, sourceImage);

		var hasAlphaImage = (alphaImage != null);
		var alphaData:DataPointer = 0;

		if (hasAlphaImage)
		{
			__writeFields(fields, FIELD_COUNT * 2, alphaImage);
			alphaData = __imageData(alphaImage);
		}

		NativeCFFI.lime_image_data_util_copy_pixels_flat(__address(fields), __imageData(image), __imageData(sourceImage), alphaData, sourceRect.x,
			sourceRect.y, sourceRect.width, sourceRect.height, destPoint == null ? 0 : destPoint.x, destPoint == null ? 0 : destPoint.y,
			alphaPoint == null ? 0 : alphaPoint.x, alphaPoint == null ? 0 : alphaPoint.y, hasAlphaImage, mergeAlpha);
	}

	public static function fillRect(image:Image, rect:Rectangle, color:Int):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		NativeCFFI.lime_image_data_util_fill_rect_flat(__address(fields), __imageData(image), rect.x, rect.y, rect.width, rect.height, color);
	}

	public static function floodFill(image:Image, x:Int, y:Int, color:Int):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		NativeCFFI.lime_image_data_util_flood_fill_flat(__address(fields), __imageData(image), x, y, color);
	}

	public static function getPixels(image:Image, rect:Rectangle, format:Int, bytes:Bytes, endian:Int):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		NativeCFFI.lime_image_data_util_get_pixels_flat(__address(fields), __imageData(image), rect.x, rect.y, rect.width, rect.height, format,
			__bytesData(bytes), bytes == null ? 0 : bytes.length, endian);
	}

	public static function merge(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, redMultiplier:Int, greenMultiplier:Int,
			blueMultiplier:Int, alphaMultiplier:Int):Void
	{
		untyped __cpp__("int lime_image_fields[24]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);
		__writeFields(fields, FIELD_COUNT, sourceImage);

		NativeCFFI.lime_image_data_util_merge_flat(__address(fields), __imageData(image), __imageData(sourceImage), sourceRect.x, sourceRect.y,
			sourceRect.width, sourceRect.height, destPoint == null ? 0 : destPoint.x, destPoint == null ? 0 : destPoint.y, redMultiplier, greenMultiplier,
			blueMultiplier, alphaMultiplier);
	}

	public static function multiplyAlpha(image:Image):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		NativeCFFI.lime_image_data_util_multiply_alpha_flat(__address(fields), __imageData(image));
	}

	public static function setFormat(image:Image, format:Int):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		NativeCFFI.lime_image_data_util_set_format_flat(__address(fields), __imageData(image), format);
	}

	public static function setPixels(image:Image, rect:Rectangle, bytes:Bytes, offset:Int, format:Int, endian:Int):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		NativeCFFI.lime_image_data_util_set_pixels_flat(__address(fields), __imageData(image), rect.x, rect.y, rect.width, rect.height, __bytesData(bytes),
			offset, format, endian);
	}

	public static function threshold(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, operation:Int, threshold:Int, color:Int,
			mask:Int, copySource:Bool):Int
	{
		untyped __cpp__("int lime_image_fields[24]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);
		__writeFields(fields, FIELD_COUNT, sourceImage);

		return NativeCFFI.lime_image_data_util_threshold_flat(__address(fields), __imageData(image), __imageData(sourceImage), sourceRect.x, sourceRect.y,
			sourceRect.width, sourceRect.height, destPoint == null ? 0 : destPoint.x, destPoint == null ? 0 : destPoint.y, operation, threshold, color, mask,
			copySource);
	}

	public static function unmultiplyAlpha(image:Image):Void
	{
		untyped __cpp__("int lime_image_fields[12]");
		var fields:RawPointer<Int> = untyped __cpp__("lime_image_fields");
		__writeFields(fields, 0, image);

		NativeCFFI.lime_image_data_util_unmultiply_alpha_flat(__address(fields), __imageData(image));
	}

	// extern inline, as is __writeFields, so neither is generated: with -D scriptable, Haxe's C++ generator
	// writes a cppia wrapper for every static function, even one it leaves out of reflection for a RawPointer
	// parameter, and that wrapper does not compile. Plain inline is not enough, and neither is @:unreflective.
	@:noCompletion private static extern inline function __address(fields:RawPointer<Int>):DataPointer
	{
		// The docs are built without DataPointer's conversions from cpp.Pointer
		#if doc_gen
		return 0;
		#else
		return DataPointer.fromPointer(Pointer.fromRaw(fields));
		#end
	}

	/**
		The address of the first byte of some bytes, or 0 when there are none, as
		`Bytes (value)` borrows them.
	**/
	@:noCompletion private static function __bytesData(bytes:Bytes):DataPointer
	{
		if (bytes == null || bytes.length <= 0) return 0;
		return DataPointer.fromBytes(bytes);
	}

	/**
		The address of the first byte of an image's data, at its view's
		`byteOffset` into its buffer, where the operations read and wrote from the
		start of the buffer (#2642).
	**/
	@:noCompletion private static inline function __imageData(image:Image):DataPointer
	{
		var data:ArrayBufferView = image.buffer.data;
		if (data == null || data.buffer == null || data.buffer.length <= 0) return 0;
		return __bytesData(data.buffer) + data.byteOffset;
	}

	/**
		Writes an image's fields from `index`, in the order of `ImagePixelsField`,
		with the values `Image (value)` reads.
	**/
	@:noCompletion private static extern inline function __writeFields(fields:RawPointer<Int>, index:Int, image:Image):Void
	{
		var buffer = image.buffer;
		var data:ArrayBufferView = buffer.data;

		fields[index] = image.width;
		fields[index + 1] = image.height;
		fields[index + 2] = image.offsetX;
		fields[index + 3] = image.offsetY;
		fields[index + 4] = buffer.width;
		fields[index + 5] = buffer.height;
		fields[index + 6] = buffer.bitsPerPixel;
		fields[index + 7] = buffer.format;
		fields[index + 8] = buffer.premultiplied ? 1 : 0;
		fields[index + 9] = buffer.transparent ? 1 : 0;
		fields[index + 10] = data == null ? 0 : data.length;
		fields[index + 11] = data == null ? 0 : data.byteLength;
	}
}
#end
