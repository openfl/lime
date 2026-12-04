package;

import haxe.Int64;
import haxe.Timer;
import haxe.io.Bytes;
import lime.app.Application;
import lime.graphics.RenderContext;
import lime.graphics.RenderContextType;
import lime.graphics.VulkanRenderContext;
import lime.graphics.vulkan.VK;
import lime.graphics.vulkan.VKBuffer;
import lime.graphics.vulkan.VKCommandBuffer;
import lime.graphics.vulkan.VKCommandPool;
import lime.graphics.vulkan.VKDescriptorPool;
import lime.graphics.vulkan.VKDescriptorPoolSize;
import lime.graphics.vulkan.VKDescriptorSet;
import lime.graphics.vulkan.VKDescriptorSetLayout;
import lime.graphics.vulkan.VKDescriptorSetLayoutBinding;
import lime.graphics.vulkan.VKDevice;
import lime.graphics.vulkan.VKFence;
import lime.graphics.vulkan.VKFramebuffer;
import lime.graphics.vulkan.VKGraphicsPipelineInfo;
import lime.graphics.vulkan.VKImage;
import lime.graphics.vulkan.VKImageView;
import lime.graphics.vulkan.VKInstance;
import lime.graphics.vulkan.VKPhysicalDevice;
import lime.graphics.vulkan.VKPipeline;
import lime.graphics.vulkan.VKPipelineLayout;
import lime.graphics.vulkan.VKQueueFamilyInfo;
import lime.graphics.vulkan.VKRenderPass;
import lime.graphics.vulkan.VKSampler;
import lime.graphics.vulkan.VKSemaphore;
import lime.graphics.vulkan.VKShaderModule;
import lime.graphics.vulkan.VKSurface;
import lime.graphics.vulkan.VKSwapchain;
import lime.graphics.vulkan.VKUploadRing;
import lime.graphics.vulkan.VKVertexAttribute;
import lime.graphics.vulkan.VKVertexBinding;
import lime.system.System;
import lime.utils.Assets;

class Main extends Application
{
	private static inline var DEPTH_FORMAT = VK.FORMAT_D32_SFLOAT;
	private static inline var OFFSCREEN_FORMAT = VK.FORMAT_R8G8B8A8_UNORM;
	private static inline var OFFSCREEN_SIZE = 256;
	private static inline var REQUESTED_MSAA_SAMPLES = VK.SAMPLE_COUNT_4_BIT;

	private var colorImage:VKImage;
	private var colorView:VKImageView;
	private var commandBuffer:VKCommandBuffer;
	private var commandPool:VKCommandPool;
	private var cubeDescriptorSet:VKDescriptorSet;
	private var cubeDescriptorSetLayout:VKDescriptorSetLayout;
	private var cubeFragmentShader:VKShaderModule;
	private var cubeIndexBuffer:VKBuffer;
	private var cubePipeline:VKPipeline;
	private var cubePipelineLayout:VKPipelineLayout;
	private var cubeVertexBuffer:VKBuffer;
	private var cubeVertexShader:VKShaderModule;
	private var depthImage:VKImage;
	private var depthView:VKImageView;
	private var descriptorPool:VKDescriptorPool;
	private var device:VKDevice;
	private var fence:VKFence;
	private var finished:Bool = false;
	// What the checks for the audit's issues found, all reported together at the end, so one failing doesn't hide the rest
	private var auditFailures:Array<String> = [];
	// 0: the first frames and the pacing check; 1: frames after a resize; 2: pacing with slow frames; 3: done
	private var auditStage:Int = 0;
	private var auditFrames:Int = 0;
	private var auditStart:Float = -1;
	private var presentedFrames:Int = 0;
	private var pacingRenderer:lime.graphics.vulkan.VKRenderer;
	private var pacingBugRate:Float = 0;
	private var pacingFrames:Int = 0;
	private var pacingIntervals:Array<Float> = [];
	private var pacingLastFrame:Float = -1;
	private var pacingMeasureStart:Float = -1;
	private var pacingRefreshRate:Float = 0;
	private var pacingStart:Float = -1;
	private var framebuffers:Array<VKFramebuffer> = [];
	private var imageAvailable:VKSemaphore;
	private var imageViews:Array<VKImageView> = [];
	private var instance:VKInstance;
	private var offscreenDescriptorSet:VKDescriptorSet;
	private var offscreenDescriptorSetLayout:VKDescriptorSetLayout;
	private var offscreenFramebuffer:VKFramebuffer;
	private var offscreenImage:VKImage;
	private var offscreenPipeline:VKPipeline;
	private var offscreenPipelineLayout:VKPipelineLayout;
	private var offscreenRenderPass:VKRenderPass;
	private var offscreenSampler:VKSampler;
	private var offscreenView:VKImageView;
	private var physicalDevice:VKPhysicalDevice;
	private var preloadComplete:Bool = false;
	private var quadFragmentShader:VKShaderModule;
	private var quadIndexBuffer:VKBuffer;
	private var quadVertexBuffer:VKBuffer;
	private var quadVertexShader:VKShaderModule;
	private var queueFamily:VKQueueFamilyInfo;
	private var renderFinished:VKSemaphore;
	private var renderPass:VKRenderPass;
	private var msaaSamples:Int = VK.SAMPLE_COUNT_1_BIT;
	private var sourceTextureImage:VKImage;
	private var sourceTextureSampler:VKSampler;
	private var sourceTextureView:VKImageView;
	private var surface:VKSurface;
	private var swapchain:VKSwapchain;
	private var uniformBuffer:VKBuffer;
	private var windowCreated:Bool = false;

	public function new()
	{
		super();
	}

	override public function onWindowCreate():Void
	{
		super.onWindowCreate();

		if (window == null)
		{
			fail("Missing primary window");
			return;
		}

		if (window.context == null || window.context.type != RenderContextType.VULKAN || window.context.vulkan == null)
		{
			fail("Primary window was not created with a Vulkan context");
			return;
		}

		windowCreated = true;
		tryCreateRenderer();
	}

	override public function onPreloadComplete():Void
	{
		super.onPreloadComplete();

		preloadComplete = true;
		tryCreateRenderer();
	}

	override public function onWindowResize(width:Int, height:Int):Void
	{
		super.onWindowResize(width, height);

		if (!finished && device != null && device.isValid() && width > 0 && height > 0)
		{
			recreateSwapchain(width, height);
		}
	}

	override public function render(context:RenderContext):Void
	{
		super.render(context);

		if (finished)
		{
			return;
		}

		// The frames of the last stage are VKRenderer's, once this test's own renderer is gone
		if (auditStage == 2)
		{
			if (!checkSlowFramePacing()) return;
			auditStage = 3;
			finished = true;
			Timer.delay(complete, 50);
			return;
		}

		if (device == null || !drawFrame())
		{
			return;
		}

		switch (auditStage)
		{
			case 0:
				if (!checkPacing()) return;
				checkWhileRendering();

				// A resize recreates the swapchain, which the frames after it must be drawn at (#2706)
				auditStage = 1;
				auditFrames = 0;
				window.resize(96, 80);

			case 1:
				if (++auditFrames < 10) return;
				checkResize();
				auditStage = 2;

			default:
		}
	}

	private function audit(failure:String):Void
	{
		trace("Vulkan smoke check failed: " + failure);
		auditFailures.push(failure);
	}

