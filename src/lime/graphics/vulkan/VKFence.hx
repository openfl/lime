package lime.graphics.vulkan;

import haxe.Int64;
#if (!lime_doc_gen || lime_cffi)
import lime._internal.backend.native.NativeCFFI;
#end

/**
	A Vulkan fence used for CPU/GPU synchronization.

	Vulkan support is experimental: this API can change in a minor release.
**/
@:access(lime.graphics.VulkanRenderContext)
@:access(lime._internal.backend.native.NativeCFFI)
class VKFence
{
	public var device(default, null):VKDevice;
	public var handle(default, null):Int64;

	@:allow(lime.graphics.vulkan.VKDevice)
	private function new(device:VKDevice, handle:Int64)
	{
		this.device = device;
		this.handle = handle;
	}

	public function dispose():Void
	{
		#if (!macro && lime_cffi && lime_vulkan)
		if (isValid() && device != null && device.isValid())
		{
			NativeCFFI.lime_vk_destroy_fence(device.instance.context.__windowHandle, device.instance.handle.high, device.instance.handle.low,
				device.handle.high, device.handle.low, handle.high, handle.low);
			handle = Int64.ofInt(0);
		}
		#end
	}

	public inline function get():Int64
	{
		return handle;
	}

	public inline function isValid():Bool
	{
		return !VK.__isZero(handle);
	}

	public function reset():Bool
	{
		#if (!macro && lime_cffi && lime_vulkan)
		if (isValid() && device != null && device.isValid())
		{
			return NativeCFFI.lime_vk_reset_fence(device.instance.context.__windowHandle, device.instance.handle.high, device.instance.handle.low,
				device.handle.high, device.handle.low, handle.high, handle.low);
		}
		#end

		return false;
	}

	/**
		Waits up to `timeout` nanoseconds for the fence to be signalled, and gives `VK.SUCCESS` once it is,
		`VK.TIMEOUT` if it isn't yet, which leaves `VK.getLastError()` as it was, or a negative `VkResult` when the
		wait failed, as with a lost device.
	**/
	public function wait(timeout:Int64):Int
	{
		#if (!macro && lime_cffi && lime_vulkan)
		if (isValid() && device != null && device.isValid())
		{
			return NativeCFFI.lime_vk_wait_for_fence(device.instance.context.__windowHandle, device.instance.handle.high, device.instance.handle.low,
				device.handle.high, device.handle.low, handle.high, handle.low, timeout.high, timeout.low);
		}
		#end

		return VK.ERROR_INITIALIZATION_FAILED;
	}

	/** Waits until the fence is signalled, and gives whether it was, or false when the wait failed. **/
	public function waitForever():Bool
	{
		return wait(Int64.make(-1, -1)) == VK.SUCCESS;
	}
}
