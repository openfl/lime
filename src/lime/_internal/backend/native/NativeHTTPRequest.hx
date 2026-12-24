package lime._internal.backend.native;

import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import haxe.Timer;
import lime.app.Future;
import lime.app.Promise;
import lime.net.curl.CURL;
import lime.net.curl.CURLCode;
import lime.net.curl.CURLMulti;
import lime.net.curl.CURLMultiCode;
import lime.net.curl.CURLMultiMessage;
import lime.net.HTTPRequest;
import lime.net.HTTPRequestHeader;
import lime.net.HTTPRequestMethod;
import lime.system.ThreadPool;
import lime.system.WorkOutput;
#if sys
#if haxe4
import sys.thread.Deque;
#elseif cpp
import cpp.vm.Deque;
#elseif neko
import neko.vm.Deque;
#end
import sys.FileSystem;
#end

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
class NativeHTTPRequest
{
	private static var activeInstances:Array<NativeHTTPRequest>;
	private static var localThreadPool:ThreadPool;
	private static var multi:CURLMulti;
	private static var multiInstances:Map<CURL, NativeHTTPRequest>;
	private static var multiProgressTimer:Timer;
	private static var multiThreadPool:ThreadPool;
	private static var multiThreadPoolRunning:Bool;
	#if (cpp || neko || hl)
	private static var multiAddHandle:Deque<CURL>;
	private static var multiRemoveHandle:Deque<CURL>;
	#end
	private static var cookieList:Array<String>;

	// libcurl's own limit
	private static inline var MAX_REDIRECTS = 30;

	// Those of the Fetch standard, for the redirects Lime follows itself
	private static var REDIRECT_STATUSES = [301, 302, 303, 307, 308];

	private var buffer:BytesBuffer = new BytesBuffer();
	// Given each part of the response as it arrives, on the transfer's thread, as a sound that streams while it downloads
	// reads it. The part is the transfer's own, so it is copied before this returns.
	@:noCompletion private var __onData:Bytes->Void;
	private var bytes:Bytes;
	private var bytesLoaded:Int;
	private var bytesTotal:Int;
	private var canceled:Bool;
	private var collectHeaders:Bool;
	private var contentType:String;
	// The session's cookies as the transfer was given them, or null when it doesn't manage cookies
	private var cookiesGiven:Array<String>;
	private var curl:CURL;
	private var followManually:Bool;
	// The status of the last response whose headers have started to arrive
	private var headerStatus:Int;
	// Whether the blank line that ends the last response's headers has arrived
	private var headersEnded:Bool;
	// Whether the last response's status and headers so far make it a redirect to follow, whose body is dropped
	private var leadsElsewhere:Bool;
	// The transfer's bytes when the progress timer last saw them change, and when that was
	private var idleBytes:Float;
	private var idleSince:Float;
	// Where the load started, whose scheme, host and port alone get its credentials
	private var initialUri:String;
	private var parent:_IHTTPRequest;
	private var promise:Promise<Bytes>;
	private var redirects:Int;
	private var requestData:Bytes;
	private var requestMethod:HTTPRequestMethod;
	private var requestUri:String;
	private var writeBytesLoaded:Int;
	private var writeBytesTotal:Int;
	private var timeout:Timer;
	// Bytes received and sent so far, as the transfer thread reports them
	private var transferredBytes:Float;

	public function new()
	{
		curl = null;
		timeout = null;
	}

	public function cancel():Void
	{
		canceled = true;

		// Nothing more is reported for the load, as with URLLoader.close()
		promise = null;

		stopTransfer();

		if (timeout != null)
		{
			timeout.stop();
			timeout = null;
		}
	}

	// Stops the transfer under way, if any, and closes its connection
	private function stopTransfer():Void
	{
		if (curl == null) return;

		var curl = this.curl;
		this.curl = null;

		if (multiInstances != null) multiInstances.remove(curl);
		if (activeInstances != null) activeInstances.remove(this);

		#if (cpp || neko || hl)
		// The transfer thread owns the handle, so it stops the transfer and closes the connection
		if (multiRemoveHandle != null)
		{
			multiRemoveHandle.add(curl);
			multi.wakeup();
		}
		#end
	}

	public function init(parent:_IHTTPRequest):Void
	{
		this.parent = parent;
	}

