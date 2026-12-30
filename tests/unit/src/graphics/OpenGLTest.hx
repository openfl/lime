package graphics;

import lime.app.Application;
import lime.graphics.OpenGLRenderContext;
import lime.graphics.WebGL2RenderContext;
import lime.graphics.WebGLRenderContext;
import lime.graphics.opengl.GLBuffer;
import lime.graphics.opengl.GLFramebuffer;
import lime.graphics.opengl.GLProgram;
import lime.graphics.opengl.GLTexture;
import lime.graphics.opengl.GLTransformFeedback;
import lime.ui.Window;
import lime.utils.ArrayBuffer;
import lime.utils.ArrayBufferView;
import lime.utils.DataPointer;
import lime.utils.Float32Array;
import lime.utils.UInt8Array;
import utest.Assert;
import utest.Test;
#if (sys && target.threaded)
import sys.thread.Deque;
import sys.thread.Thread;
#end

class OpenGLTest extends Test
{
	public function new()
	{
		super();
	}

	#if (lime_cffi && !macro && lime_opengl && (windows || mac || linux) && !rpi)
	private static inline var BUFFER_MAP_POINTER = 0x88BD;
	private static inline var MAP_WRITE_BIT = 0x0002;
	private static inline var POINT_SIZE = 0x0B11;
	private static inline var VERTEX_ATTRIB_BINDING = 0x82D4;
	private static inline var VERTEX_ATTRIB_RELATIVE_OFFSET = 0x82D5;
	private static inline var VERTEX_BINDING_DIVISOR = 0x82D6;
	private static inline var VERTEX_BINDING_OFFSET = 0x82D7;
	private static inline var VERTEX_BINDING_STRIDE = 0x82D8;
	private static inline var DOUBLE = 0x140A;

	public function testAMappedBufferGivesItsPointer():Void
	{
		var window = createWindow();
		var gl = window != null && window.context != null ? window.context.gl : null;

		if (gl == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("There is no OpenGL context here, so OpenGL was not tested");
			Assert.pass();
			return;
		}

		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
		gl.bufferData(gl.ARRAY_BUFFER, 16, 0, gl.STATIC_DRAW);
		var mapped = gl.mapBufferRange(gl.ARRAY_BUFFER, 0, 16, MAP_WRITE_BIT);

		if (mapped == 0)
		{
			trace("This OpenGL cannot map buffers, so their pointers were not tested");
			Assert.pass();
		}
		else
		{
			Assert.equals(mapped, gl.getBufferPointerv(gl.ARRAY_BUFFER, BUFFER_MAP_POINTER));
			gl.unmapBuffer(gl.ARRAY_BUFFER);
		}

		gl.deleteBuffer(buffer);
	}

	public function testImageDataIsCopiedBetweenTextures():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		if (gl.version < 4.3 && gl.getSupportedExtensions().indexOf("ARB_copy_image") == -1)
		{
			trace("This OpenGL has neither OpenGL 4.3 nor ARB_copy_image, so copying images was not tested");
			Assert.pass();
			return;
		}

		var texels = new UInt8Array(16);
		for (i in 0...16)
			texels[i] = i * 16 + 8;

		var source = createTexture(gl, texels);
		var destination = createTexture(gl, 0);

		// Clears an error left by an earlier test
		gl.getError();
		gl.copyImageSubData(source, gl.TEXTURE_2D, 0, 0, 0, 0, destination, gl.TEXTURE_2D, 0, 0, 0, 0, 2, 2, 1);
		Assert.equals(gl.NO_ERROR, gl.getError());

