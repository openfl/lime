package lime._internal.backend.native;

import haxe.io.Bytes;
import lime.net.WebSocket;
import lime.net.WebSocketError;
import lime.system.CFFI;
#if (haxe4 && (cpp || hl || neko))
import wsproto.socket.Connection;
import wsproto.socket.ConnectionError;
import wsproto.socket.Loop;
#end

/**
	A WebSocket's native side: a `Connection` of wsproto's, the library
	CrossByte's WebSocket runs on, over a socket of Haxe's own, whose
	callbacks become the `WebSocket`'s events.

	Every connection and server is on one loop of Lime's, which the
	application's loop polls once a frame (`__update`) from the first one
	on: what has arrived is read and delivered there, and what waits to go
	is written. With `FrameOptions.idleFrameRate` it is polled between
	frames as well, as often as frames would have come, while any is open. A client's connect runs on a thread of wsproto's, so the
	loop never waits on the network. wsproto needs Haxe 4.
**/
#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime._internal.backend.native.NativeApplication)
@:access(lime._internal.backend.native.NativeCFFI)
@:access(lime.net.WebSocket)
class NativeWebSocket
{
	#if (haxe4 && (cpp || hl || neko))
	// Lime's own, so a library polling wsproto's shared loop from a thread
	// of its own is not polled here as well
	private static var loop:Loop;
	private static inline var ABANDONED_POLL_MS = 1000.0;
	#if (!macro && lime_cffi && lime_curl)
	private static var trustedCertificates:sys.ssl.Certificate;
	private static var trustedCertificatesLoaded:Bool = false;
	#end
	#end

	private var parent:WebSocket;
	#if (haxe4 && (cpp || hl || neko))
	private var connection:Connection;
	#end

	// What the next connection a client makes starts with
	private var idleTimeout:Int = 60000;
	private var maxMessageSize:Int = 1024 * 1024;
	private var maxQueuedBytes:Int = WebSocket.DEFAULT_MAX_QUEUED_BYTES;
	private var pingInterval:Int = 30000;

	public function new(parent:WebSocket)
	{
		this.parent = parent;
	}

	/**
		Reads, delivers and writes what every connection has, and takes what
		every server has accepted: once a frame, from the application's loop.
	**/
	public static function __update():Void
	{
		#if (haxe4 && (cpp || hl || neko))
		if (loop != null) loop.poll();
		#end
	}

