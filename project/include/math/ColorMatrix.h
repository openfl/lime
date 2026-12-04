#ifndef LIME_MATH_COLOR_MATRIX_H
#define LIME_MATH_COLOR_MATRIX_H


#include <system/CFFI.h>
#include <system/System.h>
#include <utils/ArrayBufferView.h>
#include <stdint.h>


namespace lime {


	class ColorMatrix {


		public:

			ColorMatrix ();
			ColorMatrix (value colorMatrix);
			ColorMatrix (ArrayBufferView* colorMatrix);
			~ColorMatrix ();

			float GetAlphaMultiplier ();
			double GetAlphaOffset ();
			void GetAlphaTable (unsigned char* table);
			float GetBlueMultiplier ();
			double GetBlueOffset ();
			void GetBlueTable (unsigned char* table);
			int32_t GetColor ();
			float GetGreenMultiplier ();
			double GetGreenOffset ();
			void GetGreenTable (unsigned char* table);
			float GetRedMultiplier ();
			double GetRedOffset ();
			void GetRedTable (unsigned char* table);

			float data[20];

		private:

			void GetDataTable (unsigned char* table, double multiplier, double offset);


	};


}


#endif