#include <text/Font.h>
#include <graphics/ImageBuffer.h>
#include <system/System.h>

#include <algorithm>
#include <cstdio>
#include <list>
#include <map>
#include <vector>

#ifdef LIME_FREETYPE
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_BITMAP_H
#include FT_SFNT_NAMES_H
#include FT_TRUETYPE_IDS_H
#include FT_TRUETYPE_TABLES_H
#include FT_GLYPH_H
#include FT_OUTLINE_H
#include FT_MODULE_H
#include FT_MULTIPLE_MASTERS_H
#endif

#ifdef GetGlyphIndices
#undef GetGlyphIndices
#endif


// from http://stackoverflow.com/questions/2948308/how-do-i-read-utf-8-characters-via-a-pointer
#define IS_IN_RANGE(c, f, l) (((c) >= (f)) && ((c) <= (l)))


unsigned long readNextChar (const char*& p)
{
	 // TODO: since UTF-8 is a variable-length
	 // encoding, you should pass in the input
	 // buffer's actual byte length so that you
	 // can determine if a malformed UTF-8
	 // sequence would exceed the end of the buffer...

	 const unsigned char* ptr = (const unsigned char*) p;
	 unsigned char c1, c2;
	 unsigned long uc = 0;
	 int seqlen;

	 c1 = ptr[0];

	 if ((c1 & 0x80) == 0) {

		  uc = (unsigned long) (c1 & 0x7F);
		  seqlen = 1;

	 } else if ((c1 & 0xE0) == 0xC0) {

		  uc = (unsigned long) (c1 & 0x1F);
		  seqlen = 2;

	 } else if ((c1 & 0xF0) == 0xE0) {

		  uc = (unsigned long) (c1 & 0x0F);
		  seqlen = 3;

	 } else if ((c1 & 0xF8) == 0xF0) {

		  uc = (unsigned long) (c1 & 0x07);
		  seqlen = 4;

	 } else {

		  // malformed data, do something !!!
		  return (unsigned long) -1;

	 }

	 for (int i = 1; i < seqlen; ++i) {

		  c1 = ptr[i];

		  if ((c1 & 0xC0) != 0x80) {

				// malformed data, do something !!!
				return (unsigned long) -1;

		  }

	 }

	 switch (seqlen) {
		  case 2:
				c1 = ptr[0];

				if (!IS_IN_RANGE(c1, 0xC2, 0xDF)) {

					 // malformed data, do something !!!
					 return (unsigned long) -1;

				}

				break;
		  case 3:
				c1 = ptr[0];
				c2 = ptr[1];

				// E0 needs A0-BF (no overlong forms), ED needs 80-9F (no surrogates)
				if (((c1 == 0xE0) && !IS_IN_RANGE(c2, 0xA0, 0xBF)) ||
					 ((c1 == 0xED) && !IS_IN_RANGE(c2, 0x80, 0x9F))) {

					 // malformed data, do something !!!
					 return (unsigned long) -1;

				}

				break;
		  case 4:
				c1 = ptr[0];
				c2 = ptr[1];

				// F0 needs 90-BF (no overlong forms), F4 needs 80-8F (nothing past U+10FFFF)
				if (((c1 == 0xF0) && !IS_IN_RANGE(c2, 0x90, 0xBF)) ||
					 ((c1 == 0xF4) && !IS_IN_RANGE(c2, 0x80, 0x8F)) ||
					 (c1 > 0xF4)) {

					 // malformed data, do something !!!
					 return (unsigned long) -1;

				}

				break;
	 }

	 for (int i = 1; i < seqlen; ++i) {

		  uc = ((uc << 6) | (unsigned long)(ptr[i] & 0x3F));

	 }

	 p += seqlen;
	 return uc;
}


namespace {


	enum {

		PT_MOVE = 1,
		PT_LINE = 2,
		PT_CURVE = 3,
		PT_CUBIC = 4

	};


	struct point {

		int x, y;
		unsigned char type;

		point () { }
		point (int x, int y, unsigned char type) : x (x), y (y), type (type) { }

	};


	struct glyph {

		FT_ULong char_code;
		FT_Vector advance;
		FT_Glyph_Metrics metrics;
		int index, x, y;
		std::vector<int> pts;

		glyph () : x (0), y (0) { }

	};


	struct kerning {

		int l_glyph, r_glyph;
		int x, y;

		kerning () { }
		kerning (int l, int r, int x, int y) : l_glyph (l), r_glyph (r), x (x), y (y) { }

	};


	// The left and right glyphs of each pair in the sfnt kern subtables FreeType
	// reads kerning from, read the way tt_face_load_kern reads them: version 0
	// subtables of format 0 for horizontal kerning, at most 32, with broken
	// lengths and counts cut to the table. False where the face isn't sfnt.
	static bool GetKerningPairs (FT_Face face, std::vector<std::pair<FT_UInt, FT_UInt> >& pairs) {

		if (!FT_IS_SFNT (face)) return false;

		FT_ULong tableSize = 0;

		if (FT_Load_Sfnt_Table (face, FT_MAKE_TAG ('k', 'e', 'r', 'n'), 0, NULL, &tableSize) != 0 || tableSize < 4) {

			// No kern table, so FreeType has no pairs either
			return true;

		}

		std::vector<FT_Byte> table (tableSize);

		if (FT_Load_Sfnt_Table (face, FT_MAKE_TAG ('k', 'e', 'r', 'n'), 0, &table[0], &tableSize) != 0) {

			return false;

		}

		const FT_Byte* p = &table[0];
		const FT_Byte* limit = p + tableSize;
		FT_UInt numTables = (p[2] << 8) | p[3];
		p += 4;

		if (numTables > 32) numTables = 32;

		for (FT_UInt n = 0; n < numTables; n++) {

			if (p + 6 > limit) break;

			const FT_Byte* next = p;
			FT_UInt length = (p[2] << 8) | p[3];
			FT_UInt coverage = (p[4] << 8) | p[5];
			p += 6;

			if (length <= 6 + 8) break;

			next += length;
			if (next > limit) next = limit;

			if ((coverage >> 8) == 0 && (coverage & 3U) == 0x0001 && p + 8 <= next) {

				FT_UInt numPairs = (p[0] << 8) | p[1];
				p += 8;

				if ((next - p) < 6 * (int)numPairs) numPairs = (FT_UInt)((next - p) / 6);

				for (FT_UInt i = 0; i < numPairs; i++, p += 6) {

					pairs.push_back (std::make_pair ((FT_UInt)((p[0] << 8) | p[1]), (FT_UInt)((p[2] << 8) | p[3])));

				}

			}

			p = next;

		}

		return true;

	}


	struct kerning_order_predicate {

		bool operator () (const kerning& a, const kerning& b) const {

			return a.l_glyph != b.l_glyph ? a.l_glyph < b.l_glyph : a.r_glyph < b.r_glyph;

		}

	};


	struct glyph_sort_predicate {

		bool operator () (const glyph* g1, const glyph* g2) const {

			return g1->char_code < g2->char_code;

		}

	};


	typedef const FT_Vector *FVecPtr;


