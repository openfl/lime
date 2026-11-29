package graphics;

import haxe.io.Bytes;
import haxe.io.BytesBuffer;

/**
	Baseline JPEG files (ITU T.81) written by hand, so the decoding tests don't take their expectations from
	the decoder they check. Each 8x8 block holds only its DC coefficient, and every quantization step is 8,
	so each block decodes to one sample a component: the DC coefficient plus 128 (T.81 A.3.1, A.3.3), which
	is also what libjpeg's integer inverse DCT gives for a block with no AC coefficients. No component is
	subsampled, so a block covers the same 8x8 pixels in each.

	The Huffman tables are T.81's table K.3 for DC, and for AC a table with end of block as its only code.
**/
class JPEGFile
{
	// T.81 table K.3: how many DC codes there are of each length from 1 to 16 bits, for categories 0 to 11
	private static var DC_BITS = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0];

	/**
		A JPEG `width` by `height` pixels whose block (bx, by) has the sample `levels[c][by * blocksAcross(width)
		+ bx]`, 0 to 255, in component c. One component is greyscale. Three are YCbCr with the component IDs
		1, 2 and 3 that JFIF gives them, or RGB with the IDs "R", "G" and "B" when `rgb` is set. Four are CMYK,
		and `adobe` adds the Adobe APP14 marker (transform 0) that Adobe applications write with their CMYK,
		which they store inverted.
	**/
	public static function create(width:Int, height:Int, levels:Array<Array<Int>>, rgb:Bool = false, adobe:Bool = false):Bytes
	{
		var components = levels.length;
		var out = new BytesBuffer();

		marker(out, 0xD8);

		if (adobe)
		{
			// "Adobe", version 100, flags 0 and 0, transform 0
			var data = Bytes.alloc(12);
			data.fill(0, 12, 0);
			for (i in 0...5)
			{
				data.set(i, "Adobe".charCodeAt(i));
			}
			data.set(6, 100);
			segment(out, 0xEE, data);
		}

		// One quantization table, 8 at every step
		var quantization = Bytes.alloc(65);
		quantization.fill(0, 65, 8);
		quantization.set(0, 0);
		segment(out, 0xDB, quantization);

		var frame = new BytesBuffer();
		frame.addByte(8);
		writeUInt16(frame, height);
		writeUInt16(frame, width);
		frame.addByte(components);
		for (c in 0...components)
		{
			frame.addByte(componentId(c, components, rgb));
			// 1x1 sampling, quantization table 0
			frame.addByte(0x11);
			frame.addByte(0);
		}
		segment(out, 0xC0, frame.getBytes());

		var tables = new BytesBuffer();
		// DC table 0
		tables.addByte(0x00);
		for (count in DC_BITS)
		{
			tables.addByte(count);
		}
		for (category in 0...12)
		{
			tables.addByte(category);
		}
		// AC table 0: one code, 1 bit long, for end of block (run 0, size 0)
		tables.addByte(0x10);
		for (i in 0...16)
		{
			tables.addByte(i == 0 ? 1 : 0);
		}
		tables.addByte(0x00);
		segment(out, 0xC4, tables.getBytes());

		var scan = new BytesBuffer();
		scan.addByte(components);
		for (c in 0...components)
		{
			scan.addByte(componentId(c, components, rgb));
			scan.addByte(0x00);
		}
		// Spectral selection 0 to 63, no successive approximation
		scan.addByte(0);
		scan.addByte(63);
		scan.addByte(0);
		segment(out, 0xDA, scan.getBytes());

		out.add(entropyCoded(width, height, levels));
		marker(out, 0xD9);
		return out.getBytes();
	}

	public static inline function blocksAcross(width:Int):Int
	{
		return (width + 7) >> 3;
	}

	public static inline function blocksDown(height:Int):Int
	{
		return (height + 7) >> 3;
	}

	/**
		The entropy-coded segment: with one block a component in each MCU, block by block in raster order,
		each component's DC difference from its previous block (T.81 F.1.2.1), then end of block.
	**/
	private static function entropyCoded(width:Int, height:Int, levels:Array<Array<Int>>):Bytes
	{
		var dcCodes = canonicalCodes(DC_BITS);
		var writer = new BitWriter();
		var predictions = [for (c in 0...levels.length) 0];
		var blocks = blocksAcross(width) * blocksDown(height);

		for (block in 0...blocks)
		{
			for (c in 0...levels.length)
			{
				var dc = levels[c][block] - 128;
				var difference = dc - predictions[c];
				predictions[c] = dc;

				var magnitude = difference < 0 ? -difference : difference;
				var category = 0;
				while ((1 << category) <= magnitude)
				{
					category++;
				}

				writer.write(dcCodes[category].code, dcCodes[category].length);

				// A negative difference is sent as its low bits less one (T.81 F.1.2.1.1)
				if (category > 0) writer.write((difference < 0 ? difference - 1 : difference) & ((1 << category) - 1), category);

				// End of block: the AC table's only code, a single 0 bit
				writer.write(0, 1);
			}
		}

		return writer.finish();
	}

	/** Codes of each symbol in order, from the number of codes of each length (T.81 C.1, C.2) **/
	private static function canonicalCodes(bits:Array<Int>):Array<{code:Int, length:Int}>
	{
		var codes = [];
		var code = 0;

		for (length in 1...17)
		{
			for (i in 0...bits[length - 1])
			{
				codes.push({code: code, length: length});
				code++;
			}

			code <<= 1;
		}

		return codes;
	}

	private static function componentId(index:Int, components:Int, rgb:Bool):Int
	{
		return (components == 3 && rgb) ? "RGB".charCodeAt(index) : index + 1;
	}

	private static function marker(out:BytesBuffer, code:Int):Void
	{
		out.addByte(0xFF);
		out.addByte(code);
	}

	/** A marker segment: the marker, then its length, which counts itself, then its data (T.81 B.1.1.4) **/
	private static function segment(out:BytesBuffer, code:Int, data:Bytes):Void
	{
		marker(out, code);
		writeUInt16(out, data.length + 2);
		out.add(data);
	}

	private static function writeUInt16(out:BytesBuffer, value:Int):Void
	{
		out.addByte((value >> 8) & 0xFF);
		out.addByte(value & 0xFF);
	}
}

/** Bits written from the most significant, with a zero byte stuffed after each 0xFF (T.81 F.1.2.3) **/
private class BitWriter
{
	private var out:BytesBuffer;
	private var current:Int;
	private var count:Int;

	public function new()
	{
		out = new BytesBuffer();
		current = 0;
		count = 0;
	}

	public function write(value:Int, length:Int):Void
	{
		var i = length - 1;

		while (i >= 0)
		{
			current = (current << 1) | ((value >> i) & 1);
			count++;

			if (count == 8)
			{
				flush();
			}

			i--;
		}
	}

	/** The bytes written, the last one padded with 1 bits (T.81 F.1.2.3) **/
	public function finish():Bytes
	{
		while (count > 0)
		{
			write(1, 1);
		}

		return out.getBytes();
	}

	private function flush():Void
	{
		out.addByte(current);
		if (current == 0xFF) out.addByte(0x00);
		current = 0;
		count = 0;
	}
}