	private function initRequest(uri:String):Void
	{
		bytesLoaded = 0;
		bytesTotal = 0;
		writeBytesLoaded = 0;
		writeBytesTotal = 0;
		redirects = 0;

		var data = parent.data;
		var query = "";

		if (data == null)
		{
			for (key in parent.formData.keys())
			{
				if (query.length > 0) query += "&";
				query += StringTools.urlEncode(key) + "=" + StringTools.urlEncode(Std.string(parent.formData.get(key)));
			}

			if (query != "")
			{
				if (parent.method == GET)
				{
					if (uri.indexOf("?") > -1)
					{
						uri += "&" + query;
					}
					else
					{
						uri += "?" + query;
					}

					query = "";
				}
				else
				{
					data = Bytes.ofString(query);
				}
			}

			if (data != null && data.length == 0) data = null;
		}

		var contentType = null;

		for (header in cast(parent.headers, Array<Dynamic>))
		{
			if (isContentType(header.name))
			{
				contentType = header.value;
			}
		}

		// A request has this type from the start, so a header given for the data is used over it
		if (parent.contentType != null && (contentType == null || parent.contentType != "application/x-www-form-urlencoded"))
		{
			contentType = parent.contentType;
		}

		if (contentType == null)
		{
			if (parent.data != null)
			{
				contentType = "application/octet-stream";
			}
			else if (query != "")
			{
				contentType = "application/x-www-form-urlencoded";
			}
		}

		initialUri = uri;
		initTransfer(uri, parent.method, data, contentType, null);
	}

	// One request of the load: the first, or one a redirect leads to
	private function initTransfer(uri:String, method:HTTPRequestMethod, data:Bytes, contentType:String, referer:String):Void
	{
		bytes = Bytes.alloc(0);
		buffer = new BytesBuffer();

		requestUri = uri;
		requestMethod = method;
		requestData = data;
		this.contentType = contentType;

		// The multi thread cleans up a handle when its transfer ends, and a
		// transfer may still be running, so every load has a handle of its own
		curl = new CURL();

		curl.setOption(URL, uri);

		switch (method)
		{
			case HEAD:
				curl.setOption(NOBODY, true);

			case GET:
				curl.setOption(HTTPGET, true);

			case POST:
				curl.setOption(POST, true);

				if (data != null)
				{
					curl.setOption(INFILE, data);
					curl.setOption(INFILESIZE, data.length);
					curl.setOption(POSTFIELDSIZE, data.length);
				}
				else
				{
					curl.setOption(POSTFIELDSIZE, 0);
				}

			case PUT:
				curl.setOption(UPLOAD, true);

				if (data != null)
				{
					curl.setOption(INFILE, data);
					curl.setOption(INFILESIZE, data.length);
				}
				else
				{
					// Without a size, libcurl sends the upload chunked and reads it from the
					// application's standard input, which may never end
					curl.setOption(INFILESIZE, 0);
				}

			case _:
				if (data != null)
				{
					// curl only sends a body for a request it posts or uploads, so the
					// data goes as a POST's would, under the request's own method
					curl.setOption(POST, true);
					curl.setOption(INFILE, data);
					curl.setOption(INFILESIZE, data.length);
					curl.setOption(POSTFIELDSIZE, data.length);
				}

				curl.setOption(CUSTOMREQUEST, Std.string(method));
		}

		// A request whose method a redirect can change follows redirects itself, as curl
		// would send its Content-Type header on to a GET without content (RFC 9110 section 15.4)
		followManually = parent.followRedirects && method != GET && method != HEAD;
		curl.setOption(FOLLOWLOCATION, parent.followRedirects && !followManually);
		// The redirects curl follows go to http and https only (CURLPROTO_HTTP | CURLPROTO_HTTPS), as those Lime
		// follows itself do, not to ftp:// and ftps:// as well (#2530)
		curl.setOption(REDIR_PROTOCOLS, 1 | 2);
		curl.setOption(AUTOREFERER, true);
		if (referer != null) curl.setOption(REFERER, referer);

		var headers = [];
		headers.push("Expect: ");

		// As for the redirects curl follows itself (CURLOPT_UNRESTRICTED_AUTH), the
		// Authorization and Cookie headers go only to the origin the load started at
		var sendCredentials = uri == initialUri || (origin(uri) != null && origin(uri) == origin(initialUri));

		for (header in cast(parent.headers, Array<Dynamic>))
		{
			if (!isContentType(header.name))
			{
				var name = Std.string(header.name).toLowerCase();
				if (!sendCredentials && (name == "authorization" || name == "cookie")) continue;

				headers.push('${header.name}: ${header.value}');
			}
		}

		if (contentType != null)
		{
			headers.push("Content-Type: " + contentType);
		}

		curl.setOption(HTTPHEADER, headers);

		curl.setOption(PROGRESSFUNCTION, curl_onProgress);
		curl.setOption(WRITEFUNCTION, curl_onWrite);

		collectHeaders = parent.enableResponseHeaders;
		headersEnded = false;
		leadsElsewhere = false;
		headerStatus = 0;
		if (collectHeaders) parent.responseHeaders = [];
		curl.setOption(HEADERFUNCTION, curl_onHeader);

		cookiesGiven = parent.manageCookies ? (cookieList != null ? cookieList.copy() : []) : null;

		if (cookiesGiven != null)
		{
			// an empty string means store cookies in memory
			// cookies are stored only for the current session
			curl.setOption(COOKIEFILE, "");

			for (cookie in cookiesGiven)
			{
				// pass in each stored cookie individually
				curl.setOption(COOKIELIST, cookie);
			}
		}

		curl.setOption(SSL_VERIFYPEER, parent.verifyCertificates);
		curl.setOption(SSL_VERIFYHOST, parent.verifyCertificates ? 2 : 0);
		curl.setOption(USERAGENT, parent.userAgent == null ? "libcurl-agent/1.0" : parent.userAgent);

		// The timeout is how long the request may go without data, which the progress
		// timer measures, not a limit on the whole transfer as curl's TIMEOUT_MS is

		curl.setOption(NOSIGNAL, true);

		#if curl_verbose
		curl.setOption(VERBOSE, true);
		#end
	}