	int outline_move_to (FVecPtr to, void *user) {

		glyph *g = static_cast<glyph*> (user);

		g->pts.push_back (PT_MOVE);
		g->pts.push_back (to->x);
		g->pts.push_back (to->y);

		g->x = to->x;
		g->y = to->y;

		return 0;

	}


	int outline_line_to (FVecPtr to, void *user) {

		glyph *g = static_cast<glyph*> (user);

		g->pts.push_back (PT_LINE);
		g->pts.push_back (to->x - g->x);
		g->pts.push_back (to->y - g->y);

		g->x = to->x;
		g->y = to->y;

		return 0;

	}


	int outline_conic_to (FVecPtr ctl, FVecPtr to, void *user) {

		glyph *g = static_cast<glyph*> (user);

		g->pts.push_back (PT_CURVE);
		g->pts.push_back (ctl->x - g->x);
		g->pts.push_back (ctl->y - g->y);
		g->pts.push_back (to->x - ctl->x);
		g->pts.push_back (to->y - ctl->y);

		g->x = to->x;
		g->y = to->y;

		return 0;

	}


	int outline_cubic_to (FVecPtr control1, FVecPtr control2, FVecPtr to, void *user) {

		glyph *g = static_cast<glyph*> (user);

		g->pts.push_back (PT_CUBIC);
		g->pts.push_back (control1->x - g->x);
		g->pts.push_back (control1->y - g->y);
		g->pts.push_back (control2->x - control1->x);
		g->pts.push_back (control2->y - control1->y);
		g->pts.push_back (to->x - control2->x);
		g->pts.push_back (to->y - control2->y);

		g->x = to->x;
		g->y = to->y;

		return 0;

	}


}


namespace lime {


	// In ExternalInterface.cpp
	vbyte* hl_wstring_to_utf8_bytes (const std::wstring& val);

	static int id_buffer;
	static int id_charCode;
	static int id_codepoint;
	static int id_height;
	static int id_index;
	static int id_horizontalAdvance;
	static int id_horizontalBearingX;
	static int id_horizontalBearingY;
	static int id_image;
	static int id_offset;
	static int id_offsetX;
	static int id_offsetY;
	static int id_size;
	static int id_verticalAdvance;
	static int id_verticalBearingX;
	static int id_verticalBearingY;
	static int id_width;
	static int id_x;
	static int id_y;
	static bool init = false;


	static void initialize () {

		if (!init) {

			id_width = val_id ("width");
			id_height = val_id ("height");
			id_x = val_id ("x");
			id_y = val_id ("y");
			id_offset = val_id ("offset");
			id_size = val_id ("size");
			id_codepoint = val_id ("codepoint");

			id_buffer = val_id ("buffer");
			id_charCode = val_id ("charCode");
			id_horizontalAdvance = val_id ("horizontalAdvance");
			id_horizontalBearingX = val_id ("horizontalBearingX");
			id_horizontalBearingY = val_id ("horizontalBearingY");
			id_image = val_id ("image");
			id_index = val_id ("index");
			id_offsetX = val_id ("offsetX");
			id_offsetY = val_id ("offsetY");
			id_verticalAdvance = val_id ("verticalAdvance");
			id_verticalBearingX = val_id ("verticalBearingX");
			id_verticalBearingY = val_id ("verticalBearingY");

			init = true;

		}

	}


	Font::Font (Resource *resource, int faceIndex) {

		this->library = 0;
		this->face = 0;
		this->faceMemory = 0;
		this->mReferences = 1;

		if (resource) {

			int error;
			FT_Library library;

			error = FT_Init_FreeType (&library);

			if (error) {

				printf ("Could not initialize FreeType\n");

			} else {

				FT_Face face;
				FILE_HANDLE *file = NULL;
				unsigned char *faceMemory = NULL;

				if (resource->path) {

					file = lime::fopen (resource->path, "rb");

					if (!file) {

						FT_Done_FreeType (library);
						return;

					}

					#ifndef HX_WINDOWS
					if (file->isFile ()) {

						error = FT_New_Face (library, resource->path, faceIndex, &face);

					} else
					#endif
					{

						// On Windows, FreeType opens a path with fopen, which reads it in the ANSI
						// code page: a UTF-8 path with other characters, such as a user name in the
						// path, does not open. lime::fopen converts it, so read the font through it.

						Bytes data;
						data.ReadFile (resource->path);
						faceMemory = (unsigned char*)malloc (data.length);
						memcpy (faceMemory, data.b, data.length);

						lime::fclose (file);
						file = 0;

						error = FT_New_Memory_Face (library, faceMemory, data.length, faceIndex, &face);

					}

				} else {

					faceMemory = (unsigned char*)malloc (resource->data->length);
					memcpy (faceMemory, resource->data->b, resource->data->length);
					error = FT_New_Memory_Face (library, faceMemory, resource->data->length, faceIndex, &face);

				}

				if (file) {

					lime::fclose (file);
					file = 0;

				}

				if (!error) {

					this->library = library;
					this->face = face;
					this->faceMemory = faceMemory;

					/* Set charmap
					 *
					 * FT_Select_Charmap prefers a full Unicode map (UCS-4: 3-10, 0-4, 0-6) over a
					 * BMP-only one (UCS-2: 3-1, 0-3), so characters beyond U+FFFF such as emoji
					 * resolve. Fonts without a Unicode map keep the charmap FreeType chose on load.
					 */
					FT_Select_Charmap ((FT_Face)face, FT_ENCODING_UNICODE);

				} else {

					FT_Done_FreeType (library);
					free (faceMemory);

				}

			}

		}

	}


	Font::~Font () {

		if (library) {

			FT_Done_FreeType ((FT_Library)library);
			library = 0;
			face = 0;

		}

		free (faceMemory);
		faceMemory = 0;

	}


	void Font::Retain () {

		mReferences++;

	}


	void Font::Release () {

		if (--mReferences == 0) {

			delete this;

		}

	}


