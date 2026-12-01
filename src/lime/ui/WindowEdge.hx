package lime.ui;

/**
	The edge or corner of a window that `Window.startResize` moves.
**/
#if (haxe_ver >= 4.0) enum #else @:enum #end abstract WindowEdge(Int) from Int to Int
{
	/**
		The top edge.
	**/
	var TOP = 1;
	/**
		The bottom edge.
	**/
	var BOTTOM = 2;
	/**
		The left edge.
	**/
	var LEFT = 4;
	/**
		The right edge.
	**/
	var RIGHT = 8;
	/**
		The top left corner.
	**/
	var TOP_LEFT = 5;
	/**
		The top right corner.
	**/
	var TOP_RIGHT = 9;
	/**
		The bottom left corner.
	**/
	var BOTTOM_LEFT = 6;
	/**
		The bottom right corner.
	**/
	var BOTTOM_RIGHT = 10;
}
