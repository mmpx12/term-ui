package ohi.andre.consolelauncher.tuils;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.provider.OpenableColumns;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Locale;

public final class ConfigTransfer {

    private static final int MAX_BYTES = 2 * 1024 * 1024;
    private static final String DOWNLOAD_DIR = "Term-UI";

    private ConfigTransfer() {}

    public static int exportToDownloads(Context context) {
        File folder = Tuils.getFolder();
        if (folder == null) return 0;
        File[] files = folder.listFiles();
        if (files == null) return 0;

        int copied = 0;
        for (File file : files) {
            if (file.isFile() && safeName(file.getName()) != null && writeDownload(context, file)) copied++;
        }
        return copied;
    }

    public static int importIntent(Context context, Intent intent) {
        if (intent == null) return 0;
        int copied = 0;
        if (intent.getClipData() != null) {
            for (int i = 0; i < intent.getClipData().getItemCount(); i++) {
                if (copyUri(context, intent.getClipData().getItemAt(i).getUri())) copied++;
            }
            return copied;
        }

        java.util.ArrayList<Uri> streams = intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM);
        if (streams != null) {
            for (Uri uri : streams) {
                if (copyUri(context, uri)) copied++;
            }
            return copied;
        }

        Uri data = intent.getData();
        if (data == null) data = intent.getParcelableExtra(Intent.EXTRA_STREAM);
        if (data != null && copyUri(context, data)) copied++;
        return copied;
    }

    private static boolean writeDownload(Context context, File file) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ContentResolver resolver = context.getContentResolver();
            String relative = Environment.DIRECTORY_DOWNLOADS + "/" + DOWNLOAD_DIR + "/";
            resolver.delete(MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    MediaStore.MediaColumns.DISPLAY_NAME + "=? AND " + MediaStore.MediaColumns.RELATIVE_PATH + "=?",
                    new String[] {file.getName(), relative});

            ContentValues values = new ContentValues();
            values.put(MediaStore.MediaColumns.DISPLAY_NAME, file.getName());
            values.put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream");
            values.put(MediaStore.MediaColumns.RELATIVE_PATH, relative);
            values.put(MediaStore.MediaColumns.IS_PENDING, 1);
            Uri uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
            if (uri == null) return false;

            try {
                if (!copyStream(new FileInputStream(file), resolver.openOutputStream(uri))) {
                    resolver.delete(uri, null, null);
                    return false;
                }
            } catch (Exception e) {
                resolver.delete(uri, null, null);
                return false;
            }

            values.clear();
            values.put(MediaStore.MediaColumns.IS_PENDING, 0);
            resolver.update(uri, values, null, null);
            return true;
        }

        File destDir = new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), DOWNLOAD_DIR);
        if (!destDir.exists() && !destDir.mkdirs()) return false;
        try {
            return copyStream(new FileInputStream(file), new FileOutputStream(new File(destDir, file.getName())));
        } catch (Exception e) {
            return false;
        }
    }

    private static boolean copyUri(Context context, Uri uri) {
        if (uri == null) return false;
        File folder = Tuils.getFolder();
        if (folder == null) return false;

        String name = safeName(displayName(context, uri));
        if (name == null) return false;
        File dest = new File(folder, name);

        try {
            InputStream in = context.getContentResolver().openInputStream(uri);
            if (in == null) return false;
            if (!copyStream(in, new FileOutputStream(dest))) {
                dest.delete();
                return false;
            }
            return true;
        } catch (Exception e) {
            dest.delete();
            return false;
        }
    }

    private static boolean copyStream(InputStream in, OutputStream out) {
        try {
            byte[] buffer = new byte[8192];
            int total = 0;
            int read;
            while ((read = in.read(buffer)) > 0) {
                total += read;
                if (total > MAX_BYTES) return false;
                out.write(buffer, 0, read);
            }
            return true;
        } catch (Exception e) {
            return false;
        } finally {
            try {
                in.close();
            } catch (Exception ignored) {}
            try {
                out.close();
            } catch (Exception ignored) {}
        }
    }

    private static String displayName(Context context, Uri uri) {
        Cursor cursor = null;
        try {
            cursor = context.getContentResolver().query(uri, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null);
            if (cursor != null && cursor.moveToFirst()) {
                String name = cursor.getString(0);
                if (name != null) return name;
            }
        } catch (Exception ignored) {
        } finally {
            if (cursor != null) cursor.close();
        }
        String path = uri.getLastPathSegment();
        return path == null ? "" : path;
    }

    private static String safeName(String name) {
        if (name == null) return null;
        int slash = Math.max(name.lastIndexOf('/'), name.lastIndexOf('\\'));
        if (slash >= 0) name = name.substring(slash + 1);
        if (name.length() == 0 || name.contains("..")) return null;
        String lower = name.toLowerCase(Locale.US);
        if (lower.endsWith(".xml") || lower.endsWith(".txt") || lower.endsWith(".ttf") || lower.endsWith(".otf")) return name;
        return null;
    }
}