	void* Font::Decompose (bool useCFFIValue, int em, bool forceAutoHint) {

		int result, i, j;

		FT_Set_Char_Size ((FT_Face)face, em, em, 72, 72);
		FT_Set_Transform ((FT_Face)face, 0, NULL);

		std::vector<glyph*> glyphs;

		FT_Outline_Funcs ofn =
		{
			outline_move_to,
			outline_line_to,
			outline_conic_to,
			outline_cubic_to,
			0, // shift
			0  // delta
		};

		// Import every character in face
		FT_ULong char_code;
		FT_UInt glyph_index;

		char_code = FT_Get_First_Char ((FT_Face)face, &glyph_index);

		int loadFlags = FT_LOAD_NO_BITMAP | FT_LOAD_DEFAULT;
		if (forceAutoHint) {
			loadFlags |= FT_LOAD_FORCE_AUTOHINT;
		} else {
			loadFlags |= FT_LOAD_NO_HINTING;
		}

		while (glyph_index != 0) {

			if (FT_Load_Glyph ((FT_Face)face, glyph_index, loadFlags) == 0) {

				glyph *g = new glyph;
				result = FT_Outline_Decompose (&((FT_Face)face)->glyph->outline, &ofn, g);

				if (result == 0) {

					g->index = glyph_index;
					g->char_code = char_code;
					g->metrics = ((FT_Face)face)->glyph->metrics;
					glyphs.push_back (g);

				} else {

					delete g;

				}

			}

			char_code = FT_Get_Next_Char ((FT_Face)face, char_code, &glyph_index);

		}

		// Ascending sort by character codes
		std::sort (glyphs.begin (), glyphs.end (), glyph_sort_predicate ());

		std::vector<kerning>  kern;
		std::vector<std::pair<FT_UInt, FT_UInt> > kerningPairs;

		if (FT_HAS_KERNING (((FT_Face)face)) && GetKerningPairs ((FT_Face)face, kerningPairs)) {

			// Only the pairs the kern table lists can have a value, so FreeType
			// is asked about those, for each character that maps to their glyphs
			std::map<FT_UInt, std::vector<int> > positions;
			int n = glyphs.size ();
			FT_Vector v;

			for (i = 0; i < n; i++) {

				positions[glyphs[i]->index].push_back (i);

			}

			std::sort (kerningPairs.begin (), kerningPairs.end ());
			kerningPairs.erase (std::unique (kerningPairs.begin (), kerningPairs.end ()), kerningPairs.end ());

			for (size_t k = 0; k < kerningPairs.size (); k++) {

				std::map<FT_UInt, std::vector<int> >::iterator left = positions.find (kerningPairs[k].first);
				std::map<FT_UInt, std::vector<int> >::iterator right = positions.find (kerningPairs[k].second);

				if (left == positions.end () || right == positions.end ()) continue;

				FT_Get_Kerning ((FT_Face)face, kerningPairs[k].first, kerningPairs[k].second, FT_KERNING_DEFAULT, &v);

				if (v.x == 0 && v.y == 0) continue;

				for (size_t a = 0; a < left->second.size (); a++) {

					for (size_t b = 0; b < right->second.size (); b++) {

						kern.push_back (kerning (left->second[a], right->second[b], v.x, v.y));

					}

				}

			}

			// In the order the loop over every pair gave
			std::sort (kern.begin (), kern.end (), kerning_order_predicate ());

		} else if (FT_HAS_KERNING (((FT_Face)face))) {

			int n = glyphs.size ();
			FT_Vector v;

			for (i = 0; i < n; i++) {

				int  l_glyph = glyphs[i]->index;

				for (j = 0; j < n; j++) {

					int r_glyph = glyphs[j]->index;

					FT_Get_Kerning ((FT_Face)face, l_glyph, r_glyph, FT_KERNING_DEFAULT, &v);

					if (v.x != 0 || v.y != 0) {

						kern.push_back (kerning (i, j, v.x, v.y));

					}

				}

			}

		}

		int num_glyphs = glyphs.size ();

		wchar_t* family_name = GetFamilyName ();

		#ifdef LIME_FREETYPE_SWF_METRICS

		// this should more closely match how [Embed] works in AS3 when
		// embedding a font in a SWF

		int calculatedAscender = 0;
		int calculatedDescender = 0;
		int calculatedHeight = 0;

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		if (os2 && os2->version != 0xFFFFU) {

			calculatedAscender = (FT_Short)os2->usWinAscent;
			calculatedDescender = -(FT_Short)os2->usWinDescent;
			calculatedHeight = calculatedAscender - calculatedDescender;

		} else if (hhea) {

			calculatedAscender = hhea->Ascender;
			calculatedDescender = hhea->Descender;
			calculatedHeight = calculatedAscender - calculatedDescender + hhea->Line_Gap;

		} else {

			// should never happen, but let's have a fallback to be safe
			calculatedAscender = ((FT_Face)face)->ascender;
			calculatedDescender = ((FT_Face)face)->descender;
			calculatedHeight = ((FT_Face)face)->height;

		}

		#elif defined(LIME_FREETYPE_LEGACY_METRICS)

		// this is FreeType's font metrics algorithm from 2.9.1
		// it behaves more like SWF than the new algorithm

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		int calculatedAscender = 0;
		int calculatedDescender = 0;
		int calculatedHeight = 0;

		if (hhea) {

			calculatedAscender = hhea->Ascender;
			calculatedDescender = hhea->Descender;
			calculatedHeight = calculatedAscender - calculatedDescender + hhea->Line_Gap;

		}

        if (!( calculatedAscender || calculatedDescender ))
        {
			if (os2 && os2->version != 0xFFFFU)
			{
				if (os2->sTypoAscender || os2->sTypoDescender)
				{

					calculatedAscender = os2->sTypoAscender;
					calculatedDescender = os2->sTypoDescender;
					calculatedHeight = calculatedAscender - calculatedDescender + os2->sTypoLineGap;

				}
				else
				{

					calculatedAscender = (FT_Short)os2->usWinAscent;
					calculatedDescender = -(FT_Short)os2->usWinDescent;
					calculatedHeight = calculatedAscender - calculatedDescender;

				}
			}
        }

		if (!calculatedAscender || !calculatedDescender) {

			calculatedAscender = ((FT_Face)face)->ascender;
			calculatedDescender = ((FT_Face)face)->descender;
			calculatedHeight = ((FT_Face)face)->height;

		}

		#else

		int calculatedAscender = ((FT_Face)face)->ascender;
		int calculatedDescender = ((FT_Face)face)->descender;
		int calculatedHeight = ((FT_Face)face)->height;

		#endif

		if (useCFFIValue) {

			value ret = alloc_empty_object ();
			alloc_field (ret, val_id ("has_kerning"), alloc_bool (FT_HAS_KERNING (((FT_Face)face))));
			alloc_field (ret, val_id ("is_fixed_width"), alloc_bool (FT_IS_FIXED_WIDTH (((FT_Face)face))));
			alloc_field (ret, val_id ("has_glyph_names"), alloc_bool (FT_HAS_GLYPH_NAMES (((FT_Face)face))));
			alloc_field (ret, val_id ("is_italic"), alloc_bool (((FT_Face)face)->style_flags & FT_STYLE_FLAG_ITALIC));
			alloc_field (ret, val_id ("is_bold"), alloc_bool (((FT_Face)face)->style_flags & FT_STYLE_FLAG_BOLD));
			alloc_field (ret, val_id ("num_glyphs"), alloc_int (num_glyphs));
			alloc_field (ret, val_id ("family_name"), family_name == NULL ? alloc_null () : alloc_wstring (family_name));
			// Null where the font has none, which alloc_string can't take (#2596)
			alloc_field (ret, val_id ("style_name"), ((FT_Face)face)->style_name == NULL ? alloc_null () : alloc_string (((FT_Face)face)->style_name));
			alloc_field (ret, val_id ("em_size"), alloc_int (((FT_Face)face)->units_per_EM));
			alloc_field (ret, val_id ("ascend"), alloc_int (calculatedAscender));
			alloc_field (ret, val_id ("descend"), alloc_int (calculatedDescender));
			alloc_field (ret, val_id ("height"), alloc_int (calculatedHeight));

			free (family_name);

			// 'glyphs' field
			value neko_glyphs = alloc_array (num_glyphs);
			for (i = 0; i < glyphs.size (); i++) {

				glyph *g = glyphs[i];
				int num_points = g->pts.size ();

				value points = alloc_array (num_points);

				for (j = 0; j < num_points; j++) {

					val_array_set_i (points, j, alloc_int (g->pts[j]));

				}

				value item = alloc_empty_object ();
				val_array_set_i (neko_glyphs, i, item);
				alloc_field (item, val_id ("char_code"), alloc_int (g->char_code));
				alloc_field (item, val_id ("advance"), alloc_int (g->metrics.horiAdvance));
				alloc_field (item, val_id ("min_x"), alloc_int (g->metrics.horiBearingX));
				alloc_field (item, val_id ("max_x"), alloc_int (g->metrics.horiBearingX + g->metrics.width));
				alloc_field (item, val_id ("min_y"), alloc_int (g->metrics.horiBearingY - g->metrics.height));
				alloc_field (item, val_id ("max_y"), alloc_int (g->metrics.horiBearingY));
				alloc_field (item, val_id ("points"), points);

				delete g;

			}

			alloc_field (ret, val_id ("glyphs"), neko_glyphs);

			// 'kerning' field
			if (FT_HAS_KERNING (((FT_Face)face))) {

				value neko_kerning = alloc_array (kern.size ());

				for (i = 0; i < kern.size(); i++) {

					kerning *k = &kern[i];

					value item = alloc_empty_object();
					val_array_set_i (neko_kerning,i,item);
					alloc_field (item, val_id ("left_glyph"), alloc_int (k->l_glyph));
					alloc_field (item, val_id ("right_glyph"), alloc_int (k->r_glyph));
					alloc_field (item, val_id ("x"), alloc_int (k->x));
					alloc_field (item, val_id ("y"), alloc_int (k->y));

				}

				alloc_field (ret, val_id ("kerning"), neko_kerning);

			} else {

				alloc_field (ret, val_id ("kerning"), alloc_null ());

			}

			return ret;

		} else {

			vdynamic* ret = (vdynamic*)hl_alloc_dynobj ();
			hl_dyn_seti (ret, hl_hash_utf8 ("has_kerning"), &hlt_bool, FT_HAS_KERNING (((FT_Face)face)));
			hl_dyn_seti (ret, hl_hash_utf8 ("is_fixed_width"), &hlt_bool, FT_IS_FIXED_WIDTH (((FT_Face)face)));
			hl_dyn_seti (ret, hl_hash_utf8 ("has_glyph_names"), &hlt_bool, FT_HAS_GLYPH_NAMES (((FT_Face)face)));
			hl_dyn_seti (ret, hl_hash_utf8 ("is_italic"), &hlt_bool, ((FT_Face)face)->style_flags & FT_STYLE_FLAG_ITALIC);
			hl_dyn_seti (ret, hl_hash_utf8 ("is_bold"), &hlt_bool, ((FT_Face)face)->style_flags & FT_STYLE_FLAG_BOLD);
			hl_dyn_seti (ret, hl_hash_utf8 ("num_glyphs"), &hlt_i32, num_glyphs);

			// UTF-8, as lime_font_get_family_name gives it, in memory the collector owns
			vbyte* _family_name = NULL;

			if (family_name != NULL) {

				_family_name = hl_wstring_to_utf8_bytes (family_name);
				free (family_name);

			}

			const char* _style_name = ((FT_Face)face)->style_name;
			vbyte* style_name = _style_name ? hl_copy_bytes ((const vbyte*)_style_name, strlen (_style_name) + 1) : NULL;

			hl_dyn_setp (ret, hl_hash_utf8 ("family_name"), &hlt_bytes, _family_name);
			hl_dyn_setp (ret, hl_hash_utf8 ("style_name"), &hlt_bytes, style_name);
			hl_dyn_seti (ret, hl_hash_utf8 ("em_size"), &hlt_i32, ((FT_Face)face)->units_per_EM);
			hl_dyn_seti (ret, hl_hash_utf8 ("ascend"), &hlt_i32, calculatedAscender);
			hl_dyn_seti (ret, hl_hash_utf8 ("descend"), &hlt_i32, calculatedDescender);
			hl_dyn_seti (ret, hl_hash_utf8 ("height"), &hlt_i32, calculatedHeight);

			// 'glyphs' field
			hl_varray* _glyphs = (hl_varray*)hl_alloc_array (&hlt_dynobj, num_glyphs);
			vdynamic** _glyphsData = hl_aptr (_glyphs, vdynamic*);

			for (i = 0; i < glyphs.size (); i++) {

				glyph *g = glyphs[i];
				int num_points = g->pts.size ();

				hl_varray* points = (hl_varray*)hl_alloc_array (&hlt_i32, num_points);
				int* pointsData = hl_aptr (points, int);

				for (j = 0; j < num_points; j++) {

					*pointsData++ = g->pts[j];

				}

				vdynamic* item = (vdynamic*)hl_alloc_dynobj ();
				*_glyphsData++ = item;
				hl_dyn_seti (item, hl_hash_utf8 ("char_code"), &hlt_i32, g->char_code);
				hl_dyn_seti (item, hl_hash_utf8 ("advance"), &hlt_i32, g->metrics.horiAdvance);
				hl_dyn_seti (item, hl_hash_utf8 ("min_x"), &hlt_i32, g->metrics.horiBearingX);
				hl_dyn_seti (item, hl_hash_utf8 ("max_x"), &hlt_i32, g->metrics.horiBearingX + g->metrics.width);
				hl_dyn_seti (item, hl_hash_utf8 ("min_y"), &hlt_i32, g->metrics.horiBearingY - g->metrics.height);
				hl_dyn_seti (item, hl_hash_utf8 ("max_y"), &hlt_i32, g->metrics.horiBearingY);
				hl_dyn_setp (item, hl_hash_utf8 ("points"), &hlt_array, points);

				delete g;

			}

			hl_dyn_setp (ret, hl_hash_utf8 ("glyphs"), &hlt_array, _glyphs);

			// 'kerning' field
			if (FT_HAS_KERNING (((FT_Face)face))) {

				hl_varray* _kerning = (hl_varray*)hl_alloc_array (&hlt_dynobj, kern.size ());
				vdynamic** _kerningData = hl_aptr (_kerning, vdynamic*);

				for (i = 0; i < kern.size(); i++) {

					kerning *k = &kern[i];

					vdynamic* item = (vdynamic*)hl_alloc_dynobj ();
					*_kerningData++ = item;
					hl_dyn_seti (item, hl_hash_utf8 ("left_glyph"), &hlt_i32, k->l_glyph);
					hl_dyn_seti (item, hl_hash_utf8 ("right_glyph"), &hlt_i32, k->r_glyph);
					hl_dyn_seti (item, hl_hash_utf8 ("x"), &hlt_i32, k->x);
					hl_dyn_seti (item, hl_hash_utf8 ("y"), &hlt_i32, k->y);

				}

				hl_dyn_setp (ret, hl_hash_utf8 ("kerning"), &hlt_array, _kerning);

			} else {

				hl_dyn_setp (ret, hl_hash_utf8 ("kerning"), &hlt_array, 0);

			}

			return ret;

		}

	}


