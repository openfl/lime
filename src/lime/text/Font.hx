package lime.text;

import haxe.io.Bytes;
import lime._internal.backend.native.NativeCFFI;
import lime.app.Future;
import lime.app.Promise;
import lime.graphics.Image;
import lime.graphics.ImageBuffer;
import lime.math.Vector2;
import lime.net.HTTPRequest;
import lime.system.CFFI;
import lime.system.System;
import lime.utils.Assets;
import lime.utils.Log;
import lime.utils.UInt8Array;
#if (js && html5)
import js.html.CanvasElement;
import js.html.CanvasRenderingContext2D;
import js.html.SpanElement;
import js.Browser;
#end
#if (lime_cffi && !macro)
import haxe.io.Path;
#end

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
#if (!display && !flash && !nodejs && !macro)
@:autoBuild(lime._internal.macros.AssetsMacro.embedFont())
#end
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.text.Glyph)
class Font
{
	// GlyphImage in project/include/text/Font.h: five 32-bit fields then the
	// pixels, padded to 4 bytes, with 4 bytes for each pixel
	@:noCompletion private static inline var GLYPH_IMAGE_DATA = 20;
	@:noCompletion private static inline var GLYPH_IMAGE_SIZE = 24;

	/**
	 * The ascender value of the font.
	 */
	public var ascender:Int;

	/**
	 * The descender value of the font.
	 */
	public var descender:Int;

	/**
	 * The height of the font.
	 */
	public var height:Int;

	/**
	 * The name of the font.
	 */
	public var name(default, null):String;

	/**
	 * The number of glyphs in the font.
	 */
	public var numGlyphs:Int;

	public var src:Dynamic;

	/** Sets an OpenType variable-font axis. Unsupported axes/fonts return false.
	 * Clone/reload a font before changing an axis when other renderers share its source.
	 */
	public function setVariation(tag:String, coordinate:Float):Bool {
		if (tag == null || tag.length != 4 || !Math.isFinite(coordinate)) return false;
		for (i in 0...4) if (tag.charCodeAt(i) < 32 || tag.charCodeAt(i) > 126) return false;
		#if (lime_cffi && !macro)
		if (src == null) return false;
		var changed = NativeCFFI.lime_font_set_variation(src, tag, coordinate);
		if (changed) {
			isBold = NativeCFFI.lime_font_is_bold(src);
			isItalic = NativeCFFI.lime_font_is_italic(src);
		}
		return changed;
		#else
		return false;
		#end
	}

	/**
	 * The underline position of the font.
	 */
	public var underlinePosition:Int;

	/**
	 * The underline thickness of the font.
	 */
	public var underlineThickness:Int;

	/**
	 * The underline position of the font.
	 */
	public var strikethroughPosition:Int;

	/**
	 * The underline thickness of the font.
	 */
	public var strikethroughThickness:Int;

	/**
	 * The units per EM of the font.
	 */
	public var unitsPerEM:Int;

	/**
	 * Whether the font style is bold.
	 */
	public var isBold:Bool;

	/**
	 * Whether the font style is italic.
	 */
	public var isItalic:Bool;

	/**
		May be used enable stem darkening when rendering this font. Stem
		darkening is designed to increase legibility of a font. If a font's stem
		is measured to be narrower than the specified minimum threshold, it will
		be "darkened" by making it a bit bolder.

		This property enables affects the font rendering engine on native
		targets only. On other targets, enabling stem darkening has no effect.

		@see `Font.stemDarkeningParameters`
	**/
	public var stemDarkening(default, set):Bool;

	private function set_stemDarkening(enable:Bool):Bool
	{
		if (stemDarkening == enable) {
			return stemDarkening;
		}
		stemDarkening = enable;
		#if (lime_cffi && !macro)
		// A font with no data yet takes the setting when it loads
		if (src != null) NativeCFFI.lime_font_set_stem_darkening(src, enable);
		#end
		return stemDarkening;
	}