	// The checks that need the swapchain and the device the frames are drawn with
	private function checkWhileRendering():Void
	{
		// readPixels() on a Vulkan window took the software path, which reads through an SDL renderer, and a Vulkan
		// window has none, so it gave an empty image with no error (#2652). It reads what VKRenderer presented, which
		// checkOverlay() reads back. These frames are this test's own swapchain's, which Lime can't draw again or read
		// once presented, so as documented they give an empty image, and nothing else
		var image = window.readPixels();
		if (image != null && (image.width > 0 || image.height > 0))
		{
			audit("readPixels() on a window drawn with its own swapchain gave " + image.width + "x" + image.height + " pixels, not an empty image");
		}

		// The scale came from an SDL renderer's output or an OpenGL drawable, and a Vulkan window has neither, so it was
		// always 1, where the swapchain, sized from SDL_Vulkan_GetDrawableSize, is in pixels (#2690). It can only fail at a
		// scale other than 1, which no CI runner has
		var pixels = Math.round(window.width * window.scale);
		if (pixels != swapchain.width)
		{
			audit("window.scale is " + window.scale + " for a window " + window.width + " wide, whose swapchain is " + swapchain.width + " pixels wide");
		}

		// A wait that timed out, the usual answer to a poll, came back as a failure that set the last error, the same as a
		// lost device (#2701)
		var unsignalled = device.createFence(false);
		if (unsignalled != null)
		{
			var before = VK.getLastError();
			var result = unsignalled.wait(Int64.ofInt(0));
			var signalled = result == VK.SUCCESS;
			var after = VK.getLastError();
			unsignalled.dispose();

			// The exact text, so that a last error already "vkWaitForFences failed" before the wait doesn't hide it
			if (signalled) audit("an unsignalled fence's wait(0) said it was signalled");
			else if (result != VK.TIMEOUT) audit("an unsignalled fence's wait(0) gave " + result + ", not VK.TIMEOUT");
			else if (after != before || after == "vkWaitForFences failed") audit("an unsignalled fence's wait(0), which timed out, set the last error to \"" + after + "\"");
		}

		// Mapped memory is written and flushed inside its allocation (#2706). Writes past it are checked at the end, in
		// checkMappedWritesStayInTheMapping()
		var buffer = device.createBufferWithMemory(Int64.ofInt(256), VK.BUFFER_USAGE_TRANSFER_SRC_BIT,
			VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT);
		if (buffer == null || buffer.memory == null)
		{
			audit("a host-visible buffer could not be made: " + VK.getLastError());
		}
		else
		{
			var memory = buffer.memory;
			var size = Int64.toInt(memory.size);
			if (!memory.map())
			{
				audit("host-visible memory could not be mapped: " + VK.getLastError());
			}
			else
			{
				if (!memory.writeBytes(Bytes.alloc(size)) || !memory.flush()) audit("writing and flushing a mapped allocation's own bytes failed: " + VK.getLastError());
				memory.unmap();
			}
			buffer.dispose(true);
		}

		// The device is made with every optional feature off, and createDevice() has no way to ask for one, so an
		// anisotropic sampler on it is invalid usage that may be ignored or crash (#2699). Unless the feature was enabled,
		// asking for one fails cleanly. The fix is expected to take features as createDevice()'s argument, as the issue
		// asks: one that turns on every feature the device has by default fails this
		var sampler = device.createSampler(VK.FILTER_LINEAR, VK.SAMPLER_ADDRESS_MODE_REPEAT, VK.SAMPLER_MIPMAP_MODE_LINEAR, true, 16);
		if (sampler != null)
		{
			sampler.dispose();
			audit("an anisotropic sampler was made on a device created without the samplerAnisotropy feature");
		}
	}

	private function checkResize():Void
	{
		var width = Math.round(window.width * window.scale);
		if (window.width != 96) audit("the window is " + window.width + " wide after resizing it to 96");
		if (swapchain.width != width) audit("after resizing the window to " + window.width + " wide, its swapchain is " + swapchain.width + " pixels wide");
	}

	// With vsync on, the loop runs unpaced and lets each swap wait for the display, and to know whether swaps wait it
	// timed them; Vulkan's presents weren't timed, so the whole render stood for the swap, and a render taking a quarter
	// of a refresh counted as a swap that waited. A mailbox present never waits, so frames that take a while ran
	// unthrottled (#2694). Frames that each take a third of a refresh still come no faster than the display. Returns
	// false while it measures
	private function checkSlowFramePacing():Bool
	{
		var now = Timer.stamp();
		if (auditStart < 0)
		{
			// VKRenderer picks a mailbox present first where the driver has it, for vsync AUTO, so the frames from here on
			// are its, on the surface this test's own swapchain gives up
			var deviceType = physicalDevice.deviceType;
			disposeRenderer();
			window.vsyncMode = lime.app.VSyncMode.AUTO;
			pacingRenderer = window.context.vulkan.createRenderer("Lime Vulkan Smoke pacing");

			if (pacingRenderer == null || !pacingRenderer.isValid || pacingRenderer.info.toLowerCase().indexOf("mailbox") == -1
				|| deviceType == VK.PHYSICAL_DEVICE_TYPE_CPU || pacingRefreshRate <= 0)
			{
				trace("VKRenderer presents with " + (pacingRenderer != null ? pacingRenderer.info : "nothing")
					+ " here, so pacing with slow frames on a hardware mailbox swapchain was not measured");
				if (pacingRenderer != null) pacingRenderer.dispose();
				pacingRenderer = null;
				return true;
			}

			window.frameRate = pacingRefreshRate * 4;
			auditStart = now;
			auditFrames = 0;
			return false;
		}

		if (!pacingRenderer.render(0.1, 0.2, 0.3))
		{
			audit("VKRenderer stopped rendering while pacing was measured: " + pacingRenderer.lastError);
			pacingRenderer.dispose();
			pacingRenderer = null;
			return true;
		}

		// Each frame takes a third of a refresh
		var end = now + 1 / pacingRefreshRate / 3;
		while (Timer.stamp() < end) {}

		if (now - auditStart < 0.5) return false;
		auditFrames++;
		if (now - auditStart < 3.5) return false;

		var rate = auditFrames / (now - auditStart - 0.5);
		window.frameRate = 60;
		pacingRenderer.dispose();
		pacingRenderer = null;

		if (rate > pacingRefreshRate * 1.25 + 2)
		{
			audit("with vsync AUTO and a mailbox swapchain, frames that each took a third of a refresh came " + Math.round(rate * 10) / 10
				+ " a second at a refresh rate of " + pacingRefreshRate + " Hz");
		}
		else
		{
			trace("With vsync AUTO and a mailbox swapchain, slow frames came " + Math.round(rate * 10) / 10 + " a second at " + pacingRefreshRate + " Hz");
		}

		return true;
	}

	// With vsync on and the frame rate above the refresh rate, each frame waits on the present, as it
	// does on the swap with OpenGL, and frames come once per refresh. Presents weren't counted as swaps,
	// so each frame was timed a whole number of milliseconds after the last, 17 ms at 60 Hz. The average
	// time between frames tells the two apart, over the frames that came within a refresh and a half of the
	// last: a display that misses a refresh now and then, as the macOS runners' virtual one does, lowers the
	// rate below the bug's 58.8 at 60 Hz, but the frames it doesn't hold back still come a refresh apart.
	// Timer.stamp() counts whole milliseconds, so at 60 Hz one frame comes 16 or 17 ms after the last, and
	// only an average shows the refresh. Returns false while it measures.
	private function checkPacing():Bool
	{
		var now = Timer.stamp();

		if (pacingStart < 0)
		{
			pacingRefreshRate = window.display != null && window.display.currentMode != null ? window.display.currentMode.refreshRate : 0;
			pacingBugRate = pacingRefreshRate > 0 ? 1000 / Math.ceil(1000 / pacingRefreshRate) : 0;

			// A software device, such as CI's lavapipe, doesn't wait for a display's refresh
			if (physicalDevice.deviceType == VK.PHYSICAL_DEVICE_TYPE_CPU)
			{
				trace("The Vulkan device draws in software, so frame pacing was not measured");
				return true;
			}

			if (pacingRefreshRate <= 0 || pacingRefreshRate - pacingBugRate < 0.5)
			{
				trace("At a refresh rate of " + pacingRefreshRate + " Hz the frame timing can't tell, so frame pacing was not measured");
				return true;
			}

			window.frameRate = pacingRefreshRate * 4;
			pacingStart = now;
			return false;
		}

		// Measured for three seconds once the loop has settled
		if (now - pacingStart < 0.5) return false;

		if (pacingMeasureStart < 0)
		{
			pacingMeasureStart = now;
			return false;
		}

		pacingFrames++;
		if (pacingLastFrame >= 0) pacingIntervals.push(now - pacingLastFrame);
		pacingLastFrame = now;
		if (now - pacingMeasureStart < 3) return false;

		var rate = pacingFrames / (now - pacingMeasureStart);
		window.frameRate = 60;

		var counted = 0;
		var total = 0.0;
		for (interval in pacingIntervals)
		{
			if (interval < 1.5 / pacingRefreshRate)
			{
				counted++;
				total += interval;
			}
		}

		if (counted == 0)
		{
			fail("With vsync on, no frame came within a refresh and a half of the last at a refresh rate of " + pacingRefreshRate + " Hz");
			return false;
		}

		var average = total / counted;
		var measured = Math.round(rate * 10) / 10 + " frames a second, " + Math.round(average * 10000) / 10 + " ms apart on average where no refresh was missed ("
			+ counted + " of " + pacingIntervals.length + "),";

		if (average > (1 / pacingRefreshRate + 1 / pacingBugRate) / 2)
		{
			fail("With vsync on, " + measured + " came at a refresh rate of " + pacingRefreshRate + " Hz");
			return false;
		}

		trace("With vsync on, " + measured + " came at a refresh rate of " + pacingRefreshRate + " Hz");
		return true;
	}