	int Font::GetAscender () {

		#ifdef LIME_FREETYPE_SWF_METRICS

		// this should more closely match how [Embed] works in AS3 when
		// embedding a font in a SWF

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		if (os2 && os2->version != 0xFFFFU) {

			return (FT_Short)os2->usWinAscent;

		} else if (hhea) {

			return hhea->Ascender;

		}

		// should never happen, but let's have a fallback to be safe
		return ((FT_Face)face)->ascender;

		#elif defined(LIME_FREETYPE_LEGACY_METRICS)

		// this is FreeType's font metrics algorithm from 2.9.1
		// it behaves more like SWF than the new algorithm

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		int calculatedAscender = 0;
		int calculatedDescender = 0;

		if (hhea) {

			calculatedAscender = hhea->Ascender;
			calculatedDescender = hhea->Descender;
		}

        if (!( calculatedAscender || calculatedDescender ))
        {
			if (os2 && os2->version != 0xFFFFU)
			{
				if (os2->sTypoAscender || os2->sTypoDescender)
				{

					calculatedAscender = os2->sTypoAscender;
					calculatedDescender = os2->sTypoDescender;

				}
				else
				{

					calculatedAscender = (FT_Short)os2->usWinAscent;
					calculatedDescender = -(FT_Short)os2->usWinDescent;

				}
			}
        }

		if (!calculatedAscender || !calculatedDescender) {

			calculatedAscender = ((FT_Face)face)->ascender;
			calculatedDescender = ((FT_Face)face)->descender;

		}

		return calculatedAscender;

		#else

		return ((FT_Face)face)->ascender;

		#endif

	}