	/**
		Configure the stem darkening parameters, which is an array of exactly
		eight integers, consisting of four pairs of x and y values. The x value
		is the stem width, and the y value is the darkening amount. The units of
		each value is 1/1000th of a pixel (so 0.5 pixel would be passed as a
		value of `500`).

		All values must be positive. Each stem width (x) value must be larger
		than the previous stem width value. Each darkening amount (y) value must
		be smaller than the previous darkening amount value.

		For complete details, see the
		[FreeType darkening-parameters documentation](https://freetype.org/freetype2/docs/reference/ft2-properties.html#darkening-parameters).

		@see `Font.stemDarkening`
	**/
	public var stemDarkeningParameters(default, set):Array<Int>;

	private function set_stemDarkeningParameters(params:Array<Int>):Array<Int>
	{
		if (params == null || params.length != 8)
		{
			throw "Darkening parameters length must be exactly 8";
		}
		if (stemDarkeningParameters == params)
		{
			return stemDarkeningParameters;
		}
		stemDarkeningParameters = params;
		__setStemDarkeningParameters();
		return stemDarkeningParameters;
	}

	@:noCompletion private function __setStemDarkeningParameters():Void
	{
		#if (lime_cffi && !macro)
		if (src == null || stemDarkeningParameters == null) return;
		#if hl
		var params = new hl.NativeArray<Int>(stemDarkeningParameters.length);
		for (i in 0...stemDarkeningParameters.length)
			params[i] = stemDarkeningParameters[i];
		#else
		var params = stemDarkeningParameters;
		#end
		NativeCFFI.lime_font_set_stem_darkening_parameters(src, params);
		#end
	}

	@:noCompletion private var __fontID:String;
	@:noCompletion private var __fontPath:String;
	#if lime_cffi
	@:noCompletion private var __fontPathWithoutDirectory:String;
	#end
	@:noCompletion private var __init:Bool;

