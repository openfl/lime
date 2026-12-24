package lime._internal.graphics;

import haxe.ds.Vector;
import haxe.Int32;
import haxe.io.Bytes;
import lime._internal.backend.native.NativeCFFI;
#if (lime_cffi && !macro && cpp && !cppia)
import lime._internal.backend.native.NativeImageDataUtil;
#end
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.graphics.ImageChannel;
import lime.graphics.PixelFormat;
import lime.math.ARGB;
import lime.math.BGRA;
import lime.math.RGBA;
import lime.math.ColorMatrix;
import lime.math.Rectangle;
import lime.math.Vector2;
import lime.math.Vector4;
import lime.system.CFFI;
import lime.system.Endian;
import lime.utils.BytePointer;
import lime.utils.UInt8Array;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.graphics.Image)
@:access(lime.graphics.ImageBuffer)
@:access(lime.math.RGBA)
class ImageDataUtil
{
	public static function displaceMap(target:Image, source:Image, map:Image, mapPoint:Vector2, componentX:Vector4, componentY:Vector4, smooth:Bool):Void
	{
		var targetData:UInt8Array = target.buffer.data;
		var sourceData:UInt8Array = source.buffer.data;
		var mapData:UInt8Array = map.buffer.data;

		var targetFormat:PixelFormat = target.buffer.format;
		var sourceFormat:PixelFormat = source.buffer.format;
		var mapFormat:PixelFormat = map.buffer.format;

		var targetPremultiplied:Bool = target.premultiplied;
		var sourcePremultiplied:Bool = source.premultiplied;
		var mapPremultiplied:Bool = map.premultiplied;

		var sourceView:ImageDataView = new ImageDataView(source);
		var mapView:ImageDataView = new ImageDataView(map);

		var row:Int;

		var sourceOffset:Int;

		var sourcePixel:RGBA = 0;
		var mapPixel:RGBA = 0;
		var targetPixel:RGBA = 0;

		var mapPixelX:Float;
		var mapPixelY:Float;
		var mapPixelA:Float;

		// for bilinear smoothing
		var s1:RGBA = 0;
		var s2:RGBA = 0;
		var s3:RGBA = 0;
		var s4:RGBA = 0;

		var mPointXFloor:Int;
		var mPointYFloor:Int;

		var disOffsetXFloor:Int;
		var disOffsetYFloor:Int;

		var disX:Float;
		var disY:Float;

		for (y in 0...sourceView.height)
		{
			row = sourceView.row(y);

			for (x in 0...sourceView.width)
			{
				sourceOffset = row + (x * 4);

				mPointXFloor = Std.int(mapPoint.x);
				mPointYFloor = Std.int(mapPoint.y);

				if (smooth)
				{
					s1.readUInt8(mapData, sourceView.row(y - mPointYFloor + 1) + (x - mPointXFloor) * 4, mapFormat, mapPremultiplied);
					s2.readUInt8(mapData, sourceView.row(y - mPointYFloor) + (x - mPointXFloor + 1) * 4, mapFormat, mapPremultiplied);
					s3.readUInt8(mapData, sourceView.row(y - mPointYFloor + 1) + (x - mPointXFloor + 1) * 4, mapFormat, mapPremultiplied);
					s4.readUInt8(mapData, sourceView.row(y - mPointYFloor) + (x - mPointXFloor) * 4, mapFormat, mapPremultiplied);

					mapPixel = bilinear(s1, s2, s3, s4, mapPoint.x - mPointXFloor, mapPoint.y - mPointYFloor);
				}
				else
				{
					mapPixel.readUInt8(mapData, mapView.row(y - mPointYFloor) + (x - mPointXFloor) * 4, mapFormat, mapPremultiplied);
				}

				mapPixelA = mapPixel.a / 255.0;
				mapPixelX = (((mapPixel.r - 128) / 255.0)) * mapPixelA;
				mapPixelY = (((mapPixel.g - 128) / 255.0)) * mapPixelA;

				disX = mapPixelX * componentX.x + mapPixelY * componentY.x;
				disY = mapPixelX * componentX.y + mapPixelY * componentY.y;

				disOffsetXFloor = Math.floor(disX * sourceView.width);
				disOffsetYFloor = Math.floor(disY * sourceView.height);

				if (smooth)
				{
					s1.readUInt8(sourceData, sourceView.row(y + disOffsetYFloor + 1) + (x + disOffsetXFloor) * 4, sourceFormat, sourcePremultiplied);
					s2.readUInt8(sourceData, sourceView.row(y + disOffsetYFloor) + (x + disOffsetXFloor + 1) * 4, sourceFormat, sourcePremultiplied);
					s3.readUInt8(sourceData, sourceView.row(y + disOffsetYFloor + 1) + (x + disOffsetXFloor + 1) * 4, sourceFormat, sourcePremultiplied);
					s4.readUInt8(sourceData, sourceView.row(y + disOffsetYFloor) + (x + disOffsetXFloor) * 4, sourceFormat, sourcePremultiplied);

					sourcePixel = bilinear(s1, s2, s3, s4, disX * sourceView.width - disOffsetXFloor, disY * sourceView.height - disOffsetYFloor);
				}
				else
				{
					sourcePixel.readUInt8(sourceData, sourceView.row(y + disOffsetYFloor) + (x + disOffsetXFloor) * 4, sourceFormat, sourcePremultiplied);
				}

				sourcePixel.writeUInt8(targetData, sourceOffset, targetFormat, targetPremultiplied);
			}
		}

		target.dirty = true;
		target.version++;
	}

	// s1 = (x, y+1)
	// s2 = (x + 1, y);
	// s3 = (x + 1, y + 1);
	// s4 = (x, y)
	private static function bilinear(s1:RGBA, s2:RGBA, s3:RGBA, s4:RGBA, su:Float, sv:Float):RGBA
	{
		return lerpRGBA(lerpRGBA(s4, s2, su), lerpRGBA(s1, s3, su), sv);
	}

	private static function lerpRGBA(v0:RGBA, v1:RGBA, x:Float):RGBA
	{
		var result:RGBA = 0;
		result.r = Math.floor(lerp(v0.r, v1.r, x));
		result.g = Math.floor(lerp(v0.g, v1.g, x));
		result.b = Math.floor(lerp(v0.b, v1.b, x));
		result.a = Math.floor(lerp(v0.a, v1.a, x));

		return result;
	}

	private static function lerp4f(v0:Vector4, v1:Vector4, x:Float):Vector4
	{
		return new Vector4(lerp(v0.x, v1.x, x), lerp(v0.y, v1.y, x), lerp(v0.z, v1.z, x), lerp(v0.w, v1.w, x));
	}

	private static function lerp(v0:Float, v1:Float, x:Float):Float
	{
		return (1.0 - x) * v0 + x * v1;
	}

	public static function colorTransform(image:Image, rect:Rectangle, colorMatrix:ColorMatrix):Void
	{
		var data = image.buffer.data;
		if (data == null) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.colorTransform(image, rect, colorMatrix);
			#else
			NativeCFFI.lime_image_data_util_color_transform(image, rect, colorMatrix);
			#end
		}
		else
		#end
		{
			var format = image.buffer.format;
			var premultiplied = image.buffer.premultiplied;

			var dataView = new ImageDataView(image, rect);

			var alphaTable = colorMatrix.getAlphaTable();
			var redTable = colorMatrix.getRedTable();
			var greenTable = colorMatrix.getGreenTable();
			var blueTable = colorMatrix.getBlueTable();

			var row, offset, pixel:RGBA = 0;

			for (y in 0...dataView.height)
			{
				row = dataView.row(y);

				for (x in 0...dataView.width)
				{
					offset = row + (x * 4);

					pixel.readUInt8(data, offset, format, premultiplied);
					pixel.set(redTable[pixel.r], greenTable[pixel.g], blueTable[pixel.b], alphaTable[pixel.a]);
					pixel.writeUInt8(data, offset, format, premultiplied);
				}
			}
		}