	int Font::GetDescender () {

		#ifdef LIME_FREETYPE_SWF_METRICS

		// this should more closely match how [Embed] works in AS3 when
		// embedding a font in a SWF

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		if (os2 && os2->version != 0xFFFFU) {

			return -(FT_Short)os2->usWinDescent;

		}
		else if (hhea) {

			return hhea->Descender;

		}

		// should never happen, but let's have a fallback to be safe
		return ((FT_Face)face)->descender;

		#elif defined(LIME_FREETYPE_LEGACY_METRICS)

		// this is FreeType's font metrics algorithm from 2.9.1
		// it behaves more like SWF than the new algorithm

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		int calculatedAscender = 0;
		int calculatedDescender = 0;

		if (hhea) {

			calculatedAscender = hhea->Ascender;
			calculatedDescender = hhea->Descender;

		}

        if (!( calculatedAscender || calculatedDescender ))
        {
			if (os2 && os2->version != 0xFFFFU)
			{
				if (os2->sTypoAscender || os2->sTypoDescender)
				{

					calculatedAscender = os2->sTypoAscender;
					calculatedDescender = os2->sTypoDescender;

				}
				else
				{

					calculatedAscender = (FT_Short)os2->usWinAscent;
					calculatedDescender = -(FT_Short)os2->usWinDescent;

				}
			}
        }

		if (!calculatedAscender || !calculatedDescender) {

			calculatedAscender = ((FT_Face)face)->ascender;
			calculatedDescender = ((FT_Face)face)->descender;

		}

		return calculatedDescender;

		#else

		return ((FT_Face)face)->descender;

		#endif

	}


	wchar_t *Font::GetFamilyName () {

		#ifdef LIME_FREETYPE

		wchar_t *family_name = NULL;
		FT_SfntName sfnt_name;
		FT_UInt num_sfnt_names, sfnt_name_index;
		int len, i;

		if (FT_IS_SFNT (((FT_Face)face))) {

			num_sfnt_names = FT_Get_Sfnt_Name_Count ((FT_Face)face);
			sfnt_name_index = 0;

			while (sfnt_name_index < num_sfnt_names) {

				if (!FT_Get_Sfnt_Name ((FT_Face)face, sfnt_name_index++, (FT_SfntName *)&sfnt_name) && sfnt_name.name_id == TT_NAME_ID_FULL_NAME) {

					if (sfnt_name.platform_id == TT_PLATFORM_MACINTOSH) {

						// The string isn't terminated, and mbstowcs stops part way at
						// a byte the locale doesn't know, so each byte is copied
						len = sfnt_name.string_len;
						family_name = (wchar_t*)malloc ((len + 1) * sizeof (wchar_t));

						for (i = 0; i < len; i++) {

							family_name[i] = (wchar_t)sfnt_name.string[i];

						}

						family_name[len] = L'\0';
						return family_name;

					} else if ((sfnt_name.platform_id == TT_PLATFORM_MICROSOFT) && (sfnt_name.encoding_id == TT_MS_ID_UNICODE_CS)) {

						len = sfnt_name.string_len / 2;
						family_name = (wchar_t*)malloc ((len + 1) * sizeof (wchar_t));

						for (i = 0; i < len; i++) {

							family_name[i] = ((wchar_t)sfnt_name.string[i * 2 + 1]) | (((wchar_t)sfnt_name.string[i * 2]) << 8);

						}

						family_name[len] = L'\0';
						return family_name;

					}

				}

			}

		}

		// No full name, as in fonts that aren't SFNT, such as BDF and Type 1
		const char* freetype_name = ((FT_Face)face)->family_name;

		if (freetype_name) {

			len = strlen (freetype_name);
			family_name = (wchar_t*)malloc ((len + 1) * sizeof (wchar_t));

			for (i = 0; i < len; i++) {

				family_name[i] = (wchar_t)(unsigned char)freetype_name[i];

			}

			family_name[len] = L'\0';
			return family_name;

		}

		#endif

		return NULL;

	}


	int Font::GetGlyphIndex (const char* character) {

		long charCode = readNextChar (character);

		return FT_Get_Char_Index ((FT_Face)face, charCode);

	}


	void* Font::GetGlyphIndices (bool useCFFIValue, const char* characters) {

		if (useCFFIValue) {

			value indices = alloc_array (0);
			unsigned long character;
			int index;

			while (*characters != 0) {

				character = readNextChar (characters);

				if (character == -1)
					break;

				index = FT_Get_Char_Index ((FT_Face)face, character);
				val_array_push (indices, alloc_int (index));

			}

			return indices;

		} else {

			unsigned long character;
			int index;
			int count = 0;
			const char* characters_start = characters;

			while (*characters != 0) {

				character = readNextChar (characters);

				if (character == -1)
					break;

				count++;

			}

			hl_varray* indices = (hl_varray*)hl_alloc_array (&hlt_i32, count);
			int* indicesData = hl_aptr (indices, int);
			characters = characters_start;

			while (*characters != 0) {

				character = readNextChar (characters);

				if (character == -1)
					break;

				*indicesData++ = FT_Get_Char_Index ((FT_Face)face, character);

			}

			return indices;

		}

	}


