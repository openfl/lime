#include <system/CFFI.h>
#include <system/CFFIPointer.h>
#include <system/Mutex.h>
#include <system/System.h>
#include <utils/Bytes.h>
#include <utils/DataPointer.h>
#include "OpenGL.h"
#include "OpenGLBindings.h"
#include "OpenGLShareGroups.h"
#include <map>
#include <string>
#include <vector>


// The OpenGL ES 3 and WebGL 2 functions are compiled where they can be loaded,
// GLES 3 builds and desktop OpenGL, where they were left out on Windows and
// macOS and their calls silently did nothing. A desktop context without one
// leaves its pointer null, which each binding checks, saying so once (#2675)
#if defined (LIME_GLES3_API) || (defined (NEED_EXTENSIONS) && !defined (LIME_GLES))
#define LIME_GL3_API
#endif

#ifdef NEED_EXTENSIONS
#include <mutex>
#include <set>
#include <stdio.h>

static bool lime_gl_missing (const void* function, const char* name) {

	if (function) return false;

	static std::mutex mutex;
	static std::set<std::string> warned;
	std::lock_guard<std::mutex> lock (mutex);

	if (warned.insert (name).second) {

		fprintf (stderr, "Lime: %s is not available in this OpenGL context\n", name);

	}

	return true;

}

#define LIME_GL_MISSING(function) lime_gl_missing ((const void*)(function), #function)
#else
#define LIME_GL_MISSING(function) false
#endif

#ifdef NEED_EXTENSIONS
#define DEFINE_EXTENSION
#include "OpenGLExtensions.h"
#undef DEFINE_EXTENSION
#endif

#if defined (HX_LINUX) || (defined (HX_MACOS) && defined (NATIVE_TOOLKIT_SDL_ANGLE))
#include <dlfcn.h>
#endif

#ifndef APIENTRY
#define APIENTRY GLAPIENTRY
#endif

#ifdef LIME_SDL
#include <SDL.h>
#endif

#ifdef EMSCRIPTEN
#include <stdlib.h>
#include <string.h>
#endif


namespace lime {

	// The ES 3 and WebGL 2 wrappers are under LIME_GL3_API, defined above, each
	// checking with LIME_GL_MISSING the loaded functions it calls. A few older
	// ones still use `defined (LIME_GLES3_API) || !defined (LIME_GLES)` with
	// checks of their own.

	#ifdef EMSCRIPTEN
	#define LIME_GL_BGRA_EXT 0x80E1

	static unsigned char* sRBSwapBuffer = NULL;
	static size_t sRBSwapBufferSize = 0;

	static const void* lime_gl_swap_rb (const void* src, size_t pixelCount) {

		size_t bytes = pixelCount * 4;
		if (bytes > sRBSwapBufferSize) {
			free (sRBSwapBuffer);
			sRBSwapBuffer = (unsigned char*) malloc (bytes);
			sRBSwapBufferSize = bytes;
		}
		const unsigned char* s = (const unsigned char*) src;
		unsigned char* d = sRBSwapBuffer;
		for (size_t i = 0; i < bytes; i += 4) {
			d[i] = s[i + 2];
			d[i + 1] = s[i + 1];
			d[i + 2] = s[i];
			d[i + 3] = s[i + 3];
		}
		return sRBSwapBuffer;

	}

	static void lime_gl_swap_rb_in_place (void* dest, size_t pixelCount) {

		unsigned char* d = (unsigned char*) dest;
		size_t bytes = pixelCount * 4;
		for (size_t i = 0; i < bytes; i += 4) {
			unsigned char tmp = d[i];
			d[i] = d[i + 2];
			d[i + 2] = tmp;
		}

	}
	#endif


	bool OpenGLBindings::initialized = false;

	int OpenGLBindings::defaultFramebuffer = 0;
	int OpenGLBindings::defaultRenderbuffer = 0;
	void* OpenGLBindings::handle = 0;

	#ifdef NATIVE_TOOLKIT_SDL_ANGLE
	void* OpenGLBindings::eglHandle = 0;
	#endif

	#if (defined (HX_LINUX) || defined (HX_WINDOWS) || defined (HX_MACOS)) && !defined (NATIVE_TOOLKIT_SDL_ANGLE) && !defined (RASPBERRYPI)
	typedef void (APIENTRY * GL_DebugMessageCallback_Func)(GLDEBUGPROC, const void *);
	GL_DebugMessageCallback_Func glDebugMessageCallback_ptr = 0;
	#endif

	// Objects are found by type, by the context or group of contexts whose
	// objects they are, and by name, as each context has names of its own for
	// the objects it doesn't share
	std::map<GLObjectType, std::map<std::pair<int, GLuint>, void*> > glObjects;
	std::map<void*, GLuint> glObjectIDs;
	std::map<void*, void*> glObjectPtrs;
	std::map<void*, int> glObjectScopes;
	std::map<void*, GLObjectType> glObjectTypes;

	// A collected object, deleted where a context it belongs to is current
	struct GCGLObject {

		GLObjectType type;
		GLuint id;
		void* ptr;
		int scope;

	};

	std::vector<GCGLObject> gc_gl_queue;
	Mutex gc_gl_mutex;


	static void* gl_current_context () {

		#ifdef LIME_SDL
		return SDL_GL_GetCurrentContext ();
		#else
		return NULL;
		#endif

	}


	// Framebuffers, vertex arrays, transform feedbacks and queries belong to
	// the context that made them. Other objects belong to its group, the
	// contexts that share them.
	static bool gl_type_is_per_context (GLObjectType type) {

		switch (type) {

			case TYPE_FRAMEBUFFER:
			case TYPE_QUERY:
			case TYPE_TRANSFORM_FEEDBACK:
			case TYPE_VERTEX_ARRAY_OBJECT:

				return true;

			default:

				return false;

		}

	}


	// The context or group whose objects of a type are used where the current
	// context is, or 0 for a context Lime didn't make
	static int gl_current_scope (GLObjectType type) {

		void* context = gl_current_context ();
		return gl_type_is_per_context (type) ? OpenGLShareGroups::GetContextId (context) : OpenGLShareGroups::Get (context);

	}


	static bool gl_scope_exists (GLObjectType type, int scope) {

		return gl_type_is_per_context (type) ? OpenGLShareGroups::ContextExists (scope) : OpenGLShareGroups::Exists (scope);

	}


	// Removes an object from the maps, called under the lock. The entry for its
	// name is only removed if it is still this object's.
	static void gl_forget_object (void* object) {

		std::map<void*, GLObjectType>::iterator type = glObjectTypes.find (object);
		std::map<void*, GLuint>::iterator id = glObjectIDs.find (object);
		std::map<void*, int>::iterator scope = glObjectScopes.find (object);

		if (type != glObjectTypes.end () && id != glObjectIDs.end ()) {

			std::map<std::pair<int, GLuint>, void*>& objects = glObjects[type->second];
			std::map<std::pair<int, GLuint>, void*>::iterator entry = objects.find (std::make_pair (scope != glObjectScopes.end () ? scope->second : 0, id->second));
			if (entry != objects.end () && entry->second == object) objects.erase (entry);

		}

		if (type != glObjectTypes.end ()) glObjectTypes.erase (type);
		if (id != glObjectIDs.end ()) glObjectIDs.erase (id);
		if (scope != glObjectScopes.end ()) glObjectScopes.erase (scope);

	}


	// Queues a collected object to be deleted, called under the lock
	static void gc_gl_queue_object (void* object) {

		std::map<void*, GLObjectType>::iterator type = glObjectTypes.find (object);
		if (type == glObjectTypes.end ()) return;

		GCGLObject collected;
		collected.type = type->second;
		collected.id = glObjectIDs.find (object) != glObjectIDs.end () ? glObjectIDs[object] : 0;
		collected.ptr = collected.type == TYPE_SYNC && glObjectPtrs.find (object) != glObjectPtrs.end () ? glObjectPtrs[object] : NULL;
		collected.scope = glObjectScopes.find (object) != glObjectScopes.end () ? glObjectScopes[object] : 0;
		gc_gl_queue.push_back (collected);

		gl_forget_object (object);
		glObjectPtrs.erase (object);

	}


	// The finalizers change the maps above, and can run on another thread, so
	// registering and deregistering take the same lock. A thread that has to
	// wait is blocked for the collector, which may need it to stop.
	void lock_gl_objects () {

		if (!gc_gl_mutex.TryLock ()) {

			System::GCEnterBlocking ();
			gc_gl_mutex.Lock ();
			System::GCExitBlocking ();

		}

	}


	void gc_gl_object (value object) {

		gc_gl_mutex.Lock ();
		gc_gl_queue_object (object);
		gc_gl_mutex.Unlock ();

	}


	void hl_gc_gl_object (HL_CFFIPointer* handle) {

		gc_gl_mutex.Lock ();
		gc_gl_queue_object (handle->ptr);
		gc_gl_mutex.Unlock ();

	}


	void gc_gl_run () {

		// The finalizers fill the queues from any thread, so they are read
		// under the lock
		lock_gl_objects ();

		if (!gc_gl_queue.empty ()) {

			void* context = gl_current_context ();
			int group = OpenGLShareGroups::Get (context);
			int contextId = OpenGLShareGroups::GetContextId (context);
			std::vector<GCGLObject> kept;

			for (size_t i = 0; i < gc_gl_queue.size (); i++) {

				GLuint id = gc_gl_queue[i].id;
				GLObjectType type = gc_gl_queue[i].type;
				int scope = gl_type_is_per_context (type) ? contextId : group;

				if (gc_gl_queue[i].scope != scope) {

					// Left for a context it belongs to, unless they are all gone,
					// and the object with them
					if (gl_scope_exists (type, gc_gl_queue[i].scope)) kept.push_back (gc_gl_queue[i]);
					continue;

				}

				switch (type) {

					case TYPE_BUFFER:

						if (glIsBuffer (id)) glDeleteBuffers (1, &id);
						break;

					case TYPE_FRAMEBUFFER:

						if (glIsFramebuffer (id)) glDeleteFramebuffers (1, &id);
						break;

					case TYPE_PROGRAM:

						if (glIsProgram (id)) glDeleteProgram (id);
						break;

					#ifdef LIME_GL3_API
					case TYPE_QUERY:

						if (glIsQuery && glDeleteQueries && glIsQuery (id)) glDeleteQueries (1, &id);
						break;
					#endif

					case TYPE_RENDERBUFFER:

						if (glIsRenderbuffer (id)) glDeleteRenderbuffers (1, &id);
						break;

					#if defined(LIME_GLES3_API) || !defined(LIME_GLES)
					case TYPE_SAMPLER:

						if (glIsSampler && glIsSampler (id)) {
							if (glDeleteSamplers)
								glDeleteSamplers (1, &id);
						}
						break;
					#endif

					case TYPE_SHADER:

						if (glIsShader (id)) glDeleteShader (id);
						break;

					case TYPE_TEXTURE:

						if (glIsTexture (id)) glDeleteTextures (1, &id);
						break;

					#ifdef LIME_GL3_API
					case TYPE_TRANSFORM_FEEDBACK:

						if (glIsTransformFeedback && glDeleteTransformFeedbacks && glIsTransformFeedback (id)) glDeleteTransformFeedbacks (1, &id);
						break;
					#endif

					#if defined(LIME_GLES3_API) || !defined(LIME_GLES)
					case TYPE_VERTEX_ARRAY_OBJECT:
					
						#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
						if (glIsVertexArrayAPPLE && glIsVertexArrayAPPLE (id)) {
							if (glDeleteVertexArraysAPPLE)
								glDeleteVertexArraysAPPLE (1, &id);
						}
						else
						#endif
						if (glIsVertexArray && glIsVertexArray (id)) {
							if (glDeleteVertexArrays)
								glDeleteVertexArrays (1, &id);
						}
						break;
					#endif

					#ifdef LIME_GL3_API
					case TYPE_SYNC:

						if (glIsSync && glDeleteSync && glIsSync ((GLsync)gc_gl_queue[i].ptr)) glDeleteSync ((GLsync)gc_gl_queue[i].ptr);
						break;
					#endif

					default: break;

				}

			}

			gc_gl_queue.swap (kept);

		}

		gc_gl_mutex.Unlock ();

	}


	#if (defined (HX_LINUX) || defined (HX_WINDOWS) || defined (HX_MACOS)) && !defined (NATIVE_TOOLKIT_SDL_ANGLE) && !defined (RASPBERRYPI)
	void APIENTRY gl_debug_callback (GLenum source, GLenum type, GLuint id, GLenum severity, GLsizei length, const GLchar *message, GLvoid *userParam) {

		puts (message);

	}
	#endif


	void lime_gl_active_texture (int texture) {

		glActiveTexture (texture);

	}


	HL_PRIM void HL_NAME(hl_gl_active_texture) (int texture) {

		glActiveTexture (texture);

	}


	void lime_gl_attach_shader (int program, int shader) {

		glAttachShader (program, shader);

	}


	HL_PRIM void HL_NAME(hl_gl_attach_shader) (int program, int shader) {

		glAttachShader (program, shader);

	}


