#ifndef LIME_UTILS_BYTES_H
#define LIME_UTILS_BYTES_H


#include <system/CFFI.h>
#include <utils/QuickVec.h>


namespace lime {


	struct Bytes {

		hl_type* t;
		int length;
		unsigned char* b;

		Bytes ();
		Bytes (value bytes);
		~Bytes ();

		// Whether the file could be read, which an empty one can
		bool ReadFile (const char* path);
		bool TryResize (int size);
		void Resize (int size);
		void Set (value bytes);
		void Set (const QuickVec<unsigned char> data);
		// Gives the Haxe Bytes new memory from the Haxe heap, which this then borrows
		// as Set (value) does, so Value (bytes) has nothing to copy. Returns the value
		// that holds the memory, or 0 without one. Not inside a blocking region.
		value Allocate (value bytes, int size);
		value Value (value bytes);
		value Value ();

	};


}


#endif