	void* Font::GetGlyphMetrics (bool useCFFIValue, int index) {

		if (useCFFIValue) {

			initialize ();

			if (FT_Load_Glyph ((FT_Face)face, index, FT_LOAD_NO_BITMAP | FT_LOAD_FORCE_AUTOHINT | FT_LOAD_DEFAULT) == 0) {

				value metrics = alloc_empty_object ();

				alloc_field (metrics, id_height, alloc_int (((FT_Face)face)->glyph->metrics.height));
				alloc_field (metrics, id_horizontalBearingX, alloc_int (((FT_Face)face)->glyph->metrics.horiBearingX));
				alloc_field (metrics, id_horizontalBearingY, alloc_int (((FT_Face)face)->glyph->metrics.horiBearingY));
				alloc_field (metrics, id_horizontalAdvance, alloc_int (((FT_Face)face)->glyph->metrics.horiAdvance));
				alloc_field (metrics, id_verticalBearingX, alloc_int (((FT_Face)face)->glyph->metrics.vertBearingX));
				alloc_field (metrics, id_verticalBearingY, alloc_int (((FT_Face)face)->glyph->metrics.vertBearingY));
				alloc_field (metrics, id_verticalAdvance, alloc_int (((FT_Face)face)->glyph->metrics.vertAdvance));

				return metrics;

			}

			return alloc_null ();

		} else {

			if (FT_Load_Glyph ((FT_Face)face, index, FT_LOAD_NO_BITMAP | FT_LOAD_FORCE_AUTOHINT | FT_LOAD_DEFAULT) == 0) {

				const int id_height = hl_hash_utf8 ("height");
				const int id_horizontalBearingX = hl_hash_utf8 ("horizontalBearingX");
				const int id_horizontalBearingY = hl_hash_utf8 ("horizontalBearingY");
				const int id_horizontalAdvance = hl_hash_utf8 ("horizontalAdvance");
				const int id_verticalBearingX = hl_hash_utf8 ("verticalBearingX");
				const int id_verticalBearingY = hl_hash_utf8 ("verticalBearingY");
				const int id_verticalAdvance = hl_hash_utf8 ("verticalAdvance");

				vdynamic* metrics = (vdynamic*)hl_alloc_dynobj ();

				hl_dyn_seti (metrics, id_height, &hlt_i32, ((FT_Face)face)->glyph->metrics.height);
				hl_dyn_seti (metrics, id_horizontalBearingX, &hlt_i32, ((FT_Face)face)->glyph->metrics.horiBearingX);
				hl_dyn_seti (metrics, id_horizontalBearingY, &hlt_i32, ((FT_Face)face)->glyph->metrics.horiBearingY);
				hl_dyn_seti (metrics, id_horizontalAdvance, &hlt_i32, ((FT_Face)face)->glyph->metrics.horiAdvance);
				hl_dyn_seti (metrics, id_verticalBearingX, &hlt_i32, ((FT_Face)face)->glyph->metrics.vertBearingX);
				hl_dyn_seti (metrics, id_verticalBearingY, &hlt_i32, ((FT_Face)face)->glyph->metrics.vertBearingY);
				hl_dyn_seti (metrics, id_verticalAdvance, &hlt_i32, ((FT_Face)face)->glyph->metrics.vertAdvance);

				return metrics;

			}

			return 0;

		}

	}


	int Font::GetHeight () {

		#ifdef LIME_FREETYPE_SWF_METRICS

		// this should more closely match how [Embed] works in AS3 when
		// embedding a font in a SWF

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		if (os2 && os2->version != 0xFFFFU) {

			int calculatedAscender = (FT_Short)os2->usWinAscent;
			int calculatedDescender = -(FT_Short)os2->usWinDescent;
			return calculatedAscender - calculatedDescender;

		} else if (hhea) {

			int calculatedAscender = hhea->Ascender;
			int calculatedDescender = hhea->Descender;
			return calculatedAscender - calculatedDescender + hhea->Line_Gap;

		}

		// should never happen, but let's have a fallback to be safe
		return ((FT_Face)face)->height;

		#elif defined(LIME_FREETYPE_LEGACY_METRICS)

		// this is FreeType's font metrics algorithm from 2.9.1
		// it behaves more like SWF than the new algorithm

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);
		TT_HoriHeader* hhea = (TT_HoriHeader*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_hhea);

		int calculatedAscender = 0;
		int calculatedDescender = 0;
		int calculatedHeight = 0;

		if (hhea) {

			calculatedAscender = hhea->Ascender;
			calculatedDescender = hhea->Descender;
			calculatedHeight = calculatedAscender - calculatedDescender + hhea->Line_Gap;

		}

        if (!( calculatedAscender || calculatedDescender ))
        {
			if (os2 && os2->version != 0xFFFFU)
			{
				if (os2->sTypoAscender || os2->sTypoDescender)
				{

					calculatedAscender = os2->sTypoAscender;
					calculatedDescender = os2->sTypoDescender;
					calculatedHeight = calculatedAscender - calculatedDescender + os2->sTypoLineGap;

				}
				else
				{

					calculatedAscender = (FT_Short)os2->usWinAscent;
					calculatedDescender = -(FT_Short)os2->usWinDescent;
					calculatedHeight = calculatedAscender - calculatedDescender;

				}
			}
        }

        if (!calculatedHeight) {

			calculatedHeight = ((FT_Face)face)->height;

		}

		return calculatedHeight;

		#else

		return ((FT_Face)face)->height;