	void lime_gl_begin_query (int target, int query) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBeginQuery)) return;
		glBeginQuery (target, query);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_begin_query) (int target, int query) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBeginQuery)) return;
		glBeginQuery (target, query);
		#endif

	}


	void lime_gl_begin_transform_feedback (int primitiveNode) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBeginTransformFeedback)) return;
		glBeginTransformFeedback (primitiveNode);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_begin_transform_feedback) (int primitiveNode) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBeginTransformFeedback)) return;
		glBeginTransformFeedback (primitiveNode);
		#endif

	}


	void lime_gl_bind_attrib_location (int program, int index, HxString name) {

		glBindAttribLocation (program, index, name.__s);

	}


	HL_PRIM void HL_NAME(hl_gl_bind_attrib_location) (int program, int index, hl_vstring* name) {

		glBindAttribLocation (program, index, name ? hl_to_utf8 (name->bytes) : NULL);

	}


	void lime_gl_bind_buffer (int target, int buffer) {

		glBindBuffer (target, buffer);

	}


	HL_PRIM void HL_NAME(hl_gl_bind_buffer) (int target, int buffer) {

		glBindBuffer (target, buffer);

	}


	void lime_gl_bind_buffer_base (int target, int index, int buffer) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBindBufferBase)) return;
		glBindBufferBase (target, index, buffer);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_bind_buffer_base) (int target, int index, int buffer) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBindBufferBase)) return;
		glBindBufferBase (target, index, buffer);
		#endif

	}


	void lime_gl_bind_buffer_range (int target, int index, int buffer, double offset, int size) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBindBufferRange)) return;
		glBindBufferRange (target, index, buffer, (GLintptr)DataPointerToAddress (offset), size);
		#endif


	}


	HL_PRIM void HL_NAME(hl_gl_bind_buffer_range) (int target, int index, int buffer, double offset, int size) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBindBufferRange)) return;
		glBindBufferRange (target, index, buffer, (GLintptr)DataPointerToAddress (offset), size);
		#endif


	}


	void lime_gl_bind_framebuffer (int target, int framebuffer) {

		if (!framebuffer) {

			framebuffer = OpenGLBindings::defaultFramebuffer;

		}

		glBindFramebuffer (target, framebuffer);

	}


	HL_PRIM void HL_NAME(hl_gl_bind_framebuffer) (int target, int framebuffer) {

		if (!framebuffer) {

			framebuffer = OpenGLBindings::defaultFramebuffer;

		}

		glBindFramebuffer (target, framebuffer);

	}


	void lime_gl_bind_renderbuffer (int target, int renderbuffer) {

		if (!renderbuffer) {

			renderbuffer = OpenGLBindings::defaultRenderbuffer;

		}

		glBindRenderbuffer (target, renderbuffer);

	}


	HL_PRIM void HL_NAME(hl_gl_bind_renderbuffer) (int target, int renderbuffer) {

		if (!renderbuffer) {

			renderbuffer = OpenGLBindings::defaultRenderbuffer;

		}

		glBindRenderbuffer (target, renderbuffer);

	}


	void lime_gl_bind_sampler (int unit, int sampler) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glBindSampler) {
			glBindSampler (unit, sampler);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_bind_sampler) (int unit, int sampler) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glBindSampler) {
			glBindSampler (unit, sampler);
		}
		#endif

	}


	void lime_gl_bind_texture (int target, int texture) {

		glBindTexture (target, texture);

	}


	HL_PRIM void HL_NAME(hl_gl_bind_texture) (int target, int texture) {

		glBindTexture (target, texture);

	}


	void lime_gl_bind_transform_feedback (int target, int transformFeedback) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBindTransformFeedback)) return;
		glBindTransformFeedback (target, transformFeedback);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_bind_transform_feedback) (int target, int transformFeedback) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glBindTransformFeedback)) return;
		glBindTransformFeedback (target, transformFeedback);
		#endif

	}


	void lime_gl_bind_vertex_array (int vertexArray) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glBindVertexArrayAPPLE) {
			glBindVertexArrayAPPLE (vertexArray);
		}
		else
		#endif
		if (glBindVertexArray) {
			glBindVertexArray (vertexArray);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_bind_vertex_array) (int vertexArray) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glBindVertexArrayAPPLE) {
			glBindVertexArrayAPPLE (vertexArray);
		}
		else
		#endif
		if (glBindVertexArray) {
			glBindVertexArray (vertexArray);
		}
		#endif

	}


	void lime_gl_blend_color (float r, float g, float b, float a) {

		glBlendColor (r, g, b, a);

	}


	HL_PRIM void HL_NAME(hl_gl_blend_color) (float r, float g, float b, float a) {

		glBlendColor (r, g, b, a);

	}


	void lime_gl_blend_equation (int mode) {

		glBlendEquation (mode);

	}


	HL_PRIM void HL_NAME(hl_gl_blend_equation) (int mode) {

		glBlendEquation (mode);

	}


	void lime_gl_blend_equation_separate (int rgb, int a) {

		glBlendEquationSeparate (rgb, a);

	}


	HL_PRIM void HL_NAME(hl_gl_blend_equation_separate) (int rgb, int a) {

		glBlendEquationSeparate (rgb, a);

	}


	void lime_gl_blend_func (int sfactor, int dfactor) {

		glBlendFunc (sfactor, dfactor);

	}


	HL_PRIM void HL_NAME(hl_gl_blend_func) (int sfactor, int dfactor) {

		glBlendFunc (sfactor, dfactor);

	}


	void lime_gl_blend_func_separate (int srcRGB, int destRGB, int srcAlpha, int destAlpha) {

		glBlendFuncSeparate (srcRGB, destRGB, srcAlpha, destAlpha);

	}


	HL_PRIM void HL_NAME(hl_gl_blend_func_separate) (int srcRGB, int destRGB, int srcAlpha, int destAlpha) {

		glBlendFuncSeparate (srcRGB, destRGB, srcAlpha, destAlpha);

	}


	void lime_gl_blit_framebuffer (int srcX0, int srcY0, int srcX1, int srcY1, int dstX0, int dstY0, int dstX1, int dstY1, int mask, int filter) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glBlitFramebuffer) {
			glBlitFramebuffer (srcX0, srcY0, srcX1, srcY1, dstX0, dstY0, dstX1, dstY1, mask, filter);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_blit_framebuffer) (int srcX0, int srcY0, int srcX1, int srcY1, int dstX0, int dstY0, int dstX1, int dstY1, int mask, int filter) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glBlitFramebuffer) {
			glBlitFramebuffer (srcX0, srcY0, srcX1, srcY1, dstX0, dstY0, dstX1, dstY1, mask, filter);
		}
		#endif

	}


	void lime_gl_buffer_data (int target, int size, double data, int usage) {

		glBufferData (target, size, (void*)DataPointerToAddress (data), usage);

	}


	HL_PRIM void HL_NAME(hl_gl_buffer_data) (int target, int size, double data, int usage) {

		glBufferData (target, size, (void*)DataPointerToAddress (data), usage);

	}


	void lime_gl_buffer_sub_data (int target, int offset, int size, double data) {

		glBufferSubData (target, offset, size, (void*)DataPointerToAddress (data));

	}


	HL_PRIM void HL_NAME(hl_gl_buffer_sub_data) (int target, int offset, int size, double data) {

		glBufferSubData (target, offset, size, (void*)DataPointerToAddress (data));

	}


	int lime_gl_check_framebuffer_status (int target) {

		return glCheckFramebufferStatus (target);

	}


	HL_PRIM int HL_NAME(hl_gl_check_framebuffer_status) (int target) {

		return glCheckFramebufferStatus (target);

	}


	void lime_gl_clear (int mask) {

		gc_gl_run ();
		glClear (mask);

	}


	HL_PRIM void HL_NAME(hl_gl_clear) (int mask) {

		gc_gl_run ();
		glClear (mask);

	}


	void lime_gl_clear_bufferfi (int buffer, int drawBuffer, float depth, int stencil) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferfi) {
			glClearBufferfi (buffer, drawBuffer, depth, stencil);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_clear_bufferfi) (int buffer, int drawBuffer, float depth, int stencil) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferfi) {
			glClearBufferfi (buffer, drawBuffer, depth, stencil);
		}
		#endif

	}


	void lime_gl_clear_bufferfv (int buffer, int drawBuffer, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferfv) {
			glClearBufferfv (buffer, drawBuffer, (GLfloat*)DataPointerToAddress (data));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_clear_bufferfv) (int buffer, int drawBuffer, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferfv) {
			glClearBufferfv (buffer, drawBuffer, (GLfloat*)DataPointerToAddress (data));
		}
		#endif

	}


	void lime_gl_clear_bufferiv (int buffer, int drawBuffer, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferiv) {
			glClearBufferiv (buffer, drawBuffer, (GLint*)DataPointerToAddress (data));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_clear_bufferiv) (int buffer, int drawBuffer, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferiv) {
			glClearBufferiv (buffer, drawBuffer, (GLint*)DataPointerToAddress (data));
		}
		#endif

	}


	void lime_gl_clear_bufferuiv (int buffer, int drawBuffer, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferuiv) {
			glClearBufferuiv (buffer, drawBuffer, (GLuint*)DataPointerToAddress (data));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_clear_bufferuiv) (int buffer, int drawBuffer, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glClearBufferuiv) {
			glClearBufferuiv (buffer, drawBuffer, (GLuint*)DataPointerToAddress (data));
		}
		#endif

	}


	void lime_gl_clear_color (float red, float green, float blue, float alpha) {

		glClearColor (red, green, blue, alpha);

	}


	HL_PRIM void HL_NAME(hl_gl_clear_color) (float red, float green, float blue, float alpha) {

		glClearColor (red, green, blue, alpha);

	}


	void lime_gl_clear_depthf (float depth) {

		#ifdef LIME_GLES
		glClearDepthf (depth);
		#else
		glClearDepth (depth);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_clear_depthf) (float depth) {

		#ifdef LIME_GLES
		glClearDepthf (depth);
		#else
		glClearDepth (depth);
		#endif

	}


	void lime_gl_clear_stencil (int stencil) {

		glClearStencil (stencil);

	}


	HL_PRIM void HL_NAME(hl_gl_clear_stencil) (int stencil) {

		glClearStencil (stencil);

	}


	int lime_gl_client_wait_sync (value sync, int flags, int timeoutA, int timeoutB) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glClientWaitSync)) return 0;
		GLuint64 timeout = (GLuint64) timeoutA << 32 | timeoutB;
		return glClientWaitSync ((GLsync)val_data (sync), flags, timeout);
		#else
		return 0;
		#endif

	}


	HL_PRIM int HL_NAME(hl_gl_client_wait_sync) (HL_CFFIPointer* sync, int flags, int timeoutA, int timeoutB) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glClientWaitSync)) return 0;
		GLuint64 timeout = (GLuint64) timeoutA << 32 | timeoutB;
		return glClientWaitSync ((GLsync)sync->ptr, flags, timeout);
		#else
		return 0;
		#endif

	}


	void lime_gl_color_mask (bool red, bool green, bool blue, bool alpha) {

		glColorMask (red, green, blue, alpha);

	}


	HL_PRIM void HL_NAME(hl_gl_color_mask) (bool red, bool green, bool blue, bool alpha) {

		glColorMask (red, green, blue, alpha);

	}


	void lime_gl_compile_shader (int shader) {

		glCompileShader (shader);

	}


	HL_PRIM void HL_NAME(hl_gl_compile_shader) (int shader) {

		glCompileShader (shader);

	}


	void lime_gl_compressed_tex_image_2d (int target, int level, int internalformat, int width, int height, int border, int imageSize, double data) {

		glCompressedTexImage2D (target, level, internalformat, width, height, border, imageSize, (void*)DataPointerToAddress (data));

	}


	HL_PRIM void HL_NAME(hl_gl_compressed_tex_image_2d) (int target, int level, int internalformat, int width, int height, int border, int imageSize, double data) {

		glCompressedTexImage2D (target, level, internalformat, width, height, border, imageSize, (void*)DataPointerToAddress (data));

	}


	void lime_gl_compressed_tex_image_3d (int target, int level, int internalformat, int width, int height, int depth, int border, int imageSize, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCompressedTexImage3D) {
			glCompressedTexImage3D (target, level, internalformat, width, height, depth, border, imageSize, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_compressed_tex_image_3d) (int target, int level, int internalformat, int width, int height, int depth, int border, int imageSize, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCompressedTexImage3D) {
			glCompressedTexImage3D (target, level, internalformat, width, height, depth, border, imageSize, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	void lime_gl_compressed_tex_sub_image_2d (int target, int level, int xoffset, int yoffset, int width, int height, int format, int imageSize, double data) {

		glCompressedTexSubImage2D (target, level, xoffset, yoffset, width, height, format, imageSize, (void*)DataPointerToAddress (data));

	}


	HL_PRIM void HL_NAME(hl_gl_compressed_tex_sub_image_2d) (int target, int level, int xoffset, int yoffset, int width, int height, int format, int imageSize, double data) {

		glCompressedTexSubImage2D (target, level, xoffset, yoffset, width, height, format, imageSize, (void*)DataPointerToAddress (data));

	}


	void lime_gl_compressed_tex_sub_image_3d (int target, int level, int xoffset, int yoffset, int zoffset, int width, int height, int depth, int format, int imageSize, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCompressedTexSubImage3D) {
			glCompressedTexSubImage3D (target, level, xoffset, yoffset, zoffset, width, height, depth, format, imageSize, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_compressed_tex_sub_image_3d) (int target, int level, int xoffset, int yoffset, int zoffset, int width, int height, int depth, int format, int imageSize, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCompressedTexSubImage3D) {
			glCompressedTexSubImage3D (target, level, xoffset, yoffset, zoffset, width, height, depth, format, imageSize, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	void lime_gl_copy_buffer_sub_data (int readTarget, int writeTarget, double readOffset, double writeOffset, int size) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCopyBufferSubData) {
			glCopyBufferSubData (readTarget, writeTarget, (GLintptr)DataPointerToAddress (readOffset), (GLintptr)DataPointerToAddress (writeOffset), size);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_copy_buffer_sub_data) (int readTarget, int writeTarget, double readOffset, double writeOffset, int size) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCopyBufferSubData) {
			glCopyBufferSubData (readTarget, writeTarget, (GLintptr)DataPointerToAddress (readOffset), (GLintptr)DataPointerToAddress (writeOffset), size);
		}
		#endif

	}


	void lime_gl_copy_image_sub_data (int srcName, int srcTarget, int srcLevel, int srcX, int srcY, int srcZ, int dstName, int dstTarget, int dstLevel, int dstX, int dstY, int dstZ, int srcWidth, int srcHeight, int srcDepth) {

		#ifndef LIME_GLES
		if (glCopyImageSubData) {
			glCopyImageSubData (srcName, srcTarget, srcLevel, srcX, srcY, srcZ, dstName, dstTarget, dstLevel, dstX, dstY, dstZ, srcWidth, srcHeight, srcDepth);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_copy_image_sub_data) (int srcName, int srcTarget, int srcLevel, int srcX, int srcY, int srcZ, int dstName, int dstTarget, int dstLevel, int dstX, int dstY, int dstZ, int srcWidth, int srcHeight, int srcDepth) {

		#ifndef LIME_GLES
		if (glCopyImageSubData) {
			glCopyImageSubData (srcName, srcTarget, srcLevel, srcX, srcY, srcZ, dstName, dstTarget, dstLevel, dstX, dstY, dstZ, srcWidth, srcHeight, srcDepth);
		}
		#endif

	}


	void lime_gl_copy_tex_image_2d (int target, int level, int internalformat, int x, int y, int width, int height, int border) {

		glCopyTexImage2D (target, level, internalformat, x, y, width, height, border);

	}


	HL_PRIM void HL_NAME(hl_gl_copy_tex_image_2d) (int target, int level, int internalformat, int x, int y, int width, int height, int border) {

		glCopyTexImage2D (target, level, internalformat, x, y, width, height, border);

	}


	void lime_gl_copy_tex_sub_image_2d (int target, int level, int xoffset, int yoffset, int x, int y, int width, int height) {

		glCopyTexSubImage2D (target, level, xoffset, yoffset, x, y, width, height);

	}


	HL_PRIM void HL_NAME(hl_gl_copy_tex_sub_image_2d) (int target, int level, int xoffset, int yoffset, int x, int y, int width, int height) {

		glCopyTexSubImage2D (target, level, xoffset, yoffset, x, y, width, height);

	}


	void lime_gl_copy_tex_sub_image_3d (int target, int level, int xoffset, int yoffset, int zoffset, int x, int y, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCopyTexSubImage3D) {
			glCopyTexSubImage3D (target, level, xoffset, yoffset, zoffset, x, y, width, height);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_copy_tex_sub_image_3d) (int target, int level, int xoffset, int yoffset, int zoffset, int x, int y, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glCopyTexSubImage3D) {
			glCopyTexSubImage3D (target, level, xoffset, yoffset, zoffset, x, y, width, height);
		}
		#endif

	}


	int lime_gl_create_buffer () {

		GLuint id = 0;
		glGenBuffers (1, &id);
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_buffer) () {

		GLuint id = 0;
		glGenBuffers (1, &id);
		return id;

	}


	int lime_gl_create_framebuffer () {

		GLuint id = 0;
		glGenFramebuffers (1, &id);
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_framebuffer) () {

		GLuint id = 0;
		glGenFramebuffers (1, &id);
		return id;

	}


	int lime_gl_create_program () {

		return glCreateProgram ();

	}


	HL_PRIM int HL_NAME(hl_gl_create_program) () {

		return glCreateProgram ();

	}


	int lime_gl_create_query () {

		GLuint id = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGenQueries)) return 0;
		glGenQueries (1, &id);
		#endif
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_query) () {

		GLuint id = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGenQueries)) return 0;
		glGenQueries (1, &id);
		#endif
		return id;

	}


	int lime_gl_create_renderbuffer () {

		GLuint id = 0;
		glGenRenderbuffers (1, &id);
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_renderbuffer) () {

		GLuint id = 0;
		glGenRenderbuffers (1, &id);
		return id;

	}


	int lime_gl_create_sampler () {

		GLuint id = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGenSamplers) {
			glGenSamplers (1, &id);
		}
		#endif
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_sampler) () {

		GLuint id = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGenSamplers) {
			glGenSamplers (1, &id);
		}
		#endif
		return id;

	}


	int lime_gl_create_shader (int type) {

		return glCreateShader (type);

	}


	HL_PRIM int HL_NAME(hl_gl_create_shader) (int type) {

		return glCreateShader (type);

	}


	int lime_gl_create_texture () {

		GLuint id = 0;
		glGenTextures (1, &id);
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_texture) () {

		GLuint id = 0;
		glGenTextures (1, &id);
		return id;

	}


	int lime_gl_create_transform_feedback () {

		GLuint id = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGenTransformFeedbacks)) return 0;
		glGenTransformFeedbacks (1, &id);
		#endif
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_transform_feedback) () {

		GLuint id = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGenTransformFeedbacks)) return 0;
		glGenTransformFeedbacks (1, &id);
		#endif
		return id;

	}


	int lime_gl_create_vertex_array () {

		GLuint id = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glGenVertexArraysAPPLE) {
			glGenVertexArraysAPPLE (1, &id);
		}
		else
		#endif
		if (glGenVertexArrays) {
			glGenVertexArrays (1, &id);
		}
		#endif
		return id;

	}


	HL_PRIM int HL_NAME(hl_gl_create_vertex_array) () {

		GLuint id = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glGenVertexArraysAPPLE) {
			glGenVertexArraysAPPLE (1, &id);
		}
		else
		#endif
		if (glGenVertexArrays) {
			glGenVertexArrays (1, &id);
		}
		#endif
		return id;

	}


	void lime_gl_cull_face (int mode) {

		glCullFace (mode);

	}


	HL_PRIM void HL_NAME(hl_gl_cull_face) (int mode) {

		glCullFace (mode);

	}


	void lime_gl_delete_buffer (int buffer) {

		glDeleteBuffers (1, (GLuint*)&buffer);

	}


	HL_PRIM void HL_NAME(hl_gl_delete_buffer) (int buffer) {

		glDeleteBuffers (1, (GLuint*)&buffer);

	}


	void lime_gl_delete_framebuffer (int framebuffer) {

		glDeleteFramebuffers (1, (GLuint*)&framebuffer);

	}


	HL_PRIM void HL_NAME(hl_gl_delete_framebuffer) (int framebuffer) {

		glDeleteFramebuffers (1, (GLuint*)&framebuffer);

	}


	void lime_gl_delete_program (int program) {

		glDeleteProgram (program);

	}


	HL_PRIM void HL_NAME(hl_gl_delete_program) (int program) {

		glDeleteProgram (program);

	}


	void lime_gl_delete_query (int query) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glDeleteQueries)) return;
		glDeleteQueries (1, (GLuint*)&query);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_delete_query) (int query) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glDeleteQueries)) return;
		glDeleteQueries (1, (GLuint*)&query);
		#endif

	}


	void lime_gl_delete_renderbuffer (int renderbuffer) {

		glDeleteRenderbuffers (1, (GLuint*)&renderbuffer);

	}


	HL_PRIM void HL_NAME(hl_gl_delete_renderbuffer) (int renderbuffer) {

		glDeleteRenderbuffers (1, (GLuint*)&renderbuffer);

	}


	void lime_gl_delete_sampler (int sampler) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDeleteSamplers) {
			glDeleteSamplers (1, (GLuint*)&sampler);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_delete_sampler) (int sampler) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDeleteSamplers) {
			glDeleteSamplers (1, (GLuint*)&sampler);
		}
		#endif

	}


	void lime_gl_delete_shader (int shader) {

		glDeleteShader (shader);

	}


	HL_PRIM void HL_NAME(hl_gl_delete_shader) (int shader) {

		glDeleteShader (shader);

	}


	void lime_gl_delete_sync (value sync) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glDeleteSync)) return;
		if (val_is_null (sync)) return;

		// Forgotten first, so that collecting it later doesn't delete another
		// sync that has been given the same address
		lock_gl_objects ();
		bool registered = glObjectTypes.erase (sync) > 0;
		glObjectPtrs.erase (sync);
		glObjectScopes.erase (sync);
		gc_gl_mutex.Unlock ();

		if (registered) glDeleteSync ((GLsync)val_data (sync));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_delete_sync) (HL_CFFIPointer* sync) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glDeleteSync)) return;
		if (!sync || !sync->ptr) return;

		lock_gl_objects ();
		bool registered = glObjectTypes.erase (sync->ptr) > 0;
		glObjectPtrs.erase (sync->ptr);
		glObjectScopes.erase (sync->ptr);
		gc_gl_mutex.Unlock ();

		sync->finalizer = NULL;
		if (registered) glDeleteSync ((GLsync)sync->ptr);
		#endif

	}


	void lime_gl_delete_texture (int texture) {

		glDeleteTextures (1, (GLuint*)&texture);

	}


	HL_PRIM void HL_NAME(hl_gl_delete_texture) (int texture) {

		glDeleteTextures (1, (GLuint*)&texture);

	}


	void lime_gl_delete_transform_feedback (int transformFeedback) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glDeleteTransformFeedbacks)) return;
		glDeleteTransformFeedbacks (1, (GLuint*)&transformFeedback);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_delete_transform_feedback) (int transformFeedback) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glDeleteTransformFeedbacks)) return;
		glDeleteTransformFeedbacks (1, (GLuint*)&transformFeedback);
		#endif

	}


	void lime_gl_delete_vertex_array (int vertexArray) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glDeleteVertexArraysAPPLE) {
			glDeleteVertexArraysAPPLE (1, (GLuint*)&vertexArray);
		}
		else
		#endif
		if (glDeleteVertexArrays) {
			glDeleteVertexArrays (1, (GLuint*)&vertexArray);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_delete_vertex_array) (int vertexArray) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glDeleteVertexArraysAPPLE) {
			glDeleteVertexArraysAPPLE (1, (GLuint*)&vertexArray);
		}
		else
		#endif
		if (glDeleteVertexArrays) {
			glDeleteVertexArrays (1, (GLuint*)&vertexArray);
		}
		#endif

	}


	void lime_gl_depth_func (int func) {

		glDepthFunc (func);

	}


	HL_PRIM void HL_NAME(hl_gl_depth_func) (int func) {

		glDepthFunc (func);

	}


	void lime_gl_depth_mask (bool flag) {

		glDepthMask (flag);

	}


	HL_PRIM void HL_NAME(hl_gl_depth_mask) (bool flag) {

		glDepthMask (flag);

	}


	void lime_gl_depth_rangef (float zNear, float zFar) {

		#ifdef LIME_GLES
		glDepthRangef (zNear, zFar);
		#else
		glDepthRange (zNear, zFar);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_depth_rangef) (float zNear, float zFar) {

		#ifdef LIME_GLES
		glDepthRangef (zNear, zFar);
		#else
		glDepthRange (zNear, zFar);
		#endif

	}


	void lime_gl_detach_shader (int program, int shader) {

		glDetachShader (program, shader);

	}


	HL_PRIM void HL_NAME(hl_gl_detach_shader) (int program, int shader) {

		glDetachShader (program, shader);

	}


	void lime_gl_disable (int cap) {

		glDisable (cap);

	}


	HL_PRIM void HL_NAME(hl_gl_disable) (int cap) {

		glDisable (cap);

	}


	void lime_gl_disable_vertex_attrib_array (int index) {

		glDisableVertexAttribArray (index);

	}


	HL_PRIM void HL_NAME(hl_gl_disable_vertex_attrib_array) (int index) {

		glDisableVertexAttribArray (index);

	}


	void lime_gl_draw_arrays (int mode, int first, int count) {

		glDrawArrays (mode, first, count);

	}


	HL_PRIM void HL_NAME(hl_gl_draw_arrays) (int mode, int first, int count) {

		glDrawArrays (mode, first, count);

	}


	void lime_gl_draw_arrays_instanced (int mode, int first, int count, int instanceCount) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawArraysInstanced) {
			glDrawArraysInstanced (mode, first, count, instanceCount);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_draw_arrays_instanced) (int mode, int first, int count, int instanceCount) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawArraysInstanced) {
			glDrawArraysInstanced (mode, first, count, instanceCount);
		}
		#endif

	}


	void lime_gl_draw_buffers (value buffers) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawBuffers) {
			GLsizei size = val_array_size (buffers);
			GLenum *_buffers = (GLenum*)alloca (size * sizeof(GLenum));

			for (int i = 0; i < size; i++) {

				_buffers[i] = val_int (val_array_i (buffers, i));

			}

			glDrawBuffers (size, _buffers);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_draw_buffers) (hl_varray* buffers) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawBuffers) {
			GLsizei size = buffers->size;
			glDrawBuffers (size, (GLenum*)hl_aptr (buffers, int));
		}
		#endif

	}


	void lime_gl_draw_elements (int mode, int count, int type, double offset) {

		glDrawElements (mode, count, type, (void*)DataPointerToAddress (offset));

	}


	HL_PRIM void HL_NAME(hl_gl_draw_elements) (int mode, int count, int type, double offset) {

		glDrawElements (mode, count, type, (void*)DataPointerToAddress (offset));

	}


	void lime_gl_draw_elements_instanced (int mode, int count, int type, double offset, int instanceCount) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawElementsInstanced) {
			glDrawElementsInstanced (mode, count, type, (void*)DataPointerToAddress (offset), instanceCount);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_draw_elements_instanced) (int mode, int count, int type, double offset, int instanceCount) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawElementsInstanced) {
			glDrawElementsInstanced (mode, count, type, (void*)DataPointerToAddress (offset), instanceCount);
		}
		#endif

	}


	void lime_gl_draw_range_elements (int mode, int start, int end, int count, int type, double offset) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawRangeElements) {
			glDrawRangeElements (mode, start, end, count, type, (void*)DataPointerToAddress (offset));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_draw_range_elements) (int mode, int start, int end, int count, int type, double offset) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glDrawRangeElements) {
			glDrawRangeElements (mode, start, end, count, type, (void*)DataPointerToAddress (offset));
		}
		#endif

	}


	void lime_gl_enable (int cap) {

		glEnable (cap);

	}


	HL_PRIM void HL_NAME(hl_gl_enable) (int cap) {

		glEnable (cap);

	}


	void lime_gl_enable_vertex_attrib_array (int index) {

		glEnableVertexAttribArray (index);

	}


	HL_PRIM void HL_NAME(hl_gl_enable_vertex_attrib_array) (int index) {

		glEnableVertexAttribArray (index);

	}


	void lime_gl_end_query (int target) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glEndQuery)) return;
		glEndQuery (target);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_end_query) (int target) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glEndQuery)) return;
		glEndQuery (target);
		#endif

	}


	void lime_gl_end_transform_feedback () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glEndTransformFeedback)) return;
		glEndTransformFeedback ();
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_end_transform_feedback) () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glEndTransformFeedback)) return;
		glEndTransformFeedback ();
		#endif

	}


	value lime_gl_fence_sync (int condition, int flags) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glFenceSync)) return alloc_null ();
		GLsync result = glFenceSync (condition, flags);
		value handle = CFFIPointer (result, gc_gl_object);

		// Registered as a sync, so that its finalizer queues it for deleting
		if (!val_is_null (handle)) {

			lock_gl_objects ();
			glObjectTypes[handle] = TYPE_SYNC;
			glObjectPtrs[handle] = result;
			glObjectScopes[handle] = gl_current_scope (TYPE_SYNC);
			gc_gl_mutex.Unlock ();

		}

		return handle;
		#else
		return alloc_null ();
		#endif

	}


	HL_PRIM HL_CFFIPointer* HL_NAME(hl_gl_fence_sync) (int condition, int flags) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glFenceSync)) return NULL;
		GLsync result = glFenceSync (condition, flags);
		HL_CFFIPointer* handle = HLCFFIPointer (result, (hl_finalizer)hl_gc_gl_object);

		// The finalizer is given the sync itself, so it is registered by that
		if (handle) {

			lock_gl_objects ();
			glObjectTypes[result] = TYPE_SYNC;
			glObjectPtrs[result] = result;
			glObjectScopes[result] = gl_current_scope (TYPE_SYNC);
			gc_gl_mutex.Unlock ();

		}

		return handle;
		#else
		return NULL;
		#endif

	}


	void lime_gl_finish () {

		glFinish ();

	}


	HL_PRIM void HL_NAME(hl_gl_finish) () {

		glFinish ();

	}


	void lime_gl_flush () {

		glFlush ();

	}


	HL_PRIM void HL_NAME(hl_gl_flush) () {

		glFlush ();

	}


	void lime_gl_framebuffer_renderbuffer (int target, int attachment, int renderbuffertarget, int renderbuffer) {

		glFramebufferRenderbuffer (target, attachment, renderbuffertarget, renderbuffer);

	}


	HL_PRIM void HL_NAME(hl_gl_framebuffer_renderbuffer) (int target, int attachment, int renderbuffertarget, int renderbuffer) {

		glFramebufferRenderbuffer (target, attachment, renderbuffertarget, renderbuffer);

	}


	void lime_gl_framebuffer_texture2D (int target, int attachment, int textarget, int texture, int level) {

		glFramebufferTexture2D (target, attachment, textarget, texture, level);

	}


	HL_PRIM void HL_NAME(hl_gl_framebuffer_texture2D) (int target, int attachment, int textarget, int texture, int level) {

		glFramebufferTexture2D (target, attachment, textarget, texture, level);

	}


	void lime_gl_framebuffer_texture_layer (int target, int attachment, int texture, int level, int layer) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glFramebufferTextureLayer) {
			glFramebufferTextureLayer (target, attachment, texture, level, layer);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_framebuffer_texture_layer) (int target, int attachment, int texture, int level, int layer) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glFramebufferTextureLayer) {
			glFramebufferTextureLayer (target, attachment, texture, level, layer);
		}
		#endif

	}


	void lime_gl_front_face (int face) {

		glFrontFace (face);

	}


	HL_PRIM void HL_NAME(hl_gl_front_face) (int face) {

		glFrontFace (face);

	}


	void lime_gl_generate_mipmap (int target) {

		glGenerateMipmap (target);

	}


	HL_PRIM void HL_NAME(hl_gl_generate_mipmap) (int target) {

		glGenerateMipmap (target);

	}


	value lime_gl_get_active_attrib (int program, int index) {

		// GL_ACTIVE_ATTRIBUTE_MAX_LENGTH names the query for the longest name, with its terminator
		GLint maxLength = 0;
		glGetProgramiv (program, GL_ACTIVE_ATTRIBUTE_MAX_LENGTH, &maxLength);

		std::string buffer (maxLength > 0 ? maxLength : 1, 0);
		GLsizei outLen = 0;
		GLint size = 0;
		GLenum type = 0;

		glGetActiveAttrib (program, index, (GLsizei)buffer.size (), &outLen, &size, &type, &buffer[0]);

		buffer.resize (outLen);

		value result = alloc_empty_object ();
		alloc_field (result, val_id ("size"), alloc_int (size));
		alloc_field (result, val_id ("type"), alloc_int (type));
		alloc_field (result, val_id ("name"), alloc_string (buffer.c_str ()));

		return result;

	}


	HL_PRIM vdynamic* HL_NAME(hl_gl_get_active_attrib) (int program, int index) {

		GLint maxLength = 0;
		glGetProgramiv (program, GL_ACTIVE_ATTRIBUTE_MAX_LENGTH, &maxLength);
		if (maxLength < 1) maxLength = 1;

		// The collector owns the name, as it does other strings given to Haxe
		char* name = (char*)hl_alloc_bytes (maxLength);
		GLsizei outLen = 0;
		GLint size = 0;
		GLenum type = 0;

		glGetActiveAttrib (program, index, maxLength, &outLen, &size, &type, name);
		name[outLen] = 0;

		const int id_size = hl_hash_utf8 ("size");
		const int id_type = hl_hash_utf8 ("type");
		const int id_name = hl_hash_utf8 ("name");

		vdynamic *result = (vdynamic*)hl_alloc_dynobj();
		hl_dyn_seti (result, id_size, &hlt_i32, size);
		hl_dyn_seti (result, id_type, &hlt_i32, type);
		hl_dyn_setp (result, id_name, &hlt_bytes, name);

		return result;

	}


	value lime_gl_get_active_uniform (int program, int index) {

		// GL_ACTIVE_UNIFORM_MAX_LENGTH names the query for the longest name, with its terminator
		GLint maxLength = 0;
		glGetProgramiv (program, GL_ACTIVE_UNIFORM_MAX_LENGTH, &maxLength);

		std::string buffer (maxLength > 0 ? maxLength : 1, 0);
		GLsizei outLen = 0;
		GLint size = 0;
		GLenum type = 0;

		glGetActiveUniform (program, index, (GLsizei)buffer.size (), &outLen, &size, &type, &buffer[0]);

		buffer.resize (outLen);

		value result = alloc_empty_object ();
		alloc_field (result, val_id ("size"), alloc_int (size));
		alloc_field (result, val_id ("type"), alloc_int (type));
		alloc_field (result, val_id ("name"), alloc_string (buffer.c_str ()));

		return result;

	}


	HL_PRIM vdynamic* HL_NAME(hl_gl_get_active_uniform) (int program, int index) {

		GLint maxLength = 0;
		glGetProgramiv (program, GL_ACTIVE_UNIFORM_MAX_LENGTH, &maxLength);
		if (maxLength < 1) maxLength = 1;

		// The collector owns the name, as it does other strings given to Haxe
		char* name = (char*)hl_alloc_bytes (maxLength);
		GLsizei outLen = 0;
		GLint size = 0;
		GLenum type = 0;

		glGetActiveUniform (program, index, maxLength, &outLen, &size, &type, name);
		name[outLen] = 0;

		const int id_size = hl_hash_utf8 ("size");
		const int id_type = hl_hash_utf8 ("type");
		const int id_name = hl_hash_utf8 ("name");

		vdynamic *result = (vdynamic*)hl_alloc_dynobj();
		hl_dyn_seti (result, id_size, &hlt_i32, size);
		hl_dyn_seti (result, id_type, &hlt_i32, type);
		hl_dyn_setp (result, id_name, &hlt_bytes, name);

		return result;

	}


	int lime_gl_get_active_uniform_blocki (int program, int uniformBlockIndex, int pname) {

		GLint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformBlockiv)) return 0;
		glGetActiveUniformBlockiv (program, uniformBlockIndex, pname, &param);
		#endif
		return param;

	}


	HL_PRIM int HL_NAME(hl_gl_get_active_uniform_blocki) (int program, int uniformBlockIndex, int pname) {

		GLint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformBlockiv)) return 0;
		glGetActiveUniformBlockiv (program, uniformBlockIndex, pname, &param);
		#endif
		return param;

	}


	void lime_gl_get_active_uniform_blockiv (int program, int uniformBlockIndex, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformBlockiv)) return;
		glGetActiveUniformBlockiv (program, uniformBlockIndex, pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_active_uniform_blockiv) (int program, int uniformBlockIndex, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformBlockiv)) return;
		glGetActiveUniformBlockiv (program, uniformBlockIndex, pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	value lime_gl_get_active_uniform_block_name (int program, int uniformBlockIndex) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformBlockiv) || LIME_GL_MISSING (glGetActiveUniformBlockName)) return alloc_null ();
		GLint length;
		glGetActiveUniformBlockiv (program, uniformBlockIndex, GL_UNIFORM_BLOCK_NAME_LENGTH, &length);

		std::string buffer (length, 0);

		glGetActiveUniformBlockName (program, uniformBlockIndex, length, 0, &buffer[0]);

		return alloc_string (buffer.c_str ());
		#else
		return alloc_null ();
		#endif

	}


	HL_PRIM vbyte* HL_NAME(hl_gl_get_active_uniform_block_name) (int program, int uniformBlockIndex) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformBlockiv) || LIME_GL_MISSING (glGetActiveUniformBlockName)) return NULL;
		GLint length;
		glGetActiveUniformBlockiv (program, uniformBlockIndex, GL_UNIFORM_BLOCK_NAME_LENGTH, &length);

		char* buffer = (char*)malloc (length + 1);

		glGetActiveUniformBlockName (program, uniformBlockIndex, length, 0, buffer);

		buffer[length] = '\0';
		return (vbyte*)buffer;
		#else
		return NULL;
		#endif

	}


	void lime_gl_get_active_uniformsiv (int program, value uniformIndices, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformsiv)) return;
		GLsizei size = val_array_size (uniformIndices);
		GLenum *_uniformIndices = (GLenum*)alloca (size * sizeof(GLenum));

		for (int i = 0; i < size; i++) {

			_uniformIndices[i] = val_int (val_array_i (uniformIndices, i));

		}

		glGetActiveUniformsiv (program, size, _uniformIndices, pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_active_uniformsiv) (int program, hl_varray* uniformIndices, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetActiveUniformsiv)) return;
		GLsizei size = uniformIndices->size;
		glGetActiveUniformsiv (program, size, (GLenum*)hl_aptr (uniformIndices, int), pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	value lime_gl_get_attached_shaders (int program) {

		GLsizei maxCount = 0;
		glGetProgramiv (program, GL_ATTACHED_SHADERS, &maxCount);

		if (!maxCount) {

			return alloc_null ();

		}

		GLsizei count = 0;
		GLuint* shaders = new GLuint[maxCount];

		glGetAttachedShaders (program, maxCount, &count, shaders);

		// As many as GL wrote
		value data = alloc_array (count);

		for (int i = 0; i < count; i++) {

			val_array_set_i (data, i, alloc_int (shaders[i]));

		}

		delete[] shaders;
		return data;

	}


	HL_PRIM varray* HL_NAME(hl_gl_get_attached_shaders) (int program) {

		GLsizei maxCount = 0;
		glGetProgramiv (program, GL_ATTACHED_SHADERS, &maxCount);

		if (!maxCount) {

			return NULL;

		}

		GLsizei count = 0;
		varray* data = hl_alloc_array (&hlt_i32, maxCount);

		glGetAttachedShaders (program, maxCount, &count, (GLuint*)hl_aptr (data, int));

		// As many as GL wrote
		data->size = count;
		return data;

	}


	int lime_gl_get_attrib_location (int program, HxString name) {

		return glGetAttribLocation (program, name.__s);

	}


	HL_PRIM int HL_NAME(hl_gl_get_attrib_location) (int program, hl_vstring* name) {

		return glGetAttribLocation (program, name ? hl_to_utf8 (name->bytes) : NULL);

	}


	bool lime_gl_get_boolean (int pname) {

		unsigned char params;
		glGetBooleanv (pname, &params);
		return params;

	}


	HL_PRIM bool HL_NAME(hl_gl_get_boolean) (int pname) {

		unsigned char params;
		glGetBooleanv (pname, &params);
		return params;

	}


	void lime_gl_get_booleanv (int pname, double params) {

		glGetBooleanv (pname, (unsigned char*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_booleanv) (int pname, double params) {

		glGetBooleanv (pname, (unsigned char*)DataPointerToAddress (params));

	}


	int lime_gl_get_buffer_parameteri (int target, int index) {

		GLint params = 0;
		glGetBufferParameteriv (target, index, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_buffer_parameteri) (int target, int index) {

		GLint params = 0;
		glGetBufferParameteriv (target, index, &params);
		return params;

	}


	void lime_gl_get_buffer_parameteri64v (int target, int index, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetBufferParameteri64v)) return;
		glGetBufferParameteri64v (target, index, (GLint64*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_buffer_parameteri64v) (int target, int index, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetBufferParameteri64v)) return;
		glGetBufferParameteri64v (target, index, (GLint64*)DataPointerToAddress (params));
		#endif

	}


	void lime_gl_get_buffer_parameteriv (int target, int index, double params) {

		glGetBufferParameteriv (target, index, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_buffer_parameteriv) (int target, int index, double params) {

		glGetBufferParameteriv (target, index, (GLint*)DataPointerToAddress (params));

	}


	double lime_gl_get_buffer_pointerv (int target, int pname) {

		uintptr_t result = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetBufferPointerv) glGetBufferPointerv (target, pname, (void**)&result);
		#endif
		return (double)result;

	}


	HL_PRIM double HL_NAME(hl_gl_get_buffer_pointerv) (int target, int pname) {

		uintptr_t result = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetBufferPointerv) glGetBufferPointerv (target, pname, (void**)&result);
		#endif
		return (double)result;

	}


	// OpenGL ES has no glGetBufferSubData, so there the range is read through a
	// mapping, as WebGL 2 does over OpenGL ES
	static void GetBufferSubData (int target, double offset, int size, double data) {

		#ifndef LIME_GLES
		glGetBufferSubData (target, (GLintptr)DataPointerToAddress (offset), size, (void*)DataPointerToAddress (data));
		#elif defined (LIME_GLES3_API)
		if (!glMapBufferRange || size <= 0) return;

		void* mapped = glMapBufferRange (target, (GLintptr)DataPointerToAddress (offset), size, GL_MAP_READ_BIT);

		if (mapped) {

			memcpy ((void*)DataPointerToAddress (data), mapped, size);
			glUnmapBuffer (target);

		}
		#endif

	}


	void lime_gl_get_buffer_sub_data (int target, double offset, int size, double data) {

		GetBufferSubData (target, offset, size, data);

	}


	HL_PRIM void HL_NAME(hl_gl_get_buffer_sub_data) (int target, double offset, int size, double data) {

		GetBufferSubData (target, offset, size, data);

	}


	value lime_gl_get_context_attributes () {

		value result = alloc_empty_object ();

		alloc_field (result, val_id ("alpha"), alloc_bool (true));
		alloc_field (result, val_id ("depth"), alloc_bool (true));
		alloc_field (result, val_id ("stencil"), alloc_bool (true));
		alloc_field (result, val_id ("antialias"), alloc_bool (true));

		return result;

	}


	HL_PRIM vdynamic* HL_NAME(hl_gl_get_context_attributes) () {

		const int id_alpha = hl_hash_utf8 ("alpha");
		const int id_depth = hl_hash_utf8 ("depth");
		const int id_stencil = hl_hash_utf8 ("stencil");
		const int id_antialias = hl_hash_utf8 ("antialias");

		// TODO: Handle if depth and stencil are disabled

		vdynamic *result = (vdynamic*)hl_alloc_dynobj();
		hl_dyn_seti (result, id_alpha, &hlt_bool, true);
		hl_dyn_seti (result, id_depth, &hlt_bool, true);
		hl_dyn_seti (result, id_stencil, &hlt_bool, true);
		hl_dyn_seti (result, id_antialias, &hlt_bool, true);

		return result;

	}


	int lime_gl_get_error () {

		return glGetError ();

	}


	HL_PRIM int HL_NAME(hl_gl_get_error) () {

		return glGetError ();

	}


	value lime_gl_get_extension (HxString name) {

		#if (defined (HX_LINUX) || defined (HX_WINDOWS) || defined (HX_MACOS)) && !defined (NATIVE_TOOLKIT_SDL_ANGLE) && !defined (RASPBERRYPI)
		if (!glDebugMessageCallback_ptr && strcmp (name.__s, "KHR_debug") == 0) {

			glDebugMessageCallback_ptr = (GL_DebugMessageCallback_Func)SDL_GL_GetProcAddress ("glDebugMessageCallback");

			if (!glDebugMessageCallback_ptr) {

				glDebugMessageCallback_ptr = (GL_DebugMessageCallback_Func)SDL_GL_GetProcAddress ("glDebugMessageCallbackKHR");

			}

			if (glDebugMessageCallback_ptr) {

				glDebugMessageCallback_ptr ((GLDEBUGPROCARB)gl_debug_callback, NULL);

			}

		}
		#endif

		// void *result = 0;

		// #ifdef LIME_SDL
		// result = SDL_GL_GetProcAddress (name.__s);
		// #endif

		// if (result) {

		// 	static bool init = false;
		// 	static vkind functionKind;

		// 	if (!init) {

		// 		init = true;
		// 		kind_share (&functionKind, "function");

		// 	}

		// 	return alloc_abstract (functionKind, result);

		// }

		return alloc_null ();

	}


	HL_PRIM vdynamic* HL_NAME(hl_gl_get_extension) (hl_vstring* name) {

		if (name == NULL) return NULL;

		#if (defined (HX_LINUX) || defined (HX_WINDOWS) || defined (HX_MACOS)) && !defined (NATIVE_TOOLKIT_SDL_ANGLE) && !defined (RASPBERRYPI)
		if (!glDebugMessageCallback_ptr && strcmp (hl_to_utf8 (name->bytes), "KHR_debug") == 0) {

			glDebugMessageCallback_ptr = (GL_DebugMessageCallback_Func)SDL_GL_GetProcAddress ("glDebugMessageCallback");

			if (!glDebugMessageCallback_ptr) {

				glDebugMessageCallback_ptr = (GL_DebugMessageCallback_Func)SDL_GL_GetProcAddress ("glDebugMessageCallbackKHR");

			}

			if (glDebugMessageCallback_ptr) {

				glDebugMessageCallback_ptr ((GLDEBUGPROCARB)gl_debug_callback, NULL);

			}

		}
		#endif

		// void *result = 0;

		// #ifdef LIME_SDL
		// result = SDL_GL_GetProcAddress (name.__s);
		// #endif

		// if (result) {

		// 	static bool init = false;
		// 	static vkind functionKind;

		// 	if (!init) {

		// 		init = true;
		// 		kind_share (&functionKind, "function");

		// 	}

		// 	return alloc_abstract (functionKind, result);

		// }

		return NULL;

	}


	float lime_gl_get_float (int pname) {

		GLfloat params;
		glGetFloatv (pname, &params);
		return params;

	}


	HL_PRIM float HL_NAME(hl_gl_get_float) (int pname) {

		GLfloat params;
		glGetFloatv (pname, &params);
		return params;

	}


	void lime_gl_get_floatv (int pname, double params) {

		glGetFloatv (pname, (GLfloat*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_floatv) (int pname, double params) {

		glGetFloatv (pname, (GLfloat*)DataPointerToAddress (params));

	}


	int lime_gl_get_frag_data_location (int program, HxString name) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetFragDataLocation)) return 0;
		return glGetFragDataLocation (program, name.__s);
		#else
		return 0;
		#endif

	}


	HL_PRIM int HL_NAME(hl_gl_get_frag_data_location) (int program, hl_vstring* name) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetFragDataLocation)) return 0;
		return glGetFragDataLocation (program, name ? hl_to_utf8 (name->bytes) : NULL);
		#else
		return 0;
		#endif

	}


	int lime_gl_get_framebuffer_attachment_parameteri (int target, int attachment, int pname) {

		GLint params = 0;
		glGetFramebufferAttachmentParameteriv (target, attachment, pname, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_framebuffer_attachment_parameteri) (int target, int attachment, int pname) {

		GLint params = 0;
		glGetFramebufferAttachmentParameteriv (target, attachment, pname, &params);
		return params;

	}


	void lime_gl_get_framebuffer_attachment_parameteriv (int target, int attachment, int pname, double params) {

		glGetFramebufferAttachmentParameteriv (target, attachment, pname, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_framebuffer_attachment_parameteriv) (int target, int attachment, int pname, double params) {

		glGetFramebufferAttachmentParameteriv (target, attachment, pname, (GLint*)DataPointerToAddress (params));

	}


	int lime_gl_get_integer (int pname) {

		GLint params;
		glGetIntegerv (pname, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_integer) (int pname) {

		GLint params;
		glGetIntegerv (pname, &params);
		return params;

	}


	void lime_gl_get_integer64v (int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetInteger64v)) return;
		glGetInteger64v (pname, (GLint64*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_integer64v) (int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetInteger64v)) return;
		glGetInteger64v (pname, (GLint64*)DataPointerToAddress (params));
		#endif

	}


	void lime_gl_get_integer64i_v (int pname, int index, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetInteger64i_v)) return;
		glGetInteger64i_v (pname, index, (GLint64*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_integer64i_v) (int pname, int index, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetInteger64i_v)) return;
		glGetInteger64i_v (pname, index, (GLint64*)DataPointerToAddress (params));
		#endif

	}


	void lime_gl_get_integerv (int pname, double params) {

		glGetIntegerv (pname, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_integerv) (int pname, double params) {

		glGetIntegerv (pname, (GLint*)DataPointerToAddress (params));

	}


	void lime_gl_get_integeri_v (int pname, int index, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetIntegeri_v)) return;
		glGetIntegeri_v (pname, index, (GLint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_integeri_v) (int pname, int index, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetIntegeri_v)) return;
		glGetIntegeri_v (pname, index, (GLint*)DataPointerToAddress (params));
		#endif

	}


	void lime_gl_get_internalformativ (int target, int internalformat, int pname, int bufSize, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetInternalformativ)) return;
		glGetInternalformativ (target, internalformat, pname, (GLsizei)bufSize, (GLint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_internalformativ) (int target, int internalformat, int pname, int bufSize, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetInternalformativ)) return;
		glGetInternalformativ (target, internalformat, pname, (GLsizei)bufSize, (GLint*)DataPointerToAddress (params));
		#endif

	}


	void lime_gl_get_program_binary (int program, int binaryFormat, value bytes) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetProgramiv) || LIME_GL_MISSING (glGetProgramBinary)) return;
		GLint size = 0;
		glGetProgramiv (program, GL_PROGRAM_BINARY_LENGTH, &size);

		if (size > 0) {

			Bytes _bytes (bytes);
			_bytes.Resize (size);

			glGetProgramBinary (program, size, &size, (GLenum*)&binaryFormat, _bytes.b);

		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_program_binary) (int program, int binaryFormat, Bytes* bytes) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetProgramiv) || LIME_GL_MISSING (glGetProgramBinary)) return;
		GLint size = 0;
		glGetProgramiv (program, GL_PROGRAM_BINARY_LENGTH, &size);

		if (size > 0) {

			bytes->Resize (size);

			glGetProgramBinary (program, size, &size, (GLenum*)&binaryFormat, bytes->b);

		}
		#endif

	}


	value lime_gl_get_program_info_log (int handle) {

		GLuint program = handle;

		GLint logSize = 0;
		glGetProgramiv (program, GL_INFO_LOG_LENGTH, &logSize);

		if (logSize == 0) {

			return alloc_null ();

		}

		std::string buffer (logSize, 0);

		glGetProgramInfoLog (program, logSize, 0, &buffer[0]);

		return alloc_string (buffer.c_str ());

	}


	HL_PRIM vbyte* HL_NAME(hl_gl_get_program_info_log) (int handle) {

		GLuint program = handle;

		GLint logSize = 0;
		glGetProgramiv (program, GL_INFO_LOG_LENGTH, &logSize);

		if (logSize == 0) {

			return NULL;

		}

		char* buffer = (char*)malloc (logSize + 1);

		glGetProgramInfoLog (program, logSize, 0, buffer);

		buffer[logSize] = '\0';
		return (vbyte*)buffer;

	}


	int lime_gl_get_programi (int program, int pname) {

		GLint params = 0;
		glGetProgramiv (program, pname, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_programi) (int program, int pname) {

		GLint params = 0;
		glGetProgramiv (program, pname, &params);
		return params;

	}


	void lime_gl_get_programiv (int program, int pname, double params) {

		glGetProgramiv (program, pname, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_programiv) (int program, int pname, double params) {

		glGetProgramiv (program, pname, (GLint*)DataPointerToAddress (params));

	}


	int lime_gl_get_queryi (int target, int pname) {

		GLint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryiv)) return 0;
		glGetQueryiv (target, pname, &param);
		#endif
		return param;

	}


	HL_PRIM int HL_NAME(hl_gl_get_queryi) (int target, int pname) {

		GLint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryiv)) return 0;
		glGetQueryiv (target, pname, &param);
		#endif
		return param;

	}


	void lime_gl_get_queryiv (int target, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryiv)) return;
		glGetQueryiv (target, pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_queryiv) (int target, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryiv)) return;
		glGetQueryiv (target, pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	int lime_gl_get_query_objectui (int query, int pname) {

		GLuint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryObjectuiv)) return 0;
		glGetQueryObjectuiv (query, pname, &param);
		#endif
		return param;

	}


	HL_PRIM int HL_NAME(hl_gl_get_query_objectui) (int query, int pname) {

		GLuint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryObjectuiv)) return 0;
		glGetQueryObjectuiv (query, pname, &param);
		#endif
		return param;

	}


	void lime_gl_get_query_objectuiv (int query, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryObjectuiv)) return;
		glGetQueryObjectuiv (query, pname, (GLuint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_query_objectuiv) (int query, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetQueryObjectuiv)) return;
		glGetQueryObjectuiv (query, pname, (GLuint*)DataPointerToAddress (params));
		#endif

	}


	int lime_gl_get_renderbuffer_parameteri (int target, int pname) {

		GLint param = 0;
		glGetRenderbufferParameteriv (target, pname, &param);
		return param;

	}


	HL_PRIM int HL_NAME(hl_gl_get_renderbuffer_parameteri) (int target, int pname) {

		GLint param = 0;
		glGetRenderbufferParameteriv (target, pname, &param);
		return param;

	}


	void lime_gl_get_renderbuffer_parameteriv (int target, int pname, double params) {

		glGetRenderbufferParameteriv (target, pname, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_renderbuffer_parameteriv) (int target, int pname, double params) {

		glGetRenderbufferParameteriv (target, pname, (GLint*)DataPointerToAddress (params));

	}


	float lime_gl_get_sampler_parameterf (int sampler, int pname) {

		GLfloat param = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameterfv) {
			glGetSamplerParameterfv (sampler, pname, &param);
		}
		#endif
		return param;

	}


	HL_PRIM float HL_NAME(hl_gl_get_sampler_parameterf) (int sampler, int pname) {

		GLfloat param = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameterfv) {
			glGetSamplerParameterfv (sampler, pname, &param);
		}
		#endif
		return param;

	}


	void lime_gl_get_sampler_parameterfv (int sampler, int pname, double params) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameterfv) {
			glGetSamplerParameterfv (sampler, pname, (GLfloat*)DataPointerToAddress (params));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_sampler_parameterfv) (int sampler, int pname, double params) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameterfv) {
			glGetSamplerParameterfv (sampler, pname, (GLfloat*)DataPointerToAddress (params));
		}
		#endif

	}


	int lime_gl_get_sampler_parameteri (int sampler, int pname) {

		GLint param = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameteriv) {
			glGetSamplerParameteriv (sampler, pname, &param);
		}
		#endif
		return param;

	}


	HL_PRIM int HL_NAME(hl_gl_get_sampler_parameteri) (int sampler, int pname) {

		GLint param = 0;
		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameteriv) {
			glGetSamplerParameteriv (sampler, pname, &param);
		}
		#endif
		return param;

	}


	void lime_gl_get_sampler_parameteriv (int sampler, int pname, double params) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameteriv) {
			glGetSamplerParameteriv (sampler, pname, (GLint*)DataPointerToAddress (params));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_sampler_parameteriv) (int sampler, int pname, double params) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glGetSamplerParameteriv) {
			glGetSamplerParameteriv (sampler, pname, (GLint*)DataPointerToAddress (params));
		}
		#endif

	}


	value lime_gl_get_shader_info_log (int handle) {

		GLuint shader = handle;

		GLint logSize = 0;
		glGetShaderiv (shader, GL_INFO_LOG_LENGTH, &logSize);

		if (logSize == 0) {

			return alloc_null ();

		}

		std::string buffer (logSize, 0);
		GLint writeSize;
		glGetShaderInfoLog (shader, logSize, &writeSize, &buffer[0]);

		return alloc_string (buffer.c_str ());

	}


	HL_PRIM vbyte* HL_NAME(hl_gl_get_shader_info_log) (int handle) {

		GLuint shader = handle;

		GLint logSize = 0;
		glGetShaderiv (shader, GL_INFO_LOG_LENGTH, &logSize);

		if (logSize == 0) {

			return NULL;

		}

		char* buffer = (char*)malloc (logSize + 1);
		GLint writeSize;
		glGetShaderInfoLog (shader, logSize, &writeSize, buffer);

		buffer[logSize] = '\0';
		return (vbyte*)buffer;

	}


	int lime_gl_get_shaderi (int shader, int pname) {

		GLint params = 0;
		glGetShaderiv (shader, pname, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_shaderi) (int shader, int pname) {

		GLint params = 0;
		glGetShaderiv (shader, pname, &params);
		return params;

	}


	void lime_gl_get_shaderiv (int shader, int pname, double params) {

		glGetShaderiv (shader, pname, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_shaderiv) (int shader, int pname, double params) {

		glGetShaderiv (shader, pname, (GLint*)DataPointerToAddress (params));

	}


	value lime_gl_get_shader_precision_format (int shadertype, int precisiontype) {

		#ifdef LIME_GLES

		GLint range[2];
		GLint precision;

		glGetShaderPrecisionFormat (shadertype, precisiontype, range, &precision);

		value result = alloc_empty_object ();
		alloc_field (result, val_id ("rangeMin"), alloc_int (range[0]));
		alloc_field (result, val_id ("rangeMax"), alloc_int (range[1]));
		alloc_field (result, val_id ("precision"), alloc_int (precision));
		return result;

		#else

		return alloc_null ();

		#endif

	}


	HL_PRIM vdynamic* HL_NAME(hl_gl_get_shader_precision_format) (int shadertype, int precisiontype) {

		#ifdef LIME_GLES

		GLint range[2];
		GLint precision;

		glGetShaderPrecisionFormat (shadertype, precisiontype, range, &precision);

		const int id_rangeMin = hl_hash_utf8 ("rangeMin");
		const int id_rangeMax = hl_hash_utf8 ("rangeMax");
		const int id_precision = hl_hash_utf8 ("precision");

		vdynamic *result = (vdynamic*)hl_alloc_dynobj();
		hl_dyn_seti (result, id_rangeMin, &hlt_i32, range[0]);
		hl_dyn_seti (result, id_rangeMax, &hlt_i32, range[1]);
		hl_dyn_seti (result, id_precision, &hlt_i32, precision);
		return result;

		#else

		return NULL;

		#endif

	}


	value lime_gl_get_shader_source (int shader) {

		GLint len = 0;
		glGetShaderiv (shader, GL_SHADER_SOURCE_LENGTH, &len);

		if (len == 0) {

			return alloc_null ();

		}

		char *buf = new char[len + 1];
		glGetShaderSource (shader, len + 1, 0, buf);
		value result = alloc_string (buf);

		delete [] buf;

		return result;

	}


	HL_PRIM vbyte* HL_NAME(hl_gl_get_shader_source) (int shader) {

		GLint len = 0;
		glGetShaderiv (shader, GL_SHADER_SOURCE_LENGTH, &len);

		if (len == 0) {

			return NULL;

		}

		char *result = new char[len + 1];
		glGetShaderSource (shader, len, 0, result);

		result[len] = '\0';
		return (vbyte*)result;

	}


	value lime_gl_get_string (int pname) {

		const char* val = (const char*)glGetString (pname);

		if (val) {

			return alloc_string (val);

		} else {

			return alloc_null ();

		}

	}


	HL_PRIM vbyte* HL_NAME(hl_gl_get_string) (int pname) {

		const char* val = (const char*)glGetString (pname);

		if (val) {

			int size = strlen (val);
			char* result = (char*)malloc (size + 1);
			memcpy (result, val, size);
			result[size] = '\0';
			return (vbyte*)result;

		} else {

			return NULL;

		}

	}


	value lime_gl_get_stringi (int pname, int index) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetStringi)) return alloc_null ();
		const char* val = (const char*)glGetStringi (pname, index);

		if (val) {

			return alloc_string (val);

		} else {

			return alloc_null ();

		}
		#else
		return alloc_null ();
		#endif

	}


	HL_PRIM vbyte* HL_NAME(hl_gl_get_stringi) (int pname, int index) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetStringi)) return NULL;
		const char* val = (const char*)glGetStringi (pname, index);

		if (val) {

			int size = strlen (val);
			char* result = (char*)malloc (size + 1);
			memcpy (result, val, size);
			result[size] = '\0';
			return (vbyte*)result;

		} else {

			return NULL;

		}
		#else
		return NULL;
		#endif

	}


	// glGetSynciv, which these left out (#2677)
	int lime_gl_get_sync_parameteri (value sync, int pname) {

		GLint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetSynciv) || val_is_null (sync)) return 0;
		glGetSynciv ((GLsync)val_data (sync), pname, 1, NULL, &param);
		#endif
		return param;

	}


	HL_PRIM int HL_NAME(hl_gl_get_sync_parameteri) (HL_CFFIPointer* sync, int pname) {

		GLint param = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetSynciv) || !sync) return 0;
		glGetSynciv ((GLsync)sync->ptr, pname, 1, NULL, &param);
		#endif
		return param;

	}


	void lime_gl_get_sync_parameteriv (value sync, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetSynciv) || val_is_null (sync)) return;
		glGetSynciv ((GLsync)val_data (sync), pname, 1, NULL, (GLint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_sync_parameteriv) (HL_CFFIPointer* sync, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetSynciv) || !sync) return;
		glGetSynciv ((GLsync)sync->ptr, pname, 1, NULL, (GLint*)DataPointerToAddress (params));
		#endif

	}


	float lime_gl_get_tex_parameterf (int target, int pname) {

		GLfloat params = 0;
		glGetTexParameterfv (target, pname, &params);
		return params;

	}


	HL_PRIM float HL_NAME(hl_gl_get_tex_parameterf) (int target, int pname) {

		GLfloat params = 0;
		glGetTexParameterfv (target, pname, &params);
		return params;

	}


	void lime_gl_get_tex_parameterfv (int target, int pname, double params) {

		glGetTexParameterfv (target, pname, (GLfloat*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_tex_parameterfv) (int target, int pname, double params) {

		glGetTexParameterfv (target, pname, (GLfloat*)DataPointerToAddress (params));

	}


	int lime_gl_get_tex_parameteri (int target, int pname) {

		GLint params = 0;
		glGetTexParameteriv (target, pname, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_tex_parameteri) (int target, int pname) {

		GLint params = 0;
		glGetTexParameteriv (target, pname, &params);
		return params;

	}


	void lime_gl_get_tex_parameteriv (int target, int pname, double params) {

		glGetTexParameteriv (target, pname, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_tex_parameteriv) (int target, int pname, double params) {

		glGetTexParameteriv (target, pname, (GLint*)DataPointerToAddress (params));

	}


	value lime_gl_get_transform_feedback_varying (int program, int index) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetProgramiv) || LIME_GL_MISSING (glGetTransformFeedbackVarying)) return alloc_null ();
		value result = alloc_empty_object ();

		GLint maxLength = 0;
		glGetProgramiv (program, GL_TRANSFORM_FEEDBACK_VARYING_MAX_LENGTH, &maxLength);

		GLsizei outLen = 0;
		GLsizei size = 0;
		GLenum type = 0;

		std::string buffer (maxLength, 0);

		glGetTransformFeedbackVarying (program, index, maxLength, &outLen, &size, &type, &buffer[0]);

		buffer.resize (outLen);

		alloc_field (result, val_id ("size"), alloc_int (size));
		alloc_field (result, val_id ("type"), alloc_int (type));
		alloc_field (result, val_id ("name"), alloc_string (buffer.c_str ()));

		return result;
		#else
		return alloc_null ();
		#endif

	}


	HL_PRIM vdynamic* HL_NAME(hl_gl_get_transform_feedback_varying) (int program, int index) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetProgramiv) || LIME_GL_MISSING (glGetTransformFeedbackVarying)) return NULL;
		GLint maxLength = 0;
		glGetProgramiv (program, GL_TRANSFORM_FEEDBACK_VARYING_MAX_LENGTH, &maxLength);

		GLsizei outLen = 0;
		GLsizei size = 0;
		GLenum type = 0;

		std::vector<char> buffer (maxLength > 0 ? maxLength : 1, 0);

		glGetTransformFeedbackVarying (program, index, (GLsizei)buffer.size (), &outLen, &size, &type, &buffer[0]);

		// The name GL wrote, in memory the collector owns, where the pointer to
		// it was copied, into memory no one freed (#2646)
		vbyte* _buffer = hl_alloc_bytes (outLen + 1);
		memcpy (_buffer, &buffer[0], outLen);
		_buffer[outLen] = 0;

		const int id_size = hl_hash_utf8 ("size");
		const int id_type = hl_hash_utf8 ("type");
		const int id_name = hl_hash_utf8 ("name");

		vdynamic *result = (vdynamic*)hl_alloc_dynobj();
		hl_dyn_seti (result, id_size, &hlt_i32, size);
		hl_dyn_seti (result, id_type, &hlt_i32, type);
		hl_dyn_setp (result, id_name, &hlt_bytes, _buffer);

		return result;
		#else
		return NULL;
		#endif

	}


	float lime_gl_get_uniformf (int program, int location) {

		GLfloat params = 0;
		glGetUniformfv (program, location, &params);
		return params;

	}


	HL_PRIM float HL_NAME(hl_gl_get_uniformf) (int program, int location) {

		GLfloat params = 0;
		glGetUniformfv (program, location, &params);
		return params;

	}


	void lime_gl_get_uniformfv (int program, int location, double params) {

		glGetUniformfv (program, location, (GLfloat*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_uniformfv) (int program, int location, double params) {

		glGetUniformfv (program, location, (GLfloat*)DataPointerToAddress (params));

	}


	int lime_gl_get_uniformi (int program, int location) {

		GLint params = 0;
		glGetUniformiv (program, location, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_uniformi) (int program, int location) {

		GLint params = 0;
		glGetUniformiv (program, location, &params);
		return params;

	}


	void lime_gl_get_uniformiv (int program, int location, double params) {

		glGetUniformiv (program, location, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_uniformiv) (int program, int location, double params) {

		glGetUniformiv (program, location, (GLint*)DataPointerToAddress (params));

	}


	int lime_gl_get_uniformui (int program, int location) {

		GLuint params = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetUniformuiv)) return 0;
		glGetUniformuiv (program, location, &params);
		#endif
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_uniformui) (int program, int location) {

		GLuint params = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetUniformuiv)) return 0;
		glGetUniformuiv (program, location, &params);
		#endif
		return params;

	}


	void lime_gl_get_uniformuiv (int program, int location, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetUniformuiv)) return;
		glGetUniformuiv (program, location, (GLuint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_uniformuiv) (int program, int location, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetUniformuiv)) return;
		glGetUniformuiv (program, location, (GLuint*)DataPointerToAddress (params));
		#endif

	}


	int lime_gl_get_uniform_block_index (int program, HxString uniformBlockName) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetUniformBlockIndex)) return 0;
		return glGetUniformBlockIndex (program, uniformBlockName.__s);
		#else
		return 0;
		#endif

	}


	HL_PRIM int HL_NAME(hl_gl_get_uniform_block_index) (int program, hl_vstring* uniformBlockName) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetUniformBlockIndex)) return 0;
		return glGetUniformBlockIndex (program, uniformBlockName ? hl_to_utf8 (uniformBlockName->bytes) : NULL);
		#else
		return 0;
		#endif

	}


	int lime_gl_get_uniform_location (int program, HxString name) {

		return glGetUniformLocation (program, name.__s);

	}


	HL_PRIM int HL_NAME(hl_gl_get_uniform_location) (int program, hl_vstring* name) {

		return glGetUniformLocation (program, name ? hl_to_utf8 (name->bytes) : NULL);

	}


	float lime_gl_get_vertex_attribf (int index, int pname) {

		GLfloat params = 0;
		glGetVertexAttribfv (index, pname, &params);
		return params;

	}


	HL_PRIM float HL_NAME(hl_gl_get_vertex_attribf) (int index, int pname) {

		GLfloat params = 0;
		glGetVertexAttribfv (index, pname, &params);
		return params;

	}


	void lime_gl_get_vertex_attribfv (int index, int pname, double params) {

		glGetVertexAttribfv (index, pname, (GLfloat*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_vertex_attribfv) (int index, int pname, double params) {

		glGetVertexAttribfv (index, pname, (GLfloat*)DataPointerToAddress (params));

	}


	int lime_gl_get_vertex_attribi (int index, int pname) {

		GLint params = 0;
		glGetVertexAttribiv (index, pname, &params);
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_vertex_attribi) (int index, int pname) {

		GLint params = 0;
		glGetVertexAttribiv (index, pname, &params);
		return params;

	}


	void lime_gl_get_vertex_attribiv (int index, int pname, double params) {

		glGetVertexAttribiv (index, pname, (GLint*)DataPointerToAddress (params));

	}


	HL_PRIM void HL_NAME(hl_gl_get_vertex_attribiv) (int index, int pname, double params) {

		glGetVertexAttribiv (index, pname, (GLint*)DataPointerToAddress (params));

	}


	int lime_gl_get_vertex_attribii (int index, int pname) {

		GLint params = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIiv)) return 0;
		glGetVertexAttribIiv (index, pname, &params);
		#endif
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_vertex_attribii) (int index, int pname) {

		GLint params = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIiv)) return 0;
		glGetVertexAttribIiv (index, pname, &params);
		#endif
		return params;

	}


	void lime_gl_get_vertex_attribiiv (int index, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIiv)) return;
		glGetVertexAttribIiv (index, pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_vertex_attribiiv) (int index, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIiv)) return;
		glGetVertexAttribIiv (index, pname, (GLint*)DataPointerToAddress (params));
		#endif

	}


	int lime_gl_get_vertex_attribiui (int index, int pname) {

		GLuint params = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIuiv)) return 0;
		glGetVertexAttribIuiv (index, pname, &params);
		#endif
		return params;

	}


	HL_PRIM int HL_NAME(hl_gl_get_vertex_attribiui) (int index, int pname) {

		GLuint params = 0;
		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIuiv)) return 0;
		glGetVertexAttribIuiv (index, pname, &params);
		#endif
		return params;

	}


	void lime_gl_get_vertex_attribiuiv (int index, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIuiv)) return;
		glGetVertexAttribIuiv (index, pname, (GLuint*)DataPointerToAddress (params));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_get_vertex_attribiuiv) (int index, int pname, double params) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glGetVertexAttribIuiv)) return;
		glGetVertexAttribIuiv (index, pname, (GLuint*)DataPointerToAddress (params));
		#endif

	}


	double lime_gl_get_vertex_attrib_pointerv (int index, int pname) {

		uintptr_t result = 0;
		glGetVertexAttribPointerv (index, pname, (void**)&result);
		return (double)result;

	}


	HL_PRIM double HL_NAME(hl_gl_get_vertex_attrib_pointerv) (int index, int pname) {

		uintptr_t result = 0;
		glGetVertexAttribPointerv (index, pname, (void**)&result);
		return (double)result;

	}


	void lime_gl_hint (int target, int mode) {

		glHint (target, mode);

	}


	HL_PRIM void HL_NAME(hl_gl_hint) (int target, int mode) {

		glHint (target, mode);

	}


	void lime_gl_invalidate_framebuffer (int target, value attachments) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glInvalidateFramebuffer) {
			GLint size = val_array_size (attachments);
			GLenum *_attachments = (GLenum*)alloca (size * sizeof(GLenum));

			for (int i = 0; i < size; i++) {

				_attachments[i] = val_int (val_array_i (attachments, i));

			}

			glInvalidateFramebuffer (target, size, _attachments);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_invalidate_framebuffer) (int target, varray* attachments) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glInvalidateFramebuffer) {
			GLint size = attachments->size;
			glInvalidateFramebuffer (target, size, (GLenum*)hl_aptr (attachments, int));
		}
		#endif

	}


	void lime_gl_invalidate_sub_framebuffer (int target, value attachments, int x, int y, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glInvalidateSubFramebuffer) {
			GLint size = val_array_size (attachments);
			GLenum *_attachments = (GLenum*)alloca (size * sizeof(GLenum));

			for (int i = 0; i < size; i++) {

				_attachments[i] = val_int (val_array_i (attachments, i));

			}

			glInvalidateSubFramebuffer (target, size, _attachments, x, y, width, height);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_invalidate_sub_framebuffer) (int target, varray* attachments, int x, int y, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glInvalidateSubFramebuffer) {
			GLint size = attachments->size;
			glInvalidateSubFramebuffer (target, size, (GLenum*)hl_aptr (attachments, int), x, y, width, height);
		}
		#endif

	}


	bool lime_gl_is_buffer (int handle) {

		return glIsBuffer (handle);

	}


	HL_PRIM bool HL_NAME(hl_gl_is_buffer) (int handle) {

		return glIsBuffer (handle);

	}


	bool lime_gl_is_enabled (int cap) {

		return glIsEnabled (cap);

	}


	HL_PRIM bool HL_NAME(hl_gl_is_enabled) (int cap) {

		return glIsEnabled (cap);

	}


	bool lime_gl_is_framebuffer (int handle) {

		return glIsFramebuffer (handle);

	}


	HL_PRIM bool HL_NAME(hl_gl_is_framebuffer) (int handle) {

		return glIsFramebuffer (handle);

	}


	bool lime_gl_is_program (int handle) {

		return glIsProgram (handle);

	}


	HL_PRIM bool HL_NAME(hl_gl_is_program) (int handle) {

		return glIsProgram (handle);

	}


	bool lime_gl_is_query (int handle) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glIsQuery)) return false;
		return glIsQuery (handle);
		#else
		return false;
		#endif

	}


	HL_PRIM bool HL_NAME(hl_gl_is_query) (int handle) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glIsQuery)) return false;
		return glIsQuery (handle);
		#else
		return false;
		#endif

	}


	bool lime_gl_is_renderbuffer (int handle) {

		return glIsRenderbuffer (handle);

	}


	HL_PRIM bool HL_NAME(hl_gl_is_renderbuffer) (int handle) {

		return glIsRenderbuffer (handle);

	}


	bool lime_gl_is_sampler (int handle) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		return glIsSampler ? glIsSampler (handle) : false;
		#else
		return false;
		#endif

	}


	HL_PRIM bool HL_NAME(hl_gl_is_sampler) (int handle) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		return glIsSampler ? glIsSampler (handle) : false;
		#else
		return false;
		#endif

	}


	bool lime_gl_is_shader (int handle) {

		return glIsShader (handle);

	}


	HL_PRIM bool HL_NAME(hl_gl_is_shader) (int handle) {

		return glIsShader (handle);

	}


	bool lime_gl_is_sync (value handle) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glIsSync)) return false;
		if (val_is_null (handle)) return false;
		return glIsSync ((GLsync)val_data (handle));
		#else
		return false;
		#endif

	}


	HL_PRIM bool HL_NAME(hl_gl_is_sync) (HL_CFFIPointer* handle) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glIsSync)) return false;
		if (!handle) return false;
		return glIsSync ((GLsync)handle->ptr);
		#else
		return false;
		#endif

	}


	bool lime_gl_is_texture (int handle) {

		return glIsTexture (handle);

	}


	HL_PRIM bool HL_NAME(hl_gl_is_texture) (int handle) {

		return glIsTexture (handle);

	}


	bool lime_gl_is_transform_feedback (int handle) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glIsTransformFeedback)) return false;
		return glIsTransformFeedback (handle);
		#else
		return false;
		#endif

	}


	HL_PRIM bool HL_NAME(hl_gl_is_transform_feedback) (int handle) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glIsTransformFeedback)) return false;
		return glIsTransformFeedback (handle);
		#else
		return false;
		#endif

	}


	bool lime_gl_is_vertex_array (int handle) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glIsVertexArrayAPPLE) {
			return glIsVertexArrayAPPLE (handle);
		}
		else
		#endif
		if (glIsVertexArray) {
			return glIsVertexArray (handle);
		}

		return false;
		#else
		return false;
		#endif

	}


	HL_PRIM bool HL_NAME(hl_gl_is_vertex_array) (int handle) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		#if defined (HX_MACOS) && !defined (NATIVE_TOOLKIT_SDL_ANGLE)
		if (glIsVertexArrayAPPLE) {
			return glIsVertexArrayAPPLE (handle);
		}
		else
		#endif
		if (glIsVertexArray) {
			return glIsVertexArray (handle);
		}

		return false;
		#else
		return false;
		#endif

	}


	void lime_gl_line_width (float width) {

		glLineWidth (width);

	}


	HL_PRIM void HL_NAME(hl_gl_line_width) (float width) {

		glLineWidth (width);

	}


	// Desktop OpenGL only; OpenGL ES and WebGL draw polygons filled
	void lime_gl_polygon_mode (int face, int mode) {

		#ifndef LIME_GLES
		// Loaded at run time on desktop, as other functions OpenGL ES lacks
		if (glPolygonMode) glPolygonMode (face, mode);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_polygon_mode) (int face, int mode) {

		#ifndef LIME_GLES
		// Loaded at run time on desktop, as other functions OpenGL ES lacks
		if (glPolygonMode) glPolygonMode (face, mode);
		#endif

	}


	void lime_gl_link_program (int program) {

		glLinkProgram (program);

	}


	HL_PRIM void HL_NAME(hl_gl_link_program) (int program) {

		glLinkProgram (program);

	}


	double lime_gl_map_buffer_range (int target, double offset, int length, int access) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glMapBufferRange) return DataPointerFromAddress ((uintptr_t)glMapBufferRange (target, (GLintptr)DataPointerToAddress (offset), length, access));
		#endif
		return 0;

	}


	HL_PRIM double HL_NAME(hl_gl_map_buffer_range) (int target, double offset, int length, int access) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glMapBufferRange) return DataPointerFromAddress ((uintptr_t)glMapBufferRange (target, (GLintptr)DataPointerToAddress (offset), length, access));
		#endif
		return 0;

	}


	// Whether an explicit delete of an object one context alone can use, made
	// in a context that isn't current, is left for that context, queued as a
	// collected one is, and dropped with it if it goes first. The delete ran
	// in whichever context was current, deleting another object of that name
	// there (#2639)
	static bool gl_object_defer_delete (void* object) {

		bool deferred = false;

		lock_gl_objects ();

		std::map<void*, GLObjectType>::iterator type = glObjectTypes.find (object);

		if (type != glObjectTypes.end () && gl_type_is_per_context (type->second)) {

			std::map<void*, int>::iterator scope = glObjectScopes.find (object);
			int objectScope = scope != glObjectScopes.end () ? scope->second : 0;

			if (objectScope != gl_current_scope (type->second)) {

				gc_gl_queue_object (object);
				deferred = true;

			}

		}

		gc_gl_mutex.Unlock ();

		return deferred;

	}


	bool lime_gl_object_defer_delete (value object) {

		return gl_object_defer_delete (object);

	}


	HL_PRIM bool HL_NAME(hl_gl_object_defer_delete) (void* object) {

		return gl_object_defer_delete (object);

	}


	void lime_gl_object_deregister (value object) {

		value handle = 0;

		lock_gl_objects ();

		gl_forget_object (object);

		if (glObjectPtrs.find (object) != glObjectPtrs.end ()) {

			handle = (value)glObjectPtrs[object];
			glObjectPtrs.erase (object);

		}

		gc_gl_mutex.Unlock ();

		// Outside the lock, as the collector keeps its finalizers under a lock of its own
		if (handle) val_gc (handle, 0);

	}


	HL_PRIM void HL_NAME(hl_gl_object_deregister) (void* object) {

		lock_gl_objects ();

		gl_forget_object (object);

		if (glObjectPtrs.find (object) != glObjectPtrs.end ()) {

			HL_CFFIPointer* handle = (HL_CFFIPointer*)glObjectPtrs[object];
			handle->finalizer = NULL;
			//delete handle;
			glObjectPtrs.erase (object);

		}

		gc_gl_mutex.Unlock ();

	}


	value lime_gl_object_from_id (int id, int type) {

		GLObjectType _type = (GLObjectType)type;
		value object = 0;

		lock_gl_objects ();

		std::map<std::pair<int, GLuint>, void*>& objects = glObjects[_type];
		std::map<std::pair<int, GLuint>, void*>::iterator found = objects.find (std::make_pair (gl_current_scope (_type), (GLuint)id));
		if (found != objects.end ()) object = (value)found->second;

		gc_gl_mutex.Unlock ();

		return object ? object : alloc_null ();

	}


	HL_PRIM void* HL_NAME(hl_gl_object_from_id) (int id, int type) {

		GLObjectType _type = (GLObjectType)type;
		void* object = NULL;

		lock_gl_objects ();

		std::map<std::pair<int, GLuint>, void*>& objects = glObjects[_type];
		std::map<std::pair<int, GLuint>, void*>::iterator found = objects.find (std::make_pair (gl_current_scope (_type), (GLuint)id));
		if (found != objects.end ()) object = found->second;

		gc_gl_mutex.Unlock ();

		return object;

	}


	value lime_gl_object_register (int id, int type, value object) {

		GLObjectType _type = (GLObjectType)type;
		value handle = CFFIPointer (object, gc_gl_object);

		//if (glObjects[_type].find (id) != glObjects[_type].end ()) {
			//
			//value otherObject = glObjects[_type][id];
			//if (otherObject == object) return;
			//
			//glObjectTypes.erase (otherObject);
			//glObjectIDs.erase (object);
			//
			//val_gc (otherObject, 0);
			//
		//}

		// The handle is made first, outside the lock, as making it may collect
		lock_gl_objects ();

		int scope = gl_current_scope (_type);
		glObjectTypes[object] = (GLObjectType)type;
		glObjectIDs[object] = id;
		glObjectScopes[object] = scope;
		glObjects[_type][std::make_pair (scope, (GLuint)id)] = object;
		glObjectPtrs[object] = handle;

		gc_gl_mutex.Unlock ();

		return handle;

	}


	HL_PRIM HL_CFFIPointer* HL_NAME(hl_gl_object_register) (int id, int type, void* object) {

		GLObjectType _type = (GLObjectType)type;
		HL_CFFIPointer* handle = HLCFFIPointer ((vobj*)object, (hl_finalizer)hl_gc_gl_object);

		//if (glObjects[_type].find (id) != glObjects[_type].end ()) {
			//
			//value otherObject = glObjects[_type][id];
			//if (otherObject == object) return;
			//
			//glObjectTypes.erase (otherObject);
			//glObjectIDs.erase (object);
			//
			//val_gc (otherObject, 0);
			//
		//}

		// The handle is made first, outside the lock, as making it may collect
		lock_gl_objects ();

		int scope = gl_current_scope (_type);
		glObjectTypes[object] = (GLObjectType)type;
		glObjectIDs[object] = id;
		glObjectScopes[object] = scope;
		glObjects[_type][std::make_pair (scope, (GLuint)id)] = object;
		glObjectPtrs[object] = handle;

		gc_gl_mutex.Unlock ();

		return handle;

	}


	void lime_gl_pause_transform_feedback () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glPauseTransformFeedback)) return;
		glPauseTransformFeedback ();
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_pause_transform_feedback) () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glPauseTransformFeedback)) return;
		glPauseTransformFeedback ();
		#endif

	}


	void lime_gl_pixel_storei (int pname, int param) {

		glPixelStorei (pname, param);

	}


	HL_PRIM void HL_NAME(hl_gl_pixel_storei) (int pname, int param) {

		glPixelStorei (pname, param);

	}


	void lime_gl_polygon_offset (float factor, float units) {

		glPolygonOffset (factor, units);

	}


	HL_PRIM void HL_NAME(hl_gl_polygon_offset) (float factor, float units) {

		glPolygonOffset (factor, units);

	}


	void lime_gl_program_binary (int program, int binaryFormat, double binary, int length) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glProgramBinary)) return;
		glProgramBinary (program, binaryFormat, (void*)DataPointerToAddress (binary), length);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_program_binary) (int program, int binaryFormat, double binary, int length) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glProgramBinary)) return;
		glProgramBinary (program, binaryFormat, (void*)DataPointerToAddress (binary), length);
		#endif

	}


	void lime_gl_program_parameteri (int program, int pname, int value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glProgramParameteri)) return;
		glProgramParameteri (program, pname, value);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_program_parameteri) (int program, int pname, int value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glProgramParameteri)) return;
		glProgramParameteri (program, pname, value);
		#endif

	}


	void lime_gl_read_buffer (int src) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glReadBuffer) {
			glReadBuffer (src);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_read_buffer) (int src) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glReadBuffer) {
			glReadBuffer (src);
		}
		#endif

	}


	void lime_gl_read_pixels (int x, int y, int width, int height, int format, int type, double pixels) {

		#ifdef EMSCRIPTEN
		if (format == LIME_GL_BGRA_EXT && type == GL_UNSIGNED_BYTE) {
			void* dest = (void*) DataPointerToAddress (pixels);
			if (dest != NULL && width > 0 && height > 0) {
				glReadPixels (x, y, width, height, GL_RGBA, type, dest);
				lime_gl_swap_rb_in_place (dest, (size_t) width * (size_t) height);
				return;
			}
		}
		#endif

		glReadPixels (x, y, width, height, format, type, (void*)DataPointerToAddress (pixels));

	}


	HL_PRIM void HL_NAME(hl_gl_read_pixels) (int x, int y, int width, int height, int format, int type, double pixels) {

		glReadPixels (x, y, width, height, format, type, (void*)DataPointerToAddress (pixels));

	}


	void lime_gl_release_shader_compiler () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glReleaseShaderCompiler)) return;
		glReleaseShaderCompiler ();
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_release_shader_compiler) () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glReleaseShaderCompiler)) return;
		glReleaseShaderCompiler ();
		#endif

	}


	void lime_gl_renderbuffer_storage (int target, int internalformat, int width, int height) {

		glRenderbufferStorage (target, internalformat, width, height);

	}


	HL_PRIM void HL_NAME(hl_gl_renderbuffer_storage) (int target, int internalformat, int width, int height) {

		glRenderbufferStorage (target, internalformat, width, height);

	}


	void lime_gl_renderbuffer_storage_multisample (int target, int samples, int internalformat, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glRenderbufferStorageMultisample) {
			glRenderbufferStorageMultisample (target, samples, internalformat, width, height);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_renderbuffer_storage_multisample) (int target, int samples, int internalformat, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glRenderbufferStorageMultisample) {
			glRenderbufferStorageMultisample (target, samples, internalformat, width, height);
		}
		#endif

	}


	void lime_gl_resume_transform_feedback () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glResumeTransformFeedback)) return;
		glResumeTransformFeedback ();
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_resume_transform_feedback) () {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glResumeTransformFeedback)) return;
		glResumeTransformFeedback ();
		#endif

	}


	void lime_gl_sample_coverage (float val, bool invert) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glSampleCoverage)) return;
		glSampleCoverage (val, invert);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_sample_coverage) (float val, bool invert) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glSampleCoverage)) return;
		glSampleCoverage (val, invert);
		#endif

	}


	void lime_gl_sampler_parameterf (int sampler, int pname, float param) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glSamplerParameterf) {
			glSamplerParameterf (sampler, pname, param);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_sampler_parameterf) (int sampler, int pname, float param) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glSamplerParameterf) {
			glSamplerParameterf (sampler, pname, param);
		}
		#endif

	}


	void lime_gl_sampler_parameteri (int sampler, int pname, int param) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glSamplerParameteri) {
			glSamplerParameteri (sampler, pname, param);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_sampler_parameteri) (int sampler, int pname, int param) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glSamplerParameteri) {
			glSamplerParameteri (sampler, pname, param);
		}
		#endif

	}


	void lime_gl_scissor (int x, int y, int width, int height) {

		glScissor (x, y, width, height);

	}


	HL_PRIM void HL_NAME(hl_gl_scissor) (int x, int y, int width, int height) {

		glScissor (x, y, width, height);

	}


	void lime_gl_shader_binary (value shaders, int binaryformat, double binary, int length) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glShaderBinary)) return;
		GLsizei size = val_array_size (shaders);
		GLenum *_shaders = (GLenum*)alloca (size * sizeof(GLenum));

		for (int i = 0; i < size; i++) {

			_shaders[i] = val_int (val_array_i (shaders, i));

		}

		glShaderBinary (size, _shaders, binaryformat, (void*)DataPointerToAddress (binary), length);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_shader_binary) (varray* shaders, int binaryformat, double binary, int length) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glShaderBinary)) return;
		GLsizei size = shaders->size;
		glShaderBinary (size, (GLenum*)hl_aptr (shaders, int), binaryformat, (void*)DataPointerToAddress (binary), length);
		#endif

	}


	void lime_gl_shader_source (int handle, HxString source) {

		// As UTF-8, where hxcpp keeps a string beyond ASCII as UTF-16 (#2528)
		const char* _source = hxs_utf8 (source, nullptr);
		glShaderSource (handle, 1, &_source, 0);

	}


	HL_PRIM void HL_NAME(hl_gl_shader_source) (int handle, hl_vstring* source) {

		const char* _source = source ? hl_to_utf8 (source->bytes) : NULL;
		glShaderSource (handle, 1, (const char**)&_source, 0);

	}


	void lime_gl_stencil_func (int func, int ref, int mask) {

		glStencilFunc (func, ref, mask);

	}


	HL_PRIM void HL_NAME(hl_gl_stencil_func) (int func, int ref, int mask) {

		glStencilFunc (func, ref, mask);

	}


	void lime_gl_stencil_func_separate (int face, int func, int ref, int mask) {

		glStencilFuncSeparate (face, func, ref, mask);

	}


	HL_PRIM void HL_NAME(hl_gl_stencil_func_separate) (int face, int func, int ref, int mask) {

		glStencilFuncSeparate (face, func, ref, mask);

	}


	void lime_gl_stencil_mask (int mask) {

		glStencilMask (mask);

	}


	HL_PRIM void HL_NAME(hl_gl_stencil_mask) (int mask) {

		glStencilMask (mask);

	}


	void lime_gl_stencil_mask_separate (int face, int mask) {

		glStencilMaskSeparate (face, mask);

	}


	HL_PRIM void HL_NAME(hl_gl_stencil_mask_separate) (int face, int mask) {

		glStencilMaskSeparate (face, mask);

	}


	void lime_gl_stencil_op (int sfail, int dpfail, int dppass) {

		glStencilOp (sfail, dpfail, dppass);

	}


	HL_PRIM void HL_NAME(hl_gl_stencil_op) (int sfail, int dpfail, int dppass) {

		glStencilOp (sfail, dpfail, dppass);

	}


	void lime_gl_stencil_op_separate (int face, int sfail, int dpfail, int dppass) {

		glStencilOpSeparate (face, sfail, dpfail, dppass);

	}


	HL_PRIM void HL_NAME(hl_gl_stencil_op_separate) (int face, int sfail, int dpfail, int dppass) {

		glStencilOpSeparate (face, sfail, dpfail, dppass);

	}


	void lime_gl_tex_image_2d (int target, int level, int internalformat, int width, int height, int border, int format, int type, double data) {

		#ifdef EMSCRIPTEN
		if (format == LIME_GL_BGRA_EXT && type == GL_UNSIGNED_BYTE) {
			const void* src = (const void*) DataPointerToAddress (data);
			GLint internalRGBA = (internalformat == LIME_GL_BGRA_EXT) ? GL_RGBA : internalformat;
			if (src != NULL && width > 0 && height > 0) {
				const void* swapped = lime_gl_swap_rb (src, (size_t) width * (size_t) height);
				glTexImage2D (target, level, internalRGBA, width, height, border, GL_RGBA, type, swapped);
			} else {
				glTexImage2D (target, level, internalRGBA, width, height, border, GL_RGBA, type, NULL);
			}
			return;
		}
		if (internalformat == LIME_GL_BGRA_EXT) internalformat = GL_RGBA;
		#endif

		glTexImage2D (target, level, internalformat, width, height, border, format, type, (void*)DataPointerToAddress (data));

	}


	HL_PRIM void HL_NAME(hl_gl_tex_image_2d) (int target, int level, int internalformat, int width, int height, int border, int format, int type, double data) {

		glTexImage2D (target, level, internalformat, width, height, border, format, type, (void*)DataPointerToAddress (data));

	}


	void lime_gl_tex_image_3d (int target, int level, int internalformat, int width, int height, int depth, int border, int format, int type, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexImage3D) {
			glTexImage3D (target, level, internalformat, width, height, depth, border, format, type, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_tex_image_3d) (int target, int level, int internalformat, int width, int height, int depth, int border, int format, int type, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexImage3D) {
			glTexImage3D (target, level, internalformat, width, height, depth, border, format, type, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	void lime_gl_tex_parameterf (int target, int pname, float param) {

		glTexParameterf (target, pname, param);

	}


	HL_PRIM void HL_NAME(hl_gl_tex_parameterf) (int target, int pname, float param) {

		glTexParameterf (target, pname, param);

	}


	void lime_gl_tex_parameteri (int target, int pname, int param) {

		glTexParameterf (target, pname, param);

	}


	HL_PRIM void HL_NAME(hl_gl_tex_parameteri) (int target, int pname, int param) {

		glTexParameterf (target, pname, param);

	}


	void lime_gl_tex_storage_2d (int target, int level, int internalformat, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexStorage2D) {
			glTexStorage2D (target, level, internalformat, width, height);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_tex_storage_2d) (int target, int level, int internalformat, int width, int height) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexStorage2D) {
			glTexStorage2D (target, level, internalformat, width, height);
		}
		#endif

	}


	void lime_gl_tex_storage_3d (int target, int level, int internalformat, int width, int height, int depth) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexStorage3D) {
			glTexStorage3D (target, level, internalformat, width, height, depth);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_tex_storage_3d) (int target, int level, int internalformat, int width, int height, int depth) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexStorage3D) {
			glTexStorage3D (target, level, internalformat, width, height, depth);
		}
		#endif

	}


	void lime_gl_tex_sub_image_2d (int target, int level, int xoffset, int yoffset, int width, int height, int format, int type, double data) {

		#ifdef EMSCRIPTEN
		if (format == LIME_GL_BGRA_EXT && type == GL_UNSIGNED_BYTE) {
			const void* src = (const void*) DataPointerToAddress (data);
			if (src != NULL && width > 0 && height > 0) {
				const void* swapped = lime_gl_swap_rb (src, (size_t) width * (size_t) height);
				glTexSubImage2D (target, level, xoffset, yoffset, width, height, GL_RGBA, type, swapped);
				return;
			}
		}
		#endif

		glTexSubImage2D (target, level, xoffset, yoffset, width, height, format, type, (void*)DataPointerToAddress (data));

	}


	HL_PRIM void HL_NAME(hl_gl_tex_sub_image_2d) (int target, int level, int xoffset, int yoffset, int width, int height, int format, int type, double data) {

		glTexSubImage2D (target, level, xoffset, yoffset, width, height, format, type, (void*)DataPointerToAddress (data));

	}


	void lime_gl_tex_sub_image_3d (int target, int level, int xoffset, int yoffset, int zoffset, int width, int height, int depth, int format, int type, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexSubImage3D) {
			glTexSubImage3D (target, level, xoffset, yoffset, zoffset, width, height, depth, format, type, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_tex_sub_image_3d) (int target, int level, int xoffset, int yoffset, int zoffset, int width, int height, int depth, int format, int type, double data) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glTexSubImage3D) {
			glTexSubImage3D (target, level, xoffset, yoffset, zoffset, width, height, depth, format, type, (void*)DataPointerToAddress (data));
		}
		#endif

	}


	void lime_gl_transform_feedback_varyings (int program, value varyings, int bufferMode) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glTransformFeedbackVaryings)) return;
		// A pointer for each name, where the array was sized for GLenums, half a
		// pointer each on 64-bit (#2646)
		GLsizei size = val_array_size (varyings);
		std::vector<const char*> _varyings (size);

		for (int i = 0; i < size; i++) {

			_varyings[i] = val_string (val_array_i (varyings, i));

		}

		glTransformFeedbackVaryings (program, size, size > 0 ? &_varyings[0] : NULL, bufferMode);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_transform_feedback_varyings) (int program, varray* varyings, int bufferMode) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glTransformFeedbackVaryings)) return;
		// The names as UTF-8, where the array's own contents were passed (#2646)
		GLsizei size = varyings ? varyings->size : 0;
		std::vector<const char*> _varyings (size);

		for (int i = 0; i < size; i++) {

			hl_vstring* name = hl_aptr (varyings, hl_vstring*)[i];
			_varyings[i] = name ? (const char*)hl_to_utf8 ((const uchar*)name->bytes) : "";

		}

		glTransformFeedbackVaryings (program, size, size > 0 ? &_varyings[0] : NULL, bufferMode);
		#endif

	}


	void lime_gl_uniform1f (int location, float v0) {

		glUniform1f (location, v0);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform1f) (int location, float v0) {

		glUniform1f (location, v0);

	}


	void lime_gl_uniform1fv (int location, int count, double _value) {

		glUniform1fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform1fv) (int location, int count, double _value) {

		glUniform1fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform1i (int location, int v0) {

		glUniform1i (location, v0);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform1i) (int location, int v0) {

		glUniform1i (location, v0);

	}


	void lime_gl_uniform1iv (int location, int count, double _value) {

		glUniform1iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform1iv) (int location, int count, double _value) {

		glUniform1iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform1ui (int location, int v0) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform1ui)) return;
		glUniform1ui (location, v0);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform1ui) (int location, int v0) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform1ui)) return;
		glUniform1ui (location, v0);
		#endif

	}


	void lime_gl_uniform1uiv (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform1uiv)) return;
		glUniform1uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform1uiv) (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform1uiv)) return;
		glUniform1uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform2f (int location, float v0, float v1) {

		glUniform2f (location, v0, v1);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform2f) (int location, float v0, float v1) {

		glUniform2f (location, v0, v1);

	}


	void lime_gl_uniform2fv (int location, int count, double _value) {

		glUniform2fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform2fv) (int location, int count, double _value) {

		glUniform2fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform2i (int location, int v0, int v1) {

		glUniform2i (location, v0, v1);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform2i) (int location, int v0, int v1) {

		glUniform2i (location, v0, v1);

	}


	void lime_gl_uniform2iv (int location, int count, double _value) {

		glUniform2iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform2iv) (int location, int count, double _value) {

		glUniform2iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform2ui (int location, int v0, int v1) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform2ui)) return;
		glUniform2ui (location, v0, v1);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform2ui) (int location, int v0, int v1) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform2ui)) return;
		glUniform2ui (location, v0, v1);
		#endif

	}


	void lime_gl_uniform2uiv (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform2uiv)) return;
		glUniform2uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform2uiv) (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform2uiv)) return;
		glUniform2uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform3f (int location, float v0, float v1, float v2) {

		glUniform3f (location, v0, v1, v2);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform3f) (int location, float v0, float v1, float v2) {

		glUniform3f (location, v0, v1, v2);

	}


	void lime_gl_uniform3fv (int location, int count, double _value) {

		glUniform3fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform3fv) (int location, int count, double _value) {

		glUniform3fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform3i (int location, int v0, int v1, int v2) {

		glUniform3i (location, v0, v1, v2);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform3i) (int location, int v0, int v1, int v2) {

		glUniform3i (location, v0, v1, v2);

	}


	void lime_gl_uniform3iv (int location, int count, double _value) {

		glUniform3iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform3iv) (int location, int count, double _value) {

		glUniform3iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform3ui (int location, int v0, int v1, int v2) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform3ui)) return;
		glUniform3ui (location, v0, v1, v2);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform3ui) (int location, int v0, int v1, int v2) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform3ui)) return;
		glUniform3ui (location, v0, v1, v2);
		#endif

	}


	void lime_gl_uniform3uiv (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform3uiv)) return;
		glUniform3uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform3uiv) (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform3uiv)) return;
		glUniform3uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform4f (int location, float v0, float v1, float v2, float v3) {

		glUniform4f (location, v0, v1, v2, v3);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform4f) (int location, float v0, float v1, float v2, float v3) {

		glUniform4f (location, v0, v1, v2, v3);

	}


	void lime_gl_uniform4fv (int location, int count, double _value) {

		glUniform4fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform4fv) (int location, int count, double _value) {

		glUniform4fv (location, count, (GLfloat*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform4i (int location, int v0, int v1, int v2, int v3) {

		glUniform4i (location, v0, v1, v2, v3);

	}


	HL_PRIM void HL_NAME(hl_gl_uniform4i) (int location, int v0, int v1, int v2, int v3) {

		glUniform4i (location, v0, v1, v2, v3);

	}


	void lime_gl_uniform4iv (int location, int count, double _value) {

		glUniform4iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform4iv) (int location, int count, double _value) {

		glUniform4iv (location, count, (GLint*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform4ui (int location, int v0, int v1, int v2, int v3) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform4ui)) return;
		glUniform4ui (location, v0, v1, v2, v3);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform4ui) (int location, int v0, int v1, int v2, int v3) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform4ui)) return;
		glUniform4ui (location, v0, v1, v2, v3);
		#endif

	}


	void lime_gl_uniform4uiv (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform4uiv)) return;
		glUniform4uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform4uiv) (int location, int count, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniform4uiv)) return;
		glUniform4uiv (location, count, (GLuint*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform_block_binding (int program, int uniformBlockIndex, int uniformBlockBinding) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformBlockBinding)) return;
		glUniformBlockBinding (program, uniformBlockIndex, uniformBlockBinding);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_block_binding) (int program, int uniformBlockIndex, int uniformBlockBinding) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformBlockBinding)) return;
		glUniformBlockBinding (program, uniformBlockIndex, uniformBlockBinding);
		#endif

	}


	void lime_gl_uniform_matrix2fv (int location, int count, bool transpose, double _value) {

		glUniformMatrix2fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix2fv) (int location, int count, bool transpose, double _value) {

		glUniformMatrix2fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform_matrix2x3fv (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix2x3fv)) return;
		glUniformMatrix2x3fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix2x3fv) (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix2x3fv)) return;
		glUniformMatrix2x3fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform_matrix2x4fv (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix2x4fv)) return;
		glUniformMatrix2x4fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix2x4fv) (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix2x4fv)) return;
		glUniformMatrix2x4fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform_matrix3fv (int location, int count, bool transpose, double _value) {

		glUniformMatrix3fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix3fv) (int location, int count, bool transpose, double _value) {

		glUniformMatrix3fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform_matrix3x2fv (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix3x2fv)) return;
		glUniformMatrix3x2fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix3x2fv) (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix3x2fv)) return;
		glUniformMatrix3x2fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform_matrix3x4fv (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix3x4fv)) return;
		glUniformMatrix3x4fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix3x4fv) (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix3x4fv)) return;
		glUniformMatrix3x4fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform_matrix4fv (int location, int count, bool transpose, double _value) {

		glUniformMatrix4fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix4fv) (int location, int count, bool transpose, double _value) {

		glUniformMatrix4fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));

	}


	void lime_gl_uniform_matrix4x2fv (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix4x2fv)) return;
		glUniformMatrix4x2fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix4x2fv) (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix4x2fv)) return;
		glUniformMatrix4x2fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	void lime_gl_uniform_matrix4x3fv (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix4x3fv)) return;
		glUniformMatrix4x3fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_uniform_matrix4x3fv) (int location, int count, bool transpose, double _value) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glUniformMatrix4x3fv)) return;
		glUniformMatrix4x3fv (location, count, transpose, (GLfloat*)DataPointerToAddress (_value));
		#endif

	}


	bool lime_gl_unmap_buffer (int target) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glUnmapBuffer) return glUnmapBuffer (target);
		#endif
		return false;

	}


	HL_PRIM bool HL_NAME(hl_gl_unmap_buffer) (int target) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glUnmapBuffer) return glUnmapBuffer (target);
		#endif
		return false;

	}


	void lime_gl_use_program (int handle) {

		glUseProgram (handle);

	}


	HL_PRIM void HL_NAME(hl_gl_use_program) (int handle) {

		glUseProgram (handle);

	}


	void lime_gl_validate_program (int handle) {

		glValidateProgram (handle);

	}


	HL_PRIM void HL_NAME(hl_gl_validate_program) (int handle) {

		glValidateProgram (handle);

	}


	void lime_gl_vertex_attrib_divisor (int index, int divisor) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glVertexAttribDivisor) {
			glVertexAttribDivisor (index, divisor);
		}
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib_divisor) (int index, int divisor) {

		#if defined (LIME_GLES3_API) || !defined (LIME_GLES)
		if (glVertexAttribDivisor) {
			glVertexAttribDivisor (index, divisor);
		}
		#endif

	}


	void lime_gl_vertex_attrib_ipointer (int index, int size, int type, int stride, double offset) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribIPointer)) return;
		glVertexAttribIPointer (index, size, type, stride, (void*)DataPointerToAddress (offset));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib_ipointer) (int index, int size, int type, int stride, double offset) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribIPointer)) return;
		glVertexAttribIPointer (index, size, type, stride, (void*)DataPointerToAddress (offset));
		#endif

	}


	void lime_gl_vertex_attrib_pointer (int index, int size, int type, bool normalized, int stride, double offset) {

		glVertexAttribPointer (index, size, type, normalized, stride, (void*)DataPointerToAddress (offset));

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib_pointer) (int index, int size, int type, bool normalized, int stride, double offset) {

		glVertexAttribPointer (index, size, type, normalized, stride, (void*)DataPointerToAddress (offset));

	}


	void lime_gl_vertex_attribi4i (int index, int v0, int v1, int v2, int v3) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4i)) return;
		glVertexAttribI4i (index, v0, v1, v2, v3);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attribi4i) (int index, int v0, int v1, int v2, int v3) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4i)) return;
		glVertexAttribI4i (index, v0, v1, v2, v3);
		#endif

	}


	void lime_gl_vertex_attribi4iv (int index, double v) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4iv)) return;
		glVertexAttribI4iv (index, (GLint*)DataPointerToAddress (v));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attribi4iv) (int index, double v) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4iv)) return;
		glVertexAttribI4iv (index, (GLint*)DataPointerToAddress (v));
		#endif

	}


	void lime_gl_vertex_attribi4ui (int index, int v0, int v1, int v2, int v3) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4ui)) return;
		glVertexAttribI4ui (index, v0, v1, v2, v3);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attribi4ui) (int index, int v0, int v1, int v2, int v3) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4ui)) return;
		glVertexAttribI4ui (index, v0, v1, v2, v3);
		#endif

	}


	void lime_gl_vertex_attribi4uiv (int index, double v) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4uiv)) return;
		glVertexAttribI4uiv (index, (GLuint*)DataPointerToAddress (v));
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attribi4uiv) (int index, double v) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glVertexAttribI4uiv)) return;
		glVertexAttribI4uiv (index, (GLuint*)DataPointerToAddress (v));
		#endif

	}


	void lime_gl_vertex_attrib1f (int index, float v0) {

		glVertexAttrib1f (index, v0);

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib1f) (int index, float v0) {

		glVertexAttrib1f (index, v0);

	}


	void lime_gl_vertex_attrib1fv (int index, double v) {

		glVertexAttrib1fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib1fv) (int index, double v) {

		glVertexAttrib1fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	void lime_gl_vertex_attrib2f (int index, float v0, float v1) {

		glVertexAttrib2f (index, v0, v1);

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib2f) (int index, float v0, float v1) {

		glVertexAttrib2f (index, v0, v1);

	}


	void lime_gl_vertex_attrib2fv (int index, double v) {

		glVertexAttrib2fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib2fv) (int index, double v) {

		glVertexAttrib2fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	void lime_gl_vertex_attrib3f (int index, float v0, float v1, float v2) {

		glVertexAttrib3f (index, v0, v1, v2);

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib3f) (int index, float v0, float v1, float v2) {

		glVertexAttrib3f (index, v0, v1, v2);

	}


	void lime_gl_vertex_attrib3fv (int index, double v) {

		glVertexAttrib3fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib3fv) (int index, double v) {

		glVertexAttrib3fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	void lime_gl_vertex_attrib4f (int index, float v0, float v1, float v2, float v3) {

		glVertexAttrib4f (index, v0, v1, v2, v3);

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib4f) (int index, float v0, float v1, float v2, float v3) {

		glVertexAttrib4f (index, v0, v1, v2, v3);

	}


	void lime_gl_vertex_attrib4fv (int index, double v) {

		glVertexAttrib4fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib4fv) (int index, double v) {

		glVertexAttrib4fv (index, (GLfloat*)DataPointerToAddress (v));

	}


	void lime_gl_bind_vertex_buffer (int bindingindex, int buffer, double offset, int stride)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glBindVertexBuffer) {
			glBindVertexBuffer (bindingindex, buffer, (GLintptr)(uintptr_t)offset, stride);
		}
		#endif
	}


	HL_PRIM void HL_NAME(hl_gl_bind_vertex_buffer) (int bindingindex, int buffer, double offset, int stride)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glBindVertexBuffer) {
			glBindVertexBuffer (bindingindex, buffer, (GLintptr)(uintptr_t)offset, stride);
		}
		#endif
	}


	void lime_gl_vertex_attrib_format (int attribindex, int size, int type, bool normalized, int relativeoffset)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribFormat) {
			glVertexAttribFormat (attribindex, size, type, normalized, relativeoffset);
		}
		#endif
	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib_format) (int attribindex, int size, int type, bool normalized, int relativeoffset)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribFormat) {
			glVertexAttribFormat (attribindex, size, type, normalized, relativeoffset);
		}
		#endif
	}


	void lime_gl_vertex_attrib_iformat (int attribindex, int size, int type, int relativeoffset)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribIFormat) {
			glVertexAttribIFormat (attribindex, size, type, relativeoffset);
		}
		#endif
	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib_iformat) (int attribindex, int size, int type, int relativeoffset)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribIFormat) {
			glVertexAttribIFormat (attribindex, size, type, relativeoffset);
		}
		#endif
	}


	void lime_gl_vertex_attrib_lformat (int attribindex, int size, int type, int relativeoffset)
	{
		#if !defined (LIME_GLES) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribLFormat) {
			glVertexAttribLFormat (attribindex, size, type, relativeoffset);
		}
		#endif
	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib_lformat) (int attribindex, int size, int type, int relativeoffset)
	{
		#if !defined (LIME_GLES) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribLFormat) {
			glVertexAttribLFormat (attribindex, size, type, relativeoffset);
		}
		#endif
	}


	void lime_gl_vertex_attrib_binding (int attribindex, int bindingindex)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribBinding) {
			glVertexAttribBinding (attribindex, bindingindex);
		}
		#endif
	}


	HL_PRIM void HL_NAME(hl_gl_vertex_attrib_binding) (int attribindex, int bindingindex)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexAttribBinding) {
			glVertexAttribBinding (attribindex, bindingindex);
		}
		#endif
	}


	void lime_gl_vertex_binding_divisor (int bindingindex, int divisor)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexBindingDivisor) {
			glVertexBindingDivisor (bindingindex, divisor);
		}
		#endif
	}


	HL_PRIM void HL_NAME(hl_gl_vertex_binding_divisor) (int bindingindex, int divisor)
	{
		#if (defined (LIME_GLES3_API) || !defined (LIME_GLES)) && !defined (HX_MACOS) && !defined (IPHONE) && !defined (APPLETV)
		if (glVertexBindingDivisor) {
			glVertexBindingDivisor (bindingindex, divisor);
		}
		#endif
	}


	void lime_gl_viewport (int x, int y, int width, int height) {

		glViewport (x, y, width, height);

	}


	HL_PRIM void HL_NAME(hl_gl_viewport) (int x, int y, int width, int height) {

		glViewport (x, y, width, height);

	}


	void lime_gl_wait_sync (value sync, int flags, int timeoutA, int timeoutB) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glWaitSync)) return;
		GLuint64 timeout = (GLuint64) timeoutA << 32 | timeoutB;
		glWaitSync ((GLsync)val_data (sync), flags, timeout);
		#endif

	}


	HL_PRIM void HL_NAME(hl_gl_wait_sync) (HL_CFFIPointer* sync, int flags, int timeoutA, int timeoutB) {

		#ifdef LIME_GL3_API
		if (LIME_GL_MISSING (glWaitSync)) return;
		GLuint64 timeout = (GLuint64) timeoutA << 32 | timeoutB;
		glWaitSync ((GLsync)sync->ptr, flags, timeout);
		#endif

	}


	bool OpenGLBindings::Init () {

		static bool result = true;

		if (!initialized) {

			initialized = true;
			result = true;

			#ifdef HX_LINUX

			OpenGLBindings::handle = dlopen ("libGL.so.1", RTLD_NOW|RTLD_GLOBAL);

			if (!OpenGLBindings::handle) {

				OpenGLBindings::handle = dlopen ("libGL.so", RTLD_NOW|RTLD_GLOBAL);

			}

			if (!OpenGLBindings::handle) {

				result = false;
				return result;

			}

			#endif

			#ifdef NATIVE_TOOLKIT_SDL_ANGLE

			#ifdef HX_WINRT
			return true;
			#elif defined (HX_MACOS)
			// The libEGL that SDL opened, see SDLWindow
			const char* eglPath = SDL_getenv ("SDL_VIDEO_EGL_DRIVER");
			OpenGLBindings::eglHandle = dlopen (eglPath ? eglPath : "libEGL.dylib", RTLD_NOW);
			#else
			OpenGLBindings::eglHandle = LoadLibraryW (L"libegl.dll");

			if (!OpenGLBindings::eglHandle) {

				result = false;
				return result;

			}
			#endif

			#endif

			#ifdef NEED_EXTENSIONS
			#define GET_EXTENSION
			#include "OpenGLExtensions.h"
			#undef DEFINE_EXTENSION
			#endif

		}

		return result;

	}


	// The next Init looks the functions up again, as after SDL loads another OpenGL library
	void OpenGLBindings::Reload () {

		initialized = false;

	}


	DEFINE_PRIME1v (lime_gl_active_texture);
	DEFINE_PRIME2v (lime_gl_attach_shader);
	DEFINE_PRIME2v (lime_gl_begin_query);
	DEFINE_PRIME1v (lime_gl_begin_transform_feedback);
	DEFINE_PRIME3v (lime_gl_bind_attrib_location);
	DEFINE_PRIME2v (lime_gl_bind_buffer);
	DEFINE_PRIME3v (lime_gl_bind_buffer_base);
	DEFINE_PRIME5v (lime_gl_bind_buffer_range);
	DEFINE_PRIME2v (lime_gl_bind_framebuffer);
	DEFINE_PRIME2v (lime_gl_bind_renderbuffer);
	DEFINE_PRIME2v (lime_gl_bind_sampler);
	DEFINE_PRIME2v (lime_gl_bind_texture);
	DEFINE_PRIME2v (lime_gl_bind_transform_feedback);
	DEFINE_PRIME1v (lime_gl_bind_vertex_array);
	DEFINE_PRIME4v (lime_gl_blend_color);
	DEFINE_PRIME1v (lime_gl_blend_equation);
	DEFINE_PRIME2v (lime_gl_blend_equation_separate);
	DEFINE_PRIME2v (lime_gl_blend_func);
	DEFINE_PRIME4v (lime_gl_blend_func_separate);
	DEFINE_PRIME10v (lime_gl_blit_framebuffer);
	DEFINE_PRIME4v (lime_gl_buffer_data);
	DEFINE_PRIME4v (lime_gl_buffer_sub_data);
	DEFINE_PRIME1 (lime_gl_check_framebuffer_status);
	DEFINE_PRIME1v (lime_gl_clear);
	DEFINE_PRIME4v (lime_gl_clear_bufferfi);
	DEFINE_PRIME3v (lime_gl_clear_bufferfv);
	DEFINE_PRIME3v (lime_gl_clear_bufferiv);
	DEFINE_PRIME3v (lime_gl_clear_bufferuiv);
	DEFINE_PRIME4v (lime_gl_clear_color);
	DEFINE_PRIME1v (lime_gl_clear_depthf);
	DEFINE_PRIME1v (lime_gl_clear_stencil);
	DEFINE_PRIME4 (lime_gl_client_wait_sync);
	DEFINE_PRIME4v (lime_gl_color_mask);
	DEFINE_PRIME1v (lime_gl_compile_shader);
	DEFINE_PRIME8v (lime_gl_compressed_tex_image_2d);
	DEFINE_PRIME9v (lime_gl_compressed_tex_image_3d);
	DEFINE_PRIME9v (lime_gl_compressed_tex_sub_image_2d);
	DEFINE_PRIME11v (lime_gl_compressed_tex_sub_image_3d);
	DEFINE_PRIME5v (lime_gl_copy_buffer_sub_data);
	DEFINE_PRIME15v (lime_gl_copy_image_sub_data);
	DEFINE_PRIME8v (lime_gl_copy_tex_image_2d);
	DEFINE_PRIME8v (lime_gl_copy_tex_sub_image_2d);
	DEFINE_PRIME9v (lime_gl_copy_tex_sub_image_3d);
	DEFINE_PRIME0 (lime_gl_create_buffer);
	DEFINE_PRIME0 (lime_gl_create_framebuffer);
	DEFINE_PRIME0 (lime_gl_create_program);
	DEFINE_PRIME0 (lime_gl_create_query);
	DEFINE_PRIME0 (lime_gl_create_renderbuffer);
	DEFINE_PRIME0 (lime_gl_create_sampler);
	DEFINE_PRIME1 (lime_gl_create_shader);
	DEFINE_PRIME0 (lime_gl_create_texture);
	DEFINE_PRIME0 (lime_gl_create_transform_feedback);
	DEFINE_PRIME0 (lime_gl_create_vertex_array);
	DEFINE_PRIME1v (lime_gl_cull_face);
	DEFINE_PRIME1v (lime_gl_delete_buffer);
	DEFINE_PRIME1v (lime_gl_delete_framebuffer);
	DEFINE_PRIME1v (lime_gl_delete_program);
	DEFINE_PRIME1v (lime_gl_delete_query);
	DEFINE_PRIME1v (lime_gl_delete_renderbuffer);
	DEFINE_PRIME1v (lime_gl_delete_sampler);
	DEFINE_PRIME1v (lime_gl_delete_shader);
	DEFINE_PRIME1v (lime_gl_delete_sync);
	DEFINE_PRIME1v (lime_gl_delete_texture);
	DEFINE_PRIME1v (lime_gl_delete_transform_feedback);
	DEFINE_PRIME1v (lime_gl_delete_vertex_array);
	DEFINE_PRIME1v (lime_gl_depth_func);
	DEFINE_PRIME1v (lime_gl_depth_mask);
	DEFINE_PRIME2v (lime_gl_depth_rangef);
	DEFINE_PRIME2v (lime_gl_detach_shader);
	DEFINE_PRIME1v (lime_gl_disable);
	DEFINE_PRIME1v (lime_gl_disable_vertex_attrib_array);
	DEFINE_PRIME3v (lime_gl_draw_arrays);
	DEFINE_PRIME4v (lime_gl_draw_arrays_instanced);
	DEFINE_PRIME1v (lime_gl_draw_buffers);
	DEFINE_PRIME4v (lime_gl_draw_elements);
	DEFINE_PRIME5v (lime_gl_draw_elements_instanced);
	DEFINE_PRIME6v (lime_gl_draw_range_elements);
	DEFINE_PRIME1v (lime_gl_enable);
	DEFINE_PRIME1v (lime_gl_enable_vertex_attrib_array);
	DEFINE_PRIME1v (lime_gl_end_query);
	DEFINE_PRIME0v (lime_gl_end_transform_feedback);
	DEFINE_PRIME2 (lime_gl_fence_sync);
	DEFINE_PRIME0v (lime_gl_finish);
	DEFINE_PRIME0v (lime_gl_flush);
	DEFINE_PRIME4v (lime_gl_framebuffer_renderbuffer);
	DEFINE_PRIME5v (lime_gl_framebuffer_texture_layer);
	DEFINE_PRIME5v (lime_gl_framebuffer_texture2D);
	DEFINE_PRIME1v (lime_gl_front_face);
	DEFINE_PRIME1v (lime_gl_generate_mipmap);
	DEFINE_PRIME2 (lime_gl_get_active_attrib);
	DEFINE_PRIME2 (lime_gl_get_active_uniform);
	DEFINE_PRIME3 (lime_gl_get_active_uniform_blocki);
	DEFINE_PRIME4v (lime_gl_get_active_uniform_blockiv);
	DEFINE_PRIME2 (lime_gl_get_active_uniform_block_name);
	DEFINE_PRIME4v (lime_gl_get_active_uniformsiv);
	DEFINE_PRIME1 (lime_gl_get_attached_shaders);
	DEFINE_PRIME2 (lime_gl_get_attrib_location);
	DEFINE_PRIME1 (lime_gl_get_boolean);
	DEFINE_PRIME2v (lime_gl_get_booleanv);
	DEFINE_PRIME2 (lime_gl_get_buffer_parameteri);
	DEFINE_PRIME3v (lime_gl_get_buffer_parameteriv);
	DEFINE_PRIME3v (lime_gl_get_buffer_parameteri64v);
	DEFINE_PRIME2 (lime_gl_get_buffer_pointerv);
	DEFINE_PRIME4v (lime_gl_get_buffer_sub_data);
	DEFINE_PRIME0 (lime_gl_get_context_attributes);
	DEFINE_PRIME0 (lime_gl_get_error);
	DEFINE_PRIME1 (lime_gl_get_extension);
	DEFINE_PRIME1 (lime_gl_get_float);
	DEFINE_PRIME2v (lime_gl_get_floatv);
	DEFINE_PRIME2 (lime_gl_get_frag_data_location);
	DEFINE_PRIME3 (lime_gl_get_framebuffer_attachment_parameteri);
	DEFINE_PRIME4v (lime_gl_get_framebuffer_attachment_parameteriv);
	DEFINE_PRIME1 (lime_gl_get_integer);
	DEFINE_PRIME2v (lime_gl_get_integerv);
	DEFINE_PRIME2v (lime_gl_get_integer64v);
	DEFINE_PRIME3v (lime_gl_get_integer64i_v);
	DEFINE_PRIME3v (lime_gl_get_integeri_v);
	DEFINE_PRIME5v (lime_gl_get_internalformativ);
	DEFINE_PRIME2 (lime_gl_get_programi);
	DEFINE_PRIME3v (lime_gl_get_programiv);
	DEFINE_PRIME3v (lime_gl_get_program_binary);
	DEFINE_PRIME1 (lime_gl_get_program_info_log);
	DEFINE_PRIME2 (lime_gl_get_queryi);
	DEFINE_PRIME3v (lime_gl_get_queryiv);
	DEFINE_PRIME2 (lime_gl_get_query_objectui);
	DEFINE_PRIME3v (lime_gl_get_query_objectuiv);
	DEFINE_PRIME2 (lime_gl_get_renderbuffer_parameteri);
	DEFINE_PRIME3v (lime_gl_get_renderbuffer_parameteriv);
	DEFINE_PRIME2 (lime_gl_get_sampler_parameterf);
	DEFINE_PRIME3v (lime_gl_get_sampler_parameterfv);
	DEFINE_PRIME2 (lime_gl_get_sampler_parameteri);
	DEFINE_PRIME3v (lime_gl_get_sampler_parameteriv);
	DEFINE_PRIME1 (lime_gl_get_shader_info_log);
	DEFINE_PRIME2 (lime_gl_get_shaderi);
	DEFINE_PRIME3v (lime_gl_get_shaderiv);
	DEFINE_PRIME2 (lime_gl_get_shader_precision_format);
	DEFINE_PRIME1 (lime_gl_get_shader_source);
	DEFINE_PRIME1 (lime_gl_get_string);
	DEFINE_PRIME2 (lime_gl_get_stringi);
	DEFINE_PRIME2 (lime_gl_get_sync_parameteri);
	DEFINE_PRIME3v (lime_gl_get_sync_parameteriv);
	DEFINE_PRIME2 (lime_gl_get_tex_parameterf);
	DEFINE_PRIME3v (lime_gl_get_tex_parameterfv);
	DEFINE_PRIME2 (lime_gl_get_tex_parameteri);
	DEFINE_PRIME3v (lime_gl_get_tex_parameteriv);
	DEFINE_PRIME2 (lime_gl_get_transform_feedback_varying);
	DEFINE_PRIME2 (lime_gl_get_uniformf);
	DEFINE_PRIME3v (lime_gl_get_uniformfv);
	DEFINE_PRIME2 (lime_gl_get_uniformi);
	DEFINE_PRIME3v (lime_gl_get_uniformiv);
	DEFINE_PRIME2 (lime_gl_get_uniformui);
	DEFINE_PRIME3v (lime_gl_get_uniformuiv);
	DEFINE_PRIME2 (lime_gl_get_uniform_block_index);
	DEFINE_PRIME2 (lime_gl_get_uniform_location);
	DEFINE_PRIME2 (lime_gl_get_vertex_attribf);
	DEFINE_PRIME3v (lime_gl_get_vertex_attribfv);
	DEFINE_PRIME2 (lime_gl_get_vertex_attribi);
	DEFINE_PRIME3v (lime_gl_get_vertex_attribiv);
	DEFINE_PRIME2 (lime_gl_get_vertex_attribii);
	DEFINE_PRIME3v (lime_gl_get_vertex_attribiiv);
	DEFINE_PRIME2 (lime_gl_get_vertex_attribiui);
	DEFINE_PRIME3v (lime_gl_get_vertex_attribiuiv);
	DEFINE_PRIME2 (lime_gl_get_vertex_attrib_pointerv);
	DEFINE_PRIME2v (lime_gl_hint);
	DEFINE_PRIME2v (lime_gl_invalidate_framebuffer);
	DEFINE_PRIME6v (lime_gl_invalidate_sub_framebuffer);
	DEFINE_PRIME1 (lime_gl_is_buffer);
	DEFINE_PRIME1 (lime_gl_is_enabled);
	DEFINE_PRIME1 (lime_gl_is_framebuffer);
	DEFINE_PRIME1 (lime_gl_is_program);
	DEFINE_PRIME1 (lime_gl_is_query);
	DEFINE_PRIME1 (lime_gl_is_renderbuffer);
	DEFINE_PRIME1 (lime_gl_is_sampler);
	DEFINE_PRIME1 (lime_gl_is_shader);
	DEFINE_PRIME1 (lime_gl_is_sync);
	DEFINE_PRIME1 (lime_gl_is_texture);
	DEFINE_PRIME1 (lime_gl_is_transform_feedback);
	DEFINE_PRIME1 (lime_gl_is_vertex_array);
	DEFINE_PRIME1v (lime_gl_line_width);
	DEFINE_PRIME2v (lime_gl_polygon_mode);
	DEFINE_PRIME1v (lime_gl_link_program);
	DEFINE_PRIME4 (lime_gl_map_buffer_range);
	DEFINE_PRIME1 (lime_gl_object_defer_delete);
	DEFINE_PRIME1v (lime_gl_object_deregister);
	DEFINE_PRIME2 (lime_gl_object_from_id);
	DEFINE_PRIME3 (lime_gl_object_register);
	DEFINE_PRIME0v (lime_gl_pause_transform_feedback);
	DEFINE_PRIME2v (lime_gl_pixel_storei);
	DEFINE_PRIME2v (lime_gl_polygon_offset);
	DEFINE_PRIME4v (lime_gl_program_binary);
	DEFINE_PRIME3v (lime_gl_program_parameteri);
	DEFINE_PRIME1v (lime_gl_read_buffer);
	DEFINE_PRIME7v (lime_gl_read_pixels);
	DEFINE_PRIME0v (lime_gl_release_shader_compiler);
	DEFINE_PRIME4v (lime_gl_renderbuffer_storage);
	DEFINE_PRIME5v (lime_gl_renderbuffer_storage_multisample);
	DEFINE_PRIME0v (lime_gl_resume_transform_feedback);
	DEFINE_PRIME2v (lime_gl_sample_coverage);
	DEFINE_PRIME3v (lime_gl_sampler_parameterf);
	DEFINE_PRIME3v (lime_gl_sampler_parameteri);
	DEFINE_PRIME4v (lime_gl_scissor);
	DEFINE_PRIME4v (lime_gl_shader_binary);
	DEFINE_PRIME2v (lime_gl_shader_source);
	DEFINE_PRIME3v (lime_gl_stencil_func);
	DEFINE_PRIME4v (lime_gl_stencil_func_separate);
	DEFINE_PRIME1v (lime_gl_stencil_mask);
	DEFINE_PRIME2v (lime_gl_stencil_mask_separate);
	DEFINE_PRIME3v (lime_gl_stencil_op);
	DEFINE_PRIME4v (lime_gl_stencil_op_separate);
	DEFINE_PRIME9v (lime_gl_tex_image_2d);
	DEFINE_PRIME10v (lime_gl_tex_image_3d);
	DEFINE_PRIME3v (lime_gl_tex_parameterf);
	DEFINE_PRIME3v (lime_gl_tex_parameteri);
	DEFINE_PRIME5v (lime_gl_tex_storage_2d);
	DEFINE_PRIME6v (lime_gl_tex_storage_3d);
	DEFINE_PRIME9v (lime_gl_tex_sub_image_2d);
	DEFINE_PRIME11v (lime_gl_tex_sub_image_3d);
	DEFINE_PRIME3v (lime_gl_transform_feedback_varyings);
	DEFINE_PRIME2v (lime_gl_uniform1f);
	DEFINE_PRIME3v (lime_gl_uniform1fv);
	DEFINE_PRIME2v (lime_gl_uniform1i);
	DEFINE_PRIME3v (lime_gl_uniform1iv);
	DEFINE_PRIME2v (lime_gl_uniform1ui);
	DEFINE_PRIME3v (lime_gl_uniform1uiv);
	DEFINE_PRIME3v (lime_gl_uniform2f);
	DEFINE_PRIME3v (lime_gl_uniform2fv);
	DEFINE_PRIME3v (lime_gl_uniform2i);
	DEFINE_PRIME3v (lime_gl_uniform2iv);
	DEFINE_PRIME3v (lime_gl_uniform2ui);
	DEFINE_PRIME3v (lime_gl_uniform2uiv);
	DEFINE_PRIME4v (lime_gl_uniform3f);
	DEFINE_PRIME3v (lime_gl_uniform3fv);
	DEFINE_PRIME4v (lime_gl_uniform3i);
	DEFINE_PRIME3v (lime_gl_uniform3iv);
	DEFINE_PRIME4v (lime_gl_uniform3ui);
	DEFINE_PRIME3v (lime_gl_uniform3uiv);
	DEFINE_PRIME5v (lime_gl_uniform4f);
	DEFINE_PRIME3v (lime_gl_uniform4fv);
	DEFINE_PRIME5v (lime_gl_uniform4i);
	DEFINE_PRIME3v (lime_gl_uniform4iv);
	DEFINE_PRIME5v (lime_gl_uniform4ui);
	DEFINE_PRIME3v (lime_gl_uniform4uiv);
	DEFINE_PRIME3v (lime_gl_uniform_block_binding);
	DEFINE_PRIME4v (lime_gl_uniform_matrix2fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix2x3fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix2x4fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix3fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix3x2fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix3x4fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix4fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix4x2fv);
	DEFINE_PRIME4v (lime_gl_uniform_matrix4x3fv);
	DEFINE_PRIME1 (lime_gl_unmap_buffer);
	DEFINE_PRIME1v (lime_gl_use_program);
	DEFINE_PRIME1v (lime_gl_validate_program);
	DEFINE_PRIME2v (lime_gl_vertex_attrib_divisor);
	DEFINE_PRIME5v (lime_gl_vertex_attrib_ipointer);
	DEFINE_PRIME6v (lime_gl_vertex_attrib_pointer);
	DEFINE_PRIME5v (lime_gl_vertex_attribi4i);
	DEFINE_PRIME2v (lime_gl_vertex_attribi4iv);
	DEFINE_PRIME5v (lime_gl_vertex_attribi4ui);
	DEFINE_PRIME2v (lime_gl_vertex_attribi4uiv);
	DEFINE_PRIME2v (lime_gl_vertex_attrib1f);
	DEFINE_PRIME2v (lime_gl_vertex_attrib1fv);
	DEFINE_PRIME3v (lime_gl_vertex_attrib2f);
	DEFINE_PRIME2v (lime_gl_vertex_attrib2fv);
	DEFINE_PRIME4v (lime_gl_vertex_attrib3f);
	DEFINE_PRIME2v (lime_gl_vertex_attrib3fv);
	DEFINE_PRIME5v (lime_gl_vertex_attrib4f);
	DEFINE_PRIME2v (lime_gl_vertex_attrib4fv);
	DEFINE_PRIME4v (lime_gl_bind_vertex_buffer);
	DEFINE_PRIME5v (lime_gl_vertex_attrib_format);
	DEFINE_PRIME4v (lime_gl_vertex_attrib_iformat);
	DEFINE_PRIME4v (lime_gl_vertex_attrib_lformat);
	DEFINE_PRIME2v (lime_gl_vertex_attrib_binding);
	DEFINE_PRIME2v (lime_gl_vertex_binding_divisor);
	DEFINE_PRIME4v (lime_gl_viewport);
	DEFINE_PRIME4v (lime_gl_wait_sync);


	#define _TBYTES _OBJ (_I32 _BYTES)
	#define _TCFFIPOINTER _DYN

	#define _TGLOBJECT _OBJ (_I32 _TCFFIPOINTER _OBJ (_I32 _ARR))


	DEFINE_HL_PRIM (_VOID, hl_gl_active_texture, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_attach_shader, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_begin_query, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_begin_transform_feedback, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_attrib_location, _I32 _I32 _STRING);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_buffer, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_buffer_base, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_buffer_range, _I32 _I32 _I32 _F64 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_framebuffer, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_renderbuffer, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_sampler, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_texture, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_transform_feedback, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_vertex_array, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_blend_color, _F32 _F32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_blend_equation, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_blend_equation_separate, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_blend_func, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_blend_func_separate, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_blit_framebuffer, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_buffer_data, _I32 _I32 _F64 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_buffer_sub_data, _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_check_framebuffer_status, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear_bufferfi, _I32 _I32 _F32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear_bufferfv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear_bufferiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear_bufferuiv,  _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear_color, _F32 _F32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear_depthf, _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_clear_stencil, _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_client_wait_sync, _TCFFIPOINTER _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_color_mask, _BOOL _BOOL _BOOL _BOOL);
	DEFINE_HL_PRIM (_VOID, hl_gl_compile_shader, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_compressed_tex_image_2d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_compressed_tex_image_3d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_compressed_tex_sub_image_2d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_compressed_tex_sub_image_3d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_copy_buffer_sub_data, _I32 _I32 _F64 _F64 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_copy_image_sub_data, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_copy_tex_image_2d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_copy_tex_sub_image_2d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_copy_tex_sub_image_3d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_create_buffer, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_framebuffer, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_program, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_query, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_renderbuffer, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_sampler, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_shader, _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_create_texture, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_transform_feedback, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_create_vertex_array, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_gl_cull_face, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_buffer, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_framebuffer, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_program, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_query, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_renderbuffer, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_sampler, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_shader, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_sync, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_texture, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_transform_feedback, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_delete_vertex_array, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_depth_func, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_depth_mask, _BOOL);
	DEFINE_HL_PRIM (_VOID, hl_gl_depth_rangef, _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_detach_shader, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_disable, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_disable_vertex_attrib_array, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_draw_arrays, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_draw_arrays_instanced, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_draw_buffers, _ARR);
	DEFINE_HL_PRIM (_VOID, hl_gl_draw_elements, _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_draw_elements_instanced, _I32 _I32 _I32 _F64 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_draw_range_elements, _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_enable, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_enable_vertex_attrib_array, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_end_query, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_end_transform_feedback, _NO_ARG);
	DEFINE_HL_PRIM (_TCFFIPOINTER, hl_gl_fence_sync, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_finish, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_gl_flush, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_gl_framebuffer_renderbuffer, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_framebuffer_texture_layer, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_framebuffer_texture2D, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_front_face, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_generate_mipmap, _I32);
	DEFINE_HL_PRIM (_DYN, hl_gl_get_active_attrib, _I32 _I32);
	DEFINE_HL_PRIM (_DYN, hl_gl_get_active_uniform, _I32 _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_get_active_uniform_blocki, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_active_uniform_blockiv, _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_BYTES, hl_gl_get_active_uniform_block_name, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_active_uniformsiv, _I32 _ARR _I32 _F64);
	DEFINE_HL_PRIM (_ARR, hl_gl_get_attached_shaders, _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_get_attrib_location, _I32 _STRING);
	DEFINE_HL_PRIM (_BOOL, hl_gl_get_boolean, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_booleanv, _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_buffer_parameteri, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_buffer_parameteriv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_buffer_parameteri64v, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_F64, hl_gl_get_buffer_pointerv, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_buffer_sub_data, _I32 _F64 _I32 _F64);
	DEFINE_HL_PRIM (_DYN, hl_gl_get_context_attributes, _NO_ARG);
	DEFINE_HL_PRIM (_I32, hl_gl_get_error, _NO_ARG);
	DEFINE_HL_PRIM (_DYN, hl_gl_get_extension, _STRING);
	DEFINE_HL_PRIM (_F32, hl_gl_get_float, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_floatv, _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_frag_data_location, _I32 _STRING);
	DEFINE_HL_PRIM (_I32, hl_gl_get_framebuffer_attachment_parameteri, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_framebuffer_attachment_parameteriv, _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_integer, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_integerv, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_integer64v, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_integer64i_v, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_integeri_v, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_internalformativ, _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_programi, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_programiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_program_binary, _I32 _I32 _TBYTES);
	DEFINE_HL_PRIM (_BYTES, hl_gl_get_program_info_log, _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_get_queryi, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_queryiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_query_objectui, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_query_objectuiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_renderbuffer_parameteri, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_renderbuffer_parameteriv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_F32, hl_gl_get_sampler_parameterf, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_sampler_parameterfv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_sampler_parameteri, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_sampler_parameteriv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_BYTES, hl_gl_get_shader_info_log, _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_get_shaderi, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_shaderiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_DYN, hl_gl_get_shader_precision_format, _I32 _I32);
	DEFINE_HL_PRIM (_BYTES, hl_gl_get_shader_source, _I32);
	DEFINE_HL_PRIM (_BYTES, hl_gl_get_string, _I32);
	DEFINE_HL_PRIM (_BYTES, hl_gl_get_stringi, _I32 _I32);
	DEFINE_HL_PRIM (_I32, hl_gl_get_sync_parameteri, _TCFFIPOINTER _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_sync_parameteriv, _TCFFIPOINTER _I32 _F64);
	DEFINE_HL_PRIM (_F32, hl_gl_get_tex_parameterf, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_tex_parameterfv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_tex_parameteri, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_tex_parameteriv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_DYN, hl_gl_get_transform_feedback_varying, _I32 _I32);
	DEFINE_HL_PRIM (_F32, hl_gl_get_uniformf, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_uniformfv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_uniformi, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_uniformiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_uniformui, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_uniformuiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_uniform_block_index, _I32 _STRING);
	DEFINE_HL_PRIM (_I32, hl_gl_get_uniform_location, _I32 _STRING);
	DEFINE_HL_PRIM (_F32, hl_gl_get_vertex_attribf, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_vertex_attribfv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_vertex_attribi, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_vertex_attribiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_vertex_attribii, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_vertex_attribiiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_I32, hl_gl_get_vertex_attribiui, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_get_vertex_attribiuiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_F64, hl_gl_get_vertex_attrib_pointerv, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_hint, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_invalidate_framebuffer, _I32 _ARR);
	DEFINE_HL_PRIM (_VOID, hl_gl_invalidate_sub_framebuffer, _I32 _ARR _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_buffer, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_enabled, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_framebuffer, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_program, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_query, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_renderbuffer, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_sampler, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_shader, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_sync, _TCFFIPOINTER);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_texture, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_transform_feedback, _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_is_vertex_array, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_line_width, _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_polygon_mode, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_link_program, _I32);
	DEFINE_HL_PRIM (_F64, hl_gl_map_buffer_range, _I32 _F64 _I32 _I32);
	DEFINE_HL_PRIM (_BOOL, hl_gl_object_defer_delete, _TGLOBJECT);
	DEFINE_HL_PRIM (_VOID, hl_gl_object_deregister, _TGLOBJECT);
	DEFINE_HL_PRIM (_TGLOBJECT, hl_gl_object_from_id, _I32 _I32);
	DEFINE_HL_PRIM (_TCFFIPOINTER, hl_gl_object_register, _I32 _I32 _TGLOBJECT);
	DEFINE_HL_PRIM (_VOID, hl_gl_pause_transform_feedback, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_gl_pixel_storei, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_polygon_offset, _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_program_binary, _I32 _I32 _F64 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_program_parameteri, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_read_buffer, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_read_pixels, _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_release_shader_compiler, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_gl_renderbuffer_storage, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_renderbuffer_storage_multisample, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_resume_transform_feedback, _NO_ARG);
	DEFINE_HL_PRIM (_VOID, hl_gl_sample_coverage, _F32 _BOOL);
	DEFINE_HL_PRIM (_VOID, hl_gl_sampler_parameterf, _I32 _I32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_sampler_parameteri, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_scissor, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_shader_binary, _ARR _I32 _F64 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_shader_source, _I32 _STRING);
	DEFINE_HL_PRIM (_VOID, hl_gl_stencil_func, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_stencil_func_separate, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_stencil_mask, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_stencil_mask_separate, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_stencil_op, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_stencil_op_separate, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_image_2d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_image_3d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_parameterf, _I32 _I32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_parameteri, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_storage_2d, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_storage_3d, _I32 _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_sub_image_2d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_tex_sub_image_3d, _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_transform_feedback_varyings, _I32 _ARR _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform1f, _I32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform1fv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform1i, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform1iv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform1ui, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform1uiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform2f, _I32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform2fv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform2i, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform2iv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform2ui, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform2uiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform3f, _I32 _F32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform3fv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform3i, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform3iv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform3ui, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform3uiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform4f, _I32 _F32 _F32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform4fv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform4i, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform4iv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform4ui, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform4uiv, _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_block_binding, _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix2fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix2x3fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix2x4fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix3fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix3x2fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix3x4fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix4fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix4x2fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_uniform_matrix4x3fv, _I32 _I32 _BOOL _F64);
	DEFINE_HL_PRIM (_BOOL, hl_gl_unmap_buffer, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_use_program, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_validate_program, _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib_divisor, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib_ipointer, _I32 _I32 _I32 _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib_pointer, _I32 _I32 _I32 _BOOL _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attribi4i, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attribi4iv, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attribi4ui, _I32 _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attribi4uiv, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib1f, _I32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib1fv, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib2f, _I32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib2fv, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib3f, _I32 _F32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib3fv, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib4f, _I32 _F32 _F32 _F32 _F32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib4fv, _I32 _F64);
	DEFINE_HL_PRIM (_VOID, hl_gl_bind_vertex_buffer, _I32 _I32 _F64 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib_format, _I32 _I32 _I32 _BOOL _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib_iformat, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib_lformat, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_attrib_binding, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_vertex_binding_divisor, _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_viewport, _I32 _I32 _I32 _I32);
	DEFINE_HL_PRIM (_VOID, hl_gl_wait_sync, _TCFFIPOINTER _I32 _I32 _I32);


}


extern "C" int lime_opengl_register_prims () {

	return 0;

}