		image.dirty = true;
		image.version++;
	}

	public static function copyChannel(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, sourceChannel:ImageChannel,
			destChannel:ImageChannel):Void
	{
		var destIdx = switch (destChannel)
		{
			case RED: 0;
			case GREEN: 1;
			case BLUE: 2;
			case ALPHA: 3;
		}

		var srcIdx = switch (sourceChannel)
		{
			case RED: 0;
			case GREEN: 1;
			case BLUE: 2;
			case ALPHA: 3;
		}

		var srcData = sourceImage.buffer.data;
		var destData = image.buffer.data;

		if (srcData == null || destData == null) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.copyChannel(image, sourceImage, sourceRect, destPoint, srcIdx, destIdx);
			#else
			NativeCFFI.lime_image_data_util_copy_channel(image, sourceImage, sourceRect, destPoint, srcIdx, destIdx);
			#end
		}
		else
		#end
		{
			var srcView = new ImageDataView(sourceImage, sourceRect);
			var destView = new ImageDataView(image, new Rectangle(destPoint.x, destPoint.y, srcView.width, srcView.height));

			var srcFormat = sourceImage.buffer.format;
			var destFormat = image.buffer.format;
			var srcPremultiplied = sourceImage.buffer.premultiplied;
			var destPremultiplied = image.buffer.premultiplied;

			var srcPosition, destPosition, srcPixel:RGBA = 0, destPixel:RGBA = 0, value = 0;

			for (y in 0...destView.height)
			{
				srcPosition = srcView.row(y);
				destPosition = destView.row(y);

				for (x in 0...destView.width)
				{
					srcPixel.readUInt8(srcData, srcPosition, srcFormat, srcPremultiplied);
					destPixel.readUInt8(destData, destPosition, destFormat, destPremultiplied);

					switch (srcIdx)
					{
						case 0:
							value = srcPixel.r;
						case 1:
							value = srcPixel.g;
						case 2:
							value = srcPixel.b;
						case 3:
							value = srcPixel.a;
					}

					switch (destIdx)
					{
						case 0:
							destPixel.r = value;
						case 1:
							destPixel.g = value;
						case 2:
							destPixel.b = value;
						case 3:
							destPixel.a = value;
					}

					destPixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);

					srcPosition += 4;
					destPosition += 4;
				}
			}
		}

		image.dirty = true;
		image.version++;
	}

	@:noCompletion private static inline function __isWholeBuffer(image:Image):Bool
	{
		return image.offsetX == 0 && image.offsetY == 0 && image.width == image.buffer.width && image.height == image.buffer.height;
	}

	public static function copyPixels(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, alphaImage:Image = null,
			alphaPoint:Vector2 = null, mergeAlpha:Bool = false):Void
	{
		if (image.width == sourceImage.width
			&& image.height == sourceImage.height
			&& sourceRect.width == sourceImage.width
			&& sourceRect.height == sourceImage.height
			&& sourceRect.x == 0
			&& sourceRect.y == 0
			&& destPoint.x == 0
			&& destPoint.y == 0
			&& alphaImage == null
			&& alphaPoint == null
			&& mergeAlpha == false
			&& image.format == sourceImage.format
			// Copying the bytes gives what the code below does only when they're stored
			// the same way, cover the whole of both buffers, and keep an opaque image opaque
			&& image.premultiplied == sourceImage.premultiplied
			&& (image.transparent || !sourceImage.transparent)
			&& __isWholeBuffer(image)
			&& __isWholeBuffer(sourceImage))
		{
			image.buffer.data.set(sourceImage.buffer.data);
		}
		else
		{
			#if (lime_cffi && !disable_cffi && !macro)
			if (CFFI.enabled)
			{
				#if (cpp && !cppia && !lime_disable_flat_cffi)
				NativeImageDataUtil.copyPixels(image, sourceImage, sourceRect, destPoint, alphaImage, alphaPoint, mergeAlpha);
				#else
				NativeCFFI.lime_image_data_util_copy_pixels(image, sourceImage, sourceRect, destPoint, alphaImage, alphaPoint, mergeAlpha);
				#end
			}
			else
			#end
			{
				var sourceData = sourceImage.buffer.data;
				var destData = image.buffer.data;

				if (sourceData == null || destData == null) return;

				var sourceView = new ImageDataView(sourceImage, sourceRect);
				var destRect = new Rectangle(destPoint.x, destPoint.y, sourceView.width, sourceView.height);
				var destView = new ImageDataView(image, destRect);

				var sourceFormat = sourceImage.buffer.format;
				var destFormat = image.buffer.format;

				var sourcePosition:Int;
				var destPosition:Int;
				var sourceAlpha:Float;
				var destAlpha:Float;
				var oneMinusSourceAlpha:Float;
				var blendAlpha:Float;
				var sourcePixel:RGBA = 0;
				var destPixel:RGBA = 0;

				var sourcePremultiplied = sourceImage.buffer.premultiplied;
				var destPremultiplied = image.buffer.premultiplied;
				var sourceBytesPerPixel = Std.int(sourceImage.buffer.bitsPerPixel / 8);
				var destBytesPerPixel = Std.int(image.buffer.bitsPerPixel / 8);

				var useAlphaImage = (alphaImage != null && alphaImage.transparent);
				var blend = (mergeAlpha || (useAlphaImage && !image.transparent))
					|| (!mergeAlpha && !image.transparent && sourceImage.transparent);

				if (!useAlphaImage)
				{
					if (blend)
					{
						for (y in 0...destView.height)
						{
							sourcePosition = sourceView.row(y);
							destPosition = destView.row(y);

							for (x in 0...destView.width)
							{
								sourcePixel.readUInt8(sourceData, sourcePosition, sourceFormat, sourcePremultiplied);

								// An opaque pixel blends to itself, and a transparent one leaves
								// the destination as it is, so only the others are blended
								if (sourcePixel.a == 0xFF)
								{
									sourcePixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);
								}
								else if (sourcePixel.a != 0)
								{
									destPixel.readUInt8(destData, destPosition, destFormat, destPremultiplied);

									sourceAlpha = sourcePixel.a / 255.0;
									destAlpha = destPixel.a / 255.0;
									oneMinusSourceAlpha = 1 - sourceAlpha;
									blendAlpha = sourceAlpha + (destAlpha * oneMinusSourceAlpha);

									destPixel.r = RGBA.__clamp[
										Math.round((sourcePixel.r * sourceAlpha + destPixel.r * destAlpha * oneMinusSourceAlpha) / blendAlpha)
									];
									destPixel.g = RGBA.__clamp[
										Math.round((sourcePixel.g * sourceAlpha + destPixel.g * destAlpha * oneMinusSourceAlpha) / blendAlpha)
									];
									destPixel.b = RGBA.__clamp[
										Math.round((sourcePixel.b * sourceAlpha + destPixel.b * destAlpha * oneMinusSourceAlpha) / blendAlpha)
									];
									destPixel.a = RGBA.__clamp[Math.round(blendAlpha * 255.0)];

									destPixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);
								}

								sourcePosition += 4;
								destPosition += 4;
							}
						}
					}
					else if (sourceFormat == destFormat
						&& sourcePremultiplied == destPremultiplied
						&& sourceBytesPerPixel == destBytesPerPixel)
					{
						for (y in 0...destView.height)
						{
							sourcePosition = sourceView.row(y);
							destPosition = destView.row(y);

							#if js
							// TODO: Is this faster on HTML5 than the normal copy method?
							destData.set(sourceData.subarray(sourcePosition, sourcePosition + destView.width * destBytesPerPixel), destPosition);
							#else
							// The rows' positions are in the views, which can start partway into their buffers (#2642)
							destData.buffer.blit(destData.byteOffset + destPosition, sourceData.buffer, sourceData.byteOffset + sourcePosition,
								destView.width * destBytesPerPixel);
							#end
						}
					}
					else
					{
						for (y in 0...destView.height)
						{
							sourcePosition = sourceView.row(y);
							destPosition = destView.row(y);

							for (x in 0...destView.width)
							{
								sourcePixel.readUInt8(sourceData, sourcePosition, sourceFormat, sourcePremultiplied);
								sourcePixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);

								sourcePosition += 4;
								destPosition += 4;
							}
						}
					}
				}
				else
				{
					var alphaData = alphaImage.buffer.data;
					var alphaFormat = alphaImage.buffer.format;
					var alphaPosition, alphaPixel:RGBA = 0;

					var alphaView = new ImageDataView(alphaImage,
						new Rectangle(alphaPoint == null ? 0 : alphaPoint.x, alphaPoint == null ? 0 : alphaPoint.y,
							sourceView.width, sourceView.height));

					destView.clip(Std.int(destPoint.x), Std.int(destPoint.y), alphaView.width, alphaView.height);

					if (blend)
					{
						for (y in 0...destView.height)
						{
							sourcePosition = sourceView.row(y);
							destPosition = destView.row(y);
							alphaPosition = alphaView.row(y);

							for (x in 0...destView.width)
							{
								sourcePixel.readUInt8(sourceData, sourcePosition, sourceFormat, sourcePremultiplied);
								destPixel.readUInt8(destData, destPosition, destFormat, destPremultiplied);
								alphaPixel.readUInt8(alphaData, alphaPosition, alphaFormat, false);

								sourceAlpha = (alphaPixel.a / 255.0) * (sourcePixel.a / 255.0);

								if (sourceAlpha > 0)
								{
									destAlpha = destPixel.a / 255.0;
									oneMinusSourceAlpha = 1 - sourceAlpha;
									blendAlpha = sourceAlpha + (destAlpha * oneMinusSourceAlpha);

									destPixel.r = RGBA.__clamp[
										Math.round((sourcePixel.r * sourceAlpha + destPixel.r * destAlpha * oneMinusSourceAlpha) / blendAlpha)
									];
									destPixel.g = RGBA.__clamp[
										Math.round((sourcePixel.g * sourceAlpha + destPixel.g * destAlpha * oneMinusSourceAlpha) / blendAlpha)
									];
									destPixel.b = RGBA.__clamp[
										Math.round((sourcePixel.b * sourceAlpha + destPixel.b * destAlpha * oneMinusSourceAlpha) / blendAlpha)
									];
									destPixel.a = RGBA.__clamp[Math.round(blendAlpha * 255.0)];

									destPixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);
								}

								sourcePosition += 4;
								destPosition += 4;
								alphaPosition += 4;
							}
						}
					}
					else
					{
						for (y in 0...destView.height)
						{
							sourcePosition = sourceView.row(y);
							destPosition = destView.row(y);
							alphaPosition = alphaView.row(y);

							for (x in 0...destView.width)
							{
								sourcePixel.readUInt8(sourceData, sourcePosition, sourceFormat, sourcePremultiplied);
								alphaPixel.readUInt8(alphaData, alphaPosition, alphaFormat, false);

								sourcePixel.a = Math.round(sourcePixel.a * (alphaPixel.a / 0xFF));
								sourcePixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);

								sourcePosition += 4;
								destPosition += 4;
								alphaPosition += 4;
							}
						}
					}
				}
			}
		}

		image.dirty = true;
		image.version++;
	}

	public static function fillRect(image:Image, rect:Rectangle, color:Int, format:PixelFormat):Void
	{
		var fillColor:RGBA;

		switch (format)
		{
			case ARGB32:
				fillColor = (color : ARGB);
			case BGRA32:
				fillColor = (color : BGRA);
			default:
				fillColor = color;
		}

		if (!image.transparent)
		{
			fillColor.a = 0xFF;
		}

		var data = image.buffer.data;
		if (data == null) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.fillRect(image, rect, fillColor);
			#else
			NativeCFFI.lime_image_data_util_fill_rect(image, rect, (fillColor >> 16) & 0xFFFF, (fillColor) & 0xFFFF);
			#end
		}
		else
			// TODO: Better Int32 solution
		#end
		{
			var format = image.buffer.format;
			var premultiplied = image.buffer.premultiplied;
			if (premultiplied) fillColor.multiplyAlpha();

			var dataView = new ImageDataView(image, rect);
			var row;

			for (y in 0...dataView.height)
			{
				row = dataView.row(y);

				for (x in 0...dataView.width)
				{
					fillColor.writeUInt8(data, row + (x * 4), format, false);
				}
			}
		}

		image.dirty = true;
		image.version++;
	}

	public static function floodFill(image:Image, x:Int, y:Int, color:Int, format:PixelFormat):Void
	{
		var data = image.buffer.data;
		if (data == null) return;

		// A start point outside the image changes nothing, as with setPixel32
		if (x < 0 || y < 0 || x >= image.width || y >= image.height) return;

		var fillColor:RGBA = switch (format)
		{
			case ARGB32: (color : ARGB);
			case BGRA32: (color : BGRA);
			default: color;
		}

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.floodFill(image, x, y, fillColor);
			#else
			NativeCFFI.lime_image_data_util_flood_fill(image, x, y, (fillColor >> 16) & 0xFFFF, (fillColor) & 0xFFFF);
			#end
		}
		else
			// TODO: Better Int32 solution
		#end
		{
			var format = image.buffer.format;
			var premultiplied = image.buffer.premultiplied;
			var transparent = image.transparent;

			// Within the image's own part of the buffer, whose rows are stride long
			var stride = image.buffer.stride;
			var originX = image.offsetX;
			var originY = image.offsetY;

			if (!transparent) fillColor.a = 0xFF;
			if (premultiplied) fillColor.multiplyAlpha();

			// Pixels are compared as they are stored, so that a fill colour
			// premultiplied to the same bytes as the start isn't taken for it
			var position = (y + originY) * stride + (x + originX) * 4;
			var hitColor:RGBA = 0;
			hitColor.readUInt8(data, position, format, false);
			if (!transparent) hitColor.a = 0xFF;

			if (fillColor == hitColor) return;

			// The start pixel, then each pixel joined to a filled one by an edge
			fillColor.writeUInt8(data, position, format, false);

			var dx = [0, -1, 1, 0];
			var dy = [-1, 0, 0, 1];

			var queue = new Array<Int>();
			queue.push(x);
			queue.push(y);

			var curPointX, curPointY, nextPointX, nextPointY, nextPointOffset, readColor:RGBA = 0;

			while (queue.length > 0)
			{
				curPointY = queue.pop();
				curPointX = queue.pop();

				for (i in 0...4)
				{
					nextPointX = curPointX + dx[i];
					nextPointY = curPointY + dy[i];

					if (nextPointX < 0 || nextPointY < 0 || nextPointX >= image.width || nextPointY >= image.height)
					{
						continue;
					}

					nextPointOffset = (nextPointY + originY) * stride + (nextPointX + originX) * 4;
					readColor.readUInt8(data, nextPointOffset, format, false);
					if (!transparent) readColor.a = 0xFF;

					if (readColor == hitColor)
					{
						fillColor.writeUInt8(data, nextPointOffset, format, false);

						queue.push(nextPointX);
						queue.push(nextPointY);
					}
				}
			}
		}

		image.dirty = true;
		image.version++;
	}

	public static function gaussianBlur(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, blurX:Float = 4, blurY:Float = 4,
			quality:Int = 1, strength:Float = 1, color:Null<Int> = null, alphaOnly:Bool = false):Image
	{
		// TODO: Support sourceRect better, do not modify sourceImage

		// As Flash's applyFilter, only the part of the rect inside both images is blurred, the part
		// copyPixels copies, so the blur reads and writes nothing past the image
		if (sourceRect == null || destPoint == null) return image;
		var clippedPoint = new Vector2();
		sourceRect = image.__clipCopy(sourceImage != null ? sourceImage : image, sourceRect, destPoint, clippedPoint);
		if (sourceRect == null) return image;
		destPoint = clippedPoint;

		// TODO: Faster approach
		var imagePremultiplied = image.premultiplied;

		// TODO: Use ImageDataView

		// if (image.buffer.premultiplied || sourceImage.buffer.premultiplied) {
		// 	// TODO: Better handling of premultiplied alpha
		// 	throw "Pre-multiplied bitmaps are not supported";

		// }

		var blurWidth = Std.int(sourceRect.width);
		var blurHeight = Std.int(sourceRect.height);
		// Where copyPixels puts the first pixel, which it rounds down on a canvas and up elsewhere
		var x = image.type == CANVAS ? Std.int(destPoint.x) : Math.ceil(destPoint.x);
		var y = image.type == CANVAS ? Std.int(destPoint.y) : Math.ceil(destPoint.y);

		if (image.type != FLASH
			&& blurWidth > 0
			&& blurHeight > 0
			&& (x + image.offsetX != 0 || y + image.offsetY != 0 || blurWidth != image.buffer.width || blurHeight != image.buffer.height))
		{
			// The blurs below take the first pixels of the data, as rows of the width blurred, so any
			// other part of the buffer is blurred in a copy of its own
			image.copyPixels(sourceImage, sourceRect, destPoint);
			#if (js && html5)
			ImageCanvasUtil.convertToData(image);
			#end

			var part = image.__copyRect(new Rectangle(x, y, blurWidth, blurHeight));
			gaussianBlur(part, null, part.rect, new Vector2(), blurX, blurY, quality, strength, color, alphaOnly);
			image.copyPixels(part, part.rect, new Vector2(x, y));

			return image;
		}

		image.copyPixels(sourceImage, sourceRect, destPoint);

		var radiusX = Math.round(blurX) >> 1;
		var radiusY = Math.round(blurY) >> 1;
		var pixels = image.data;
		// The colors are blurred premultiplied, or a color would weigh as much where it is faint as
		// where it is opaque, and the last pass of the blur unmultiplies them. What the blurs below
		// return from without a pass is left unmultiplied. With alphaOnly, for a caller that then gives
		// every pixel one color (a glow, a drop shadow): the alpha is the same premultiplied or not,
		// and the other channels are set to 0
		var blurPremultiplied = !alphaOnly
			&& image.type != FLASH
			&& radiusX >= 0
			&& radiusY >= 0
			&& blurWidth > 0
			&& blurHeight > 0
			&& pixels != null
			&& (blurWidth : Float) * blurHeight * 4 <= pixels.length
			&& @:privateAccess StackBlur.MUL_TABLE != null;
		if (!alphaOnly) image.premultiplied = blurPremultiplied;

		#if (lime_cffi && !disable_cffi && !macro)
		// StackBlur blurs the first width * height pixels of the data, as rows width long. The native
		// blur takes the same steps and writes the same bytes, where the data holds all of those pixels
		// from the start of its buffer.
		var data = image.buffer.data;

		if (CFFI.enabled
			&& data != null
			&& data.byteOffset == 0
			&& blurWidth > 0
			&& blurHeight > 0
			&& (blurWidth : Float) * blurHeight * 4 <= data.length)
		{
			NativeCFFI.lime_image_data_util_gaussian_blur(image, blurWidth, blurHeight, radiusX, radiusY, quality, strength, alphaOnly);
		}
		else
		#end
		{
			if (alphaOnly)
			{
				StackBlur.blurAlpha(image, null, sourceRect, destPoint, blurX, blurY, quality);
			}
			else
			{
				StackBlur.blur(image, null, sourceRect, destPoint, blurX, blurY, quality);
			}

			if (strength != 1)
			{
				// as in Flash, the blurred alpha is multiplied by the strength, over the pixels StackBlur wrote
				var data = image.data;
				var alphaOffset = image.buffer.format == ARGB32 ? 0 : 3;
				var end = Std.int(Math.min(Std.int(sourceRect.width) * Std.int(sourceRect.height) * 4, data.length));
				var i = alphaOffset;
				var alpha:Float;

				while (i < end)
				{
					alpha = data[i] * strength;
					data[i] = alpha >= 0xFF ? 0xFF : (alpha <= 0 ? 0 : Std.int(alpha));
					i += 4;
				}
			}
		}

		image.dirty = true;
		image.version++;

		if (blurPremultiplied) image.buffer.premultiplied = false;
		if (!alphaOnly && imagePremultiplied) image.premultiplied = true;

		return image;
	}

	public static function getColorBoundsRect(image:Image, mask:Int, color:Int, findColor:Bool, format:PixelFormat):Rectangle
	{
		var left = image.width + 1;
		var right = 0;
		var top = image.height + 1;
		var bottom = 0;

		var _color:RGBA, _mask:RGBA;

		switch (format)
		{
			case ARGB32:
				_color = (color : ARGB);
				_mask = (mask : ARGB);

			case BGRA32:
				_color = (color : BGRA);
				_mask = (mask : BGRA);

			default:
				_color = color;
				_mask = mask;
		}

		if (!image.transparent)
		{
			_color.a = 0xFF;
			_mask.a = 0xFF;
		}

		// The buffer is read here rather than through getPixel32, which checks the
		// image's type and bounds for every pixel
		var data = image.buffer.data;
		var sourceFormat = image.buffer.format;
		var premultiplied = image.buffer.premultiplied;
		var stride = image.buffer.width * 4;
		var originX = image.offsetX * 4;
		var originY = image.offsetY;
		var read:RGBA = 0;

		var width = image.width;
		var height = image.height;
		var origin = originY * stride + originX;
		var m:Int = _mask;
		var c:Int = _color;
		// Alpha is the low byte of an RGBA value, and is the same premultiplied or not
		var alphaOnly = (m & 0xFFFFFF00) == 0;
		var alphaOffset = sourceFormat == ARGB32 ? 0 : 3;
		var pixel:Int;
		var row:Int;
		var hit = false;

		inline function readPixel(offset:Int):Int
		{
			if (alphaOnly)
			{
				return data[offset + alphaOffset];
			}
			else
			{
				read.readUInt8(data, offset, sourceFormat, premultiplied);
				return read;
			}
		}

		// The rows are read in the order the buffer holds them: the first and the last
		// row with a hit, then between them the first and the last column, each row
		// stopping where another one already went further
		for (y in 0...height)
		{
			row = origin + y * stride;

			for (x in 0...width)
			{
				pixel = readPixel(row + x * 4);
				hit = findColor ? (pixel & m) == c : (pixel & m) != c;

				if (hit) break;
			}

			if (hit)
			{
				top = y;
				break;
			}
		}

		if (hit)
		{
			var y = height;
			hit = false;

			while (!hit && --y >= top)
			{
				row = origin + y * stride;

				for (x in 0...width)
				{
					pixel = readPixel(row + x * 4);
					hit = findColor ? (pixel & m) == c : (pixel & m) != c;

					if (hit)
					{
						bottom = y;
						break;
					}
				}
			}

			left = width;
			right = -1;

			for (y in top...bottom + 1)
			{
				row = origin + y * stride;

				for (x in 0...left)
				{
					pixel = readPixel(row + x * 4);

					if (findColor ? (pixel & m) == c : (pixel & m) != c)
					{
						left = x;
						break;
					}
				}

				var x = width;

				while (--x > right)
				{
					pixel = readPixel(row + x * 4);

					if (findColor ? (pixel & m) == c : (pixel & m) != c)
					{
						right = x;
						break;
					}
				}
			}
		}

		var w = right - left;
		var h = bottom - top;

		if (w > 0) w++;
		if (h > 0) h++;

		if (w < 0) w = 0;
		if (h < 0) h = 0;

		if (left == right) w = 1;
		if (top == bottom) h = 1;

		if (left > image.width) left = 0;
		if (top > image.height) top = 0;

		return new Rectangle(left, top, w, h);
	}

	public static function getPixel(image:Image, x:Int, y:Int, format:PixelFormat):Int
	{
		var pixel:RGBA = 0;

		pixel.readUInt8(image.buffer.data, (4 * (y + image.offsetY) * image.buffer.width + (x + image.offsetX) * 4), image.buffer.format,
			image.buffer.premultiplied);
		pixel.a = 0;

		switch (format)
		{
			case ARGB32:
				return (pixel : ARGB);
			case BGRA32:
				return (pixel : BGRA);
			default:
				return pixel;
		}
	}

	public static function getPixel32(image:Image, x:Int, y:Int, format:PixelFormat):Int
	{
		var pixel:RGBA = 0;

		pixel.readUInt8(image.buffer.data, (4 * (y + image.offsetY) * image.buffer.width + (x + image.offsetX) * 4), image.buffer.format,
			image.buffer.premultiplied);

		switch (format)
		{
			case ARGB32:
				return (pixel : ARGB);
			case BGRA32:
				return (pixel : BGRA);
			default:
				return pixel;
		}
	}

	public static function getPixels(image:Image, rect:Rectangle, format:PixelFormat, endian:Endian = null):Bytes
	{
		if (image.buffer.data == null) return null;

		var length = Std.int(rect.width * rect.height);
		var bytes = Bytes.alloc(length * 4);
		// Little endian is each pixel's bytes in reverse, as setPixels() reads them
		var littleEndian = (endian == LITTLE_ENDIAN);

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.getPixels(image, rect, format, bytes, littleEndian ? 0 : 1);
			#else
			NativeCFFI.lime_image_data_util_get_pixels_endian(image, rect, format, bytes, littleEndian ? 0 : 1);
			#end
		}
		else
		#end
		{
			var data = image.buffer.data;
			var sourceFormat = image.buffer.format;
			var premultiplied = image.buffer.premultiplied;

			var dataView = new ImageDataView(image, rect);
			var position;
			var argb:ARGB = 0;
			var bgra:BGRA = 0;
			var pixel:RGBA = 0;
			var destPosition = 0;

			for (y in 0...dataView.height)
			{
				position = dataView.row(y);

				for (x in 0...dataView.width)
				{
					pixel.readUInt8(data, position, sourceFormat, premultiplied);

					switch (format)
					{
						case ARGB32:
							argb = pixel;
							pixel = cast argb;
						case BGRA32:
							bgra = pixel;
							pixel = cast bgra;
						default:
					}

					if (littleEndian)
					{
						bytes.set(destPosition++, pixel.a);
						bytes.set(destPosition++, pixel.b);
						bytes.set(destPosition++, pixel.g);
						bytes.set(destPosition++, pixel.r);
					}
					else
					{
						bytes.set(destPosition++, pixel.r);
						bytes.set(destPosition++, pixel.g);
						bytes.set(destPosition++, pixel.b);
						bytes.set(destPosition++, pixel.a);
					}

					position += 4;
				}
			}
		}

		return bytes;
	}

	public static function merge(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, redMultiplier:Int, greenMultiplier:Int,
			blueMultiplier:Int, alphaMultiplier:Int):Void
	{
		if (image.buffer.data == null || sourceImage.buffer.data == null) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.merge(image, sourceImage, sourceRect, destPoint, redMultiplier, greenMultiplier, blueMultiplier, alphaMultiplier);
			#else
			NativeCFFI.lime_image_data_util_merge(image, sourceImage, sourceRect, destPoint, redMultiplier, greenMultiplier, blueMultiplier,
				alphaMultiplier);
			#end
		}
		else
		#end
		{
			var sourceView = new ImageDataView(sourceImage, sourceRect);
			var destView = new ImageDataView(image, new Rectangle(destPoint.x, destPoint.y, sourceView.width, sourceView.height));

			var sourceData = sourceImage.buffer.data;
			var destData = image.buffer.data;
			var sourceFormat = sourceImage.buffer.format;
			var destFormat = image.buffer.format;
			var sourcePremultiplied = sourceImage.buffer.premultiplied;
			var destPremultiplied = image.buffer.premultiplied;

			var sourcePosition:Int;
			var destPosition:Int;
			var sourcePixel:RGBA = 0;
			var destPixel:RGBA = 0;

			for (y in 0...destView.height)
			{
				sourcePosition = sourceView.row(y);
				destPosition = destView.row(y);

				for (x in 0...destView.width)
				{
					sourcePixel.readUInt8(sourceData, sourcePosition, sourceFormat, sourcePremultiplied);
					destPixel.readUInt8(destData, destPosition, destFormat, destPremultiplied);

					destPixel.r = Std.int(((sourcePixel.r * redMultiplier) + (destPixel.r * (256 - redMultiplier))) / 256);
					destPixel.g = Std.int(((sourcePixel.g * greenMultiplier) + (destPixel.g * (256 - greenMultiplier))) / 256);
					destPixel.b = Std.int(((sourcePixel.b * blueMultiplier) + (destPixel.b * (256 - blueMultiplier))) / 256);
					destPixel.a = Std.int(((sourcePixel.a * alphaMultiplier) + (destPixel.a * (256 - alphaMultiplier))) / 256);

					destPixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);

					sourcePosition += 4;
					destPosition += 4;
				}
			}
		}

		image.dirty = true;
		image.version++;
	}

	public static function multiplyAlpha(image:Image):Void
	{
		var data = image.buffer.data;
		if (data == null || !image.buffer.transparent) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.multiplyAlpha(image);
			#else
			NativeCFFI.lime_image_data_util_multiply_alpha(image);
			#end
		}
		else
		#end
		{
			var format = image.buffer.format;
			var length = Std.int(data.length / 4);
			var pixel:RGBA = 0;

			for (i in 0...length)
			{
				pixel.readUInt8(data, i * 4, format, false);
				pixel.writeUInt8(data, i * 4, format, true);
			}
		}

		image.buffer.premultiplied = true;
		image.dirty = true;
		image.version++;
	}

	public static function resize(image:Image, newWidth:Int, newHeight:Int):Void
	{
		var buffer = image.buffer;
		if (buffer.width == newWidth && buffer.height == newHeight) return;
		var newBuffer = new ImageBuffer(new UInt8Array(newWidth * newHeight * 4), newWidth, newHeight);

		if (newWidth <= 0 || newHeight <= 0 || image.width <= 0 || image.height <= 0 || image.data == null)
		{
			// There are no pixels to write, or none to scale, which leaves the new ones clear
		}
		else
		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled) NativeCFFI.lime_image_data_util_resize(image, newBuffer, newWidth, newHeight);
		else
		#end
		{
			var imageWidth = image.width;
			var imageHeight = image.height;

			var data = image.data;
			var newData = newBuffer.data;
			var sourceIndex:Int, sourceIndexX:Int, sourceIndexY:Int, sourceIndexXY:Int, index:Int;
			var sourceX:Int, sourceY:Int;
			var u:Float, v:Float, uRatio:Float, vRatio:Float, uOpposite:Float, vOpposite:Float;

			// Each sample is at ((x + 0.5) / newWidth) * imageWidth - 0.5, worked out as the whole numbers
			// (2x + 1) * imageWidth - newWidth over 2 * newWidth, as the native code does. Rounded, a sample on
			// a source pixel could fall a hair before it, and take its alpha from the pixel before (#2808)
			var uSpan:Float = 2.0 * newWidth;
			var vSpan:Float = 2.0 * newHeight;

			for (y in 0...newHeight)
			{
				for (x in 0...newWidth)
				{
					// TODO: Handle more color formats

					u = (2.0 * x + 1) * imageWidth - newWidth;
					v = (2.0 * y + 1) * imageHeight - newHeight;

					// Samples before the first pixel are held at the edge, as at the right and
					// bottom, rather than extrapolated past it
					if (u < 0) u = 0;
					if (v < 0) v = 0;

					sourceX = Std.int(u / uSpan);
					sourceY = Std.int(v / vSpan);

					sourceIndex = (sourceY * imageWidth + sourceX) * 4;
					sourceIndexX = (sourceX < imageWidth - 1) ? sourceIndex + 4 : sourceIndex;
					sourceIndexY = (sourceY < imageHeight - 1) ? sourceIndex + (imageWidth * 4) : sourceIndex;
					sourceIndexXY = (sourceIndexX != sourceIndex) ? sourceIndexY + 4 : sourceIndexY;

					index = (y * newWidth + x) * 4;

					uRatio = (u - sourceX * uSpan) / uSpan;
					vRatio = (v - sourceY * vSpan) / vSpan;
					uOpposite = 1 - uRatio;
					vOpposite = 1 - vRatio;

					// Rounded, as interpolating between equal pixels can come out a hair under their value
					newData[index] = Std.int(0.5 + (data[sourceIndex] * uOpposite + data[sourceIndexX] * uRatio) * vOpposite
						+ (data[sourceIndexY] * uOpposite + data[sourceIndexXY] * uRatio) * vRatio);
					newData[index + 1] = Std.int(0.5 + (data[sourceIndex + 1] * uOpposite + data[sourceIndexX + 1] * uRatio) * vOpposite
						+ (data[sourceIndexY + 1] * uOpposite + data[sourceIndexXY + 1] * uRatio) * vRatio);
					newData[index + 2] = Std.int(0.5 + (data[sourceIndex + 2] * uOpposite + data[sourceIndexX + 2] * uRatio) * vOpposite
						+ (data[sourceIndexY + 2] * uOpposite + data[sourceIndexXY + 2] * uRatio) * vRatio);

					// Maybe it would be better to not weigh colors with an alpha of zero, but the below should help prevent black fringes caused by transparent pixels made visible

					if (data[sourceIndexX + 3] == 0 || data[sourceIndexY + 3] == 0 || data[sourceIndexXY + 3] == 0)
					{
						newData[index + 3] = 0;
					}
					else
					{
						newData[index + 3] = data[sourceIndex + 3];
					}
				}
			}
		}

		buffer.data = newBuffer.data;
		buffer.width = newWidth;
		buffer.height = newHeight;

		#if (js && html5)
		buffer.__srcImage = null;
		buffer.__srcImageData = null;
		buffer.__srcCanvas = null;
		buffer.__srcContext = null;
		#end

		image.dirty = true;
		image.version++;
	}

	public static function resizeBuffer(image:Image, newWidth:Int, newHeight:Int):Void
	{
		var buffer = image.buffer;
		var data = image.data;
		var newData = new UInt8Array(newWidth * newHeight * 4);
		var sourceIndex:Int, index:Int;

		for (y in 0...buffer.height)
		{
			for (x in 0...buffer.width)
			{
				sourceIndex = (y * buffer.width + x) * 4;
				index = (y * newWidth + x) * 4;

				newData[index] = data[sourceIndex];
				newData[index + 1] = data[sourceIndex + 1];
				newData[index + 2] = data[sourceIndex + 2];
				newData[index + 3] = data[sourceIndex + 3];
			}
		}

		buffer.data = newData;
		buffer.width = newWidth;
		buffer.height = newHeight;

		#if (js && html5)
		buffer.__srcImage = null;
		buffer.__srcImageData = null;
		buffer.__srcCanvas = null;
		buffer.__srcContext = null;
		#end

		image.dirty = true;
		image.version++;
	}

	public static function setFormat(image:Image, format:PixelFormat):Void
	{
		var data = image.buffer.data;
		if (data == null) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.setFormat(image, format);
			#else
			NativeCFFI.lime_image_data_util_set_format(image, format);
			#end
		}
		else
		#end
		{
			var index:Int;
			var length = Std.int(data.length / 4);
			var r1:Int;
			var g1:Int;
			var b1:Int;
			var a1:Int;
			var r2:Int;
			var g2:Int;
			var b2:Int;
			var a2:Int;
			var r:Int;
			var g:Int;
			var b:Int;
			var a:Int;

			switch (image.format)
			{
				case RGBA32:
					r1 = 0;
					g1 = 1;
					b1 = 2;
					a1 = 3;

				case ARGB32:
					r1 = 1;
					g1 = 2;
					b1 = 3;
					a1 = 0;

				case BGRA32:
					r1 = 2;
					g1 = 1;
					b1 = 0;
					a1 = 3;
			}

			switch (format)
			{
				case RGBA32:
					r2 = 0;
					g2 = 1;
					b2 = 2;
					a2 = 3;

				case ARGB32:
					r2 = 1;
					g2 = 2;
					b2 = 3;
					a2 = 0;

				case BGRA32:
					r2 = 2;
					g2 = 1;
					b2 = 0;
					a2 = 3;
			}

			for (i in 0...length)
			{
				index = i * 4;

				r = data[index + r1];
				g = data[index + g1];
				b = data[index + b1];
				a = data[index + a1];

				data[index + r2] = r;
				data[index + g2] = g;
				data[index + b2] = b;
				data[index + a2] = a;
			}
		}

		image.buffer.format = format;
		image.dirty = true;
		image.version++;
	}

	public static function setPixel(image:Image, x:Int, y:Int, color:Int, format:PixelFormat):Void
	{
		var pixel:RGBA;

		switch (format)
		{
			case ARGB32:
				pixel = (color : ARGB);
			case BGRA32:
				pixel = (color : BGRA);
			default:
				pixel = color;
		}

		var offset = 4 * (y + image.offsetY) * image.buffer.width + (x + image.offsetX) * 4;

		// The pixel keeps its alpha, which is read on its own: unmultiplying
		// a premultiplied pixel never changes its alpha
		pixel.a = image.buffer.data[offset + (image.buffer.format == ARGB32 ? 0 : 3)];
		pixel.writeUInt8(image.buffer.data, offset, image.buffer.format, image.buffer.premultiplied);

		image.dirty = true;
		image.version++;
	}

	public static function setPixel32(image:Image, x:Int, y:Int, color:Int, format:PixelFormat):Void
	{
		var pixel:RGBA;

		switch (format)
		{
			case ARGB32:
				pixel = (color : ARGB);
			case BGRA32:
				pixel = (color : BGRA);
			default:
				pixel = color;
		}

		if (!image.transparent) pixel.a = 0xFF;
		pixel.writeUInt8(image.buffer.data, (4 * (y + image.offsetY) * image.buffer.width + (x + image.offsetX) * 4), image.buffer.format,
			image.buffer.premultiplied);

		image.dirty = true;
		image.version++;
	}

	public static function setPixels(image:Image, rect:Rectangle, bytePointer:BytePointer, format:PixelFormat, endian:Endian):Void
	{
		if (image.buffer.data == null) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.setPixels(image, rect, bytePointer.bytes, bytePointer.offset, format, endian == BIG_ENDIAN ? 1 : 0);
			#else
			NativeCFFI.lime_image_data_util_set_pixels(image, rect, bytePointer.bytes, bytePointer.offset, format, endian == BIG_ENDIAN ? 1 : 0);
			#end
		}
		else
		#end
		{
			var data = image.buffer.data;
			var sourceFormat = image.buffer.format;
			var premultiplied = image.buffer.premultiplied;
			var dataView = new ImageDataView(image, rect);
			var row, color, pixel:RGBA;
			var transparent = image.transparent;
			var bytes = bytePointer.bytes;
			var dataPosition = bytePointer.offset;
			var littleEndian = (endian != BIG_ENDIAN);

			for (y in 0...dataView.height)
			{
				row = dataView.row(y);

				for (x in 0...dataView.width)
				{
					if (littleEndian)
					{
						color = bytes.getInt32(dataPosition); // can this be trusted on big endian systems?
					}
					else
					{
						color = bytes.get(dataPosition + 3) | (bytes.get(dataPosition + 2) << 8) | (bytes.get(dataPosition +
							1) << 16) | (bytes.get(dataPosition) << 24);
					}

					dataPosition += 4;

					switch (format)
					{
						case ARGB32:
							pixel = (color : ARGB);
						case BGRA32:
							pixel = (color : BGRA);
						default:
							pixel = color;
					}

					if (!transparent) pixel.a = 0xFF;
					pixel.writeUInt8(data, row + (x * 4), sourceFormat, premultiplied);
				}
			}
		}

		image.dirty = true;
		image.version++;
	}

	public static function threshold(image:Image, sourceImage:Image, sourceRect:Rectangle, destPoint:Vector2, operation:String, threshold:Int, color:Int,
			mask:Int, copySource:Bool, format:PixelFormat):Int
	{
		var _color:RGBA, _mask:RGBA, _threshold:RGBA;

		switch (format)
		{
			case ARGB32:
				_color = (color : ARGB);
				_mask = (mask : ARGB);
				_threshold = (threshold : ARGB);

			case BGRA32:
				_color = (color : BGRA);
				_mask = (mask : BGRA);
				_threshold = (threshold : BGRA);

			default:
				_color = color;
				_mask = mask;
				_threshold = threshold;
		}

		if (!image.transparent) _color.a = 0xFF;

		var _operation = switch (operation)
		{
			case "!=": NOT_EQUALS;
			case "==": EQUALS;
			case "<": LESS_THAN;
			case "<=": LESS_THAN_OR_EQUAL_TO;
			case ">": GREATER_THAN;
			case ">=": GREATER_THAN_OR_EQUAL_TO;
			default: -1;
		}

		if (_operation == -1) return 0;

		var srcData = sourceImage.buffer.data;
		var destData = image.buffer.data;

		if (srcData == null || destData == null) return 0;

		var hits = 0;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			hits = NativeImageDataUtil.threshold(image, sourceImage, sourceRect, destPoint, _operation, _threshold, _color, _mask, copySource);
			#else
			hits = NativeCFFI.lime_image_data_util_threshold(image, sourceImage, sourceRect, destPoint, _operation, (_threshold >> 16) & 0xFFFF,
				(_threshold) & 0xFFFF, (_color >> 16) & 0xFFFF, (_color) & 0xFFFF, (_mask >> 16) & 0xFFFF, (_mask) & 0xFFFF, copySource);
			#end
		}
		else
		#end
		{
			var srcView = new ImageDataView(sourceImage, sourceRect);
			var destView = new ImageDataView(image, new Rectangle(destPoint.x, destPoint.y, srcView.width, srcView.height));

			var srcFormat = sourceImage.buffer.format;
			var destFormat = image.buffer.format;
			var srcPremultiplied = sourceImage.buffer.premultiplied;
			var destPremultiplied = image.buffer.premultiplied;

			var srcPosition, destPosition, srcPixel:RGBA = 0, destPixel:RGBA = 0, pixelMask:UInt, test:Bool, value:Int;

			// As in Flash: (pixel & mask) compared with (threshold & mask), both as
			// ARGB numbers, in which alpha is the highest byte
			var thresholdMask:UInt = __argbOrder(_threshold & _mask);

			for (y in 0...destView.height)
			{
				srcPosition = srcView.row(y);
				destPosition = destView.row(y);

				for (x in 0...destView.width)
				{
					srcPixel.readUInt8(srcData, srcPosition, srcFormat, srcPremultiplied);

					pixelMask = __argbOrder(srcPixel & _mask);

					value = __pixelCompare(pixelMask, thresholdMask);

					test = switch (_operation)
					{
						case NOT_EQUALS: (value != 0);
						case EQUALS: (value == 0);
						case LESS_THAN: (value == -1);
						case LESS_THAN_OR_EQUAL_TO: (value == 0 || value == -1);
						case GREATER_THAN: (value == 1);
						case GREATER_THAN_OR_EQUAL_TO: (value == 0 || value == 1);
						default: false;
					}

					if (test)
					{
						_color.writeUInt8(destData, destPosition, destFormat, destPremultiplied);
						hits++;
					}
					else if (copySource)
					{
						srcPixel.writeUInt8(destData, destPosition, destFormat, destPremultiplied);
					}

					srcPosition += 4;
					destPosition += 4;
				}
			}
		}

		if (hits > 0 || copySource)
		{
			image.dirty = true;
			image.version++;
		}

		return hits;
	}

	public static function unmultiplyAlpha(image:Image):Void
	{
		var data = image.buffer.data;
		if (data == null) return;

		#if (lime_cffi && !disable_cffi && !macro)
		if (CFFI.enabled)
		{
			#if (cpp && !cppia && !lime_disable_flat_cffi)
			NativeImageDataUtil.unmultiplyAlpha(image);
			#else
			NativeCFFI.lime_image_data_util_unmultiply_alpha(image);
			#end
		}
		else
		#end
		{
			var format = image.buffer.format;
			var length = Std.int(data.length / 4);
			var pixel:RGBA = 0;

			for (i in 0...length)
			{
				pixel.readUInt8(data, i * 4, format, true);
				pixel.writeUInt8(data, i * 4, format, false);
			}
		}

		image.buffer.premultiplied = false;
		image.dirty = true;
		image.version++;
	}

	private static function __boxBlur(imgA:UInt8Array, imgB:UInt8Array, w:Int, h:Int, bx:Float, by:Float):Void
	{
		// for(i in 0...imgA.length)
		// 	imgB[i] = imgA[i];
		imgB.set(imgA);

		var bx = Std.int(bx);
		var by = Std.int(by);

		__boxBlurH(imgB, imgA, w, h, bx, 0);
		__boxBlurH(imgB, imgA, w, h, bx, 1);
		__boxBlurH(imgB, imgA, w, h, bx, 2);
		__boxBlurH(imgB, imgA, w, h, bx, 3);

		__boxBlurT(imgA, imgB, w, h, by, 0);
		__boxBlurT(imgA, imgB, w, h, by, 1);
		__boxBlurT(imgA, imgB, w, h, by, 2);
		__boxBlurT(imgA, imgB, w, h, by, 3);
	}

	private static #if cpp inline #end function __boxBlurH(imgA:UInt8Array, imgB:UInt8Array, w:Int, h:Int, r:Int, off:Int):Void
	{
		var iarr = 1 / (r + r + 1);
		var ti:Int;
		var li:Int;
		var ri:Int;
		var fv:Int;
		var lv:Int;
		var val:Int;

		for (i in 0...h)
		{
			ti = i * w;
			li = ti;
			ri = ti + r;

			fv = imgA[ti * 4 + off];
			lv = imgA[(ti + w - 1) * 4 + off];
			val = (r + 1) * fv;

			for (j in 0...r)
			{
				val += imgA[(ti + j) * 4 + off];
			}

			for (j in 0...(r + 1))
			{
				val += imgA[ri * 4 + off] - fv;
				imgB[ti * 4 + off] = Math.round(val * iarr);
				ri++;
				ti++;
			}

			for (j in (r + 1)...(w - r))
			{
				val += imgA[ri * 4 + off] - imgA[li * 4 + off];
				imgB[ti * 4 + off] = Math.round(val * iarr);
				ri++;
				li++;
				ti++;
			}

			for (j in (w - r)...w)
			{
				val += lv - imgA[li * 4 + off];
				imgB[ti * 4 + off] = Math.round(val * iarr);
				li++;
				ti++;
			}
		}
	}

	private static inline function __boxBlurT(imgA:UInt8Array, imgB:UInt8Array, w:Int, h:Int, r:Int, off:Int):Void
	{
		var iarr = 1 / (r + r + 1);
		var ws = w * 4;
		var ti:Int;
		var li:Int;
		var ri:Int;
		var fv:Int;
		var lv:Int;
		var val:Int;

		for (i in 0...w)
		{
			ti = i * 4 + off;
			li = ti;
			ri = ti + (r * ws);

			fv = imgA[ti];
			lv = imgA[ti + (ws * (h - 1))];
			val = (r + 1) * fv;

			for (j in 0...r)
			{
				val += imgA[ti + (j * ws)];
			}

			for (j in 0...(r + 1))
			{
				val += imgA[ri] - fv;
				imgB[ti] = Math.round(val * iarr);
				ri += ws;
				ti += ws;
			}

			for (j in (r + 1)...(h - r))
			{
				val += imgA[ri] - imgA[li];
				imgB[ti] = Math.round(val * iarr);
				li += ws;
				ri += ws;
				ti += ws;
			}

			for (j in (h - r)...h)
			{
				val += lv - imgA[li];
				imgB[ti] = Math.round(val * iarr);
				li += ws;
				ti += ws;
			}
		}
	}

	/**
	 * Returns: the offset for translated coordinate in the source image or -1 if the source the coordinate out of the source or destination bounds
	 * Note: destX and destY should be valid coordinates
	**/
	private static #if cpp inline #end function __calculateSourceOffset(sourceRect:Rectangle, destPoint:Vector2, destX:Int, destY:Int):Int
	{
		var sourceX:Int = destX - Std.int(destPoint.x);
		var sourceY:Int = destY - Std.int(destPoint.y);

		var offset = 0;

		if (sourceX < 0 || sourceY < 0 || sourceX >= sourceRect.width || sourceY >= sourceRect.height)
		{
			offset = -1;
		}
		else
		{
			offset = 4 * (sourceY * Std.int(sourceRect.width) + sourceX);
		}

		return offset;
	}

	private static function __getBoxesForGaussianBlur(sigma:Float, n:Int):Array<Float>
	{
		var wIdeal = Math.sqrt((12 * sigma * sigma / n) + 1); // Ideal averaging filter width
		var wl = Math.floor(wIdeal);
		if (wl % 2 == 0) wl--;
		var wu = wl + 2;

		var mIdeal = ((12 * sigma * sigma) - (n * wl * wl) - (4 * n * wl) - (3 * n)) / ((-4 * wl) - 4);
		var m = Math.round(mIdeal);
		var sizes:Array<Float> = [];

		for (i in 0...n)
		{
			sizes.push(i < m ? wl : wu);
		}

		return sizes;
	}

	private static inline function __argbOrder(rgba:Int):Int
	{
		return ((rgba & 0xFF) << 24) | ((rgba >> 8) & 0xFFFFFF);
	}

	private static inline function __pixelCompare(n1:UInt, n2:UInt):Int
	{
		var tmp1:UInt;
		var tmp2:UInt;

		tmp1 = (n1 >> 24) & 0xFF;
		tmp2 = (n2 >> 24) & 0xFF;

		if (tmp1 != tmp2)
		{
			return (tmp1 > tmp2 ? 1 : -1);
		}
		else
		{
			tmp1 = (n1 >> 16) & 0xFF;
			tmp2 = (n2 >> 16) & 0xFF;

			if (tmp1 != tmp2)
			{
				return (tmp1 > tmp2 ? 1 : -1);
			}
			else
			{
				tmp1 = (n1 >> 8) & 0xFF;
				tmp2 = (n2 >> 8) & 0xFF;

				if (tmp1 != tmp2)
				{
					return (tmp1 > tmp2 ? 1 : -1);
				}
				else
				{
					tmp1 = n1 & 0xFF;
					tmp2 = n2 & 0xFF;

					if (tmp1 != tmp2)
					{
						return (tmp1 > tmp2 ? 1 : -1);
					}
					else
					{
						return 0;
					}
				}
			}
		}
	}

	private static #if cpp inline #end function __translatePixel(imgB:UInt8Array, sourceRect:Rectangle, destRect:Rectangle, destPoint:Vector2, destX:Int,
			destY:Int, strength:Float):Void
	{
		var d = 4 * (destY * Std.int(destRect.width) + destX);
		var s = __calculateSourceOffset(sourceRect, destPoint, destX, destY);

		if (s < 0)
		{
			imgB[d] = imgB[d + 1] = imgB[d + 2] = imgB[d + 3] = 0;
		}
		else
		{
			imgB[d] = imgB[s];
			imgB[d + 1] = imgB[s + 1];
			imgB[d + 2] = imgB[s + 2];

			var a = Std.int(imgB[s + 3] * strength);
			imgB[d + 3] = a < 0 ? 0 : (a > 255 ? 255 : a);
		}
	}
}

