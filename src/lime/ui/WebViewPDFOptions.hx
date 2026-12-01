package lime.ui;

/**
	How `WebView.printToPDF` lays the page out. Sizes are in inches, and
	everything is optional: the defaults are US Letter with 0.4 inch margins.
**/
typedef WebViewPDFOptions =
{
	/**
		Whether the page is turned on its side. `false` by default.
	**/
	@:optional public var landscape:Bool;

	/**
		The margin below the content on each page, in inches. 0.4 by default.
	**/
	@:optional public var marginBottom:Float;

	/**
		The margin left of the content on each page, in inches. 0.4 by default.
	**/
	@:optional public var marginLeft:Float;

	/**
		The margin right of the content on each page, in inches. 0.4 by default.
	**/
	@:optional public var marginRight:Float;

	/**
		The margin above the content on each page, in inches. 0.4 by default.
	**/
	@:optional public var marginTop:Float;

	/**
		The height of the paper, in inches. 11 by default.
	**/
	@:optional public var pageHeight:Float;

	/**
		The width of the paper, in inches. 8.5 by default.
	**/
	@:optional public var pageWidth:Float;

	/**
		Whether backgrounds are printed. `true` by default.
	**/
	@:optional public var printBackground:Bool;

	/**
		Whether a table's header repeats on each page it runs onto, which WebKit
		does not do by itself. `true` by default.
	**/
	@:optional public var repeatTableHeaders:Bool;

	/**
		The size of the page's content, where `1` is its own size. `1` by default.
	**/
	@:optional public var scale:Float;
}