	/**
	 * Creates a new instance of a Font object.
	 *
	 * @param name Optional name of the font.
	 */
	public function new(name:String = null)
	{
		if (name != null)
		{
			this.name = name;
		}

		if (!__init)
		{
			#if js if (ascender == untyped #if haxe4 js.Syntax.code #else __js__ #end ("undefined")) #end ascender = 0;
			#if js
			if (descender == untyped #if haxe4 js.Syntax.code #else __js__ #end ("undefined"))
			#end
			descender = 0;
			#if js
			if (height == untyped #if haxe4 js.Syntax.code #else __js__ #end ("undefined"))
			#end
			height = 0;
			#if js
			if (numGlyphs == untyped #if haxe4 js.Syntax.code #else __js__ #end ("undefined"))
			#end
			numGlyphs = 0;
			#if js
			if (underlinePosition == untyped #if haxe4 js.Syntax.code #else __js__ #end ("undefined"))
			#end
			underlinePosition = 0;
			#if js
			if (underlineThickness == untyped #if haxe4 js.Syntax.code #else __js__ #end ("undefined"))
			#end
			underlineThickness = 0;
			#if js
			if (unitsPerEM == untyped #if haxe4 js.Syntax.code #else __js__ #end ("undefined"))
			#end
			unitsPerEM = 0;

			if (__fontID != null)
			{
				if (Assets.isLocal(__fontID))
				{
					__fromBytes(Assets.getBytes(__fontID));
				}
			}
			else if (__fontPath != null)
			{
				__fromFile(__fontPath);
			}
		}
	}

	/**
	 * Decomposes the font into outline data, with the glyph outlines auto-hinted.
	 *
	 * @return An instance of `NativeFontData` that contains decomposed font outline information.
	 */
	public function decompose():NativeFontData
	{
		return __decompose(true);
	}

	/**
	 * Decomposes the font into outline data, keeping the glyph outlines unhinted, as
	 * the font draws them.
	 *
	 * @return An instance of `NativeFontData` that contains decomposed font outline information.
	 */
	public function decomposeUnhinted():NativeFontData
	{
		return __decompose(false);
	}

	@:noCompletion private function __decompose(forceAutoHint:Bool):NativeFontData
	{
		#if (lime_cffi && !macro)
		if (src == null) throw "Uninitialized font handle.";
		var data:Dynamic = forceAutoHint ? NativeCFFI.lime_font_outline_decompose(src,
			1024 * 20) : NativeCFFI.lime_font_outline_decompose_no_hint(src, 1024 * 20);
		#if hl
		if (data != null)
		{
			data.family_name = data.family_name != null ? @:privateAccess String.fromUTF8(data.family_name) : null;
			// Null for a font with no style name, which String.fromUTF8 can't take (#2596)
			data.style_name = data.style_name != null ? @:privateAccess String.fromUTF8(data.style_name) : null;
		}
		#end
		return data;
		#else
		return null;
		#end
	}

	/**
	 * Creates a Font instance from byte data.
	 *
	 * @param bytes The byte data containing the font.
	 * @return A `Font` instance.
	 */
	public static function fromBytes(bytes:Bytes):Font
	{
		if (bytes == null) return null;

		var font = new Font();
		font.__fromBytes(bytes);

		#if (lime_cffi && !macro)
		return (font.src != null) ? font : null;
		#else
		return font;
		#end
	}

	/**
	 * Creates a Font instance from a file path.
	 *
	 * @param path The file path of the font.
	 * @return A `Font` instance.
	 */
	public static function fromFile(path:String):Font
	{
		if (path == null) return null;

		var font = new Font();
		font.__fromFile(path);

		#if (lime_cffi && !macro)
		return (font.src != null) ? font : null;
		#else
		return font;
		#end
	}

	/**
	 * Loads a Font from byte data asynchronously.
	 *
	 * @param bytes The byte data containing the font.
	 * @return A `Future` containing a `Font` instance.
	 */
	public static function loadFromBytes(bytes:Bytes):Future<Font>
	{
		return Future.withValue(fromBytes(bytes));
	}

	/**
	 * Loads a Font from a file path asynchronously.
	 *
	 * @param path The file path of the font.
	 * @return A `Future` containing a `Font` instance.
	 */
	public static function loadFromFile(path:String):Future<Font>
	{
		var request = new HTTPRequest<Font>();
		return request.load(path).then(function(font)
		{
			if (font != null)
			{
				return Future.withValue(font);
			}
			else
			{
				return cast Future.withError("");
			}
		});
	}

	/**
	 * Loads a Font by its name asynchronously.
	 *
	 * @param path The name of the font.
	 * @return A `Future` containing a `Font` instance.
	 */
	public static function loadFromName(path:String):Future<Font>
	{
		#if (js && html5)
		var font = new Font();
		return font.__loadFromName(path);
		#else
		return cast Future.withError("");
		#end
	}

	/**
	 * Retrieves a glyph from the font by a character.
	 *
	 * @param character The character whose glyph to retrieve.
	 * @return A `Glyph` instance representing the glyph of the character.
	 */
	public function getGlyph(character:String):Glyph
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_font_get_glyph_index(src, character);
		#else
		return -1;
		#end
	}

	/**
	 * Retrieves an array of glyphs for a set of characters.
	 *
	 * @param characters The string containing characters to retrieve glyphs for.
	 * @return An array of `Glyph` instances representing the glyphs of the characters.
	 */
	public function getGlyphs(characters:String = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#$%^`'\"/\\&*()[]{}<>|:;_-+=?,. "):Array<Glyph>
	{
		#if (lime_cffi && !macro)
		#if hl
		return [
			for (index in NativeCFFI.lime_font_get_glyph_indices(src, characters)) new Glyph(index)
		];
		#else
		return NativeCFFI.lime_font_get_glyph_indices(src, characters);
		#end
		#else
		return null;
		#end
	}

	/**
	 * Retrieves metrics for a given glyph.
	 *
	 * @param glyph The glyph whose metrics to retrieve.
	 * @return A `GlyphMetrics` instance containing the metrics of the glyph.
	 */
	public function getGlyphMetrics(glyph:Glyph):GlyphMetrics
	{
		#if (lime_cffi && !macro)
		var value:Dynamic = NativeCFFI.lime_font_get_glyph_metrics(src, glyph);
		var metrics = new GlyphMetrics();

		metrics.advance = new Vector2(value.horizontalAdvance, value.verticalAdvance);
		metrics.height = value.height;
		metrics.horizontalBearing = new Vector2(value.horizontalBearingX, value.horizontalBearingY);
		metrics.verticalBearing = new Vector2(value.verticalBearingX, value.verticalBearingY);

		return metrics;
		#else
		return null;
		#end
	}

	/**
	 * Renders a specific glyph to an image, at 96 DPI. `renderGlyphWithLoadFlags()`
	 * renders at another DPI.
	 *
	 * @param glyph The glyph to render.
	 * @param fontSize The size to render the glyph at.
	 * @return An `Image` instance representing the rendered glyph.
	 */
	public function renderGlyph(glyph:Glyph, fontSize:Int):Image
	{
		return renderGlyphWithLoadFlags(glyph, fontSize, 96);
	}

	/**
	 * Renders a specific glyph to an image using explicit FreeType load flags.
	 *
	 * @param glyph The glyph to render.
	 * @param fontSize The size to render the glyph at.
	 * @param dpi The DPI used to size the glyph before rasterization.
	 * @param loadFlags Additional FreeType load flags to apply when rasterizing.
	 * @param subpixelX A horizontal shift of the outline before rasterizing, in pixels (0 to 1): for
	 *   drawing a glyph at a whole pixel while showing where it falls between pixels. The image's
	 *   origin stays at the whole pixel. Without `loadFlags`, a shifted glyph is rendered as
	 *   `renderGlyph()` renders it.
	 * @return An `Image` instance representing the rendered glyph.
	 */
	public function renderGlyphWithLoadFlags(glyph:Glyph, fontSize:Int, dpi:Int = 96, ?loadFlags:Int, subpixelX:Float = 0.0):Image
	{
		#if (lime_cffi && !macro)
		__setSize(fontSize, dpi);

		// Allocate an estimated buffer size - adjust if necessary
		var bytes:Bytes = Bytes.alloc(0); // Allocate some reasonable initial size

		// Call native function to render glyph and get byte data
		var subpixelX64:Int = Math.round(subpixelX * 64);
		bytes = subpixelX64 != 0 ? NativeCFFI.lime_font_render_glyph_with_offset(src, glyph, loadFlags == null ? -1 : loadFlags, subpixelX64, bytes)
			: loadFlags == null ? NativeCFFI.lime_font_render_glyph(src, glyph, bytes)
			: NativeCFFI.lime_font_render_glyph_with_flags(src, glyph, loadFlags, bytes);

		if (bytes != null && bytes.length > 0)
		{
			var dataPosition = 0;

			// Extract glyph information from the byte array
			var index:Int = bytes.getInt32(dataPosition);
			dataPosition += 4;

			var width:Int = bytes.getInt32(dataPosition);
			dataPosition += 4;

			var height:Int = bytes.getInt32(dataPosition);
			dataPosition += 4;

			var x:Int = bytes.getInt32(dataPosition);
			dataPosition += 4;

			var y:Int = bytes.getInt32(dataPosition);
			dataPosition += 4;

			// Check if width and height are valid before proceeding
			if (width <= 0 || height <= 0)
			{
				return null;
			}

			// Extract pixel data from the byte array, accounting for 32-bit RGBA data
			var pitch = width * 4; // 32-bit color data

			// Create a new Bytes array to store the extracted bitmap data without padding
			var dataBytes = Bytes.alloc(width * height * 4);

			// Extract row by row to handle RGBA data
			for (i in 0...height)
			{
				dataBytes.blit(i * width * 4, bytes, dataPosition + (i * pitch), width * 4);
			}

			// Create ImageBuffer and Image from the extracted data
			var buffer = new ImageBuffer(new UInt8Array(dataBytes), width, height, 32);
			var image = new Image(buffer, 0, 0, width, height);
			image.x = x;
			image.y = y;

			return image;
		}
		#end

		return null;
	}

	/**
	 * Renders a set of glyphs to images.
	 *
	 * @param glyphs The glyphs to render.
	 * @param fontSize The size to render the glyphs at.
	 * @return A `Map` containing glyphs mapped to their corresponding images.
	 */
	public function renderGlyphs(glyphs:Array<Glyph>, fontSize:Int):Map<Glyph, Image>
	{
		#if (lime_cffi && !macro)
		var uniqueGlyphs = new Map<Int, Bool>();

		for (glyph in glyphs)
		{
			uniqueGlyphs.set(glyph, true);
		}

		var glyphList = [];

		for (key in uniqueGlyphs.keys())
		{
			glyphList.push(key);
		}

		#if hl
		var _glyphList = new hl.NativeArray<Glyph>(glyphList.length);

		for (i in 0...glyphList.length)
		{
			_glyphList[i] = glyphList[i];
		}

		var glyphList = _glyphList;
		#end

		__setSize(fontSize, 96);

		var bytes = Bytes.alloc(0);
		bytes = NativeCFFI.lime_font_render_glyphs(src, glyphList, bytes);

		if (bytes != null && bytes.length > 0)
		{
			var bytesPosition = 0;
			var count = bytes.getInt32(bytesPosition);
			bytesPosition += 4;

			var bufferWidth = 128;
			var bufferHeight = 128;
			var offsetX = 0;
			var offsetY = 0;
			var maxRows = 0;

			var width:Int;
			var height:Int;
			var i = 0;

			while (i < count)
			{
				var recordPosition = bytesPosition;
				width = bytes.getInt32(recordPosition + 4);
				height = bytes.getInt32(recordPosition + 8);
				bytesPosition = recordPosition + GLYPH_IMAGE_SIZE + width * height * 4;

				// A glyph wider than the atlas widens it, as a row running out of height makes it taller, where it was
				// written across the atlas' rows and past its end (#2591)
				if (width > bufferWidth)
				{
					while (width > bufferWidth)
					{
						bufferWidth *= 2;
					}

					offsetX = 0;
					offsetY = 0;
					maxRows = 0;
					bytesPosition = 4;
					i = 0;
					continue;
				}

				if (offsetX + width > bufferWidth)
				{
					offsetY += maxRows + 1;
					offsetX = 0;
					maxRows = 0;
				}

				if (offsetY + height > bufferHeight)
				{
					if (bufferWidth < bufferHeight)
					{
						bufferWidth *= 2;
					}
					else
					{
						bufferHeight *= 2;
					}

					offsetX = 0;
					offsetY = 0;
					maxRows = 0;

					// TODO: make this better

					bytesPosition = 4;
					i = 0;
					continue;
				}

				offsetX += width + 1;

				if (height > maxRows)
				{
					maxRows = height;
				}

				i++;
			}

			var map = new Map<Int, Image>();
			var buffer = new ImageBuffer(null, bufferWidth, bufferHeight, 8);
			var dataPosition = 0;
			var data = Bytes.alloc(bufferWidth * bufferHeight);

			bytesPosition = 4;
			offsetX = 0;
			offsetY = 0;
			maxRows = 0;

			var index:Int;
			var x:Int;
			var y:Int;
			var image:Image;

			for (i in 0...count)
			{
				var recordPosition = bytesPosition;
				index = bytes.getInt32(recordPosition);
				width = bytes.getInt32(recordPosition + 4);
				height = bytes.getInt32(recordPosition + 8);
				x = bytes.getInt32(recordPosition + 12);
				y = bytes.getInt32(recordPosition + 16);
				var pixelPosition = recordPosition + GLYPH_IMAGE_DATA;

				if (offsetX + width > bufferWidth)
				{
					offsetY += maxRows + 1;
					offsetX = 0;
					maxRows = 0;
				}

				// Glyphs come as white with their coverage in alpha, which the atlas keeps
				for (row in 0...height)
				{
					dataPosition = ((row + offsetY) * bufferWidth) + offsetX;

					for (column in 0...width)
					{
						data.set(dataPosition + column, bytes.get(pixelPosition + (row * width + column) * 4 + 3));
					}
				}

				bytesPosition = recordPosition + GLYPH_IMAGE_SIZE + width * height * 4;

				image = new Image(buffer, offsetX, offsetY, width, height);
				image.x = x;
				image.y = y;

				map.set(index, image);

				offsetX += width + 1;

				if (height > maxRows)
				{
					maxRows = height;
				}
			}

			#if js
			buffer.data = data.byteView;
			#else
			buffer.data = new UInt8Array(data);
			#end

			return map;
		}
		#end

		return null;
	}

	@:noCompletion private function __copyFrom(other:Font):Void
	{
		if (other != null)
		{
			ascender = other.ascender;
			descender = other.descender;
			height = other.height;
			name = other.name;
			numGlyphs = other.numGlyphs;
			src = other.src;
			underlinePosition = other.underlinePosition;
			underlineThickness = other.underlineThickness;
			unitsPerEM = other.unitsPerEM;
			isBold = other.isBold;
			isItalic = other.isItalic;

			__fontID = other.__fontID;
			__fontPath = other.__fontPath;

			#if lime_cffi
			__fontPathWithoutDirectory = other.__fontPathWithoutDirectory;
			#end

			__init = true;
		}
	}

	@:noCompletion private function __fromBytes(bytes:Bytes):Void
	{
		__fontPath = null;

		#if (lime_cffi && !macro)
		__fontPathWithoutDirectory = null;

		src = NativeCFFI.lime_font_load_bytes(bytes);

		__initializeSource();
		#end
	}

	@:noCompletion private function __fromFile(path:String):Void
	{
		__fontPath = path;

		#if (lime_cffi && !macro)
		__fontPathWithoutDirectory = Path.withoutDirectory(__fontPath);

		src = NativeCFFI.lime_font_load_file(__fontPath);

		__initializeSource();
		#end
	}

	@:noCompletion private function __initializeSource():Void
	{
		#if (lime_cffi && !macro)
		if (src != null)
		{
			if (name == null)
			{
				name = CFFI.stringValue(cast NativeCFFI.lime_font_get_family_name(src));
			}

			ascender = NativeCFFI.lime_font_get_ascender(src);
			descender = NativeCFFI.lime_font_get_descender(src);
			height = NativeCFFI.lime_font_get_height(src);
			numGlyphs = NativeCFFI.lime_font_get_num_glyphs(src);
			underlinePosition = NativeCFFI.lime_font_get_underline_position(src);
			underlineThickness = NativeCFFI.lime_font_get_underline_thickness(src);
			strikethroughPosition = NativeCFFI.lime_font_get_strikethrough_position(src);
			strikethroughThickness = NativeCFFI.lime_font_get_strikethrough_thickness(src);
			unitsPerEM = NativeCFFI.lime_font_get_units_per_em(src);
			isBold = NativeCFFI.lime_font_is_bold(src);
			isItalic = NativeCFFI.lime_font_is_italic(src);

			if (stemDarkening) NativeCFFI.lime_font_set_stem_darkening(src, true);
			__setStemDarkeningParameters();
		}
		#end

		__init = true;
	}

	@:noCompletion private function __loadFromName(name:String):Future<Font>
	{
		var promise = new Promise<Font>();

		#if (js && html5)
		this.name = name;

		// The CSS Font Loading API, which Safari has had since version 10. Without it, the font is
		// taken as loaded once text in it measures differently from the fallback fonts.
		if (untyped (Browser.document).fonts && untyped (Browser.document).fonts.load)
		{
			untyped (Browser.document).fonts.load("1em '" + name + "'").then(function(_)
			{
				promise.complete(this);
			}, function(_)
			{
				Log.warn("Could not load web font \"" + name + "\"");
				promise.complete(this);
			});
		}
		else
		{
			var node1 = __measureFontNode("'" + name + "', sans-serif");
			var node2 = __measureFontNode("'" + name + "', serif");

			var width1 = node1.offsetWidth;
			var width2 = node2.offsetWidth;

			var interval = -1;
			var timeout = 3000;
			var intervalLength = 50;
			var intervalCount = 0;
			var loaded:Bool;
			var timeExpired:Bool;

			var checkFont = function()
			{
				intervalCount++;

				loaded = (node1.offsetWidth != width1 || node2.offsetWidth != width2);
				timeExpired = (intervalCount * intervalLength >= timeout);

				if (loaded || timeExpired)
				{
					Browser.window.clearInterval(interval);
					node1.parentNode.removeChild(node1);
					node2.parentNode.removeChild(node2);
					node1 = null;
					node2 = null;

					if (timeExpired)
					{
						Log.warn("Could not load web font \"" + name + "\"");
					}

					promise.complete(this);
				}
			}

			interval = Browser.window.setInterval(checkFont, intervalLength);
		}
		#else
		promise.error("");
		#end

		return promise.future;
	}

	#if (js && html5)
	private static function __measureFontNode(fontFamily:String):SpanElement
	{
		var node:SpanElement = cast Browser.document.createElement("span");
		node.setAttribute("aria-hidden", "true");
		var text = Browser.document.createTextNode("BESbswy");
		node.appendChild(text);
		var style = node.style;
		style.display = "block";
		style.position = "absolute";
		style.top = "-9999px";
		style.left = "-9999px";
		style.fontSize = "300px";
		style.width = "auto";
		style.height = "auto";
		style.lineHeight = "normal";
		style.margin = "0";
		style.padding = "0";
		style.fontVariant = "normal";
		style.whiteSpace = "nowrap";
		style.fontFamily = fontFamily;
		Browser.document.body.appendChild(node);
		return node;
	}
	#end

	@:noCompletion private function __setSize(size:Int, dpi:Int = 72):Void
	{
		#if (lime_cffi && !macro)
		NativeCFFI.lime_font_set_size(src, size, dpi);
		#end
	}
}

/**
 * Represents decomposed font data, containing kerning information, glyphs, and other properties.
 */
typedef NativeFontData =
{
	var has_kerning:Bool;
	var is_fixed_width:Bool;
	var has_glyph_names:Bool;
	var is_italic:Bool;
	var is_bold:Bool;
	var num_glyphs:Int;
	var family_name:String;
	var style_name:String;
	var em_size:Int;
	var ascend:Int;
	var descend:Int;
	var height:Int;
	var glyphs:Array<NativeGlyphData>;
	var kerning:Array<NativeKerningData>;
}

/**
 * Represents data for an individual glyph, including dimensions and control points.
 */
typedef NativeGlyphData =
{
	var char_code:Int;
	var advance:Int;
	var min_x:Int;
	var max_x:Int;
	var min_y:Int;
	var max_y:Int;
	var points:Array<Int>;
}

/**
 * Represents kerning information between two glyphs.
 */
typedef NativeKerningData =
{
	var left_glyph:Int;
	var right_glyph:Int;
	var x:Int;
	var y:Int;
}
