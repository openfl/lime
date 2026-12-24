package lime.text.harfbuzz;

#if (!lime_doc_gen || lime_harfbuzz)
import lime._internal.backend.native.NativeCFFI;

@:access(lime._internal.backend.native.NativeCFFI)
class HB
{
	/**
		Shapes the buffer's text with the font, applying `features` over it,
		where a feature with no tag is left out.
	**/
	public static function shape(font:HBFont, buffer:HBBuffer, features:Array<HBFeature> = null):Void
	{
		#if (lime_cffi && lime_harfbuzz && !macro)
		// HBFTFont is null for a Font without data
		if (font == null || buffer == null) return;
		NativeCFFI.lime_hb_shape(font, buffer, __featureValues(features));
		#end
	}

	/**
		The features as four ints each, the tag, value, start and end, which the
		native bindings make HarfBuzz's feature records from. They read an
		Array<HBFeature> as doubles and gave those to HarfBuzz as features, so a
		non-empty array crashed (#2598).
	**/
	@:noCompletion private static function __featureValues(features:Array<HBFeature>):#if hl hl.NativeArray<Int> #else Array<Int> #end
	{
		var values = [];

		if (features != null)
		{
			for (feature in features)
			{
				if (feature == null || feature.tag == null || feature.tag == "") continue;

				// As hb_tag_from_string: four characters, padded with spaces
				var tag = 0;
				for (i in 0...4)
				{
					var code = i < feature.tag.length ? StringTools.fastCodeAt(feature.tag, i) & 0xFF : " ".code;
					tag = (tag << 8) | code;
				}

				values.push(tag);
				values.push(feature.value);
				values.push(feature.start);
				values.push(feature.end);
			}
		}

		#if hl
		var native = new hl.NativeArray<Int>(values.length);
		for (i in 0...values.length)
			native[i] = values[i];
		return native;
		#else
		return values;
		#end
	}
}
#end