		#endif

	}


	int Font::GetNumGlyphs () {

		return ((FT_Face)face)->num_glyphs;

	}


	int Font::GetUnderlinePosition () {

		return ((FT_Face)face)->underline_position;

	}


	int Font::GetUnderlineThickness () {

		return ((FT_Face)face)->underline_thickness;

	}


	int Font::GetStrikethroughPosition () {

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);

		if (os2 && os2->version != 0xFFFFU)
		{

			return os2->yStrikeoutPosition;

		}

		return 0;
	}


	int Font::GetStrikethroughThickness () {

		TT_OS2* os2 = (TT_OS2*)FT_Get_Sfnt_Table(((FT_Face)face), ft_sfnt_os2);


		if (os2 && os2->version != 0xFFFFU)
		{

			return os2->yStrikeoutSize;

		}

		return 0;
	}


	int Font::GetUnitsPerEM () {

		return ((FT_Face)face)->units_per_EM;

	}


	bool Font::IsBold () {

		return ((FT_Face)face)->style_flags & FT_STYLE_FLAG_BOLD;

	}


	bool Font::IsItalic () {

		return ((FT_Face)face)->style_flags & FT_STYLE_FLAG_ITALIC;

	}


	// subpixelX (1/64 pixel) shifts the outline before rasterizing, so a glyph drawn at a whole
	// pixel shows where it falls between pixels; bitmap_left stays the whole-pixel origin
	static int LoadGlyphShifted(void* face, int index, int loadFlags, int subpixelX)
	{
		if (subpixelX != 0)
		{
			FT_Vector delta;
			delta.x = subpixelX;
			delta.y = 0;
			FT_Set_Transform((FT_Face)face, NULL, &delta);
		}

		int loaded = FT_Load_Glyph((FT_Face)face, index, loadFlags);

		if (subpixelX != 0)
		{
			FT_Set_Transform((FT_Face)face, NULL, NULL);
		}

		return loaded;
	}


	int Font::RenderGlyph(int index, Bytes *bytes, int offset, int subpixelX)
	{
		if (LoadGlyphShifted(face, index, FT_LOAD_FORCE_AUTOHINT | FT_LOAD_DEFAULT, subpixelX) == 0)
		{
			if (FT_Render_Glyph(((FT_Face)face)->glyph, FT_RENDER_MODE_LCD) == 0)
			{
				FT_Bitmap bitmap = ((FT_Face)face)->glyph->bitmap;

				// An outline is rendered as LCD, three bytes a pixel. A font's
				// embedded bitmap, which FreeType loads instead where the font has
				// one at this size, is left as it is: 1-bit, 8-bit grey or BGRA.
				int height = bitmap.rows;
				int width;
				int pitch = bitmap.pitch;

				switch (bitmap.pixel_mode)
				{
					case FT_PIXEL_MODE_LCD:
						width = bitmap.width / 3;
						break;

					case FT_PIXEL_MODE_MONO:
					case FT_PIXEL_MODE_GRAY:
					case FT_PIXEL_MODE_BGRA:
						width = bitmap.width;
						break;

					default:
						return 0;
				}

				if (width == 0 || height == 0)
					return 0;

				//We calculate the size needed for the glyph image, including metadata and 24-bit RGB color data
				uint32_t size = sizeof(GlyphImage) + (width * height * 4);

				if (bytes->length < size + offset)
				{
					bytes->Resize(size + offset);
				}

				GlyphImage *data = (GlyphImage *)(bytes->b + offset);

				//We should initialize the GlyphImage struct here with zero to avoid uninitialized values
				memset(data, 0, sizeof(GlyphImage));

				data->index = index;
				data->width = width;
				data->height = height;
				data->x = ((FT_Face)face)->glyph->bitmap_left;
				data->y = ((FT_Face)face)->glyph->bitmap_top;

				unsigned char *position = &data->data;

				//Copy the bitmap data row by row, as RGBA, the alpha of LCD pixels being the mean of their three components
				for (int i = 0; i < height; i++)
				{
					// A negative pitch has the bottom row first
					const unsigned char *row = pitch >= 0 ? bitmap.buffer + i * pitch : bitmap.buffer + (height - 1 - i) * -pitch;

					for (int j = 0; j < width; j++)
					{
						unsigned char r, g, b, a;

						switch (bitmap.pixel_mode)
						{
							case FT_PIXEL_MODE_LCD:
								r = row[j * 3 + 0];
								g = row[j * 3 + 1];
								b = row[j * 3 + 2];
								a = (r + g + b) / 3;
								break;

							case FT_PIXEL_MODE_MONO:
								r = g = b = a = (row[j >> 3] & (0x80 >> (j & 7))) ? 255 : 0;
								break;

							case FT_PIXEL_MODE_GRAY:
								r = g = b = a = row[j];
								break;

							default: // FT_PIXEL_MODE_BGRA
								b = row[j * 4 + 0];
								g = row[j * 4 + 1];
								r = row[j * 4 + 2];
								a = row[j * 4 + 3];
								break;
						}

						//Red
						position[(i * width + j) * 4 + 0] = r;
						//Green
						position[(i * width + j) * 4 + 1] = g;
						//Blue
						position[(i * width + j) * 4 + 2] = b;
						//Alpha
						position[(i * width + j) * 4 + 3] = a;
					}
				}

				return size;
			}
		}

		return 0;
	}


	int Font::RenderGlyphWithFlags(int index, int loadFlags, Bytes *bytes, int offset, int subpixelX)
	{
		int resolvedLoadFlags = FT_LOAD_NO_BITMAP | FT_LOAD_DEFAULT | loadFlags;

		if (LoadGlyphShifted(face, index, resolvedLoadFlags, subpixelX) == 0)
		{
			if (FT_Render_Glyph(((FT_Face)face)->glyph, FT_RENDER_MODE_NORMAL) == 0)
			{
				FT_Bitmap bitmap = ((FT_Face)face)->glyph->bitmap;

				// FT_LOAD_RENDER in the flags renders while loading, in the mode the
				// load target names, which FT_Render_Glyph then leaves: 1-bit for
				// MONO, three bytes a pixel for LCD. Each is read as RenderGlyph
				// reads it, where every bitmap was read as 8-bit grey, past the end
				// of 1-bit ones (#2582)
				int height = bitmap.rows;
				int width;
				int pitch = bitmap.pitch;

				switch (bitmap.pixel_mode)
				{
					case FT_PIXEL_MODE_LCD:
						width = bitmap.width / 3;
						break;

					case FT_PIXEL_MODE_MONO:
					case FT_PIXEL_MODE_GRAY:
					case FT_PIXEL_MODE_BGRA:
						width = bitmap.width;
						break;

					default:
						return 0;
				}

				if (width == 0 || height == 0)
					return 0;

				//We calculate the size needed for the glyph image, including metadata and 24-bit RGB color data
				uint32_t size = sizeof(GlyphImage) + (width * height * 4);

				if (bytes->length < size + offset)
				{
					bytes->Resize(size + offset);
				}

				GlyphImage *data = (GlyphImage *)(bytes->b + offset);

				//We should initialize the GlyphImage struct here with zero to avoid uninitialized values
				memset(data, 0, sizeof(GlyphImage));

				data->index = index;
				data->width = width;
				data->height = height;
				data->x = ((FT_Face)face)->glyph->bitmap_left;
				data->y = ((FT_Face)face)->glyph->bitmap_top;

				unsigned char *position = &data->data;

				//Copy the bitmap data row by row, as white with the coverage as alpha, or a colour bitmap's own colours
				for (int i = 0; i < height; i++)
				{
					// A negative pitch has the bottom row first
					const unsigned char *row = pitch >= 0 ? bitmap.buffer + i * pitch : bitmap.buffer + (height - 1 - i) * -pitch;

					for (int j = 0; j < width; j++)
					{
						unsigned char r = 255, g = 255, b = 255, a;

						switch (bitmap.pixel_mode)
						{
							case FT_PIXEL_MODE_LCD:
								a = (row[j * 3 + 0] + row[j * 3 + 1] + row[j * 3 + 2]) / 3;
								break;

							case FT_PIXEL_MODE_MONO:
								a = (row[j >> 3] & (0x80 >> (j & 7))) ? 255 : 0;
								break;

							case FT_PIXEL_MODE_GRAY:
								a = row[j];
								break;

							default: // FT_PIXEL_MODE_BGRA
								b = row[j * 4 + 0];
								g = row[j * 4 + 1];
								r = row[j * 4 + 2];
								a = row[j * 4 + 3];
								break;
						}

						//Red
						position[(i * width + j) * 4 + 0] = r;
						//Green
						position[(i * width + j) * 4 + 1] = g;
						//Blue
						position[(i * width + j) * 4 + 2] = b;
						//Alpha
						position[(i * width + j) * 4 + 3] = a;
					}
				}

				return size;
			}
		}

		return 0;
	}


	int Font::RenderGlyphs (value indices, Bytes *bytes) {

		int numIndices = val_array_size (indices);
		std::vector<int> indexList (numIndices);

		for (int i = 0; i < numIndices; i++) {

			indexList[i] = val_int (val_array_i (indices, i));

		}

		return RenderGlyphs (indexList.data (), numIndices, bytes);

	}


	int Font::RenderGlyphs (hl_varray* indices, Bytes *bytes) {

		return RenderGlyphs (hl_aptr (indices, int), indices->size, bytes);

	}


	int Font::RenderGlyphs (const int* indices, int numIndices, Bytes *bytes) {

		int startLength = bytes->length;
		int size = 0;
		int totalOffset = 4;
		uint32_t count = 0;

		// Each glyph is rendered aside and appended to bytes, which grows by
		// doubling: growing it to fit each glyph in turn copied everything
		// rendered so far for every glyph
		Bytes glyph;

		for (int i = 0; i < numIndices; i++) {

			size = RenderGlyph (indices[i], &glyph, 0);

			if (size > 0) {

				if (bytes->length < totalOffset + size) {

					int grown = bytes->length * 2;
					bytes->Resize (grown > totalOffset + size ? grown : totalOffset + size);

				}

				memcpy (bytes->b + totalOffset, glyph.b, size);
				totalOffset += size;
				count++;

			}

		}

		if (count > 0) {

			// The glyphs' length, as growing to fit each one gave, or the length
			// bytes had to start with if that's more
			int length = totalOffset > startLength ? totalOffset : startLength;

			if (bytes->length != length) {

				bytes->Resize (length);

			}

			*(uint32_t*)(bytes->b) = count;

		}

		return totalOffset;

	}

	void Font::SetSize(size_t size, size_t dpi)
	{
		//We changed the function signature to include a dpi argument which changes this from
		//the default value of 72 for dpi. Any public api that uses this should probably be changed
		//to allow setting the dpi in an appropriate future release.
		size_t hdpi = dpi;
		size_t vdpi = dpi;

		FT_Set_Char_Size(
			(FT_Face)face,						//Handle to the target face object
			0,									//Char width in 1/64th of points (0 means same as height)
			static_cast<int>(size * 64), 		//Char height in 1/64th of points
			hdpi,								//Horizontal DPI
			vdpi								//Vertical DPI
		);
		mSize = size;

	}


	bool Font::SetVariation (int tag, double coordinate)
	{
		FT_MM_Var* axes = 0;
		if (!face || FT_Get_MM_Var((FT_Face)face, &axes) != 0 || !axes) return false;
		std::vector<FT_Fixed> coordinates(axes->num_axis);
		if (FT_Get_Var_Design_Coordinates((FT_Face)face, axes->num_axis, coordinates.data()) != 0) {
			for (FT_UInt i = 0; i < axes->num_axis; ++i) coordinates[i] = axes->axis[i].def;
		}
		bool found = false;
		for (FT_UInt i = 0; i < axes->num_axis; ++i) {
			if (axes->axis[i].tag != (FT_ULong)(unsigned int)tag) continue;
			double fixed = coordinate * 65536.0;
			fixed = std::max((double)axes->axis[i].minimum, std::min((double)axes->axis[i].maximum, fixed));
			coordinates[i] = (FT_Fixed)fixed;
			found = true;
			break;
		}
		bool applied = found && FT_Set_Var_Design_Coordinates((FT_Face)face, axes->num_axis, coordinates.data()) == 0;
		if (applied) {
			FT_Face nativeFace = (FT_Face)face;
			bool hasWeight = false, hasItalic = false, bold = false, italic = false;
			for (FT_UInt i = 0; i < axes->num_axis; ++i) {
				if (axes->axis[i].tag == FT_MAKE_TAG('w','g','h','t')) { hasWeight = true; bold = coordinates[i] >= 600 * 65536; }
				if (axes->axis[i].tag == FT_MAKE_TAG('i','t','a','l')) { hasItalic = true; italic = italic || coordinates[i] >= 32768; }
				if (axes->axis[i].tag == FT_MAKE_TAG('s','l','n','t')) { hasItalic = true; italic = italic || coordinates[i] != 0; }
			}
			if (hasWeight) nativeFace->style_flags = bold ? nativeFace->style_flags | FT_STYLE_FLAG_BOLD : nativeFace->style_flags & ~FT_STYLE_FLAG_BOLD;
			if (hasItalic) nativeFace->style_flags = italic ? nativeFace->style_flags | FT_STYLE_FLAG_ITALIC : nativeFace->style_flags & ~FT_STYLE_FLAG_ITALIC;
		}
		FT_Done_MM_Var((FT_Library)library, axes);
		return applied;
	}

	std::string Font::GetVariations ()
	{
		std::string result;
		FT_MM_Var* axes = 0;
		if (!face || FT_Get_MM_Var((FT_Face)face, &axes) != 0 || !axes) return result;
		std::vector<FT_Fixed> coordinates(axes->num_axis);
		if (FT_Get_Var_Design_Coordinates((FT_Face)face, axes->num_axis, coordinates.data()) == 0) {
			for (FT_UInt i = 0; i < axes->num_axis; ++i) {
				// Written out exactly, 16.16 as a whole number and 16 decimal places, and with a point whatever
				// the locale, as Cairo reads them back
				FT_ULong tag = axes->axis[i].tag;
				FT_Fixed value = coordinates[i];
				unsigned long long magnitude = value < 0 ? (unsigned long long)(-(long long)value) : (unsigned long long)value;
				char text[64];
				snprintf(text, sizeof(text), "%s%c%c%c%c=%s%llu.%016llu", i > 0 ? "," : "", (char)((tag >> 24) & 0xFF), (char)((tag >> 16) & 0xFF),
					(char)((tag >> 8) & 0xFF), (char)(tag & 0xFF), value < 0 ? "-" : "", magnitude >> 16, (magnitude & 0xFFFF) * 152587890625ULL);
				result += text;
			}
		}
		FT_Done_MM_Var((FT_Library)library, axes);
		return result;
	}

	void Font::SetStemDarkening (bool enable)
	{

		FT_Bool no_darkening = enable ? 0 : 1;

		FT_Property_Set((FT_Library)library, "cff", "no-stem-darkening", &no_darkening);
		FT_Property_Set((FT_Library)library, "autofitter", "no-stem-darkening", &no_darkening);
		FT_Property_Set((FT_Library)library, "t1cid", "no-stem-darkening", &no_darkening);
		FT_Property_Set((FT_Library)library, "type1", "no-stem-darkening", &no_darkening);

	}


	void Font::SetStemDarkeningParameters (int params[])
	{

		FT_Property_Set((FT_Library)library, "cff", "darkening-parameters", params);
		FT_Property_Set((FT_Library)library, "autofitter", "darkening-parameters", params);
		FT_Property_Set((FT_Library)library, "t1cid", "darkening-parameters", params);
		FT_Property_Set((FT_Library)library, "type1", "darkening-parameters", params);

	}


}