private class ImageDataView
{
	public var x(default, null):Int;
	public var y(default, null):Int;
	public var height(default, null):Int;
	public var width(default, null):Int;

	private var byteOffset:Int;
	private var image:Image;
	private var rect:Rectangle;
	private var stride:Int;
	private var tempRect:Rectangle;

	public function new(image:Image, rect:Rectangle = null)
	{
		this.image = image;

		if (rect == null)
		{
			this.rect = image.rect;
		}
		else
		{
			if (rect.x < 0) rect.x = 0;
			if (rect.y < 0) rect.y = 0;
			if (rect.x + rect.width > image.width) rect.width = image.width - rect.x;
			if (rect.y + rect.height > image.height) rect.height = image.height - rect.y;
			if (rect.width < 0) rect.width = 0;
			if (rect.height < 0) rect.height = 0;
			this.rect = rect;
		}

		stride = image.buffer.stride;

		__update();
	}

	public function clip(x:Int, y:Int, width:Int, height:Int):Void
	{
		if (tempRect == null) tempRect = new Rectangle();
		tempRect.setTo(x, y, width, height);

		rect.intersection(tempRect, rect);
		__update();
	}

	public inline function hasRow(y:Int):Bool
	{
		return (y >= 0 && y < height);
	}

	public function offset(x:Int, y:Int):Void
	{
		if (x < 0)
		{
			rect.x += x;
			if (rect.x < 0) rect.x = 0;
		}
		else
		{
			rect.x += x;
			rect.width -= x;
		}

		if (y < 0)
		{
			rect.y += y;
			if (rect.y < 0) rect.y = 0;
		}
		else
		{
			rect.y += y;
			rect.height -= y;
		}

		__update();
	}

	public inline function row(y:Int):Int
	{
		return byteOffset + stride * y;
	}

	private function __update():Void
	{
		this.x = Math.ceil(rect.x);
		this.y = Math.ceil(rect.y);
		this.width = Math.floor(rect.width);
		this.height = Math.floor(rect.height);
		byteOffset = (stride * (this.y + image.offsetY)) + ((this.x + image.offsetX) * 4);
	}
}

@:noCompletion @:dox(hide) #if (haxe_ver >= 4.0) private enum #else @:enum private #end abstract ThresholdOperation(Int) from Int to Int
{
	var NOT_EQUALS = 0;
	var EQUALS = 1;
	var LESS_THAN = 2;
	var LESS_THAN_OR_EQUAL_TO = 3;
	var GREATER_THAN = 4;
	var GREATER_THAN_OR_EQUAL_TO = 5;
}