	public function loadData(uri:String, binary:Bool = true):Future<Bytes>
	{
		if (uri == null)
		{
			// As every other error, which HTTPRequest reads as an error response (#2719)
			return cast Future.withError(new _HTTPRequestErrorResponse("The URI must not be null", null));
		}

		// A transfer this load replaces is stopped, as nothing more is reported for it, where a stalled server held
		// its connection open for good (#2585)
		stopTransfer();

		var promise = new Promise<Bytes>();
		this.promise = promise;

		canceled = false;

		// A URL is one whose scheme is http or https, in any case, and anything else is a path, so another scheme's
		// URL with http:// later in it never goes to curl (#2611)
		if (!~/^https?:\/\//i.match(uri))
		{
			if (localThreadPool == null)
			{
				localThreadPool = new ThreadPool(0, 1);
				localThreadPool.onProgress.add(localThreadPool_onProgress);
				localThreadPool.onComplete.add(localThreadPool_onComplete);
				localThreadPool.onError.add(localThreadPool_onError);
			}

			// The promise is taken here, as cancel() and a later load change the instance's
			localThreadPool.run(localThreadPool_doWork, {instance: this, promise: promise, uri: uri});
		}
		else
		{
			if (multi == null)
			{
				CURL.globalInit(CURL.GLOBAL_ALL);

				multi = new CURLMulti();
				activeInstances = new Array();
				multiInstances = new Map();
			}

			initRequest(uri);
			startTransfer();
		}

		return promise.future;
	}

	// Hands the request initTransfer() made to the transfer thread
	private function startTransfer():Void
	{
		if (curl == null) return;

		if (activeInstances.indexOf(this) == -1) activeInstances.push(this);
		multiInstances.set(curl, this);

		transferredBytes = 0;
		idleBytes = 0;
		idleSince = Timer.stamp();

		#if (cpp || neko || hl)
		if (multiAddHandle == null) multiAddHandle = new Deque<CURL>();
		if (multiRemoveHandle == null) multiRemoveHandle = new Deque<CURL>();
		multiAddHandle.add(curl);
		// The transfer thread may be waiting on other transfers' sockets
		multi.wakeup();
		#end

		if (multiThreadPool == null)
		{
			multiThreadPool = new ThreadPool(0, 1);
			multiThreadPool.onProgress.add(multiThreadPool_onProgress);
			multiThreadPool.onComplete.add(multiThreadPool_onComplete);
		}

		if (!multiThreadPoolRunning)
		{
			multiThreadPoolRunning = true;
			multiThreadPool.run(multiThreadPool_doWork, multi);
		}

		if (multiProgressTimer == null)
		{
			multiProgressTimer = new Timer(8);
			multiProgressTimer.run = multiProgressTimer_onRun;
			multiProgressTimer_onRun();
		}
	}

	// RFC 9110 section 5.1: field names are case-insensitive
	private static function isContentType(name:Dynamic):Bool
	{
		return Std.string(name).toLowerCase() == "content-type";
	}

	// The scheme, host and port of a URL, with the scheme's own port when it has none
	private static function origin(uri:String):String
	{
		var parts = ~/^([A-Za-z][A-Za-z0-9+.-]*):\/\/(?:[^@\/?#]*@)?(\[[^\]]*\]|[^:\/?#]*)(?::([0-9]*))?/;
		if (uri == null || !parts.match(uri)) return null;

		var scheme = parts.matched(1).toLowerCase();
		var port = parts.matched(3);
		if (port == null || port == "") port = scheme == "https" ? "443" : scheme == "http" ? "80" : "";

		return scheme + "://" + parts.matched(2).toLowerCase() + ":" + Std.parseInt(port);
	}

	private function followRedirect(status:Int, uri:String):Void
	{
		redirects++;

		var method = requestMethod;
		var data = requestData;
		var contentType = this.contentType;

		// RFC 9110 sections 15.4.2 to 15.4.4: a 303 is followed with GET, as is a POST after
		// a 301 or 302, as browsers and curl do, and without the content. 307 and 308 keep both.
		if ((status == 303 && method != HEAD) || ((status == 301 || status == 302) && method == POST))
		{
			method = GET;
			data = null;
			contentType = null;
		}

		initTransfer(uri, method, data, contentType, referer(requestUri));
		startTransfer();
	}

	// A URL as a Referer, without its user, password or fragment, as curl's own redirects send it (RFC 9110 section
	// 10.1.3), where the URL was sent as it was given (#2529)
	private static function referer(uri:String):String
	{
		var hash = uri.indexOf("#");
		if (hash > -1) uri = uri.substr(0, hash);

		var credentials = ~/^([A-Za-z][A-Za-z0-9+.-]*:\/\/)[^@\/?#]*@/;
		if (credentials.match(uri)) uri = credentials.matched(1) + credentials.matchedRight();

		return uri;
	}

	public function loadText(uri:String):Future<String>
	{
		var promise = new Promise<String>();
		var future = loadData(uri, false);

		future.onProgress(promise.progress);

		future.onError(function(error:Dynamic)
		{
			// The body of an error status is text too, for a text request
			if (#if (haxe_ver >= 4.2) Std.isOfType #else Std.is #end (error, _HTTPRequestErrorResponse))
			{
				var response:_HTTPRequestErrorResponse<Bytes> = cast error;
				promise.error(new _HTTPRequestErrorResponse(response.error, response.responseData == null ? null : decodeText(response.responseData)));
			}
			else
			{
				promise.error(error);
			}
		});

		future.onComplete(function(bytes)
		{
			promise.complete(bytes == null ? null : decodeText(bytes));
		});

		return promise.future;
	}

	// The Encoding Standard's UTF-8 decode, as XMLHttpRequest's responseText: a leading
	// byte order mark is dropped, and each invalid sequence becomes U+FFFD
	private static function decodeText(bytes:Bytes):String
	{
		var start = (bytes.length >= 3 && bytes.get(0) == 0xEF && bytes.get(1) == 0xBB && bytes.get(2) == 0xBF) ? 3 : 0;

		// Replaced here, as hxcpp ends the text at the first invalid sequence, and
		// Neko and HashLink keep its bytes
		var text = validUTF8(bytes, start);
		return text.getString(0, text.length);
	}

	// The bytes from start, with each invalid sequence, the lead byte and the continuation
	// bytes that fit it, replaced by U+FFFD
	private static function validUTF8(bytes:Bytes, start:Int):Bytes
	{
		var length = bytes.length;
		var output:BytesBuffer = null;
		var copied = start;
		var i = start;

		while (i < length)
		{
			var lead = bytes.get(i);

			if (lead < 0x80)
			{
				i++;
				continue;
			}

			var needed = 0;
			var lower = 0x80;
			var upper = 0xBF;

			if (lead >= 0xC2 && lead <= 0xDF)
			{
				needed = 1;
			}
			else if (lead >= 0xE0 && lead <= 0xEF)
			{
				needed = 2;
				if (lead == 0xE0) lower = 0xA0;
				else if (lead == 0xED) upper = 0x9F;
			}
			else if (lead >= 0xF0 && lead <= 0xF4)
			{
				needed = 3;
				if (lead == 0xF0) lower = 0x90;
				else if (lead == 0xF4) upper = 0x8F;
			}

			var fit = 0;

			while (fit < needed && i + 1 + fit < length)
			{
				var next = bytes.get(i + 1 + fit);
				if (next < (fit == 0 ? lower : 0x80) || next > (fit == 0 ? upper : 0xBF)) break;
				fit++;
			}

			if (needed > 0 && fit == needed)
			{
				i += needed + 1;
				continue;
			}

			if (output == null) output = new BytesBuffer();
			output.addBytes(bytes, copied, i - copied);
			output.addByte(0xEF);
			output.addByte(0xBF);
			output.addByte(0xBD);

			i += 1 + fit;
			copied = i;
		}

		if (output == null) return start == 0 ? bytes : bytes.sub(start, length - start);

		output.addBytes(bytes, copied, length - copied);
		return output.getBytes();
	}

	private function timeOut():Void
	{
		var promise = this.promise;

		// Stops the transfer and leaves nothing more to report
		cancel();

		// No response finished, as when curl itself times out
		parent.responseStatus = 0;

		if (promise != null)
		{
			promise.error(new _HTTPRequestErrorResponse(CURL.strerror(CURLCode.OPERATION_TIMEDOUT), null));
		}
	}

	private function buildBuffer()
	{
		bytes = buffer.getBytes();
		return bytes;
	}

	// Called before the load's promise is completed, which may load the
	// request again
	private function finishLoad(promise:Promise<Bytes>):Void
	{
		if (this.promise != promise) return;

		if (timeout != null)
		{
			timeout.stop();
			timeout = null;
		}

		bytes = null;
		this.promise = null;
	}

	// Event Handlers
	private function curl_onHeader(curl:CURL, header:String):Void
	{
		if (curl != this.curl) return;

		// A status line starts each response, and only the last one's headers are kept,
		// not those of the redirects and interim 1xx responses before it
		if (StringTools.startsWith(header, "HTTP/"))
		{
			headersEnded = false;
			leadsElsewhere = false;
			var status = Std.parseInt(header.substr(header.indexOf(" ") + 1, 3));
			headerStatus = status == null ? 0 : status;
			if (collectHeaders) parent.responseHeaders = [];
			return;
		}

		// RFC 9112 section 2.1: an empty line ends the headers
		if (StringTools.trim(header) == "")
		{
			headersEnded = true;
			return;
		}

		if (parent.followRedirects && StringTools.startsWith(header.toLowerCase(), "location:"))
		{
			leadsElsewhere = followManually ? REDIRECT_STATUSES.indexOf(headerStatus) > -1 : headerStatus >= 300 && headerStatus < 400;
		}

		if (!collectHeaders) return;

		// RFC 9112 section 5.1: the name, a colon, and the value with optional whitespace around it
		var colon = header.indexOf(":");

		if (colon > 0)
		{
			parent.responseHeaders.push(new HTTPRequestHeader(StringTools.trim(header.substr(0, colon)), StringTools.trim(header.substr(colon + 1))));
		}
	}

	private function curl_onProgress(curl:CURL, dltotal:Float, dlnow:Float, uptotal:Float, upnow:Float):Int
	{
		if (curl != this.curl) return 0;

		transferredBytes = dlnow + upnow;

		// Only the body the load gives counts as downloaded, not that of a redirect on the way, nor the Content-Length
		// of a HEAD's response, which has none
		if (!headersEnded || leadsElsewhere || requestMethod == HEAD)
		{
			dltotal = 0;
			dlnow = 0;
		}

		var loaded = writeBytesLoaded;
		var total = writeBytesTotal;
		if (upnow > loaded) loaded = Std.int(upnow);
		if (dlnow > loaded) loaded = Std.int(dlnow);
		if (uptotal > total) total = Std.int(uptotal);
		if (dltotal > total) total = Std.int(dltotal);

		// The length of a chunked body isn't known, and the total is the upload's, which the body can pass
		if (loaded > total) total = 0;

		writeBytesLoaded = loaded;
		writeBytesTotal = total;

		// Wrong thread
		// promise.progress (bytesLoaded, bytesTotal);

		return 0;
	}

	private function curl_onWrite(curl:CURL, output:Bytes):Int
	{
		// The request was loaded again, so this transfer is stopped
		if (curl != this.curl) return 0;

		buffer.addBytes(output, 0, output.length);
		if (__onData != null) __onData(output);

		return output.length;
	}

	private static function localThreadPool_doWork(state:Dynamic, output:WorkOutput):Void
	{
		var instance:NativeHTTPRequest = state.instance;
		var promise:Promise<Bytes> = state.promise;
		var path:String = state.uri;

		// A throw here, which no listener of the pool's hears, would be thrown again on the main thread by Log.error and
		// end the application, where it is this request that failed
		try
		{
			var index = path.indexOf("?");

			if (index > -1)
			{
				path = path.substring(0, index);
			}

			if (StringTools.startsWith(path.toLowerCase(), "file:"))
			{
				// a file URL, as AIR's File.url gives: file:///home/user/a%20b.txt, file:///C:/dir/file.txt.
				// RFC 8089 also allows file:/home/user/a.txt and file://localhost/home/user/a.txt
				var rest = path.substr("file:".length);

				if (rest.substr(0, "//localhost/".length).toLowerCase() == "//localhost/")
				{
					rest = rest.substr("//localhost".length);
				}
				else if (StringTools.startsWith(rest, "///"))
				{
					rest = rest.substr("//".length);
				}

				// a file on another host, file://host/path, is left as it is, and fails to load
				if (StringTools.startsWith(rest, "/") && !StringTools.startsWith(rest, "//"))
				{
					// urlDecode reads a plus as a space, as in a query, but in a path it is a plus
					path = StringTools.urlDecode(StringTools.replace(rest, "+", "%2B"));

					#if windows
					if (~/^\/[A-Za-z]:/.match(path))
					{
						path = path.substr(1);
					}
					#end
				}
			}

			#if (sys && !windows)
			if (StringTools.startsWith(path, "~/"))
			{
				path = Sys.getEnv("HOME") + "/" + path.substr(2);
			}
			#end

			if (path == null #if (sys && !android) || !FileSystem.exists(path) #end)
			{
				output.sendError({instance: instance, promise: promise, error: "Cannot load file: " + path});
			}
			else
			{
				var bytes:Bytes = lime.utils.Bytes.fromFile(path);

				if (bytes != null)
				{
					output.sendProgress(
						{
							instance: instance,
							promise: promise,
							bytesLoaded: bytes.length,
							bytesTotal: bytes.length
						});
					output.sendComplete({instance: instance, promise: promise, result: bytes});
				}
				else
				{
					output.sendError({instance: instance, promise: promise, error: "Cannot load file: " + path});
				}
			}
		}
		catch (e:Dynamic)
		{
			output.sendError({instance: instance, promise: promise, error: "Cannot load file: " + path + ": " + Std.string(e)});
		}
	}

	private static function localThreadPool_onComplete(state:{instance:NativeHTTPRequest, promise:Promise<Bytes>, result:Bytes}):Void
	{
		var promise:Promise<Bytes> = state.promise;
		// Cancelled, or loaded again
		if (state.instance.promise != promise || promise.isError) return;
		state.instance.finishLoad(promise);
		promise.complete(state.result);
	}

	private static function localThreadPool_onError(state:{instance:NativeHTTPRequest, promise:Promise<Bytes>, error:String}):Void
	{
		var promise:Promise<Bytes> = state.promise;
		if (state.instance.promise != promise) return;
		state.instance.finishLoad(promise);
		promise.error(new _HTTPRequestErrorResponse(state.error, null));
	}

	private static function localThreadPool_onProgress(state:
		{
			instance:NativeHTTPRequest,
			promise:Promise<Bytes>,
			bytesLoaded:Int,
			bytesTotal:Int
		}):Void
	{
		var promise:Promise<Bytes> = state.promise;
		if (state.instance.promise != promise || promise.isComplete || promise.isError) return;
		promise.progress(state.bytesLoaded, state.bytesTotal);
	}

	private static function multiThreadPool_doWork(multi:CURLMulti, output:WorkOutput):Void
	{
		// The handles this pass added that are still running
		var transfers:Array<CURL> = [];

		while (true)
		{
			#if (cpp || neko || hl)
			// Every request queued since the last pass
			var curl = multiAddHandle.pop(false);

			while (curl != null)
			{
				multi.addHandle(curl);
				transfers.push(curl);
				curl = multiAddHandle.pop(false);
			}

			// Then those cancelled, whose transfers end here
			curl = multiRemoveHandle.pop(false);

			while (curl != null)
			{
				if (transfers.remove(curl))
				{
					multi.removeHandle(curl);
					curl.cleanup();
				}

				curl = multiRemoveHandle.pop(false);
			}
			#end

			// load() wakes this when it queues a request, which wait() would leave queued until
			// the other transfers' sockets had activity or the second ran out
			var code = multi.poll(1000);

			if (code == CURLMultiCode.OK)
			{
				multi.perform();
				var message = multi.infoRead();

				if (message == null && multi.runningHandles == 0)
				{
					output.sendComplete();
					break;
				}

				while (message != null)
				{
					var curl = message.curl;
					var status = curl.getInfo(RESPONSE_CODE);

					// Where a redirect leads, for a request that follows them itself
					var redirect:String = (status >= 300 && status < 400) ? curl.getInfo(REDIRECT_URL) : null;

					// The transfer's cookies, in Netscape's format, one a line, which the main thread merges into the session's
					var cookies:Array<String> = curl.getInfo(COOKIELIST);

					multi.removeHandle(curl);
					transfers.remove(curl);
					curl.cleanup();

					output.sendProgress({curl: curl, result: message.result, status: status, redirect: redirect, cookies: cookies});
					message = multi.infoRead();
				}
			}
		}
	}

	private static function multiThreadPool_onComplete(_):Void
	{
		#if (cpp || neko || hl)
		var curl = multiAddHandle.pop(false);

		if (curl != null)
		{
			multiAddHandle.push(curl);
			multiThreadPool.run(multiThreadPool_doWork, multi);
		}
		else
		{
			if (multiProgressTimer != null)
			{
				multiProgressTimer.stop();
				multiProgressTimer = null;
			}

			multiThreadPoolRunning = false;
		}
		#end
	}

	private static function multiThreadPool_onProgress(state:{curl:CURL, result:Int, status:Int, redirect:String, cookies:Array<String>}):Void
	{
		if (multiInstances.exists(state.curl))
		{
			var instance = multiInstances.get(state.curl);
			multiInstances.remove(state.curl);

			// The request was loaded again before this transfer ended
			if (state.curl != instance.curl)
			{
				state.curl = null;
				return;
			}

			if (instance.cookiesGiven != null && state.cookies != null) mergeCookies(instance.cookiesGiven, state.cookies);

			activeInstances.remove(instance);

			// Cleaned up on the multi thread
			instance.curl = null;

			instance.parent.responseStatus = state.status;

			var promise = instance.promise;

			if (state.result == CURLCode.OK && instance.followManually && state.redirect != null && state.redirect != ""
				&& REDIRECT_STATUSES.indexOf(state.status) > -1)
			{
				var location = state.redirect.toLowerCase();

				// Only to HTTP and HTTPS: a file: URL would read a local file, which curl's own
				// redirects refuse
				if (!StringTools.startsWith(location, "http://") && !StringTools.startsWith(location, "https://"))
				{
					instance.finishLoad(promise);
					promise.error(new _HTTPRequestErrorResponse(CURL.strerror(CURLCode.UNSUPPORTED_PROTOCOL), null));
				}
				else if (instance.redirects < MAX_REDIRECTS)
				{
					instance.followRedirect(state.status, state.redirect);
				}
				else
				{
					instance.finishLoad(promise);
					promise.error(new _HTTPRequestErrorResponse(CURL.strerror(CURLCode.TOO_MANY_REDIRECTS), null));
				}
			}
			else if (state.result == CURLCode.OK && !instance.headersEnded)
			{
				// libcurl gives a response cut off in its headers as complete, which it isn't (#2708)
				instance.finishLoad(promise);
				promise.error(new _HTTPRequestErrorResponse(CURL.strerror(CURLCode.RECV_ERROR), null));
			}
			else if (state.result == CURLCode.OK)
			{
				if ((state.status >= 200 && state.status < 400) || state.status == 0)
				{
					var data = instance.buildBuffer();

					// The last report has every byte, as the transfer can end between two ticks
					// of the progress timer. A total that is unknown, or counts the body before
					// it was decoded, is the body's length by now. Progress is the larger of the
					// upload and the download, so an upload larger than its response doesn't go
					// back to the response's length at the end (#2595)
					var loaded = data != null ? data.length : 0;
					if (instance.writeBytesLoaded > loaded) loaded = instance.writeBytesLoaded;
					if (instance.writeBytesTotal > loaded) loaded = instance.writeBytesTotal;
					var total = loaded;

					if (instance.bytesLoaded != loaded || instance.bytesTotal != total)
					{
						instance.bytesLoaded = loaded;
						instance.bytesTotal = total;
						promise.progress(loaded, total);
					}

					// Unless a progress handler cancelled it, or loaded it again
					if (instance.promise == promise)
					{
						instance.finishLoad(promise);

						if (!promise.isError)
						{
							promise.complete(data);
						}
					}
				}
				else
				{
					// The body is kept as responseData, as XMLHttpRequest keeps it
					var error = 'Status ${state.status}';
					var responseData = instance.buildBuffer();
					instance.finishLoad(promise);
					promise.error(new _HTTPRequestErrorResponse(error, responseData));
				}
			}
			else
			{
				var error = CURL.strerror(state.result);
				instance.finishLoad(promise);
				promise.error(new _HTTPRequestErrorResponse(error, null));
			}
		}

		state.curl = null;
	}

	/**
		Brings what a transfer did to the cookies into the session's: those it was given and no longer has are
		removed, and those it has are added or replace the session's of the same domain, path and name. Each transfer
		replaced the session's cookies with its own, so one that ended last lost those another set meanwhile (#2597)
	**/
	private static function mergeCookies(given:Array<String>, held:Array<String>):Void
	{
		if (cookieList == null) cookieList = [];

		for (cookie in given)
		{
			if (held.indexOf(cookie) > -1) continue;

			var key = cookieKey(cookie);
			for (other in cookieList.copy())
			{
				if (cookieKey(other) == key) cookieList.remove(other);
			}
		}

		for (cookie in held)
		{
			if (given.indexOf(cookie) > -1) continue;

			var key = cookieKey(cookie);
			for (other in cookieList.copy())
			{
				if (cookieKey(other) == key) cookieList.remove(other);
			}

			cookieList.push(cookie);
		}
	}

	// A cookie's domain, path and name, from its Netscape line: domain, subdomains, path, secure, expiry, name, value
	private static function cookieKey(cookie:String):String
	{
		var fields = cookie.split("\t");
		return fields.length >= 6 ? fields[0] + "\t" + fields[2] + "\t" + fields[5] : cookie;
	}

	private static function multiProgressTimer_onRun():Void
	{
		var now = Timer.stamp();

		// A request that times out leaves the list
		for (instance in activeInstances.copy())
		{
			// Cancelled by another request's handler
			if (instance.promise == null) continue;

			// The timeout counts from the last data either way, as OpenFL's
			// URLRequest.idleTimeout, which it sets it from, does: a download or upload
			// that is still under way carries on past it
			if (instance.transferredBytes != instance.idleBytes)
			{
				instance.idleBytes = instance.transferredBytes;
				instance.idleSince = now;
			}
			else if (instance.parent.timeout > 0 && (now - instance.idleSince) * 1000 >= instance.parent.timeout)
			{
				instance.timeOut();
				continue;
			}

			if (instance.bytesLoaded != instance.writeBytesLoaded || instance.bytesTotal != instance.writeBytesTotal)
			{
				instance.bytesLoaded = instance.writeBytesLoaded;
				instance.bytesTotal = instance.writeBytesTotal;
				instance.promise.progress(instance.bytesLoaded, instance.bytesTotal);
			}
		}
	}
}
