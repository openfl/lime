package lime.graphics.opengl;

#if (!lime_doc_gen || lime_opengl || lime_opengles || lime_webgl)
import lime.utils.ArrayBufferView;
import lime.utils.Float32Array;
import lime.utils.Float64Array;
import lime.utils.Int8Array;
import lime.utils.Int16Array;
import lime.utils.Int32Array;
import lime.utils.UInt8Array;
import lime.utils.UInt8ClampedArray;
import lime.utils.UInt16Array;
import lime.utils.UInt32Array;

/**
	What `bufferData` fills a buffer from in `WebGLRenderContext` and `WebGL2RenderContext`:
	a typed array, whose bytes are copied into the buffer, or a size in bytes, which gives
	the buffer that size without copying anything, as in WebGL.

	WebGL fills a buffer made from a size with zeros. On native targets, as in OpenGL, its
	contents are undefined until they are written.
**/
// Each typed array converts directly, so none depends on chaining its conversion to ArrayBufferView
abstract GLBufferDataSource(Dynamic) from Int from ArrayBufferView from Float32Array from Float64Array from Int8Array from Int16Array from Int32Array
	from UInt8Array from UInt8ClampedArray from UInt16Array from UInt32Array {}
#end
