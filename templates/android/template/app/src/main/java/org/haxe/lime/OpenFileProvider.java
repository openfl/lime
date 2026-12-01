package org.haxe.lime;


import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;
import java.io.File;
import java.io.FileNotFoundException;
import java.util.Locale;


// The files System.openFile() hands another application, as content:// URIs,
// as Android refuses a file:// URI given to another application from SDK 24,
// and couldn't let it read the application's own files. It isn't exported, so
// another application reads only a file whose URI it was granted, and only to
// read it. The manifest declares it with the authority getAuthority() gives.
public class OpenFileProvider extends ContentProvider {


	public static String getAuthority (Context context) {

		return context.getPackageName () + ".lime.files";

	}


	public static String getMimeType (String path) {

		int index = path.lastIndexOf ('.');

		if (index < 0 || index < path.lastIndexOf ('/')) {

			return null;

		}

		return MimeTypeMap.getSingleton ().getMimeTypeFromExtension (path.substring (index + 1).toLowerCase (Locale.ROOT));

	}


	public static Uri getUri (Context context, File file) {

		return new Uri.Builder ().scheme ("content").authority (getAuthority (context)).path (file.getAbsolutePath ()).build ();

	}


	@Override public boolean onCreate () {

		return true;

	}


	@Override public String getType (Uri uri) {

		String type = getMimeType (uri.getPath ());
		return type != null ? type : "application/octet-stream";

	}


	@Override public ParcelFileDescriptor openFile (Uri uri, String mode) throws FileNotFoundException {

		if (mode.indexOf ('w') > -1 || mode.indexOf ('a') > -1) {

			throw new SecurityException ("A file opened with System.openFile() is given only to read");

		}

		return ParcelFileDescriptor.open (new File (uri.getPath ()), ParcelFileDescriptor.MODE_READ_ONLY);

	}


	// The name and size, which a viewer reads to show the file and to know how much to read
	@Override public Cursor query (Uri uri, String[] projection, String selection, String[] selectionArgs, String sortOrder) {

		File file = new File (uri.getPath ());

		if (projection == null) {

			projection = new String[] { OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE };

		}

		String[] columns = new String[projection.length];
		Object[] row = new Object[projection.length];
		int count = 0;

		for (String column : projection) {

			if (OpenableColumns.DISPLAY_NAME.equals (column)) {

				columns[count] = column;
				row[count++] = file.getName ();

			} else if (OpenableColumns.SIZE.equals (column)) {

				columns[count] = column;
				row[count++] = file.length ();

			}

		}

		String[] knownColumns = new String[count];
		Object[] knownRow = new Object[count];
		System.arraycopy (columns, 0, knownColumns, 0, count);
		System.arraycopy (row, 0, knownRow, 0, count);

		MatrixCursor cursor = new MatrixCursor (knownColumns, 1);
		cursor.addRow (knownRow);
		return cursor;

	}


	@Override public Uri insert (Uri uri, ContentValues values) {

		throw new UnsupportedOperationException ("A file opened with System.openFile() is given only to read");

	}


	@Override public int update (Uri uri, ContentValues values, String selection, String[] selectionArgs) {

		throw new UnsupportedOperationException ("A file opened with System.openFile() is given only to read");

	}


	@Override public int delete (Uri uri, String selection, String[] selectionArgs) {

		throw new UnsupportedOperationException ("A file opened with System.openFile() is given only to read");

	}


}