	public function close(code:Int, reason:String):Void
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) connection.close(code, reason);
		#end
	}

	public function connect(url:String, protocols:Array<String>, timeout:Int):Void
	{
		#if (haxe4 && (cpp || hl || neko))
		release();

		var connection = new Connection(getLoop());
		connection.idleTimeout = idleTimeout / 1000;
		connection.maxMessageSize = maxMessageSize;
		connection.maxQueuedBytes = maxQueuedBytes;
		connection.pingInterval = pingInterval / 1000;
		connection.verifyCertificates = parent.verifyCertificates;
		#if (!macro && lime_cffi && lime_curl)
		if (parent.verifyCertificates) connection.certificateAuthority = getTrustedCertificates();
		#end
		adopt(connection);

		connection.connect(url, protocols, timeout > 0 ? timeout / 1000 : 0);
		#else
		parent.onError.dispatch(WebSocketError.CONNECT_FAILED, "WebSockets are not supported on this target");
		parent.onClose.dispatch(1006, "");
		#end
	}

	public function getBytesPending():Int
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return connection.bytesPending;
		#end

		return 0;
	}

	public function getExtensions():String
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return connection.extensions;
		#end

		return "";
	}

	public function getIdleTimeout():Int
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return Math.round(connection.idleTimeout * 1000);
		#end

		return idleTimeout;
	}

	public function getMaxMessageSize():Int
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return connection.maxMessageSize;
		#end

		return maxMessageSize;
	}

	public function getMaxQueuedBytes():Int
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return connection.maxQueuedBytes;
		#end

		return maxQueuedBytes;
	}

	public function getPingInterval():Int
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return Math.round(connection.pingInterval * 1000);
		#end

		return pingInterval;
	}

	public function getProtocol():String
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return connection.protocol;
		#end

		return null;
	}

	public function getRemoteAddress():String
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return connection.remoteAddress;
		#end

		return null;
	}

	public function getRemotePort():Int
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) return connection.remotePort;
		#end

		return 0;
	}

	public function isConnected():Bool
	{
		#if (haxe4 && (cpp || hl || neko))
		return connection != null && connection.connected;
		#else
		return false;
		#end
	}

	public static function isSupported():Bool
	{
		#if (haxe4 && (cpp || hl || neko) && lime_cffi && !macro)
		return true;
		#else
		return false;
		#end
	}

	public function ping(data:Bytes):Void
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null && connection.connected) connection.ping(data);
		#end
	}

	public function pong(data:Bytes):Void
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null && connection.connected) connection.pong(data);
		#end
	}

	public function send(data:Bytes, offset:Int, length:Int):Bool
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection == null || !connection.connected) return false;
		connection.send(data, offset, length);
		// Closed, if it took what waits past maxQueuedBytes
		return connection != null && connection.connected;
		#else
		return false;
		#end
	}

	public function sendText(text:String):Bool
	{
		#if (haxe4 && (cpp || hl || neko))
		if (connection == null || !connection.connected) return false;
		connection.sendText(text);
		return connection != null && connection.connected;
		#else
		return false;
		#end
	}

	public function setIdleTimeout(value:Int):Void
	{
		idleTimeout = value;
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) connection.idleTimeout = value / 1000;
		#end
	}

	public function setMaxMessageSize(value:Int):Void
	{
		maxMessageSize = value;
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) connection.maxMessageSize = value;
		#end
	}

	public function setMaxQueuedBytes(value:Int):Void
	{
		maxQueuedBytes = value;
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) connection.maxQueuedBytes = value;
		#end
	}

	public function setPingInterval(value:Int):Void
	{
		pingInterval = value;
		#if (haxe4 && (cpp || hl || neko))
		if (connection != null) connection.pingInterval = value / 1000;
		#end
	}

	#if (haxe4 && (cpp || hl || neko))
	// The connection this WebSocket is from now on: a client's, or one a
	// server accepted, open
	private function adopt(connection:Connection):Void
	{
		this.connection = connection;
		connection.onOpen = function() parent.onConnect.dispatch();
		connection.onText = function(text) parent.onText.dispatch(text);
		connection.onBinary = function(data) parent.onData.dispatch(data);
		connection.onPong = function(data) parent.onPong.dispatch(data);
		connection.onError = function(error, message) parent.onError.dispatch(toWebSocketError(error), message);
		connection.onClose = function(code, reason) parent.onClose.dispatch(code, reason);
	}

	// wsproto's reason as Lime's. They are numbered alike up to OVERFLOW, but
	// wsproto's CERTIFICATE_REJECTED is 5, which Lime's LISTEN_FAILED has.
	private static function toWebSocketError(error:ConnectionError):WebSocketError
	{
		return switch (error)
		{
			case ConnectionError.CONNECT_FAILED: WebSocketError.CONNECT_FAILED;
			case ConnectionError.TIMEOUT: WebSocketError.TIMEOUT;
			case ConnectionError.REFUSED: WebSocketError.REFUSED;
			case ConnectionError.OVERFLOW: WebSocketError.OVERFLOW;
			case ConnectionError.CERTIFICATE_REJECTED: WebSocketError.CERTIFICATE_REJECTED;
			default: WebSocketError.CONNECT_FAILED;
		}
	}

	private static function getLoop():Loop
	{
		if (loop == null)
		{
			loop = new Loop();
			NativeApplication.__updateWebSockets = __update;
			NativeApplication.__webSocketsPollDelay = function()
			{
				if (@:privateAccess loop.__connections.length > 0 || @:privateAccess loop.__servers.length > 0) return 0.0;

				// A connect given up on while its thread still waits, as for an
				// address nobody answers, holds nothing the application hears
				// of: the loop only closes what it opens, once it does. That can
				// take the system's connect timeout, minutes on Linux, so it is
				// looked at once a second, where each frame period kept an
				// application at an idle frame rate awake for as long
				return loop.active ? ABANDONED_POLL_MS : Math.POSITIVE_INFINITY;
			};

			#if (!macro && lime_cffi)
			// Haxe's standard library has no secure source for a client's
			// masks and key
			if (Connection.random == null)
			{
				Connection.random = function(bytes, offset, length) return NativeCFFI.lime_system_get_secure_random_bytes(bytes, offset, length);
			}
			#end
		}

		return loop;
	}

	#if (!macro && lime_cffi && lime_curl)
	// The authorities native HTTPRequest trusts: the system's, and Lime's own
	// list where the system's cannot be read, as on iOS. Null leaves wsproto
	// to load the system's.
	private static function getTrustedCertificates():sys.ssl.Certificate
	{
		if (!trustedCertificatesLoaded)
		{
			trustedCertificatesLoaded = true;

			try
			{
				var pem = CFFI.stringValue(NativeCFFI.lime_curl_get_certificates());
				if (pem != null && pem != "") trustedCertificates = sys.ssl.Certificate.fromString(pem);
			}
			catch (_:Dynamic) {}
		}

		return trustedCertificates;
	}
	#end

	// The connection there was, let go of without events: one still open
	// finishes its closing handshake on its own
	private function release():Void
	{
		var connection = this.connection;
		if (connection == null) return;

		this.connection = null;
		connection.onOpen = null;
		connection.onText = null;
		connection.onBinary = null;
		connection.onPong = null;
		connection.onError = null;
		connection.onClose = null;
		connection.close(1000);
	}
	#end
}