	private function createRenderer(context:VulkanRenderContext):Void
	{
		var extensions = context.getInstanceExtensions();
		if (extensions == null || extensions.length == 0)
		{
			fail("No Vulkan instance extensions were reported");
			return;
		}

		var procAddr = context.getInstanceProcAddr();
		if (!isNonZero(procAddr))
		{
			fail("vkGetInstanceProcAddr was not available");
			return;
		}

		instance = VK.createInstance(context, "LimeVulkanSmoke");
		if (instance == null || !instance.isValid())
		{
			fail("Failed to create Vulkan instance: " + VK.getLastError());
			return;
		}

		surface = instance.createSurface();
		if (surface == null || !surface.isValid())
		{
			fail("Failed to create Vulkan surface");
			return;
		}

		physicalDevice = instance.pickPhysicalDevice(surface);
		if (physicalDevice == null || !physicalDevice.hasQueueFamily(true, true))
		{
			fail("No present-capable graphics queue family was found");
			return;
		}
		msaaSamples = physicalDevice.supportsSampleCount(REQUESTED_MSAA_SAMPLES, true) ? REQUESTED_MSAA_SAMPLES : VK.SAMPLE_COUNT_1_BIT;

		queueFamily = physicalDevice.getQueueFamily(true, true);
		device = physicalDevice.createDevice(queueFamily);
		if (device == null || !device.isValid() || device.graphicsQueue == null || !device.graphicsQueue.isValid())
		{
			fail("Failed to create Vulkan logical device: " + VK.getLastError());
			return;
		}

		commandPool = device.createCommandPool(queueFamily);
		commandBuffer = commandPool != null ? commandPool.allocateCommandBuffer() : null;
		imageAvailable = device.createSemaphore();
		renderFinished = device.createSemaphore();
		fence = device.createFence(true);

		if (commandPool == null || commandBuffer == null || imageAvailable == null || renderFinished == null || fence == null)
		{
			fail("Failed to create Vulkan frame synchronization resources: " + VK.getLastError());
			return;
		}

		swapchain = device.createSwapchain(surface, window.width, window.height);
		if (swapchain == null || !swapchain.isValid() || swapchain.images.length == 0)
		{
			fail("Failed to create Vulkan swapchain: " + VK.getLastError());
			return;
		}

		if (!createSourceTexture()
			|| !createGeometry()
			|| !createDescriptorLayouts()
			|| !createOffscreenPass()
			|| !createOnscreenPass())
		{
			return;
		}
	}

	private function tryCreateRenderer():Void
	{
		if (device != null || !windowCreated || !preloadComplete || window == null || window.context == null || window.context.vulkan == null)
		{
			return;
		}

		createRenderer(window.context.vulkan);
	}