		var framebuffer = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, destination, 0);

		var copied = new UInt8Array(16);
		gl.readPixels(0, 0, 2, 2, gl.RGBA, gl.UNSIGNED_BYTE, copied);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		gl.deleteFramebuffer(framebuffer);

		Assert.same([for (i in 0...16) texels[i]], [for (i in 0...16) copied[i]]);

		gl.deleteTexture(source);
		gl.deleteTexture(destination);
	}

	public function testAnAttributeTakesTheFormatAndBufferBindingItIsGiven():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		// The functions do nothing on macOS, whose OpenGL stops at 4.1
		var supported = #if mac false #else gl.version >= 4.3
			|| gl.getSupportedExtensions().indexOf("ARB_vertex_attrib_binding") != -1 #end;

		if (!supported)
		{
			#if (lime_test_require_opengl && !angle && (windows || linux))
			// Each CI job that requires a context there has Mesa's OpenGL 4.5, so a skip means the check above broke
			Assert.fail("Mesa's OpenGL 4.5 should have ARB_vertex_attrib_binding, but this OpenGL is " + gl.version);
			return;
			#end

			// Where the context doesn't have them, they do nothing. Each is given the values the last attribute and
			// binding have from the start, so where a driver takes them all the same, nothing is changed
			var last = gl.getInteger(gl.MAX_VERTEX_ATTRIBS) - 1;
			clearErrors(gl);
			gl.vertexAttribIFormat(last, 4, gl.INT, 0);
			gl.vertexAttribLFormat(last, 4, DOUBLE, 0);
			gl.vertexAttribFormat(last, 4, gl.FLOAT, false, 0);
			gl.vertexAttribBinding(last, last);
			gl.bindVertexBuffer(last, null, 0, 16);
			gl.vertexBindingDivisor(last, 0);
			#if mac
			Assert.equals(gl.NO_ERROR, gl.getError(), "a function that does nothing raised an error");
			#end
			clearErrors(gl);

			trace("This OpenGL has neither OpenGL 4.3 nor ARB_vertex_attrib_binding, so binding vertex formats was not tested");
			Assert.pass();
			return;
		}

		var vertexArray = gl.createVertexArray();
		gl.bindVertexArray(vertexArray);
		var buffer = gl.createBuffer();

		clearErrors(gl);
		// None of these is the value an attribute or binding has from the start
		gl.vertexAttribFormat(1, 3, gl.UNSIGNED_BYTE, true, 8);
		gl.vertexAttribBinding(1, 2);
		gl.bindVertexBuffer(2, buffer, 16, 24);
		gl.vertexBindingDivisor(2, 1);
		gl.vertexAttribIFormat(3, 2, gl.UNSIGNED_SHORT, 4);
		gl.vertexAttribLFormat(4, 2, DOUBLE, 12);
		Assert.equals(gl.NO_ERROR, gl.getError());

		Assert.equals(2, gl.getVertexAttribi(1, VERTEX_ATTRIB_BINDING), "the attribute's binding");
		Assert.equals(8, gl.getVertexAttribi(1, VERTEX_ATTRIB_RELATIVE_OFFSET), "the attribute's relative offset");
		Assert.equals(3, gl.getVertexAttribi(1, gl.VERTEX_ATTRIB_ARRAY_SIZE), "the attribute's size");
		Assert.equals(gl.UNSIGNED_BYTE, gl.getVertexAttribi(1, gl.VERTEX_ATTRIB_ARRAY_TYPE), "the attribute's type");
		Assert.equals(1, gl.getVertexAttribi(1, gl.VERTEX_ATTRIB_ARRAY_NORMALIZED), "the attribute is normalized");

		Assert.equals(1, gl.getVertexAttribi(3, gl.VERTEX_ATTRIB_ARRAY_INTEGER), "an integer attribute");
		Assert.equals(gl.UNSIGNED_SHORT, gl.getVertexAttribi(3, gl.VERTEX_ATTRIB_ARRAY_TYPE), "the integer attribute's type");
		Assert.equals(4, gl.getVertexAttribi(3, VERTEX_ATTRIB_RELATIVE_OFFSET), "the integer attribute's relative offset");
		Assert.equals(DOUBLE, gl.getVertexAttribi(4, gl.VERTEX_ATTRIB_ARRAY_TYPE), "the 64-bit attribute's type");
		Assert.equals(12, gl.getVertexAttribi(4, VERTEX_ATTRIB_RELATIVE_OFFSET), "the 64-bit attribute's relative offset");

		var value = new lime.utils.Int32Array(1);
		gl.getIntegeri_v(VERTEX_BINDING_OFFSET, 2, value);
		Assert.equals(16, value[0], "the binding's offset");
		gl.getIntegeri_v(VERTEX_BINDING_STRIDE, 2, value);
		Assert.equals(24, value[0], "the binding's stride");
		gl.getIntegeri_v(VERTEX_BINDING_DIVISOR, 2, value);
		Assert.equals(1, value[0], "the binding's divisor");

		gl.bindVertexArray(null);
		gl.deleteVertexArray(vertexArray);
		gl.deleteBuffer(buffer);
	}

	public function testPointSizeSetsTheSizeOfPointsOnDesktopOpenGL():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		if (main.context.type != OPENGL)
		{
			// It does nothing there, where POINT_SIZE can't be read back
			clearErrors(gl);
			gl.pointSize(4);
			Assert.equals(gl.NO_ERROR, gl.getError(), "pointSize did something on " + main.context.type);

			// utest takes a warning as a failure, so the test passes, saying why
			trace("The context is " + main.context.type + ", whose shaders size points themselves, so pointSize was not tested");
			Assert.pass();
			return;
		}

		var before = gl.getFloat(POINT_SIZE);

		clearErrors(gl);
		gl.pointSize(4);
		Assert.equals(gl.NO_ERROR, gl.getError());
		Assert.equals(4.0, gl.getFloat(POINT_SIZE));

		gl.pointSize(before);
		Assert.equals(before, gl.getFloat(POINT_SIZE));
	}

	public function testWindowsShareTextures():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);
		var texture = gl.createTexture();
		gl.bindTexture(gl.TEXTURE_2D, texture);
		gl.bindTexture(gl.TEXTURE_2D, null);

		var other = createWindow();
		makeCurrent(other);
		var shared = gl.isTexture(texture);

		makeCurrent(main);
		gl.deleteTexture(texture);
		Assert.isTrue(shared, "a texture made for one window could not be drawn in another");
	}

	public function testTheMainWindowsContextStaysCurrent():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		// Each context has its own active texture unit, so it tells which one is current
		var gl = main.context.gl;
		makeCurrent(main);
		gl.activeTexture(gl.TEXTURE5);

		var other = createWindow();
		Assert.equals(gl.TEXTURE5, gl.getParameter(gl.ACTIVE_TEXTURE), "making a window left its context current");

		makeCurrent(other);
		Assert.equals(gl.TEXTURE0, gl.getParameter(gl.ACTIVE_TEXTURE), "another window had the main window's context");

		// Each window makes its own context current to render
		var backend = @:privateAccess Application.current.__backend;
		@:privateAccess backend.renderEventInfo.type = RENDER;
		@:privateAccess backend.handleRenderEvent();
		Assert.equals(gl.TEXTURE5, gl.getParameter(gl.ACTIVE_TEXTURE), "rendering left the last window's context current");

		makeCurrent(other);
		other.close();
		Assert.equals(gl.TEXTURE5, gl.getParameter(gl.ACTIVE_TEXTURE), "closing the window whose context was current left none current");

		makeCurrent(main);
		gl.activeTexture(gl.TEXTURE0);
	}

	#if mac
	// SDL gave a context that isn't current a surface of the window's new size only after its next frame, so the first
	// frame a second window drew once resized was stretched, and stayed where nothing drew another
	public function testASecondWindowDrawsAtItsNewSizeOnceResized():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		// Shown, as a window has no surface before it is
		var other = Application.current.createWindow({width: 64, height: 64, title: "OpenGLTest resize", context: {type: OPENGL}});
		makeCurrent(other);
		gl.clear(gl.COLOR_BUFFER_BIT);
		makeCurrent(main);
		other.resize(256, 256);

		makeCurrent(other);
		gl.clearColor(1, 0, 0, 1);
		gl.clear(gl.COLOR_BUFFER_BIT);
		var pixel = new UInt8Array(4);
		gl.readPixels(250, 250, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
		Assert.equals(255, pixel[0], "the window drew into a surface of its old size");

		gl.clearColor(0, 0, 0, 0);
		clearErrors(gl);
		other.close();
		makeCurrent(main);
	}
	#end

	public function testARenderKeepsItsContextWhenAnotherWindowOpensAndCloses():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);
		gl.activeTexture(gl.TEXTURE5);

		var other = createWindow();
		makeCurrent(other);
		gl.activeTexture(gl.TEXTURE3);
		makeCurrent(main);

		var units:Array<Int> = [];
		var listener = function(_)
		{
			var popup = createWindow();
			units.push(gl.getParameter(gl.ACTIVE_TEXTURE));
			popup.close();
			units.push(gl.getParameter(gl.ACTIVE_TEXTURE));
		};

		other.onRender.add(listener);
		var backend = @:privateAccess Application.current.__backend;
		@:privateAccess backend.renderEventInfo.type = RENDER;
		@:privateAccess backend.handleRenderEvent();
		other.onRender.remove(listener);

		Assert.equals(2, units.length);
		Assert.equals(gl.TEXTURE3, units[0], "making a window moved the rest of the render to another context");
		Assert.equals(gl.TEXTURE3, units[1], "closing a window moved the rest of the render to another context");
		Assert.equals(gl.TEXTURE5, gl.getParameter(gl.ACTIVE_TEXTURE), "rendering left the last window's context current");

		makeCurrent(other);
		gl.activeTexture(gl.TEXTURE0);
		other.close();
		makeCurrent(main);
		gl.activeTexture(gl.TEXTURE0);
	}

	public function testGetUniformReturnsTheUniformAtALocationWithItsOwnType():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		// An array takes a location for each element, so the uniform after it has a location past its index
		var program = createProgram(gl,
			"uniform vec4 colors[3]; uniform float scale; attribute vec4 position; void main () { gl_Position = position * scale + colors[0] + colors[1] + colors[2]; }",
			"void main () { gl_FragColor = vec4 (1.0); }");
		gl.useProgram(program);

		var colors = gl.getUniformLocation(program, "colors");
		var second = gl.getUniformLocation(program, "colors[1]");
		var scale = gl.getUniformLocation(program, "scale");
		gl.uniform4fv(colors, 3, new Float32Array([for (i in 1...13) i]));
		gl.uniform1f(scale, 2.5);

		var count:Int = gl.getProgramParameter(program, gl.ACTIVE_UNIFORMS);
		var layout = "colors at " + colors + ", scale at " + scale + ", active uniforms "
			+ [for (i in 0...count) gl.getActiveUniform(program, i).name].join(", ");

		// As WebGL's getUniform(): a number for a float, and a Float32Array for a vec4 or an element of a vec4 array
		var scaleValue = describeUniform(gl.getUniform(program, scale));
		var secondValue = describeUniform(gl.getUniform(program, second));
		Assert.equals("2.5", scaleValue, "scale gave " + scaleValue + ", with " + layout);
		Assert.equals("Float32Array [5, 6, 7, 8]", secondValue, "colors[1] gave " + secondValue + ", with " + layout);

		finishProgramTest(gl, program);
	}

	public function testActiveAttributesAndUniformsGiveTheirWholeNames():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		// Names longer than a few characters, so a name read through the wrong buffer or cut short shows
		var attribute = "aVertexPositionWithAVeryLongName";
		var uniform = "uTransformationMatrixWithAVeryLongName";
		var program = createProgram(gl,
			'attribute vec4 $attribute; attribute vec4 aColor; uniform mat4 $uniform; uniform float uAlpha; varying vec4 vColor; void main () { vColor = aColor * uAlpha; gl_Position = $uniform * $attribute; }',
			// OpenGL ES, as through ANGLE, has no default precision for floats in a fragment shader
			"#ifdef GL_ES
precision mediump float;
#endif
varying vec4 vColor; void main () { gl_FragColor = vColor; }");

		var attributes = [for (i in 0...(gl.getProgramParameter(program, gl.ACTIVE_ATTRIBUTES) : Int)) gl.getActiveAttrib(program, i)];
		var uniforms = [for (i in 0...(gl.getProgramParameter(program, gl.ACTIVE_UNIFORMS) : Int)) gl.getActiveUniform(program, i)];
		var attributeNames = [for (info in attributes) info.name];
		var uniformNames = [for (info in uniforms) info.name];
		attributeNames.sort(Reflect.compare);
		uniformNames.sort(Reflect.compare);

		Assert.same(["aColor", attribute], attributeNames);
		Assert.same(["uAlpha", uniform], uniformNames);

		for (info in attributes) if (info.name == attribute) Assert.equals(gl.FLOAT_VEC4, info.type);
		for (info in uniforms) if (info.name == uniform) Assert.equals(gl.FLOAT_MAT4, info.type);

		finishProgramTest(gl, program);
	}

	// 8.3.2 sized the name buffer with the enum GL_ACTIVE_ATTRIBUTE_MAX_LENGTH itself, 0x8B8A, and the names above
	// fit in that, so the test passed with #1995 reverted (#2682). A name longer than 35,722 characters, which
	// desktop GLSL allows, comes back whole only from a buffer sized by the query
	public function testAnAttributeNameLongerThanTheOldBufferComesBackWhole():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		var attribute = "a" + StringTools.lpad("", "x", 36000);
		var program = gl.createProgram();
		var compiled = true;

		for (source in [
			{type: gl.VERTEX_SHADER, text: 'attribute vec4 $attribute; void main () { gl_Position = $attribute; }'},
			{type: gl.FRAGMENT_SHADER, text: "void main () { gl_FragColor = vec4 (1.0); }"}
		])
		{
			var shader = gl.createShader(source.type);
			gl.shaderSource(shader, source.text);
			gl.compileShader(shader);
			if (gl.getShaderParameter(shader, gl.COMPILE_STATUS) == 0) compiled = false;
			gl.attachShader(program, shader);
			gl.deleteShader(shader);
		}

		gl.linkProgram(program);

		if (!compiled || gl.getProgramParameter(program, gl.LINK_STATUS) == 0)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("This driver refuses a 36,000-character attribute name, so long names were not tested");
			Assert.pass();
			finishProgramTest(gl, program);
			return;
		}

		var info = gl.getActiveAttrib(program, 0);
		Assert.notNull(info, "the attribute was not listed");
		if (info != null) Assert.equals(attribute.length, info.name.length, "the attribute's name came back " + info.name.length + " characters long");

		finishProgramTest(gl, program);
	}

	// Where the GL ES 3 calls are built: on C++ and Neko the array of names was sized by sizeof (GLenum), half a
	// pointer on 64-bit builds, so filling it ran past it; on HashLink the names went to GL as their first character
	// codes, read as pointers; and HashLink's getter copied the name from the address of the pointer, past it for a
	// name over eight characters (#2646). Twelve long names set, each comes back whole, in its place. Where transform
	// feedback can be made, which is Linux, iOS and tvOS until #2675 builds the calls on Windows and macOS too
	public function testTransformFeedbackVaryingsComeBackAsTheyWereNamed():Void
	{
		var gl = getWebGL2();
		if (gl == null) return;

		var feedback = gl.createTransformFeedback();
		if (feedback == null)
		{
			trace("Transform feedback can't be made here, so its varyings were not tested");
			Assert.pass();
			return;
		}
		gl.deleteTransformFeedback(feedback);

		#if (target.threaded && desktop)
		// With the bug the names reach the driver as pointers on HashLink, and on C++ the array of names is written
		// past its end, either of which can end the process, which no try can catch, so the calls run in a copy
		if (!TestChild.isChild())
		{
			var result = TestChild.run("testTransformFeedbackVaryingsComeBackAsTheyWereNamed");
			Assert.equals("ok", result, "in a copy of the application, " + result);
			return;
		}
		#end

		var names = [for (i in 0...12) "vOutputNumber" + i + "WithALongName"];
		var vertex = "#version 300 es\n" + [for (name in names) 'out float $name;'].join(" ") + " void main () { "
			+ [for (i in 0...names.length) names[i] + ' = float ($i);'].join(" ") + " gl_Position = vec4 (0.0); }";
		var fragment = "#version 300 es\nprecision mediump float; out vec4 color; void main () { color = vec4 (1.0); }";

		var program = gl.createProgram();
		for (source in [{type: gl.VERTEX_SHADER, text: vertex}, {type: gl.FRAGMENT_SHADER, text: fragment}])
		{
			var shader = gl.createShader(source.type);
			gl.shaderSource(shader, source.text);
			gl.compileShader(shader);
			Assert.isTrue(gl.getShaderParameter(shader, gl.COMPILE_STATUS) != 0, gl.getShaderInfoLog(shader));
			gl.attachShader(program, shader);
			gl.deleteShader(shader);
		}

		try
		{
			gl.transformFeedbackVaryings(program, names, gl.INTERLEAVED_ATTRIBS);
			gl.linkProgram(program);
			Assert.isTrue(gl.getProgramParameter(program, gl.LINK_STATUS) != 0, "the program didn't link with its varyings: " + gl.getProgramInfoLog(program));

			var given = [];
			for (i in 0...names.length)
			{
				var info = gl.getTransformFeedbackVarying(program, i);
				given.push(info != null ? info.name : null);
			}
			Assert.same(names, given, "the transform feedback varyings came back named " + given.join(", "));
		}
		catch (e:Dynamic)
		{
			Assert.fail("setting or reading the transform feedback varyings threw " + e);
		}

		finishProgramTest(gl, program);
	}

	// A device reset sends RENDER_CONTEXT_LOST and then RENDER_CONTEXT_RESTORED. The first dropped the window's
	// context, and the second dispatched the context it had just dropped, so onRenderContextRestored got null and
	// the window, whose context stayed null, never rendered again (#2663). The two events go to a window of the
	// test's own, as the application would send them, and it has a context again, the one it was given
	public function testAWindowHasAContextAgainOnceItsContextIsRestored():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var window = createWindow();
		if (window == null || window.context == null)
		{
			trace("A second OpenGL window could not be made here, so a restored context was not tested");
			Assert.pass();
			return;
		}

		var application = Application.current;
		var backend:Dynamic = @:privateAccess application.__backend;
		var info:Dynamic = backend.renderEventInfo;
		var type:Int = info.type;
		var windows = @:privateAccess application.__windows;
		var lost = 0;
		var restored:Array<lime.graphics.RenderContext> = [];
		window.onRenderContextLost.add(function() lost++);
		window.onRenderContextRestored.add(function(context) restored.push(context));

		try
		{
			// Only this window hears them
			@:privateAccess application.__windows = [window];
			// RenderEventType's RENDER_CONTEXT_LOST and RENDER_CONTEXT_RESTORED, a type private to NativeApplication
			info.type = 1;
			backend.handleRenderEvent();
			info.type = 2;
			backend.handleRenderEvent();
		}
		catch (e:Dynamic)
		{
			Assert.fail("handling the lost and restored context threw " + e);
		}

		info.type = type;
		@:privateAccess application.__windows = windows;

		Assert.equals(1, lost, "onRenderContextLost was dispatched " + lost + " times");
		Assert.equals(1, restored.length, "onRenderContextRestored was dispatched " + restored.length + " times");
		Assert.notNull(window.context, "the window has no context once it was restored, so it never renders again");
		if (restored.length > 0) Assert.isTrue(restored[0] != null && restored[0] == window.context, "onRenderContextRestored was given " + restored[0]);

		window.close();
		makeCurrent(main);
	}

	// WebGL2RenderContext's srcOffset, srcLength and length count elements of the view, as in WebGL 2.
	// The views here start partway into their buffers, so a read that runs past a view stays in its buffer.

	public function testWebGL2BufferDataUploadsTheWholeView():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var view = floatsAt(new ArrayBuffer(48), 8, [1, 2, 3, 4, 5, 6]);
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);

		gl2.bufferData(gl.ARRAY_BUFFER, view, gl.STATIC_DRAW);

		Assert.same([1.0, 2, 3, 4, 5, 6], readArrayBuffer(gl));
		finishBufferTest(gl, buffer);
	}

	public function testWebGL2BufferDataTakesSrcOffsetAndLengthInElements():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var view = floatsAt(new ArrayBuffer(48), 8, [1, 2, 3, 4, 5, 6]);
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);

		gl2.bufferData(gl.ARRAY_BUFFER, view, gl.STATIC_DRAW, 2, 3);
		var uploaded = readArrayBuffer(gl);
		Assert.same([3.0, 4, 5], uploaded, "srcOffset 2, length 3 uploaded " + uploaded.join(", "));

		// A length of 0 takes the rest of the view
		gl2.bufferData(gl.ARRAY_BUFFER, view, gl.STATIC_DRAW, 4);
		uploaded = readArrayBuffer(gl);
		Assert.same([5.0, 6], uploaded, "srcOffset 4 uploaded " + uploaded.join(", "));

		finishBufferTest(gl, buffer);
	}

	public function testWebGL2BufferDataTakesASizeInBytes():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);

		gl2.bufferData(gl.ARRAY_BUFFER, 32, gl.DYNAMIC_DRAW);
		Assert.equals(32, gl.getBufferParameter(gl.ARRAY_BUFFER, gl.BUFFER_SIZE));

		// What is written into it afterwards is kept, as in a buffer filled from a view
		gl2.bufferSubData(gl.ARRAY_BUFFER, 0, floatsAt(new ArrayBuffer(32), 0, [1, 2, 3, 4, 5, 6, 7, 8]));
		Assert.same([1.0, 2, 3, 4, 5, 6, 7, 8], readArrayBuffer(gl));

		// null is no size, and still empties the buffer
		gl2.bufferData(gl.ARRAY_BUFFER, null, gl.DYNAMIC_DRAW);
		Assert.equals(0, gl.getBufferParameter(gl.ARRAY_BUFFER, gl.BUFFER_SIZE));

		finishBufferTest(gl, buffer);
	}

	public function testWebGLBufferDataTakesASizeInBytes():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var webgl:WebGLRenderContext = gl2;
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);

		webgl.bufferData(gl.ARRAY_BUFFER, 16, gl.DYNAMIC_DRAW);
		Assert.equals(16, gl.getBufferParameter(gl.ARRAY_BUFFER, gl.BUFFER_SIZE));

		finishBufferTest(gl, buffer);
	}

	public function testWebGL2BufferSubDataWritesTheWholeView():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
		gl.bufferData(gl.ARRAY_BUFFER, 32, new Float32Array(8), gl.STATIC_DRAW);

		gl2.bufferSubData(gl.ARRAY_BUFFER, 8, floatsAt(new ArrayBuffer(32), 4, [7, 8, 9]));

		Assert.same([0.0, 0, 7, 8, 9, 0, 0, 0], readArrayBuffer(gl));
		finishBufferTest(gl, buffer);
	}

	public function testWebGL2BufferSubDataTakesSrcOffsetAndLengthInElements():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
		gl.bufferData(gl.ARRAY_BUFFER, 32, new Float32Array(8), gl.STATIC_DRAW);

		gl2.bufferSubData(gl.ARRAY_BUFFER, 4, floatsAt(new ArrayBuffer(32), 4, [10, 20, 30, 40]), 1, 2);

		Assert.same([0.0, 20, 30, 0, 0, 0, 0, 0], readArrayBuffer(gl));
		finishBufferTest(gl, buffer);
	}

	public function testWebGL2UniformVectorsTakeTheWholeArray():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var program = createUniformProgram(gl);
		var location = gl.getUniformLocation(program, "values");

		gl2.uniform4fv(location, new Float32Array([for (i in 1...13) i]));

		Assert.same([1.0, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], readVectorUniforms(gl, program));
		finishProgramTest(gl, program);
	}

	public function testWebGL2UniformVectorsTakeSrcOffsetAndSrcLength():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var program = createUniformProgram(gl);
		var location = gl.getUniformLocation(program, "values");
		gl.uniform4fv(location, 3, new Float32Array(12));

		// Two vectors, from the fifth float on
		gl2.uniform4fv(location, new Float32Array([for (i in 1...17) i]), 4, 8);

		Assert.same([5.0, 6, 7, 8, 9, 10, 11, 12, 0, 0, 0, 0], readVectorUniforms(gl, program));
		finishProgramTest(gl, program);
	}

	public function testWebGL2UniformMatrixTakesTheWholeArray():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var program = createUniformProgram(gl);
		var location = gl.getUniformLocation(program, "transform");

		gl2.uniformMatrix4fv(location, false, new Float32Array([for (i in 1...17) i]));

		Assert.same([for (i in 1...17) (i : Float)], readMatrixUniform(gl, program));
		finishProgramTest(gl, program);
	}

	public function testWebGL2UniformMatrixTakesSrcOffsetAndSrcLengthInFloats():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var program = createUniformProgram(gl);
		var location = gl.getUniformLocation(program, "transform");
		gl.uniformMatrix4fv(location, 1, false, new Float32Array(16));

		gl2.uniformMatrix4fv(location, false, new Float32Array([for (i in 1...33) i]), 16, 16);

		Assert.same([for (i in 17...33) (i : Float)], readMatrixUniform(gl, program));
		finishProgramTest(gl, program);
	}

	public function testWebGL2ReadPixelsFillsTheViewFromItsStart():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var target = createTargetTexture(gl);
		var buffer = new ArrayBuffer(24);
		var view = new UInt8Array(buffer, 4, 16);

		gl2.readPixels(0, 0, 2, 2, gl.RGBA, gl.UNSIGNED_BYTE, view);

		Assert.same(TEXELS, [for (i in 0...16) view[i]]);
		Assert.same([0, 0, 0, 0, 0, 0, 0, 0], [for (i in 0...4) buffer.get(i)].concat([for (i in 20...24) buffer.get(i)]), "outside the view");
		finishTargetTest(gl, target);
	}

	public function testWebGL2ReadPixelsTakesDstOffsetInBytesForBytes():Void
	{
		// An element of a UInt8Array is a byte, so this offset is right whichever way it is counted
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var target = createTargetTexture(gl);
		var view = new UInt8Array(new ArrayBuffer(32), 2, 24);

		gl2.readPixels(0, 0, 2, 2, gl.RGBA, gl.UNSIGNED_BYTE, view, 4);

		Assert.same([0, 0, 0, 0].concat(TEXELS).concat([0, 0, 0, 0]), [for (i in 0...24) view[i]]);
		finishTargetTest(gl, target);
	}

	public function testWebGL2ReadPixelsTakesDstOffsetInElements():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		// Floats read from a float texture, so no driver converts them
		var gl = Application.current.window.context.gl;
		var texture = gl.createTexture();
		gl.bindTexture(gl.TEXTURE_2D, texture);
		gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
		gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, 1, 1, 0, gl.RGBA, gl.FLOAT, new Float32Array([0.25, 0.5, 0.75, 1]));
		gl.bindTexture(gl.TEXTURE_2D, null);
		var framebuffer = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);

		if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) != gl.FRAMEBUFFER_COMPLETE)
		{
			trace("This OpenGL cannot draw to a float texture, so readPixels with a dstOffset was not tested");
			Assert.pass();
		}
		else
		{
			var view = new Float32Array(new ArrayBuffer(48), 0, 12);
			gl2.readPixels(0, 0, 1, 1, gl.RGBA, gl.FLOAT, view, 4);
			Assert.same([0.0, 0, 0, 0, 0.25, 0.5, 0.75, 1, 0, 0, 0, 0], [for (i in 0...12) view[i]]);
		}

		finishTargetTest(gl, {texture: texture, framebuffer: framebuffer});
	}

	public function testWebGL2ClearBufferTakesTheWholeView():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var target = createTargetTexture(gl);

		gl2.clearBufferfv(gl.COLOR, 0, new Float32Array([0.2, 0.4, 0.6, 0.8]));

		assertTargetIs(gl, [51, 102, 153, 204]);
		finishTargetTest(gl, target);
	}

	public function testWebGL2ClearBufferTakesSrcOffsetInElements():Void
	{
		var gl2 = getWebGL2();
		if (gl2 == null) return;

		var gl = Application.current.window.context.gl;
		var target = createTargetTexture(gl);

		gl2.clearBufferfv(gl.COLOR, 0, new Float32Array([9, 9, 9, 9, 0.2, 0.4, 0.6, 0.8]), 4);

		assertTargetIs(gl, [51, 102, 153, 204]);
		finishTargetTest(gl, target);
	}

	#if (sys && target.threaded)
	public function testGLObjectsStayRegisteredWhileOtherThreadsCollect():Void
	{
		// Objects are made and deleted here while other threads collect, which runs the finalizers of
		// the objects dropped without being deleted. Registering and deregistering changed the same
		// objects without the finalizers' lock, which could hang or crash this (#2136).
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		var running = [true];
		var finished = new Deque<Int>();

		for (i in 0...3)
		{
			Thread.create(function()
			{
				var collections = 0;

				while (running[0])
				{
					var garbage = [for (j in 0...500) [j, j + 1, j + 2]];
					garbage = null;
					collect();
					collections++;
				}

				finished.add(collections);
			});
		}

		var live:Array<{texture:GLTexture, buffer:GLBuffer, framebuffer:GLFramebuffer}> = [];
		var made = 0;
		var end = haxe.Timer.stamp() + 1;

		while (haxe.Timer.stamp() < end)
		{
			for (i in 0...16)
			{
				// A name is only an object once it has been bound
				var texture = gl.createTexture();
				gl.bindTexture(gl.TEXTURE_2D, texture);
				var buffer = gl.createBuffer();
				gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
				var framebuffer = gl.createFramebuffer();
				gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
				made++;

				// One in four is kept, and the rest dropped for the collector to finalize
				if (i % 4 == 0) live.push({texture: texture, buffer: buffer, framebuffer: framebuffer});
			}

			while (live.length > 96)
			{
				var objects = live.shift();
				gl.deleteTexture(objects.texture);
				gl.deleteBuffer(objects.buffer);
				gl.deleteFramebuffer(objects.framebuffer);
			}

			gl.bindTexture(gl.TEXTURE_2D, null);
			gl.bindBuffer(gl.ARRAY_BUFFER, null);
			gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		}

		running[0] = false;
		var collections = 0;
		var stopped = 0;
		var deadline = haxe.Timer.stamp() + 5;

		while (stopped < 3 && haxe.Timer.stamp() < deadline)
		{
			var count:Null<Int> = finished.pop(false);

			if (count != null)
			{
				collections += count;
				stopped++;
			}
			else
			{
				Sys.sleep(0.01);
			}
		}

		var problems = [];
		for (objects in live)
		{
			if (!gl.isTexture(objects.texture)) problems.push("a live texture is not a texture");
			if (!gl.isBuffer(objects.buffer)) problems.push("a live buffer is not a buffer");
			if (!gl.isFramebuffer(objects.framebuffer)) problems.push("a live framebuffer is not a framebuffer");

			// Bindings are read back through the registered objects
			gl.bindTexture(gl.TEXTURE_2D, objects.texture);
			if (gl.getParameter(gl.TEXTURE_BINDING_2D) != objects.texture) problems.push("a bound texture is not found by its name");
			gl.bindBuffer(gl.ARRAY_BUFFER, objects.buffer);
			if (gl.getParameter(gl.ARRAY_BUFFER_BINDING) != objects.buffer) problems.push("a bound buffer is not found by its name");
			gl.bindFramebuffer(gl.FRAMEBUFFER, objects.framebuffer);
			if (gl.getParameter(gl.FRAMEBUFFER_BINDING) != objects.framebuffer) problems.push("a bound framebuffer is not found by its name");
		}

		gl.bindTexture(gl.TEXTURE_2D, null);
		gl.bindBuffer(gl.ARRAY_BUFFER, null);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);

		for (objects in live)
		{
			gl.deleteTexture(objects.texture);
			gl.deleteBuffer(objects.buffer);
			gl.deleteFramebuffer(objects.framebuffer);
		}

		Assert.equals(0, problems.length, problems.length + " problems with " + live.length + " live sets of " + made + ", first: " + problems[0]);
		Assert.equals(3, stopped, "the other threads did not all stop");
		Assert.isTrue(collections > 0, "the other threads did not collect");
	}
	#end

	// Framebuffers aren't shared between contexts, so each window's have names of their own, which
	// in two new contexts are usually the same numbers
	public function testACollectedFramebufferIsDeletedInTheContextThatMadeIt():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var first = createWindow();
		var other = createWindow();
		if (first == null || first.context == null || other == null || other.context == null) return;

		makeCurrent(first);
		var kept = makeFramebuffer(gl);

		makeCurrent(other);
		var names = makeFramebuffers(gl, 8);

		// Collected, then cleared with the first window's context current
		makeCurrent(first);
		collect();
		collect();
		gl.clear(gl.COLOR_BUFFER_BIT);
		Assert.isTrue(gl.isFramebuffer(kept), "another window's collected framebuffer deleted this window's of the same name");

		// and with the other window's
		makeCurrent(other);
		gl.clear(gl.COLOR_BUFFER_BIT);
		var left = [for (name in names) if (gl.isFramebuffer(framebufferNamed(name))) name];
		Assert.isTrue(left.length < names.length / 2, left.length + " of " + names.length + " collected framebuffers were not deleted in the context that made them");
		for (name in left) gl.deleteFramebuffer(framebufferNamed(name));

		makeCurrent(first);
		gl.deleteFramebuffer(kept);
		clearErrors(gl);
		makeCurrent(main);
	}

	// deleteFramebuffer() and the other deletes of objects contexts don't share deleted the name in whichever context
	// was current, so a framebuffer deleted while another window's context was current was never deleted from its
	// own, and a framebuffer of that name there was deleted instead (#2639). It is deleted in its own context, at
	// the latest once that is current again, as a collected one is
	public function testAFramebufferDeletedFromAnotherContextIsDeletedInItsOwn():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var first = createWindow();
		var other = createWindow();
		if (first == null || first.context == null || other == null || other.context == null) return;

		makeCurrent(first);
		var framebuffer = makeFramebuffer(gl);
		var object:lime.graphics.opengl.GL.GLObject = framebuffer;
		var name:Int = @:privateAccess object.id;

		makeCurrent(other);
		// A framebuffer of the other window's own with the same name, which the delete must leave alone: made until one
		// takes that name, the others deleted again
		var theirs:GLFramebuffer = null;
		var spare = [];
		for (i in 0...32)
		{
			var made = makeFramebuffer(gl);
			var madeObject:lime.graphics.opengl.GL.GLObject = made;
			if (@:privateAccess madeObject.id == name)
			{
				theirs = made;
				break;
			}
			spare.push(made);
		}
		for (made in spare) gl.deleteFramebuffer(made);
		if (theirs == null) theirs = makeFramebuffer(gl);
		var theirsObject:lime.graphics.opengl.GL.GLObject = theirs;
		var sameName = @:privateAccess theirsObject.id == name;
		gl.deleteFramebuffer(framebuffer);
		var theirsKept = gl.isFramebuffer(theirs);

		makeCurrent(first);
		collect();
		gl.clear(gl.COLOR_BUFFER_BIT);
		var left = gl.isFramebuffer(framebufferNamed(name));
		Assert.isFalse(left, "a framebuffer deleted while another window's context was current is still in its own");
		if (left) gl.deleteFramebuffer(framebufferNamed(name));

		makeCurrent(other);
		if (sameName)
		{
			Assert.isTrue(theirsKept, "deleting a framebuffer of another window's while this one's context was current deleted this one's of the same name");
		}
		else
		{
			trace("The two windows' framebuffers have different names here, so deleting this one's by mistake was not tested");
		}
		if (gl.isFramebuffer(theirs)) gl.deleteFramebuffer(theirs);

		clearErrors(gl);
		makeCurrent(main);
	}

	// readPixels() of an OpenGL window read whichever context was current, so reading a second window from outside
	// its own render read another window's pixels (#2649). The windows are hidden, and the pixel ownership rule leaves
	// a hidden window's default framebuffer undefined, so this depends on the driver keeping them, as NVIDIA's and
	// llvmpipe do
	public function testReadPixelsReadsTheWindowItIsCalledOn():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var red = createWindow();
		var blue = createWindow();
		if (red == null || red.context == null || blue == null || blue.context == null) return;

		makeCurrent(red);
		gl.clearColor(1, 0, 0, 1);
		gl.clear(gl.COLOR_BUFFER_BIT);
		makeCurrent(blue);
		gl.clearColor(0, 0, 1, 1);
		gl.clear(gl.COLOR_BUFFER_BIT);

		var image = red.readPixels(new lime.math.Rectangle(0, 0, 4, 4));
		Assert.notNull(image, "readPixels() gave nothing");
		if (image != null) Assert.equals(StringTools.hex(0xFFFF0000, 8), StringTools.hex(image.getPixel32(1, 1, ARGB32), 8), "the red window read as another's pixels");

		// And with an offscreen framebuffer of its own bound in the window's context, which the read went to instead
		makeCurrent(red);
		var offscreen = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, offscreen);
		makeCurrent(blue);

		var bound = red.readPixels(new lime.math.Rectangle(0, 0, 4, 4));
		Assert.notNull(bound, "readPixels() with a framebuffer bound gave nothing");
		if (bound != null) Assert.equals(StringTools.hex(0xFFFF0000, 8), StringTools.hex(bound.getPixel32(1, 1, ARGB32), 8), "with a framebuffer bound, the red window didn't read as itself");

		makeCurrent(red);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		gl.deleteFramebuffer(offscreen);
		clearErrors(gl);

		gl.clearColor(0, 0, 0, 0);
		makeCurrent(main);
	}

	// getAttachedShaders() turned the names GL gives into GLShader objects on HashLink alone, so on C++ and Neko it
	// gave plain integers typed as GLShader, which are no shader Lime knows (#2657)
	public function testAttachedShadersAreTheShadersAttached():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var program = gl.createProgram();
		var shader = gl.createShader(gl.VERTEX_SHADER);
		gl.attachShader(program, shader);

		var attached = gl.getAttachedShaders(program);
		Assert.equals(1, attached == null ? 0 : attached.length, "the attached shaders");
		if (attached != null && attached.length == 1) Assert.isTrue(attached[0] == shader, "the attached shader isn't the GLShader attached: " + attached[0]);

		gl.deleteProgram(program);
		gl.deleteShader(shader);
	}

	// getFramebufferAttachmentParameter(OBJECT_NAME) took the name for a texture first, and made and registered a
	// GLTexture for it when there was none, so a renderbuffer came back as a texture, whose collection later deleted
	// a real texture of that name (#2659)
	public function testARenderbufferAttachmentNamesTheRenderbuffer():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var framebuffer = gl.createFramebuffer();
		var renderbuffer = gl.createRenderbuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.bindRenderbuffer(gl.RENDERBUFFER, renderbuffer);
		gl.renderbufferStorage(gl.RENDERBUFFER, gl.RGBA4, 4, 4);
		gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, renderbuffer);

		var named:Dynamic = gl.getFramebufferAttachmentParameter(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.FRAMEBUFFER_ATTACHMENT_OBJECT_NAME);
		Assert.isTrue(named == renderbuffer, "the attachment's name gave " + Std.string(named) + ", not the renderbuffer");

		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		gl.bindRenderbuffer(gl.RENDERBUFFER, null);
		gl.deleteFramebuffer(framebuffer);
		gl.deleteRenderbuffer(renderbuffer);
		clearErrors(gl);
	}

	// Queries, transform feedback, syncs, bindBufferBase and uniform*ui were compiled only for GLES 3 targets, so on
	// Windows, macOS and Android they did nothing (#2675), and getQueryParameter, getInteger64 and other GL 3 getters
	// were stubs that gave 0 or null (#2677). On a desktop context of GL 3.3 or later both work
	public function testGL3QueriesAndGettersWorkOnADesktopContext():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var version:String = gl.getParameter(gl.VERSION);
		var number = ~/^(\d+)\.(\d+)/;
		if (version == null || version.indexOf("OpenGL ES") > -1 || !number.match(version) || Std.parseInt(number.matched(1)) * 10 + Std.parseInt(number.matched(2)) < 33)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("This context is " + version + ", not desktop GL 3.3 or later, so its GL 3 calls were not tested");
			Assert.pass();
			return;
		}

		var query = gl.createQuery();
		Assert.notNull(query, "createQuery() gave nothing on " + version);
		if (query != null)
		{
			gl.beginQuery(gl.ANY_SAMPLES_PASSED, query);
			gl.endQuery(gl.ANY_SAMPLES_PASSED);
			gl.finish();
			Assert.isTrue(gl.isQuery(query), "the query isn't one");
			Assert.notNull(gl.getQueryParameter(query, gl.QUERY_RESULT_AVAILABLE), "getQueryParameter() gave nothing");
			gl.deleteQuery(query);
		}

		var timeout = gl.getInteger64(gl.MAX_SERVER_WAIT_TIMEOUT);
		Assert.isFalse(haxe.Int64.isZero(timeout), "getInteger64(MAX_SERVER_WAIT_TIMEOUT) gave 0");

		// The rest of the lists: a sync, transform feedback, an unsigned uniform and an indexed buffer binding, each of
		// which does nothing, or gives nothing, while the calls are left out or stubbed
		var gl2:WebGL2RenderContext = gl;
		var sync = gl2.fenceSync(gl2.SYNC_GPU_COMMANDS_COMPLETE, 0);
		Assert.notNull(sync, "fenceSync() gave nothing");
		if (sync != null)
		{
			gl2.finish();
			Assert.equals(gl2.SIGNALED, gl2.getSyncParameter(sync, gl2.SYNC_STATUS), "a sync after finish() isn't signalled");
			gl2.deleteSync(sync);
		}

		var feedback = gl2.createTransformFeedback();
		Assert.notNull(feedback, "createTransformFeedback() gave nothing");
		if (feedback != null) gl2.deleteTransformFeedback(feedback);

		var program = gl2.createProgram();
		var sources = [
			{type: gl2.VERTEX_SHADER, text: "#version 330\nuniform uint u;\nlayout(std140) uniform Block { vec4 v; };\nout float x;\n"
				+ "void main () { x = float (u) + v.x; gl_Position = vec4 (0.0); }"},
			{type: gl2.FRAGMENT_SHADER, text: "#version 330\nin float x;\nout vec4 color;\nvoid main () { color = vec4 (x); }"}
		];
		for (source in sources)
		{
			var shader = gl2.createShader(source.type);
			gl2.shaderSource(shader, source.text);
			gl2.compileShader(shader);
			gl2.attachShader(program, shader);
			gl2.deleteShader(shader);
		}
		gl2.linkProgram(program);
		Assert.isTrue(gl2.getProgramParameter(program, gl2.LINK_STATUS) != 0, "the GL 3 program didn't link: " + gl2.getProgramInfoLog(program));
		gl2.useProgram(program);

		var location = gl2.getUniformLocation(program, "u");
		gl2.uniform1ui(location, 7);
		var given:Dynamic = gl2.getUniform(program, location);
		Assert.equals(7, given == null ? -1 : Std.int(given), "uniform1ui() of 7 read back as " + given);

		var indices = gl2.getUniformIndices(program, ["v"]);
		Assert.isTrue(indices != null && indices.length == 1, "getUniformIndices() gave " + indices);

		var block = gl2.createBuffer();
		gl2.bindBuffer(gl2.UNIFORM_BUFFER, block);
		gl2.bufferData(gl2.UNIFORM_BUFFER, new lime.utils.Float32Array(4), gl2.DYNAMIC_DRAW);
		gl2.bindBufferBase(gl2.UNIFORM_BUFFER, 0, block);
		var bound:Dynamic = gl2.getIndexedParameter(gl2.UNIFORM_BUFFER_BINDING, 0);
		// WebGL 2 gives the buffer, and a number is compared only as one, which HashLink needs
		Assert.isTrue(bound != null && !(Std.isOfType(bound, Int) && (bound : Int) == 0), "bindBufferBase() left UNIFORM_BUFFER_BINDING at 0 as " + bound);
		gl2.bindBuffer(gl2.UNIFORM_BUFFER, null);
		gl2.deleteBuffer(block);

		gl2.useProgram(null);
		gl2.deleteProgram(program);
		clearErrors(gl);
	}

	// The changelog lists collected vertex arrays as deleted in the context that made them, as framebuffers are, and
	// no test made one (#2709)
	public function testACollectedVertexArrayIsDeletedInTheContextThatMadeIt():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var first = createWindow();
		var other = createWindow();
		if (first == null || first.context == null || other == null || other.context == null) return;

		makeCurrent(first);
		var kept = makeVertexArray(gl);
		if (kept == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("This context has no vertex arrays, so they were not tested");
			Assert.pass();
			makeCurrent(main);
			return;
		}

		makeCurrent(other);
		var names = makeVertexArrays(gl, 8);

		makeCurrent(first);
		collect();
		collect();
		gl.clear(gl.COLOR_BUFFER_BIT);
		Assert.isTrue(gl.isVertexArray(kept), "another window's collected vertex array deleted this window's of the same name");

		makeCurrent(other);
		gl.clear(gl.COLOR_BUFFER_BIT);
		var left = [for (name in names) if (gl.isVertexArray(vertexArrayNamed(name))) name];
		Assert.isTrue(left.length < names.length / 2, left.length + " of " + names.length + " collected vertex arrays were not deleted in the context that made them");
		for (name in left) gl.deleteVertexArray(vertexArrayNamed(name));

		makeCurrent(first);
		gl.deleteVertexArray(kept);
		clearErrors(gl);
		makeCurrent(main);
	}

	private static function makeVertexArray(gl:OpenGLRenderContext):lime.graphics.opengl.GLVertexArrayObject
	{
		// A name becomes a vertex array once it is bound
		var vertexArray = gl.createVertexArray();
		if (vertexArray == null) return null;
		gl.bindVertexArray(vertexArray);
		gl.bindVertexArray(null);
		return vertexArray;
	}

	// Made here, so that nothing on the caller's stack keeps them
	private static function makeVertexArrays(gl:OpenGLRenderContext, count:Int):Array<Int>
	{
		var names = [];

		for (i in 0...count)
		{
			var object:lime.graphics.opengl.GL.GLObject = makeVertexArray(gl);
			names.push(@:privateAccess object.id);
		}

		return names;
	}

	private static function vertexArrayNamed(name:Int):lime.graphics.opengl.GLVertexArrayObject
	{
		return @:privateAccess new lime.graphics.opengl.GL.GLObject(name);
	}

	// And queries, which the changelog lists with vertex arrays (#2709). Where createQuery() gives nothing, as on Windows
	// and macOS until #2675 builds the calls there, the test says so and passes
	public function testACollectedQueryIsDeletedInTheContextThatMadeIt():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var first = createWindow();
		var other = createWindow();
		if (first == null || first.context == null || other == null || other.context == null) return;

		makeCurrent(first);
		var kept = makeQuery(gl);
		if (kept == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("This context makes no queries, so collected queries were not tested");
			Assert.pass();
			makeCurrent(main);
			return;
		}

		// Before anything is collected, so a query that was never made isn't taken for one deleted
		if (!gl.isQuery(kept))
		{
			Assert.fail("a query that was begun and ended is not a query, before anything was collected");
			gl.deleteQuery(kept);
			clearErrors(gl);
			makeCurrent(main);
			return;
		}

		makeCurrent(other);
		var names = makeQueries(gl, 8);

		makeCurrent(first);
		collect();
		collect();
		gl.clear(gl.COLOR_BUFFER_BIT);
		Assert.isTrue(gl.isQuery(kept), "another window's collected query deleted this window's of the same name");

		makeCurrent(other);
		gl.clear(gl.COLOR_BUFFER_BIT);
		var left = [for (name in names) if (gl.isQuery(queryNamed(name))) name];
		Assert.isTrue(left.length < names.length / 2, left.length + " of " + names.length + " collected queries were not deleted in the context that made them");
		for (name in left) gl.deleteQuery(queryNamed(name));

		makeCurrent(first);
		gl.deleteQuery(kept);
		clearErrors(gl);
		makeCurrent(main);
	}

	private static function makeQuery(gl:OpenGLRenderContext):lime.graphics.opengl.GLQuery
	{
		// A name becomes a query once it is begun. ANY_SAMPLES_PASSED is GL 3.3's, which macOS's
		// legacy 2.1 context, the one Lime asks for there, doesn't have: its begin failed, so the name
		// never became a query, and the test took that for one deleted. GL 1.5's SAMPLES_PASSED is there
		var query = gl.createQuery();
		if (query == null) return null;
		gl.beginQuery(gl.ANY_SAMPLES_PASSED, query);
		gl.endQuery(gl.ANY_SAMPLES_PASSED);

		if (!gl.isQuery(query))
		{
			clearErrors(gl);
			var SAMPLES_PASSED = 0x8914;
			gl.beginQuery(SAMPLES_PASSED, query);
			gl.endQuery(SAMPLES_PASSED);
		}

		return query;
	}

	// Made here, so that nothing on the caller's stack keeps them
	private static function makeQueries(gl:OpenGLRenderContext, count:Int):Array<Int>
	{
		var names = [];

		for (i in 0...count)
		{
			var object:lime.graphics.opengl.GL.GLObject = makeQuery(gl);
			names.push(@:privateAccess object.id);
		}

		return names;
	}

	private static function queryNamed(name:Int):lime.graphics.opengl.GLQuery
	{
		return @:privateAccess new lime.graphics.opengl.GL.GLObject(name);
	}

	public function testABoundFramebufferIsFoundInTheCurrentContext():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		var first = createWindow();
		var other = createWindow();
		if (first == null || first.context == null || other == null || other.context == null) return;

		makeCurrent(first);
		var mine = makeFramebuffer(gl);
		gl.bindFramebuffer(gl.FRAMEBUFFER, mine);

		makeCurrent(other);
		var theirs = makeFramebuffer(gl);

		makeCurrent(first);
		var bound:GLFramebuffer = gl.getParameter(gl.FRAMEBUFFER_BINDING);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		Assert.isTrue(bound == mine, "this window's bound framebuffer was found as another window's");
		gl.deleteFramebuffer(mine);
		clearErrors(gl);

		makeCurrent(other);
		gl.deleteFramebuffer(theirs);
		clearErrors(gl);
		makeCurrent(main);
	}

	private static function makeFramebuffer(gl:OpenGLRenderContext):GLFramebuffer
	{
		// A name becomes a framebuffer once it is bound
		var framebuffer = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		return framebuffer;
	}

	// Made here, so that nothing on the caller's stack keeps them
	private static function makeFramebuffers(gl:OpenGLRenderContext, count:Int):Array<Int>
	{
		var names = [];

		for (i in 0...count)
		{
			var object:lime.graphics.opengl.GL.GLObject = makeFramebuffer(gl);
			names.push(@:privateAccess object.id);
		}

		return names;
	}

	private static function framebufferNamed(name:Int):GLFramebuffer
	{
		return @:privateAccess new lime.graphics.opengl.GL.GLObject(name);
	}

	// A GLTransformFeedback dropped without deleteTransformFeedback() is deleted at the next clear()
	// Lime recorded a window's context as sharing whenever SDL made it, and on Windows SDL's legacy path ignores
	// wglShareLists' result, so a context that failed to share was still taken for one that did (#2667). Lime deletes
	// a collected texture where a context it records as sharing it is current, so with that wrong record the delete
	// went to a context without the texture, and it was never freed. Textures dropped from the main window and
	// cleared in a window of another pixel format, then in the main window, are gone from the main window's context:
	// deleted in the other where they're shared, or left for the main window where Lime knows they aren't. It can only
	// fail where wglShareLists fails, which no machine here or on CI makes happen
	public function testCollectedTexturesAreFreedWhetherOrNotAWindowShares():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);
		var names = makeTextures(gl, 32);

		var other = Application.current.createWindow({
			width: 64,
			height: 64,
			hidden: true,
			title: "OpenGLTest other format",
			context: {type: OPENGL, antialiasing: 4, depth: true, stencil: true}
		});

		if (other == null || other.context == null)
		{
			trace("A window of another pixel format could not be made here, so sharing with it was not tested");
			Assert.pass();
			makeCurrent(main);
			return;
		}

		collect();
		collect();
		makeCurrent(other);
		gl.clear(gl.COLOR_BUFFER_BIT);
		makeCurrent(main);
		gl.clear(gl.COLOR_BUFFER_BIT);

		var left = [];
		for (name in names)
		{
			var texture:GLTexture = @:privateAccess new lime.graphics.opengl.GL.GLObject(name);
			if (gl.isTexture(texture)) left.push(texture);
		}

		// The collector scans the stack conservatively, so it may keep the odd one
		Assert.isTrue(left.length < names.length / 2, left.length + " of " + names.length + " collected textures were left in the main window's context");

		for (texture in left) gl.deleteTexture(texture);
		clearErrors(gl);
		other.close();
		makeCurrent(main);
	}

	// Made here, so that nothing on the caller's stack keeps them
	private static function makeTextures(gl:OpenGLRenderContext, count:Int):Array<Int>
	{
		var names = [];

		for (i in 0...count)
		{
			var texture = gl.createTexture();
			gl.bindTexture(gl.TEXTURE_2D, texture);
			gl.bindTexture(gl.TEXTURE_2D, null);
			var object:lime.graphics.opengl.GL.GLObject = texture;
			names.push(@:privateAccess object.id);
		}

		return names;
	}

	#if (linux && software_gl)
	// With software-gl, the first window chose between the GPU and llvmpipe with an X11 probe, which said "no GPU"
	// whenever it couldn't run, as with no DISPLAY on Wayland or KMSDRM, and then set LIBGL_ALWAYS_SOFTWARE for the
	// process (#2671). A copy of the application with no DISPLAY, on Wayland where there is one and on SDL's offscreen
	// driver elsewhere, isn't put on the software renderer, which shows on any Linux machine, llvmpipe ones too, as
	// llvmpipe is what the GPU path gives there. Lime's SDL has neither driver, so there the copy has no video at all,
	// and software OpenGL, which can't help that, isn't chosen either. Where this window has hardware GL and the copy
	// makes a context, it draws with the GPU
	public function testWithoutAnX11DisplayTheGPUIsNotGivenUpOn():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var renderer:String = main.context.gl.getParameter(main.context.gl.RENDERER);
		var wayland = Sys.getEnv("WAYLAND_DISPLAY");
		var onWayland = wayland != null && wayland != "";
		var hardware = renderer != null && !~/llvmpipe|softpipe|swrast|software/i.match(renderer);

		// The probe of this process may have set LIBGL_ALWAYS_SOFTWARE, which the copy would take as its own
		var saved = new Map<String, String>();
		// LIME_SOFTWARE_GL, which a run that tests forced software OpenGL sets, would force the copy onto it too
		for (name in ["DISPLAY", "SDL_VIDEODRIVER", "LIBGL_ALWAYS_SOFTWARE", "LIME_SOFTWARE_GL", SOFTWARE_CHILD])
		{
			var value = Sys.getEnv(name);
			saved.set(name, value != null ? value : "");
		}
		Sys.putEnv("DISPLAY", "");
		Sys.putEnv("SDL_VIDEODRIVER", onWayland ? "wayland" : "offscreen");
		Sys.putEnv("LIBGL_ALWAYS_SOFTWARE", "");
		Sys.putEnv("LIME_SOFTWARE_GL", "");
		Sys.putEnv(SOFTWARE_CHILD, "1");
		var process = ChildProcess.start();
		for (name in saved.keys()) Sys.putEnv(name, saved.get(name));

		// Read on a thread with a time limit, so a copy that hangs fails the test instead of stopping the run
		var read = new sys.thread.Deque<String>();
		sys.thread.Thread.create(function()
		{
			var text = "";
			try
			{
				text = process.stdout.readAll().toString();
			}
			catch (_:Dynamic) {}
			read.add(text);
		});

		var output:String = null;
		var end = haxe.Timer.stamp() + 20;
		while ((output = read.pop(false)) == null && haxe.Timer.stamp() < end)
		{
			Sys.sleep(0.05);
		}

		var ended:String;
		if (output == null)
		{
			ChildProcess.end(process);
			output = read.pop(true);
			ended = "was killed after 20 s";
		}
		else
		{
			ended = "ended with code " + process.exitCode();
		}
		process.close();

		var said = output.indexOf("software-gl ");
		var answer = said > -1 ? StringTools.trim(output.substring(said + 12).split("\n")[0]) : "no answer, as the copy " + ended;
		Assert.isTrue(said > -1 && answer.indexOf("LIBGL_ALWAYS_SOFTWARE=1") == -1,
			"a copy with no X11 display, on " + (onWayland ? "Wayland" : "SDL's offscreen driver") + ", was put on the software renderer: " + answer);

		var drew = answer.indexOf("renderer=");
		if (hardware && drew > -1)
		{
			var copyRenderer = answer.substring(drew + 9);
			Assert.isFalse(~/llvmpipe|softpipe|swrast|software/i.match(copyRenderer),
				"with hardware GL here (" + renderer + "), a copy with no X11 display drew with " + copyRenderer);
		}
	}

	private static inline var SOFTWARE_CHILD = "LIME_TEST_SOFTWARE_GL_PROBE";

	/** Whether this is a copy of the application started on Wayland without an X11 display **/
	public static function isSoftwareChild():Bool
	{
		var value = Sys.getEnv(SOFTWARE_CHILD);
		return value != null && value != "";
	}

	/** In the copy: makes an OpenGL window, and says what it renders with and whether software was forced **/
	public static function runSoftwareChild():Void
	{
		var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "OpenGLTest probe", context: {type: OPENGL}});
		var renderer = (window != null && window.context != null && window.context.gl != null) ? window.context.gl.getParameter(window.context.gl.RENDERER) : null;
		var stdout = Sys.stdout();
		stdout.writeString("software-gl LIBGL_ALWAYS_SOFTWARE=" + Sys.getEnv("LIBGL_ALWAYS_SOFTWARE") + (renderer != null ? " renderer=" + renderer : " no context")
			+ "\n");
		stdout.flush();
	}
	#end

	public function testCollectedTransformFeedbacksAreDeleted():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		var names = makeTransformFeedbacks(gl, 32);

		if (names == null)
		{
			trace("There are no transform feedbacks here, so collecting them was not tested");
			Assert.pass();
			return;
		}

		collect();
		collect();
		gl.clear(gl.COLOR_BUFFER_BIT);

		var left = [];

		for (name in names)
		{
			var transformFeedback:GLTransformFeedback = @:privateAccess new lime.graphics.opengl.GL.GLObject(name);
			if (gl.isTransformFeedback(transformFeedback)) left.push(transformFeedback);
		}

		// The collector scans the stack conservatively, so it may keep the odd one
		Assert.isTrue(left.length < names.length / 2, left.length + " of " + names.length + " collected transform feedbacks were not deleted");

		for (transformFeedback in left) gl.deleteTransformFeedback(transformFeedback);
		clearErrors(gl);
	}

	// Made here, so that nothing on the caller's stack keeps them
	private static function makeTransformFeedbacks(gl:OpenGLRenderContext, count:Int):Array<Int>
	{
		var names = [];

		for (i in 0...count)
		{
			var transformFeedback = gl.createTransformFeedback();
			if (transformFeedback == null) return null;

			// A name becomes a transform feedback once it is bound
			gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, transformFeedback);
			gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, null);
			var object:lime.graphics.opengl.GL.GLObject = transformFeedback;
			names.push(@:privateAccess object.id);
		}

		clearErrors(gl);
		return names;
	}

	// A sync's address can be given to the next one, which collecting the first must not delete
	public function testCollectingADeletedSyncLeavesTheSyncsMadeAfterIt():Void
	{
		var main = getMainWindow();
		if (main == null) return;

		var gl = main.context.gl;
		makeCurrent(main);

		if (!makeAndDeleteSyncs(gl, 32))
		{
			trace("There are no syncs here, so collecting them was not tested");
			Assert.pass();
			return;
		}

		var syncs = [for (i in 0...32) gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0)];

		collect();
		collect();
		gl.clear(gl.COLOR_BUFFER_BIT);

		var deleted = 0;

		for (sync in syncs)
		{
			if (!gl.isSync(sync)) deleted++;
			gl.deleteSync(sync);
		}

		Assert.equals(0, deleted, "collecting deleted syncs deleted syncs that were still in use");
		clearErrors(gl);
	}

	private static function makeAndDeleteSyncs(gl:OpenGLRenderContext, count:Int):Bool
	{
		for (i in 0...count)
		{
			var sync = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
			if (sync == null) return false;
			gl.deleteSync(sync);
		}

		return true;
	}

	public function testPolygonModeDrawsLinesAndPointsOnDesktopOpenGL():Void
	{
		var window = getMainWindow();
		if (window == null) return;

		var gl = window.context.gl;
		makeCurrent(window);
		clearErrors(gl);

		Assert.equals(0x1B00, gl.POINT);
		Assert.equals(0x1B01, gl.LINE);
		Assert.equals(0x1B02, gl.FILL);
		Assert.equals(0x0B40, gl.POLYGON_MODE);

		if (window.context.type != OPENGL)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("The context is " + window.context.type + ", which has no polygon mode, so wireframes were not tested");
			Assert.pass();
			return;
		}

		// GL is the first window's context
		if (lime.graphics.opengl.GL.context == gl) Assert.isTrue(lime.graphics.opengl.GL.supportsPolygonMode, "GL does not support polygonMode on OpenGL");

		// A triangle over most of a 9x9 target, so its middle is not on an edge
		var size = 9;
		var texture = gl.createTexture();
		gl.bindTexture(gl.TEXTURE_2D, texture);
		gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
		gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, size, size, 0, gl.RGBA, gl.UNSIGNED_BYTE, 0);
		gl.bindTexture(gl.TEXTURE_2D, null);
		var framebuffer = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
		gl.viewport(0, 0, size, size);

		var program = createProgram(gl, "attribute vec2 position; void main () { gl_Position = vec4 (position, 0.0, 1.0); }",
			"void main () { gl_FragColor = vec4 (1.0, 1.0, 1.0, 1.0); }");
		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
		gl.bufferData(gl.ARRAY_BUFFER, 24, new Float32Array([-0.9, -0.9, 0.9, -0.9, 0.0, 0.9]), gl.STATIC_DRAW);
		var position = gl.getAttribLocation(program, "position");
		gl.useProgram(program);
		gl.enableVertexAttribArray(position);
		gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);

		var pixels = new UInt8Array(size * size * 4);
		var draw = function(mode:Int):{middle:Int, lit:Int}
		{
			gl.clearColor(0, 0, 0, 1);
			gl.clear(gl.COLOR_BUFFER_BIT);
			gl.polygonMode(gl.FRONT_AND_BACK, mode);
			gl.drawArrays(gl.TRIANGLES, 0, 3);
			gl.readPixels(0, 0, size, size, gl.RGBA, gl.UNSIGNED_BYTE, pixels);

			var lit = 0;
			for (i in 0...size * size)
			{
				if (pixels[i * 4] > 127) lit++;
			}

			return {middle: pixels[((size >> 1) * size + (size >> 1)) * 4], lit: lit};
		};

		var filled = draw(gl.FILL);
		var lines = draw(gl.LINE);
		var points = draw(gl.POINT);
		var error = gl.getError();

		// Put back, as other drawing in the context expects
		gl.polygonMode(gl.FRONT_AND_BACK, gl.FILL);
		var restored = draw(gl.FILL);

		gl.disableVertexAttribArray(position);
		gl.useProgram(null);
		gl.bindBuffer(gl.ARRAY_BUFFER, null);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		gl.deleteBuffer(buffer);
		gl.deleteFramebuffer(framebuffer);
		gl.deleteTexture(texture);
		gl.deleteProgram(program);
		clearErrors(gl);

		Assert.equals(gl.NO_ERROR, error, "polygonMode set GL error " + error);
		Assert.equals(255, filled.middle, "a filled triangle left its middle empty");
		Assert.equals(0, lines.middle, "a triangle drawn as lines filled its middle");
		Assert.isTrue(lines.lit > 0 && lines.lit < filled.lit, lines.lit + " pixels were drawn as lines, and " + filled.lit + " filled");
		Assert.equals(0, points.middle, "a triangle drawn as points filled its middle");
		Assert.isTrue(points.lit > 0 && points.lit < lines.lit, points.lit + " pixels were drawn as points, and " + lines.lit + " as lines");
		Assert.equals(filled.lit, restored.lit, "the triangle was not filled again");
	}

	#if software_gl
	public function testAForcedSoftwareContextDraws():Void
	{
		var forced = Sys.getEnv("LIME_SOFTWARE_GL");

		if (forced == null || forced == "" || forced == "0")
		{
			trace("LIME_SOFTWARE_GL is not set, so software OpenGL was not tested");
			Assert.pass();
			return;
		}

		if (Application.current.window == null) createWindow();
		var main = Application.current.window;

		if (main == null || main.context == null)
		{
			trace("There is no window here, so software OpenGL was not tested");
			Assert.pass();
			return;
		}

		var gl = main.context.gl;

		if (gl == null)
		{
			Assert.fail("The window fell back to " + main.context.type + " instead of software OpenGL");
			return;
		}

		makeCurrent(main);
		var renderer = gl.getString(gl.RENDERER);
		Assert.isFalse(main.context.attributes.hardware, renderer + " was reported as hardware");

		// A quad drawn over a red clear, so the pixels come from a shader, not only the clear
		var program = createProgram(gl, "attribute vec2 position; void main () { gl_Position = vec4 (position, 0.0, 1.0); }",
			"void main () { gl_FragColor = vec4 (0.0, 1.0, 0.0, 1.0); }");
		var texture = createTexture(gl, 0);
		var framebuffer = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
		gl.viewport(0, 0, 2, 2);
		gl.clearColor(1, 0, 0, 1);
		gl.clear(gl.COLOR_BUFFER_BIT);

		var buffer = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
		gl.bufferData(gl.ARRAY_BUFFER, 32, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
		var position = gl.getAttribLocation(program, "position");
		gl.useProgram(program);
		gl.enableVertexAttribArray(position);
		gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);
		gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);

		var pixels = new UInt8Array(16);
		gl.readPixels(0, 0, 2, 2, gl.RGBA, gl.UNSIGNED_BYTE, pixels);

		gl.disableVertexAttribArray(position);
		gl.useProgram(null);
		gl.bindBuffer(gl.ARRAY_BUFFER, null);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		gl.deleteBuffer(buffer);
		gl.deleteFramebuffer(framebuffer);
		gl.deleteTexture(texture);
		gl.deleteProgram(program);

		Assert.same([for (i in 0...16) i % 2 == 1 ? 255 : 0], [for (i in 0...16) pixels[i]], renderer + " did not draw the quad");
	}
	#end

	#if (android && !gles2)
	// Android asks for OpenGL ES 3.0, and 2.0 only where the GPU has no 3.0 or the application is built with gles2,
	// where SDL asked for 2.0 and a driver could give it, without the 3.0 calls (#1038, #1039). The emulator, as
	// nearly every Android GPU since 2013, has 3.0
	public function testAndroidGivesOpenGLES3WhereTheGPUHasIt():Void
	{
		if (Application.current.window == null) createWindow();
		var main = Application.current.window;

		if (main == null || main.context == null || main.context.gl == null)
		{
			Assert.fail("Android gave no OpenGL ES context");
			return;
		}

		var gl = main.context.gl;
		makeCurrent(main);
		var version:String = gl.getString(gl.VERSION);
		Assert.equals(lime.graphics.RenderContextType.OPENGLES, gl.type);

		// A device's GPU may have no 3.0, where 2.0 is what Lime falls back to, but the emulator always has it
		var model = lime.system.System.deviceModel;
		var emulator = model != null && (model.indexOf("SDK built for") > -1 || StringTools.startsWith(model, "sdk_gphone"));
		if (gl.version < 3 && !emulator)
		{
			trace("This GPU gave " + version + ", so whether Android asks for OpenGL ES 3.0 was not tested");
			Assert.pass();
			return;
		}

		Assert.isTrue(gl.version >= 3, "Android gave " + version + ", on " + gl.getString(gl.RENDERER));
		Assert.notNull(main.context.gles3, "Android's context has no GLES3 context, with " + version);
	}
	#end

	#if angle
	public function testAngleGivesOpenGLES3():Void
	{
		if (Application.current.window == null) createWindow();
		var main = Application.current.window;

		if (main == null || main.context == null || main.context.gl == null)
		{
			Assert.fail("ANGLE gave no OpenGL ES context");
			return;
		}

		var gl = main.context.gl;
		makeCurrent(main);
		var renderer:String = gl.getString(gl.RENDERER);
		Assert.isTrue(renderer.indexOf("ANGLE") > -1, renderer + " is not ANGLE");
		Assert.equals(lime.graphics.RenderContextType.OPENGLES, gl.type);
		Assert.isTrue(gl.version >= 3, "ANGLE gave OpenGL ES " + gl.version);
		Assert.notNull(main.context.gles3, "ANGLE's context has no GLES3 context");
		Assert.notNull(main.context.webgl2, "ANGLE's context has no WebGL 2 context");

		// Two instances of a quad, in GLSL ES 3.00, each placed over half of the
		// target by an attribute that steps once an instance
		var program = createProgram(gl,
			"#version 300 es\nin vec2 position; in float offset; void main () { gl_Position = vec4 (position.x * 0.5 + offset, position.y, 0.0, 1.0); }",
			"#version 300 es\nprecision mediump float; out vec4 color; void main () { color = vec4 (0.0, 1.0, 0.0, 1.0); }");
		var texture = createTexture(gl, 0);
		var framebuffer = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
		gl.viewport(0, 0, 2, 2);
		gl.clearColor(1, 0, 0, 1);
		gl.clear(gl.COLOR_BUFFER_BIT);

		var vertices = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, vertices);
		gl.bufferData(gl.ARRAY_BUFFER, 32, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
		var position = gl.getAttribLocation(program, "position");
		gl.useProgram(program);
		gl.enableVertexAttribArray(position);
		gl.vertexAttribPointer(position, 2, gl.FLOAT, false, 0, 0);

		var offsets = gl.createBuffer();
		gl.bindBuffer(gl.ARRAY_BUFFER, offsets);
		gl.bufferData(gl.ARRAY_BUFFER, 8, new Float32Array([-0.5, 0.5]), gl.STATIC_DRAW);
		var offset = gl.getAttribLocation(program, "offset");
		gl.enableVertexAttribArray(offset);
		gl.vertexAttribPointer(offset, 1, gl.FLOAT, false, 0, 0);
		gl.vertexAttribDivisor(offset, 1);

		gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, 2);
		var error = gl.getError();

		var pixels = new UInt8Array(16);
		gl.readPixels(0, 0, 2, 2, gl.RGBA, gl.UNSIGNED_BYTE, pixels);

		gl.vertexAttribDivisor(offset, 0);
		gl.disableVertexAttribArray(offset);
		gl.disableVertexAttribArray(position);
		gl.useProgram(null);
		gl.bindBuffer(gl.ARRAY_BUFFER, null);
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		gl.deleteBuffer(offsets);
		gl.deleteBuffer(vertices);
		gl.deleteFramebuffer(framebuffer);
		gl.deleteTexture(texture);
		gl.deleteProgram(program);

		Assert.equals(gl.NO_ERROR, error, "drawArraysInstanced set GL error " + error);
		Assert.same([for (i in 0...16) i % 2 == 1 ? 255 : 0], [for (i in 0...16) pixels[i]], renderer + " did not draw both instances");
	}
	#end

	private static function createProgram(gl:OpenGLRenderContext, vertexSource:String, fragmentSource:String):lime.graphics.opengl.GLProgram
	{
		var program = gl.createProgram();

		for (source in [{type: gl.VERTEX_SHADER, text: vertexSource}, {type: gl.FRAGMENT_SHADER, text: fragmentSource}])
		{
			var shader = gl.createShader(source.type);
			gl.shaderSource(shader, source.text);
			gl.compileShader(shader);
			Assert.isTrue(gl.getShaderParameter(shader, gl.COMPILE_STATUS) != 0, gl.getShaderInfoLog(shader));
			gl.attachShader(program, shader);
			gl.deleteShader(shader);
		}

		gl.linkProgram(program);
		Assert.isTrue(gl.getProgramParameter(program, gl.LINK_STATUS) != 0, gl.getProgramInfoLog(program));
		return program;
	}

	private static var TEXELS = [for (i in 0...16) i * 16 + 8];

	private static function getWebGL2():WebGL2RenderContext
	{
		var main = getMainWindow();
		if (main == null) return null;

		makeCurrent(main);
		if (main.context.webgl2 != null) return main.context.webgl2;

		// Desktop OpenGL 3 has every call these tests make, and a WebGL2RenderContext wraps the same context
		if (main.context.gl.version >= 3) return main.context.gl;

		trace("This OpenGL is older than 3.0, so WebGL2RenderContext was not tested");
		Assert.pass();
		return null;
	}

	private static function floatsAt(buffer:ArrayBuffer, byteOffset:Int, values:Array<Float>):Float32Array
	{
		var view = new Float32Array(buffer, byteOffset, values.length);
		for (i in 0...values.length)
			view[i] = values[i];
		return view;
	}

	/** The floats in the buffer bound to ARRAY_BUFFER, however many it holds **/
	private static function readArrayBuffer(gl:OpenGLRenderContext):Array<Float>
	{
		var size:Int = gl.getBufferParameter(gl.ARRAY_BUFFER, gl.BUFFER_SIZE);
		var floats = new Float32Array(size >> 2);
		if (size > 0) gl.getBufferSubData(gl.ARRAY_BUFFER, 0, floats.byteLength, floats);
		return [for (i in 0...floats.length) floats[i]];
	}

	private static function finishBufferTest(gl:OpenGLRenderContext, buffer:GLBuffer):Void
	{
		gl.bindBuffer(gl.ARRAY_BUFFER, null);
		gl.deleteBuffer(buffer);
		clearErrors(gl);
	}

	private static function createUniformProgram(gl:OpenGLRenderContext):GLProgram
	{
		var program = createProgram(gl,
			"uniform vec4 values[3]; uniform mat4 transform; attribute vec4 position; void main () { gl_Position = transform * position + values[0] + values[1] + values[2]; }",
			"void main () { gl_FragColor = vec4 (1.0); }");
		gl.useProgram(program);
		return program;
	}

	private static function readVectorUniforms(gl:OpenGLRenderContext, program:GLProgram):Array<Float>
	{
		var values = [];
		var vector = new Float32Array(4);

		for (i in 0...3)
		{
			gl.getUniformfv(program, gl.getUniformLocation(program, "values[" + i + "]"), vector);
			for (j in 0...4)
				values.push(vector[j]);
		}

		return values;
	}

	private static function readMatrixUniform(gl:OpenGLRenderContext, program:GLProgram):Array<Float>
	{
		var matrix = new Float32Array(16);
		gl.getUniformfv(program, gl.getUniformLocation(program, "transform"), matrix);
		return [for (i in 0...16) matrix[i]];
	}

	private static function describeUniform(value:Dynamic):String
	{
		if (value == null) return "null";

		if (Std.isOfType(value, ArrayBufferView))
		{
			var view:ArrayBufferView = value;
			if (view.type != lime.utils.ArrayBufferView.TypedArrayType.Float32) return "a typed array of type " + view.type;

			var floats:Float32Array = view;
			return "Float32Array [" + [for (i in 0...floats.length) floats[i]].join(", ") + "]";
		}

		return Std.string(value);
	}

	private static function finishProgramTest(gl:OpenGLRenderContext, program:GLProgram):Void
	{
		gl.useProgram(null);
		gl.deleteProgram(program);
		clearErrors(gl);
	}

	/** A framebuffer bound to a 2x2 texture holding TEXELS **/
	private static function createTargetTexture(gl:OpenGLRenderContext):{texture:GLTexture, framebuffer:GLFramebuffer}
	{
		var texels = new UInt8Array(16);
		for (i in 0...16)
			texels[i] = TEXELS[i];

		var texture = createTexture(gl, texels);
		var framebuffer = gl.createFramebuffer();
		gl.bindFramebuffer(gl.FRAMEBUFFER, framebuffer);
		gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
		return {texture: texture, framebuffer: framebuffer};
	}

	private static function assertTargetIs(gl:OpenGLRenderContext, rgba:Array<Int>, ?pos:haxe.PosInfos):Void
	{
		var pixels = new UInt8Array(16);
		gl.readPixels(0, 0, 2, 2, gl.RGBA, gl.UNSIGNED_BYTE, pixels);

		// A float becomes a byte by rounding, which may go either way at .5
		var actual:Array<Int> = [for (i in 0...16) pixels[i]];
		var close = true;
		for (i in 0...16)
		{
			if (Math.abs(actual[i] - rgba[i % 4]) > 1) close = false;
		}

		Assert.isTrue(close, "cleared to " + actual.slice(0, 4).join(", ") + ", not " + rgba.join(", "), pos);
	}

	private static function finishTargetTest(gl:OpenGLRenderContext, target:{texture:GLTexture, framebuffer:GLFramebuffer}):Void
	{
		gl.bindFramebuffer(gl.FRAMEBUFFER, null);
		gl.deleteFramebuffer(target.framebuffer);
		gl.deleteTexture(target.texture);
		clearErrors(gl);
	}

	private static function clearErrors(gl:OpenGLRenderContext):Void
	{
		var count = 0;
		while (gl.getError() != gl.NO_ERROR && count++ < 16) {}
	}

	private static function collect():Void
	{
		#if cpp
		cpp.vm.Gc.run(true);
		#elseif neko
		neko.vm.Gc.run(true);
		#elseif hl
		hl.Gc.major();
		#end
	}

	private static function getMainWindow():Window
	{
		// The first window created becomes the application's own
		if (Application.current.window == null) createWindow();

		var window = Application.current.window;

		if (window == null || window.context == null || window.context.gl == null)
		{
			// utest takes a warning as a failure, so the test passes, saying why
			trace("There is no OpenGL context here, so OpenGL was not tested");
			Assert.pass();
			return null;
		}

		return window;
	}

	private static function createTexture(gl:OpenGLRenderContext, data:DataPointer):GLTexture
	{
		var texture = gl.createTexture();
		gl.bindTexture(gl.TEXTURE_2D, texture);
		// A texture without mipmaps is complete, as copying needs, only with a filter that doesn't use them
		gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
		gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 2, 2, 0, gl.RGBA, gl.UNSIGNED_BYTE, data);
		gl.bindTexture(gl.TEXTURE_2D, null);
		return texture;
	}

	private static function createWindow():Window
	{
		// The window is left open, hidden, as closing the last window of the application ends it
		var window = Application.current.createWindow({width: 64, height: 64, hidden: true, title: "OpenGLTest", context: {type: OPENGL}});
		#if lime_test_require_opengl
		Assert.isTrue(window != null && window.context != null && window.context.gl != null, "The OpenGL tests require an OpenGL context");
		#end
		return window;
	}

	private static function makeCurrent(window:Window):Void
	{
		@:privateAccess lime._internal.backend.native.NativeCFFI.lime_window_context_make_current(window.__backend.handle);
	}
	#elseif (js && html5)
	public function testWebGLHasNoPolygonMode():Void
	{
		Assert.isFalse(lime.graphics.opengl.GL.supportsPolygonMode);

		// Does nothing, rather than failing
		lime.graphics.opengl.GL.polygonMode(lime.graphics.opengl.GL.FRONT_AND_BACK, lime.graphics.opengl.GL.LINE);
		Assert.equals(0x1B01, lime.graphics.opengl.GL.LINE);
	}

	@:timeout(10000)
	public function testWebGLBufferDataTakesASizeInBytes(async:utest.Async):Void
	{
		withWindow(function()
		{
			var context = Application.current.window.context;
			var webgl:WebGLRenderContext = context.webgl;

			if (webgl == null)
			{
				trace("The window has no WebGL context, so a buffer made from a size was not tested");
				Assert.pass();
				async.done();
				return;
			}

			var buffer = webgl.createBuffer();
			webgl.bindBuffer(webgl.ARRAY_BUFFER, buffer);

			webgl.bufferData(webgl.ARRAY_BUFFER, 32, webgl.DYNAMIC_DRAW);
			Assert.equals(32, webgl.getBufferParameter(webgl.ARRAY_BUFFER, webgl.BUFFER_SIZE));

			var webgl2:WebGL2RenderContext = context.webgl2;

			if (webgl2 != null)
			{
				webgl2.bufferData(webgl.ARRAY_BUFFER, 16, webgl.DYNAMIC_DRAW);
				Assert.equals(16, webgl.getBufferParameter(webgl.ARRAY_BUFFER, webgl.BUFFER_SIZE));
			}

			webgl.bindBuffer(webgl.ARRAY_BUFFER, null);
			webgl.deleteBuffer(buffer);
			async.done();
		});
	}

	/** The tests can start before the application has made its window **/
	private static function withWindow(done:Void->Void):Void
	{
		if (Application.current.window != null) done();
		else haxe.Timer.delay(withWindow.bind(done), 50);
	}
	#end
}