	private function createSourceTexture():Bool
	{
		sourceTextureImage = device.createImage(2, 2, OFFSCREEN_FORMAT, VK.IMAGE_USAGE_TRANSFER_DST_BIT | VK.IMAGE_USAGE_SAMPLED_BIT);
		if (sourceTextureImage == null || sourceTextureImage.allocateMemory(VK.MEMORY_PROPERTY_DEVICE_LOCAL_BIT) == null)
		{
			fail("Failed to create Vulkan texture image: " + VK.getLastError());
			return false;
		}

		var pixels = Bytes.alloc(16);
		var values = [
			0xFF, 0x90, 0x20, 0xFF,
			0x10, 0xD8, 0xFF, 0xFF,
			0xFF, 0xFF, 0xFF, 0xFF,
			0x20, 0x40, 0xFF, 0xFF
		];
		for (i in 0...values.length)
		{
			pixels.set(i, values[i]);
		}

		var staging = device.createStagingBuffer(Int64.ofInt(pixels.length), pixels);
		if (staging == null)
		{
			fail("Failed to create Vulkan texture staging buffer: " + VK.getLastError());
			return false;
		}

		if (!commandBuffer.reset()
			|| !commandBuffer.begin(VK.COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
			|| !commandBuffer.pipelineBarrierImage(sourceTextureImage, VK.IMAGE_LAYOUT_UNDEFINED, VK.IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
				VK.PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK.PIPELINE_STAGE_TRANSFER_BIT, 0, VK.ACCESS_TRANSFER_WRITE_BIT, VK.IMAGE_ASPECT_COLOR_BIT)
			|| !commandBuffer.copyBufferToImage(staging, sourceTextureImage, 2, 2)
			|| !commandBuffer.pipelineBarrierImage(sourceTextureImage, VK.IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK.IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
				VK.PIPELINE_STAGE_TRANSFER_BIT, VK.PIPELINE_STAGE_FRAGMENT_SHADER_BIT, VK.ACCESS_TRANSFER_WRITE_BIT, VK.ACCESS_SHADER_READ_BIT,
				VK.IMAGE_ASPECT_COLOR_BIT)
			|| !commandBuffer.end())
		{
			staging.dispose(true);
			fail("Failed to record Vulkan texture upload commands: " + VK.getLastError());
			return false;
		}

		if (!fence.waitForever() || !fence.reset() || !device.graphicsQueue.submit(commandBuffer, fence) || !fence.waitForever())
		{
			staging.dispose(true);
			fail("Failed to submit Vulkan texture upload: " + VK.getLastError());
			return false;
		}

		staging.dispose(true);

		sourceTextureView = sourceTextureImage.createView(OFFSCREEN_FORMAT);
		sourceTextureSampler = device.createSampler(VK.FILTER_NEAREST, VK.SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, VK.SAMPLER_MIPMAP_MODE_NEAREST);

		if (sourceTextureView == null || sourceTextureSampler == null)
		{
			fail("Failed to create Vulkan texture view/sampler: " + VK.getLastError());
			return false;
		}

		return true;
	}

	private function createGeometry():Bool
	{
		if (!createQuadGeometry() || !createCubeGeometry())
		{
			return false;
		}

		uniformBuffer = device.createUniformBuffer(Int64.ofInt(64), VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT);
		if (uniformBuffer == null)
		{
			fail("Failed to create Vulkan uniform buffer: " + VK.getLastError());
			return false;
		}

		return true;
	}

	private function createQuadGeometry():Bool
	{
		var vertices = Bytes.alloc(4 * 32);
		var data = [
			-0.72, -0.72, 0.0, 1.0, 1.0, 1.0, 1.0, 0.86,
			 0.72, -0.72, 1.0, 1.0, 1.0, 1.0, 1.0, 0.86,
			 0.72,  0.72, 1.0, 0.0, 1.0, 1.0, 1.0, 0.86,
			-0.72,  0.72, 0.0, 0.0, 1.0, 1.0, 1.0, 0.86
		];
		for (i in 0...data.length)
		{
			vertices.setFloat(i * 4, data[i]);
		}

		var indices = Bytes.alloc(6 * 2);
		var indexData = [0, 1, 2, 2, 3, 0];
		for (i in 0...indexData.length)
		{
			indices.setUInt16(i * 2, indexData[i]);
		}

		quadVertexBuffer = device.createVertexBuffer(Int64.ofInt(vertices.length), VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT,
			vertices);
		quadIndexBuffer = device.createIndexBuffer(Int64.ofInt(indices.length), VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT,
			indices);

		if (quadVertexBuffer == null || quadIndexBuffer == null)
		{
			fail("Failed to create Vulkan quad buffers: " + VK.getLastError());
			return false;
		}

		return true;
	}

	private function createCubeGeometry():Bool
	{
		var vertexData = [
			-1.0, -1.0,  1.0, 0.0, 1.0,  1.0, 0.85, 0.55, 1.0,
			 1.0, -1.0,  1.0, 1.0, 1.0,  1.0, 0.85, 0.55, 1.0,
			 1.0,  1.0,  1.0, 1.0, 0.0,  1.0, 0.85, 0.55, 1.0,
			-1.0,  1.0,  1.0, 0.0, 0.0,  1.0, 0.85, 0.55, 1.0,
			 1.0, -1.0, -1.0, 0.0, 1.0, 0.55,  0.8,  1.0, 1.0,
			-1.0, -1.0, -1.0, 1.0, 1.0, 0.55,  0.8,  1.0, 1.0,
			-1.0,  1.0, -1.0, 1.0, 0.0, 0.55,  0.8,  1.0, 1.0,
			 1.0,  1.0, -1.0, 0.0, 0.0, 0.55,  0.8,  1.0, 1.0,
			-1.0, -1.0, -1.0, 0.0, 1.0, 0.75,  1.0, 0.65, 1.0,
			-1.0, -1.0,  1.0, 1.0, 1.0, 0.75,  1.0, 0.65, 1.0,
			-1.0,  1.0,  1.0, 1.0, 0.0, 0.75,  1.0, 0.65, 1.0,
			-1.0,  1.0, -1.0, 0.0, 0.0, 0.75,  1.0, 0.65, 1.0,
			 1.0, -1.0,  1.0, 0.0, 1.0,  1.0, 0.75,  0.6, 1.0,
			 1.0, -1.0, -1.0, 1.0, 1.0,  1.0, 0.75,  0.6, 1.0,
			 1.0,  1.0, -1.0, 1.0, 0.0,  1.0, 0.75,  0.6, 1.0,
			 1.0,  1.0,  1.0, 0.0, 0.0,  1.0, 0.75,  0.6, 1.0,
			-1.0,  1.0,  1.0, 0.0, 1.0, 0.65, 0.95,  1.0, 1.0,
			 1.0,  1.0,  1.0, 1.0, 1.0, 0.65, 0.95,  1.0, 1.0,
			 1.0,  1.0, -1.0, 1.0, 0.0, 0.65, 0.95,  1.0, 1.0,
			-1.0,  1.0, -1.0, 0.0, 0.0, 0.65, 0.95,  1.0, 1.0,
			-1.0, -1.0, -1.0, 0.0, 1.0,  1.0, 0.65, 0.75, 1.0,
			 1.0, -1.0, -1.0, 1.0, 1.0,  1.0, 0.65, 0.75, 1.0,
			 1.0, -1.0,  1.0, 1.0, 0.0,  1.0, 0.65, 0.75, 1.0,
			-1.0, -1.0,  1.0, 0.0, 0.0,  1.0, 0.65, 0.75, 1.0
		];

		var indexData = [
			 0,  1,  2,  2,  3,  0,
			 4,  5,  6,  6,  7,  4,
			 8,  9, 10, 10, 11,  8,
			12, 13, 14, 14, 15, 12,
			16, 17, 18, 18, 19, 16,
			20, 21, 22, 22, 23, 20
		];

		var vertices = Bytes.alloc(vertexData.length * 4);
		for (i in 0...vertexData.length)
		{
			vertices.setFloat(i * 4, vertexData[i]);
		}

		var indices = Bytes.alloc(indexData.length * 2);
		for (i in 0...indexData.length)
		{
			indices.setUInt16(i * 2, indexData[i]);
		}

		cubeVertexBuffer = device.createVertexBuffer(Int64.ofInt(vertices.length), VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT,
			vertices);
		cubeIndexBuffer = device.createIndexBuffer(Int64.ofInt(indices.length), VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT,
			indices);

		if (cubeVertexBuffer == null || cubeIndexBuffer == null)
		{
			fail("Failed to create Vulkan cube buffers: " + VK.getLastError());
			return false;
		}

		return true;
	}

	private function createDescriptorLayouts():Bool
	{
		offscreenDescriptorSetLayout = device.createDescriptorSetLayout([
			new VKDescriptorSetLayoutBinding(0, VK.DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, VK.SHADER_STAGE_FRAGMENT_BIT)
		]);
		cubeDescriptorSetLayout = device.createDescriptorSetLayout([
			new VKDescriptorSetLayoutBinding(0, VK.DESCRIPTOR_TYPE_UNIFORM_BUFFER, VK.SHADER_STAGE_VERTEX_BIT),
			new VKDescriptorSetLayoutBinding(1, VK.DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, VK.SHADER_STAGE_FRAGMENT_BIT)
		]);
		descriptorPool = device.createDescriptorPool(2, [
			new VKDescriptorPoolSize(VK.DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, 2),
			new VKDescriptorPoolSize(VK.DESCRIPTOR_TYPE_UNIFORM_BUFFER, 1)
		]);

		if (offscreenDescriptorSetLayout == null || cubeDescriptorSetLayout == null || descriptorPool == null)
		{
			fail("Failed to create Vulkan descriptor layouts: " + VK.getLastError());
			return false;
		}

		return true;
	}

	private function createOffscreenPass():Bool
	{
		offscreenRenderPass = device.createRenderPass(OFFSCREEN_FORMAT, VK.FORMAT_UNDEFINED, VK.SAMPLE_COUNT_1_BIT, VK.ATTACHMENT_LOAD_OP_CLEAR,
			VK.ATTACHMENT_STORE_OP_STORE, VK.IMAGE_LAYOUT_UNDEFINED, VK.IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL);
		offscreenImage = device.createImage(OFFSCREEN_SIZE, OFFSCREEN_SIZE, OFFSCREEN_FORMAT,
			VK.IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK.IMAGE_USAGE_SAMPLED_BIT | VK.IMAGE_USAGE_TRANSFER_SRC_BIT);

		if (offscreenRenderPass == null
			|| offscreenImage == null
			|| offscreenImage.allocateMemory(VK.MEMORY_PROPERTY_DEVICE_LOCAL_BIT) == null)
		{
			fail("Failed to create Vulkan offscreen render target: " + VK.getLastError());
			return false;
		}

		offscreenView = offscreenImage.createView(OFFSCREEN_FORMAT);
		offscreenSampler = device.createSampler(VK.FILTER_LINEAR, VK.SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, VK.SAMPLER_MIPMAP_MODE_LINEAR);
		offscreenFramebuffer = offscreenView != null ? device.createFramebuffer(offscreenRenderPass, [offscreenView], OFFSCREEN_SIZE, OFFSCREEN_SIZE) : null;

		offscreenDescriptorSet = descriptorPool.allocate(offscreenDescriptorSetLayout);
		offscreenPipelineLayout = device.createPipelineLayout([offscreenDescriptorSetLayout]);
		quadVertexShader = device.createShaderModule(Assets.getBytes("Assets/shaders/quad.vert.spv"));
		quadFragmentShader = device.createShaderModule(Assets.getBytes("Assets/shaders/quad.frag.spv"));

		if (offscreenView == null
			|| offscreenSampler == null
			|| offscreenFramebuffer == null
			|| offscreenDescriptorSet == null
			|| offscreenPipelineLayout == null
			|| quadVertexShader == null
			|| quadFragmentShader == null
			|| !offscreenDescriptorSet.updateImage(0, sourceTextureView, sourceTextureSampler))
		{
			fail("Failed to create Vulkan offscreen pipeline resources: " + VK.getLastError());
			return false;
		}

		var info = new VKGraphicsPipelineInfo();
		info.blend = true;
		info.cullMode = VK.CULL_MODE_NONE;
		info.vertexBindings.push(new VKVertexBinding(0, 32, VK.VERTEX_INPUT_RATE_VERTEX));
		info.vertexAttributes.push(new VKVertexAttribute(0, 0, VK.FORMAT_R32G32_SFLOAT, 0));
		info.vertexAttributes.push(new VKVertexAttribute(1, 0, VK.FORMAT_R32G32_SFLOAT, 8));
		info.vertexAttributes.push(new VKVertexAttribute(2, 0, VK.FORMAT_R32G32B32A32_SFLOAT, 16));

		offscreenPipeline = device.createGraphicsPipeline(offscreenRenderPass, offscreenPipelineLayout, quadVertexShader, quadFragmentShader, info);
		if (offscreenPipeline == null)
		{
			fail("Failed to create Vulkan offscreen graphics pipeline: " + VK.getLastError());
			return false;
		}

		return true;
	}

	private function createOnscreenPass():Bool
	{
		if (msaaSamples != VK.SAMPLE_COUNT_1_BIT)
		{
			renderPass = device.createRenderPass(swapchain.format, DEPTH_FORMAT, msaaSamples, VK.ATTACHMENT_LOAD_OP_CLEAR, VK.ATTACHMENT_STORE_OP_DONT_CARE,
				VK.IMAGE_LAYOUT_UNDEFINED, VK.IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK.IMAGE_LAYOUT_UNDEFINED,
				VK.IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL, VK.ATTACHMENT_LOAD_OP_CLEAR, VK.ATTACHMENT_STORE_OP_DONT_CARE, swapchain.format,
				VK.ATTACHMENT_LOAD_OP_DONT_CARE, VK.ATTACHMENT_STORE_OP_STORE, VK.IMAGE_LAYOUT_UNDEFINED, VK.IMAGE_LAYOUT_PRESENT_SRC_KHR);
		}
		else
		{
			renderPass = device.createRenderPass(swapchain.format, DEPTH_FORMAT, VK.SAMPLE_COUNT_1_BIT, VK.ATTACHMENT_LOAD_OP_CLEAR,
				VK.ATTACHMENT_STORE_OP_STORE, VK.IMAGE_LAYOUT_UNDEFINED, VK.IMAGE_LAYOUT_PRESENT_SRC_KHR);
		}

		if (renderPass == null || !createColorResources() || !createDepthResources() || !createFramebuffers())
		{
			fail("Failed to create Vulkan onscreen render pass resources: " + VK.getLastError());
			return false;
		}

		cubeDescriptorSet = descriptorPool.allocate(cubeDescriptorSetLayout);
		cubePipelineLayout = device.createPipelineLayout([cubeDescriptorSetLayout]);
		cubeVertexShader = device.createShaderModule(Assets.getBytes("Assets/shaders/cube.vert.spv"));
		cubeFragmentShader = device.createShaderModule(Assets.getBytes("Assets/shaders/cube.frag.spv"));

		if (cubeDescriptorSet == null
			|| cubePipelineLayout == null
			|| cubeVertexShader == null
			|| cubeFragmentShader == null
			|| !cubeDescriptorSet.updateBuffer(0, uniformBuffer, 64)
			|| !cubeDescriptorSet.updateImage(1, offscreenView, offscreenSampler))
		{
			fail("Failed to create Vulkan cube descriptor resources: " + VK.getLastError());
			return false;
		}

		var info = new VKGraphicsPipelineInfo();
		info.depthTest = true;
		info.depthWrite = true;
		info.depthCompareOp = VK.COMPARE_OP_LESS;
		info.cullMode = VK.CULL_MODE_BACK_BIT;
		// The faces wind counter-clockwise seen from outside, and the projection's flip of Y undoes Vulkan's downward Y,
		// so they still do on screen. Taken as clockwise, the faces toward the viewer were the ones culled, and the cube
		// was drawn inside out, its far faces showing, which looked distorted as it turned
		info.frontFace = VK.FRONT_FACE_COUNTER_CLOCKWISE;
		info.rasterizationSamples = msaaSamples;
		info.vertexBindings.push(new VKVertexBinding(0, 36, VK.VERTEX_INPUT_RATE_VERTEX));
		info.vertexAttributes.push(new VKVertexAttribute(0, 0, VK.FORMAT_R32G32B32_SFLOAT, 0));
		info.vertexAttributes.push(new VKVertexAttribute(1, 0, VK.FORMAT_R32G32_SFLOAT, 12));
		info.vertexAttributes.push(new VKVertexAttribute(2, 0, VK.FORMAT_R32G32B32A32_SFLOAT, 20));

		cubePipeline = device.createGraphicsPipeline(renderPass, cubePipelineLayout, cubeVertexShader, cubeFragmentShader, info);
		if (cubePipeline == null)
		{
			fail("Failed to create Vulkan cube graphics pipeline: " + VK.getLastError());
			return false;
		}

		return true;
	}

	private function createColorResources():Bool
	{
		disposeColorResources();

		if (msaaSamples == VK.SAMPLE_COUNT_1_BIT)
		{
			return true;
		}

		colorImage = device.createImage(swapchain.width, swapchain.height, swapchain.format,
			VK.IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK.IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT, 1, 1, 1, VK.IMAGE_TYPE_2D, VK.IMAGE_TILING_OPTIMAL, msaaSamples);
		if (colorImage == null || colorImage.allocateMemory(VK.MEMORY_PROPERTY_DEVICE_LOCAL_BIT) == null)
		{
			return false;
		}

		colorView = colorImage.createView(swapchain.format);
		return colorView != null;
	}

	private function createDepthResources():Bool
	{
		disposeDepthResources();

		depthImage = device.createImage(swapchain.width, swapchain.height, DEPTH_FORMAT, VK.IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT, 1, 1, 1,
			VK.IMAGE_TYPE_2D, VK.IMAGE_TILING_OPTIMAL, msaaSamples);
		if (depthImage == null || depthImage.allocateMemory(VK.MEMORY_PROPERTY_DEVICE_LOCAL_BIT) == null)
		{
			return false;
		}

		depthView = depthImage.createView(DEPTH_FORMAT, VK.IMAGE_ASPECT_DEPTH_BIT);
		return depthView != null;
	}

	private function createFramebuffers():Bool
	{
		disposeSwapchainFramebuffers();

		for (image in swapchain.images)
		{
			var imageView = image.createView(swapchain.format);
			if (imageView == null)
			{
				fail("Failed to create Vulkan swapchain image view: " + VK.getLastError());
				return false;
			}

			var attachments = msaaSamples != VK.SAMPLE_COUNT_1_BIT ? [colorView, depthView, imageView] : [imageView, depthView];
			var framebuffer = device.createFramebuffer(renderPass, attachments, swapchain.width, swapchain.height);
			if (framebuffer == null)
			{
				imageView.dispose();
				fail("Failed to create Vulkan framebuffer: " + VK.getLastError());
				return false;
			}

			imageViews.push(imageView);
			framebuffers.push(framebuffer);
		}

		return true;
	}

	private function drawFrame():Bool
	{
		if (!fence.waitForever())
		{
			fail("Failed to wait for Vulkan frame fence: " + VK.getLastError());
			return false;
		}

		var acquired = swapchain.acquireNextImage(imageAvailable);
		if (acquired.result == VK.ERROR_OUT_OF_DATE_KHR)
		{
			return recreateSwapchain(window.width, window.height);
		}
		if (!acquired.isSuccess())
		{
			fail("Failed to acquire Vulkan swapchain image: " + VK.getLastError());
			return false;
		}

		var framebuffer = framebuffers[acquired.imageIndex];
		if (framebuffer == null)
		{
			fail("Swapchain image did not have a framebuffer");
			return false;
		}

		if (!updateCubeUniform())
		{
			fail("Failed to update Vulkan uniform buffer: " + VK.getLastError());
			return false;
		}

		// The offscreen image is every face's texture, with the quad in its middle. Its border is cleared to a mid grey,
		// which each face's colour tints, so the faces reach their edges and meet: cleared near black, as the window's
		// background is, the borders vanished and the cube looked like six squares apart
		if (!commandBuffer.reset()
			|| !commandBuffer.begin(VK.COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
			|| !commandBuffer.beginRenderPass(offscreenRenderPass, offscreenFramebuffer, OFFSCREEN_SIZE, OFFSCREEN_SIZE, 0.45, 0.5, 0.55, 1.0)
			|| !commandBuffer.setViewport(0, 0, OFFSCREEN_SIZE, OFFSCREEN_SIZE)
			|| !commandBuffer.setScissor(0, 0, OFFSCREEN_SIZE, OFFSCREEN_SIZE)
			|| !commandBuffer.bindPipeline(offscreenPipeline)
			|| !commandBuffer.bindDescriptorSet(offscreenPipelineLayout, offscreenDescriptorSet)
			|| !commandBuffer.bindVertexBuffer(quadVertexBuffer)
			|| !commandBuffer.bindIndexBuffer(quadIndexBuffer)
			|| !commandBuffer.drawIndexed(6)
			|| !commandBuffer.endRenderPass()
			|| !commandBuffer.pipelineBarrierImage(offscreenImage, VK.IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, VK.IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL,
				VK.PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, VK.PIPELINE_STAGE_FRAGMENT_SHADER_BIT, VK.ACCESS_COLOR_ATTACHMENT_WRITE_BIT,
				VK.ACCESS_SHADER_READ_BIT, VK.IMAGE_ASPECT_COLOR_BIT)
			|| !commandBuffer.beginRenderPass(renderPass, framebuffer, swapchain.width, swapchain.height, 0.07, 0.08, 0.09, 1.0, 1.0)
			|| !commandBuffer.setViewport(0, 0, swapchain.width, swapchain.height)
			|| !commandBuffer.setScissor(0, 0, swapchain.width, swapchain.height)
			|| !commandBuffer.bindPipeline(cubePipeline)
			|| !commandBuffer.bindDescriptorSet(cubePipelineLayout, cubeDescriptorSet)
			|| !commandBuffer.bindVertexBuffer(cubeVertexBuffer)
			|| !commandBuffer.bindIndexBuffer(cubeIndexBuffer)
			|| !commandBuffer.drawIndexed(36)
			|| !commandBuffer.endRenderPass()
			|| !commandBuffer.end())
		{
			fail("Failed to record Vulkan draw commands: " + VK.getLastError());
			return false;
		}

		if (!fence.reset()
			|| !device.graphicsQueue.submitSynced(commandBuffer, imageAvailable, renderFinished, fence)
			|| !fence.waitForever())
		{
			fail("Failed to submit Vulkan draw commands: " + VK.getLastError());
			return false;
		}

		var presentResult = device.graphicsQueue.present(swapchain, acquired.imageIndex, renderFinished);
		if (presentResult == VK.ERROR_OUT_OF_DATE_KHR)
		{
			return recreateSwapchain(window.width, window.height);
		}
		if (presentResult != VK.SUCCESS && presentResult != VK.SUBOPTIMAL_KHR)
		{
			fail("Failed to present Vulkan swapchain image: " + VK.getLastError());
			return false;
		}

		presentedFrames++;
		return true;
	}

	private function updateCubeUniform():Bool
	{
		var aspect = swapchain.height > 0 ? swapchain.width / swapchain.height : 1.0;
		var angle = Timer.stamp();
		var model = multiply(rotationY(angle), rotationX(angle * 0.61));
		var view = translation(0, 0, -4.25);
		var projection = perspective(Math.PI / 3, aspect, 0.1, 100);
		var mvp = multiply(projection, multiply(view, model));
		var bytes = Bytes.alloc(64);

		for (i in 0...16)
		{
			bytes.setFloat(i * 4, mvp[i]);
		}

		return uniformBuffer.upload(bytes);
	}

	private function recreateSwapchain(width:Int, height:Int):Bool
	{
		if (width <= 0 || height <= 0 || swapchain == null)
		{
			return false;
		}

		if (!device.waitIdle())
		{
			fail("Failed to idle Vulkan device before swapchain recreation: " + VK.getLastError());
			return false;
		}

		disposeSwapchainResources();
		var oldSwapchain = swapchain;
		swapchain = oldSwapchain.recreate(width, height);
		oldSwapchain.dispose();

		if (swapchain == null || !swapchain.isValid() || swapchain.images.length == 0)
		{
			fail("Failed to recreate Vulkan swapchain: " + VK.getLastError());
			return false;
		}

		return createColorResources() && createDepthResources() && createFramebuffers();
	}

	private function disposeSwapchainResources():Void
	{
		disposeSwapchainFramebuffers();
		disposeColorResources();
		disposeDepthResources();
	}

	private function disposeSwapchainFramebuffers():Void
	{
		for (framebuffer in framebuffers)
		{
			if (framebuffer != null)
			{
				framebuffer.dispose();
			}
		}
		framebuffers = [];

		for (imageView in imageViews)
		{
			if (imageView != null)
			{
				imageView.dispose();
			}
		}
		imageViews = [];
	}

	private function disposeColorResources():Void
	{
		if (colorView != null)
		{
			colorView.dispose();
			colorView = null;
		}
		if (colorImage != null)
		{
			colorImage.dispose(true);
			colorImage = null;
		}
	}

	private function disposeDepthResources():Void
	{
		if (depthView != null)
		{
			depthView.dispose();
			depthView = null;
		}
		if (depthImage != null)
		{
			depthImage.dispose(true);
			depthImage = null;
		}
	}

	private function complete():Void
	{
		disposeRenderer();

		if (!checkRendererRecovers())
		{
			return;
		}

		if (!checkDevicesRecordTheirOwnCommands())
		{
			return;
		}

		checkRendererWhileMinimised();
		checkOverlay();

		// A frame that only recreated the swapchain counted as drawn, so the test could pass without presenting (#2706)
		if (presentedFrames == 0) audit("no frame was presented");

		// Last, as with the bug its writes go outside the mapping
		checkMappedWritesStayInTheMapping();

		if (auditFailures.length > 0)
		{
			fail(auditFailures.length + " checks failed: " + auditFailures.join("; "));
			return;
		}

		if (window != null)
		{
			window.close();
		}
		System.exit(0);
	}

	/**
		map() with the default size recorded VK_WHOLE_SIZE, for which writeMapped() skipped its only bounds check, so a
		write past the end of the allocation went ahead (#2688). A write one byte past it is refused: one byte, which
		stays in any allocator's padding where the write goes ahead, on an instance and device of its own, after the
		other checks, once the renderer's instance is gone. Then upload() into memory map() had mapped mapped and
		unmapped it itself, so a write after it went through a pointer that was no longer mapped. That can end the
		process, so it comes last of all, saying so first.
	**/
	private function checkMappedWritesStayInTheMapping():Void
	{
		var lateInstance = VK.createInstance(window.context.vulkan, "LimeVulkanSmokeMapped");
		var latePhysicalDevice = lateInstance != null ? lateInstance.pickPhysicalDevice() : null;
		var family = latePhysicalDevice != null ? latePhysicalDevice.getQueueFamily(true, false) : null;
		var late = family != null ? latePhysicalDevice.createDevice(family) : null;
		if (late == null || !late.isValid())
		{
			audit("a device for the mapped write checks could not be made: " + VK.getLastError());
			if (lateInstance != null) lateInstance.dispose();
			return;
		}

		var buffer = late.createBufferWithMemory(Int64.ofInt(256), VK.BUFFER_USAGE_TRANSFER_SRC_BIT,
			VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT);
		if (buffer == null || buffer.memory == null)
		{
			audit("a host-visible buffer for the mapped write checks could not be made: " + VK.getLastError());
			late.dispose();
			lateInstance.dispose();
			return;
		}

		var memory = buffer.memory;
		var size = Int64.toInt(memory.size);
		if (!memory.map())
		{
			audit("host-visible memory could not be mapped: " + VK.getLastError());
		}
		else
		{
			if (memory.writeBytes(Bytes.alloc(size + 1))) audit("writeBytes() wrote " + (size + 1) + " bytes into a mapped allocation of " + size);

			Sys.println("Writing to mapped memory after upload() into it: a crash from here on is #2688's upload path");
			buffer.upload(Bytes.alloc(16));
			if (!memory.writeBytes(Bytes.alloc(size)))
			{
				audit("writeBytes() of a mapped allocation's own size failed after upload() into it: " + VK.getLastError());
			}
			memory.unmap();
		}

		buffer.dispose(true);
		late.dispose();
		lateInstance.dispose();
	}

	// A minimised window's surface reports a currentExtent of 0x0 on Windows, which the swapchain was made at, and
	// Vulkan allows no zero-sized swapchain (#2695). Resized while minimised, the renderer makes none, and renders once
	// the window is restored
	private function checkRendererWhileMinimised():Void
	{
		var renderer = window.context.vulkan.createRenderer("Lime Vulkan Smoke minimised");
		if (renderer == null || !renderer.isValid)
		{
			audit("VKRenderer was not created for the minimised window check: " + (renderer != null ? renderer.lastError : "null"));
			return;
		}

		renderer.render(0, 0, 0);
		window.minimized = true;

		// With no window manager, as under xvfb, minimising does nothing, and the check can't fail. (SDL keeps a minimised
		// window's size, so only the state tells; the surface's extent is what goes to 0x0)
		if (!window.minimized)
		{
			trace("The window couldn't be minimised to an empty surface here, so a swapchain at a zero extent was not tested");
		}

		renderer.resize();
		renderer.render(0, 0, 0);
		var minimisedError = renderer.lastError;
		window.minimized = false;
		renderer.resize();

		var rendered = false;
		for (i in 0...5)
		{
			if (renderer.render(0, 0, 0)) rendered = true;
		}

		if (minimisedError != null && minimisedError.indexOf("vkCreateSwapchainKHR") > -1)
		{
			audit("resizing while minimised made a swapchain at the surface's zero extent: " + minimisedError);
		}
		if (!rendered) audit("VKRenderer didn't render once the window was restored: " + renderer.lastError);
		renderer.dispose();
	}

	// setOverlayImage() gave the native renderer the whole buffer with no length, in the buffer's own layout, and the
	// frame copied it byte for byte into a B8G8R8A8 swapchain image, so an RGBA image showed red and blue swapped
	// (#2697). An opaque red overlay reads back red (through readPixels(), so it fails with it too, #2652)
	private function checkOverlay():Void
	{
		var renderer = window.context.vulkan.createRenderer("Lime Vulkan Smoke overlay");
		if (renderer == null || !renderer.isValid)
		{
			audit("VKRenderer was not created for the overlay check: " + (renderer != null ? renderer.lastError : "null"));
			return;
		}

		checkOverlayIsRed(renderer, new lime.graphics.Image(null, 0, 0, 16, 16, 0xFF0000FF), "an opaque red 16x16 overlay");

		// An overlay that is a window into a larger image showed the larger image's first rows (#2697): a red 16x16
		// window at (16, 16) of a 32x32 image that is blue elsewhere reads back red
		var whole = new lime.graphics.Image(null, 0, 0, 32, 32, 0x0000FFFF);
		whole.fillRect(new lime.math.Rectangle(16, 16, 16, 16), 0xFF0000FF);
		checkOverlayIsRed(renderer, new lime.graphics.Image(whole.buffer, 16, 16, 16, 16), "an overlay that is a red 16x16 window into a blue 32x32 image");

		renderer.dispose();
	}

	private function checkOverlayIsRed(renderer:lime.graphics.vulkan.VKRenderer, image:lime.graphics.Image, what:String):Void
	{
		if (!renderer.setOverlayImage(image, 0, 0))
		{
			audit("setOverlayImage() refused " + what + ": " + renderer.lastError);
			return;
		}

		for (i in 0...3) renderer.render(0, 0, 0);

		var read = window.readPixels();
		if (read == null || read.width < 8 || read.height < 8)
		{
			audit(what + " couldn't be read back, as readPixels() gave " + (read == null ? "null" : read.width + "x" + read.height + " pixels"));
			return;
		}

		var pixel = read.getPixel32(4, 4, RGBA32);
		var channels = [(pixel >> 24) & 0xFF, (pixel >> 16) & 0xFF, (pixel >> 8) & 0xFF];
		if (channels[0] < 200 || channels[1] > 50 || channels[2] > 50) audit(what + " read back as red, green, blue " + channels.join(", "));
	}

	// Each logical device records commands through its own Vulkan functions. Two devices alive at once
	// each clear an image to a colour of their own and read it back, in turn, and a device made after one
	// is disposed does as well, so functions looked up once for a device must stay with that device.
	private function checkDevicesRecordTheirOwnCommands():Bool
	{
		var checkInstance = VK.createInstance(window.context.vulkan, "LimeVulkanSmokeDevices");
		if (checkInstance == null || !checkInstance.isValid())
		{
			fail("Failed to create a Vulkan instance for the device check: " + VK.getLastError());
			return false;
		}

		var checkPhysicalDevice = checkInstance.pickPhysicalDevice();
		var family = checkPhysicalDevice != null ? checkPhysicalDevice.getQueueFamily(true, false) : null;
		if (family == null)
		{
			checkInstance.dispose();
			fail("No graphics queue family was found for the device check");
			return false;
		}

		var first = ClearTarget.create(checkPhysicalDevice, family);
		var second = ClearTarget.create(checkPhysicalDevice, family);
		var result:String = null;

		if (first == null || second == null)
		{
			result = "Failed to create two Vulkan devices at once: " + VK.getLastError();
		}
		else
		{
			result = first.check(255, 0, 0);
			if (result == null) result = second.check(0, 255, 0);
			if (result == null) result = first.check(0, 0, 255);
			if (result == null) result = second.check(255, 255, 0);

			first.dispose();
			first = null;

			var third = ClearTarget.create(checkPhysicalDevice, family);
			if (third == null) result = "Failed to create a Vulkan device after disposing one: " + VK.getLastError();
			if (result == null) result = third.check(0, 255, 255);
			if (result == null) result = second.check(255, 0, 255);
			if (third != null) third.dispose();
		}

		if (first != null) first.dispose();
		if (second != null) second.dispose();

		// The upload ring was in no check, though the renderer stages every dynamic upload through one (#2706)
		var ringFailure = UploadRingCheck.run(checkPhysicalDevice, family);
		if (ringFailure != null) audit(ringFailure);

		checkInstance.dispose();

		if (result != null)
		{
			fail(result);
			return false;
		}

		trace("Two Vulkan devices at once, and one made after another was disposed, each recorded its own commands");
		return true;
	}

	// VKRenderer, made to fail one step of a render, renders again afterwards. A render that failed
	// after resetting its fence used to leave it unsignalled, and the next render waited on it forever,
	// which the job's timeout catches. The fault is read only by natives built with
	// LIME_VULKAN_RENDERER_TESTS, which CI's are, and says so with the variable of that name.
	private function checkRendererRecovers():Bool
	{
		var built = Sys.getEnv("LIME_VULKAN_RENDERER_TESTS");
		if (built == null || built == "")
		{
			trace("Renderer recovery not checked: natives built without LIME_VULKAN_RENDERER_TESTS ignore the fault");
			return true;
		}

		for (step in ["reset", "record", "submit"])
		{
			Sys.putEnv("LIME_VULKAN_RENDERER_FAULT", step);
			var renderer = window.context.vulkan.createRenderer("Lime Vulkan Smoke");
			Sys.putEnv("LIME_VULKAN_RENDERER_FAULT", "");

			if (renderer == null || !renderer.isValid)
			{
				fail("VKRenderer was not created: " + (renderer != null ? renderer.lastError : "null"));
				return false;
			}

			if (renderer.render(0, 0, 0))
			{
				renderer.dispose();
				fail("VKRenderer rendered although its " + step + " step was made to fail");
				return false;
			}

			for (i in 0...3)
			{
				if (!renderer.render(0, 0, 0))
				{
					var error = renderer.lastError;
					renderer.dispose();
					fail("VKRenderer did not render again after its " + step + " step failed: " + error);
					return false;
				}
			}

			renderer.dispose();
			trace("VKRenderer rendered again after its " + step + " step failed");
		}

		return true;
	}

	private function disposeRenderer():Void
	{
		if (device != null && device.isValid())
		{
			device.waitIdle();
		}

		disposeSwapchainResources();
		if (offscreenFramebuffer != null) offscreenFramebuffer.dispose();
		if (offscreenView != null) offscreenView.dispose();
		if (offscreenImage != null) offscreenImage.dispose(true);
		if (offscreenSampler != null) offscreenSampler.dispose();
		if (cubeIndexBuffer != null) cubeIndexBuffer.dispose(true);
		if (cubeVertexBuffer != null) cubeVertexBuffer.dispose(true);
		if (quadIndexBuffer != null) quadIndexBuffer.dispose(true);
		if (quadVertexBuffer != null) quadVertexBuffer.dispose(true);
		if (uniformBuffer != null) uniformBuffer.dispose(true);
		if (cubePipeline != null) cubePipeline.dispose();
		if (cubePipelineLayout != null) cubePipelineLayout.dispose();
		if (offscreenPipeline != null) offscreenPipeline.dispose();
		if (offscreenPipelineLayout != null) offscreenPipelineLayout.dispose();
		if (descriptorPool != null) descriptorPool.dispose();
		if (cubeDescriptorSetLayout != null) cubeDescriptorSetLayout.dispose();
		if (offscreenDescriptorSetLayout != null) offscreenDescriptorSetLayout.dispose();
		if (sourceTextureSampler != null) sourceTextureSampler.dispose();
		if (sourceTextureView != null) sourceTextureView.dispose();
		if (sourceTextureImage != null) sourceTextureImage.dispose(true);
		if (cubeFragmentShader != null) cubeFragmentShader.dispose();
		if (cubeVertexShader != null) cubeVertexShader.dispose();
		if (quadFragmentShader != null) quadFragmentShader.dispose();
		if (quadVertexShader != null) quadVertexShader.dispose();
		if (renderPass != null) renderPass.dispose();
		if (offscreenRenderPass != null) offscreenRenderPass.dispose();
		if (fence != null) fence.dispose();
		if (renderFinished != null) renderFinished.dispose();
		if (imageAvailable != null) imageAvailable.dispose();
		if (commandBuffer != null) commandBuffer.dispose();
		if (commandPool != null) commandPool.dispose();
		if (swapchain != null) swapchain.dispose();
		if (device != null) device.dispose();
		if (surface != null) surface.dispose();
		if (instance != null) instance.dispose();

		commandBuffer = null;
		commandPool = null;
		colorImage = null;
		colorView = null;
		cubeDescriptorSet = null;
		cubeDescriptorSetLayout = null;
		cubeFragmentShader = null;
		cubeIndexBuffer = null;
		cubePipeline = null;
		cubePipelineLayout = null;
		cubeVertexBuffer = null;
		cubeVertexShader = null;
		descriptorPool = null;
		device = null;
		fence = null;
		imageAvailable = null;
		instance = null;
		offscreenDescriptorSet = null;
		offscreenDescriptorSetLayout = null;
		offscreenFramebuffer = null;
		offscreenImage = null;
		offscreenPipeline = null;
		offscreenPipelineLayout = null;
		offscreenRenderPass = null;
		offscreenSampler = null;
		offscreenView = null;
		quadFragmentShader = null;
		quadIndexBuffer = null;
		quadVertexBuffer = null;
		quadVertexShader = null;
		renderFinished = null;
		renderPass = null;
		sourceTextureImage = null;
		sourceTextureSampler = null;
		sourceTextureView = null;
		surface = null;
		swapchain = null;
		uniformBuffer = null;
	}

	private function fail(message:String):Void
	{
		trace("Vulkan smoke failed: " + message);
		disposeRenderer();
		System.exit(1);
	}

	private static function identity():Array<Float>
	{
		return [
			1.0, 0.0, 0.0, 0.0,
			0.0, 1.0, 0.0, 0.0,
			0.0, 0.0, 1.0, 0.0,
			0.0, 0.0, 0.0, 1.0
		];
	}

	private static inline function isNonZero(value:Int64):Bool
	{
		return value.high != 0 || value.low != 0;
	}

	private static function multiply(a:Array<Float>, b:Array<Float>):Array<Float>
	{
		var result = [];

		for (column in 0...4)
		{
			for (row in 0...4)
			{
				var value = 0.0;
				for (i in 0...4)
				{
					value += a[i * 4 + row] * b[column * 4 + i];
				}
				result[column * 4 + row] = value;
			}
		}

		return result;
	}

	private static function perspective(fovY:Float, aspect:Float, near:Float, far:Float):Array<Float>
	{
		var f = 1.0 / Math.tan(fovY * 0.5);
		var result = [
			f / aspect, 0.0,                         0.0,  0.0,
			       0.0,  -f,                         0.0,  0.0,
			       0.0, 0.0,          far / (near - far), -1.0,
			       0.0, 0.0, (far * near) / (near - far),  0.0
		];
		return result;
	}

	private static function rotationX(angle:Float):Array<Float>
	{
		var c = Math.cos(angle);
		var s = Math.sin(angle);
		var result = identity();
		result[5] = c;
		result[6] = s;
		result[9] = -s;
		result[10] = c;
		return result;
	}

	private static function rotationY(angle:Float):Array<Float>
	{
		var c = Math.cos(angle);
		var s = Math.sin(angle);
		var result = identity();
		result[0] = c;
		result[2] = -s;
		result[8] = s;
		result[10] = c;
		return result;
	}

	private static function translation(x:Float, y:Float, z:Float):Array<Float>
	{
		var result = identity();
		result[12] = x;
		result[13] = y;
		result[14] = z;
		return result;
	}
}

/** A logical device of its own with a 4x4 image that it clears and reads back **/
private class ClearTarget
{
	private static inline var SIZE = 4;

	private var buffer:VKBuffer;
	private var commandBuffer:VKCommandBuffer;
	private var commandPool:VKCommandPool;
	private var device:VKDevice;
	private var fence:VKFence;
	private var image:VKImage;

	private function new() {}

	public static function create(physicalDevice:VKPhysicalDevice, family:VKQueueFamilyInfo):ClearTarget
	{
		var target = new ClearTarget();
		target.device = physicalDevice.createDevice(family);
		if (target.device == null || !target.device.isValid()) return null;

		target.commandPool = target.device.createCommandPool(family);
		target.commandBuffer = target.commandPool != null ? target.commandPool.allocateCommandBuffer() : null;
		target.fence = target.device.createFence(false);
		target.image = target.device.createImage(SIZE, SIZE, VK.FORMAT_R8G8B8A8_UNORM, VK.IMAGE_USAGE_TRANSFER_DST_BIT | VK.IMAGE_USAGE_TRANSFER_SRC_BIT);
		var memory = target.image != null ? target.image.allocateMemory(VK.MEMORY_PROPERTY_DEVICE_LOCAL_BIT) : null;
		target.buffer = target.device.createBufferWithMemory(Int64.ofInt(SIZE * SIZE * 4), VK.BUFFER_USAGE_TRANSFER_DST_BIT,
			VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT);

		if (target.commandBuffer == null || target.fence == null || memory == null || target.buffer == null)
		{
			target.dispose();
			return null;
		}

		return target;
	}

	/** Clears the image, copies it to the buffer and reads it back, giving what went wrong or null **/
	public function check(red:Int, green:Int, blue:Int):String
	{
		if (!commandBuffer.reset()
			|| !commandBuffer.begin(VK.COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
			|| !commandBuffer.pipelineBarrierImage(image, VK.IMAGE_LAYOUT_UNDEFINED, VK.IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
				VK.PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK.PIPELINE_STAGE_TRANSFER_BIT, 0, VK.ACCESS_TRANSFER_WRITE_BIT, VK.IMAGE_ASPECT_COLOR_BIT)
			|| !commandBuffer.clearColorImage(image, VK.IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, red / 255, green / 255, blue / 255, 1)
			|| !commandBuffer.pipelineBarrierImage(image, VK.IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK.IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
				VK.PIPELINE_STAGE_TRANSFER_BIT, VK.PIPELINE_STAGE_TRANSFER_BIT, VK.ACCESS_TRANSFER_WRITE_BIT, VK.ACCESS_TRANSFER_READ_BIT,
				VK.IMAGE_ASPECT_COLOR_BIT)
			|| !commandBuffer.copyImageToBufferRegion(image, buffer, SIZE, SIZE)
			|| !commandBuffer.end())
		{
			return "Failed to record the device check's commands: " + VK.getLastError();
		}

		if (!fence.reset() || !device.graphicsQueue.submit(commandBuffer, fence) || !fence.waitForever())
		{
			return "Failed to run the device check's commands: " + VK.getLastError();
		}

		var bytes = Bytes.alloc(SIZE * SIZE * 4);
		if (!buffer.download(bytes))
		{
			return "Failed to read back the device check's image: " + VK.getLastError();
		}

		for (i in 0...SIZE * SIZE)
		{
			var pixel = [bytes.get(i * 4), bytes.get(i * 4 + 1), bytes.get(i * 4 + 2), bytes.get(i * 4 + 3)];
			if (pixel.join(",") != [red, green, blue, 255].join(","))
			{
				return "A device cleared its image to " + [red, green, blue, 255].join(",") + ", and read back " + pixel.join(",") + " at pixel " + i;
			}
		}

		return null;
	}

	public function dispose():Void
	{
		if (device != null && device.isValid()) device.waitIdle();
		if (buffer != null) buffer.dispose(true);
		if (image != null) image.dispose(true);
		if (fence != null) fence.dispose();
		if (commandBuffer != null) commandBuffer.dispose();
		if (commandPool != null) commandPool.dispose();
		if (device != null) device.dispose();
		buffer = null;
		image = null;
		fence = null;
		commandBuffer = null;
		commandPool = null;
		device = null;
	}
}

/**
	A device of its own with a 64-byte VKUploadRing. Two slices fill the ring, which is copied into a buffer and read
	back; a full ring gives no third; and the next frame starts over at the front, which is written and read back again
**/
private class UploadRingCheck
{
	private static inline var CAPACITY = 64;

	/** What went wrong, or null **/
	public static function run(physicalDevice:VKPhysicalDevice, family:VKQueueFamilyInfo):String
	{
		var device = physicalDevice.createDevice(family);
		if (device == null || !device.isValid()) return "a device for the upload ring check could not be made: " + VK.getLastError();

		var commandPool = device.createCommandPool(family);
		var commandBuffer = commandPool != null ? commandPool.allocateCommandBuffer() : null;
		var fence = device.createFence(false);
		var ring = new VKUploadRing(device, CAPACITY);
		var readback = device.createBufferWithMemory(Int64.ofInt(CAPACITY), VK.BUFFER_USAGE_TRANSFER_DST_BIT,
			VK.MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK.MEMORY_PROPERTY_HOST_COHERENT_BIT);

		var result:String = null;
		if (commandBuffer == null || fence == null || !ring.isValid() || readback == null)
		{
			result = "the upload ring check's ring, buffer or commands could not be made: " + VK.getLastError();
		}
		else
		{
			result = fill(ring, [0x11, 0x22], 0, device, commandBuffer, fence, readback);
			if (result == null && ring.reserve(1, 1) != null) result = "a full upload ring of " + CAPACITY + " bytes gave another slice";
			if (result == null)
			{
				ring.beginFrame(1);
				result = fill(ring, [0x33, 0x44], 1, device, commandBuffer, fence, readback);
			}
		}

		device.waitIdle();
		if (readback != null) readback.dispose(true);
		ring.dispose();
		if (fence != null) fence.dispose();
		if (commandBuffer != null) commandBuffer.dispose();
		if (commandPool != null) commandPool.dispose();
		device.dispose();
		return result;
	}

	/** Two slices of half the ring each, written with `values`, then the ring copied out and read back **/
	private static function fill(ring:VKUploadRing, values:Array<Int>, frame:Int, device:VKDevice, commandBuffer:VKCommandBuffer, fence:VKFence,
			readback:VKBuffer):String
	{
		var half = CAPACITY >> 1;

		for (index in 0...values.length)
		{
			var slice = ring.reserve(half, 4);
			if (slice == null) return "frame " + frame + "'s upload ring gave no slice " + index + " of " + half + " bytes";

			var bytes = Bytes.alloc(half);
			bytes.fill(0, half, values[index]);
			if (!ring.writeBytes(slice, bytes)) return "frame " + frame + "'s upload ring slice " + index + " could not be written: " + VK.getLastError();
		}

		if (!ring.flush()) return "the upload ring could not be flushed: " + VK.getLastError();

		if (!commandBuffer.reset()
			|| !commandBuffer.begin(VK.COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT)
			|| !commandBuffer.copyBuffer(ring.buffer, readback, Int64.ofInt(CAPACITY))
			|| !commandBuffer.end())
		{
			return "the upload ring's copy could not be recorded: " + VK.getLastError();
		}

		if (!fence.reset() || !device.graphicsQueue.submit(commandBuffer, fence) || !fence.waitForever())
		{
			return "the upload ring's copy could not be run: " + VK.getLastError();
		}

		var read = Bytes.alloc(CAPACITY);
		if (!readback.download(read)) return "the upload ring's copy could not be read back: " + VK.getLastError();

		for (i in 0...CAPACITY)
		{
			var expected = values[i < half ? 0 : 1];
			if (read.get(i) != expected) return "frame " + frame + "'s upload ring read back byte " + i + " as " + read.get(i) + ", where " + expected + " was written";
		}

		return null;
	}
}
