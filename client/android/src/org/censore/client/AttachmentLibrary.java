package org.patronus.client;

import android.Manifest;
import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.ImageDecoder;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.util.Size;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.LinkedHashMap;

final class AttachmentLibrary {
    static final int REQUEST_MEDIA = 18463;
    private final Activity activity;
    volatile boolean requesting;

    AttachmentLibrary(Activity activity) {
        this.activity = activity;
    }

    private boolean granted(String permission) {
        return activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    // 0 = denied, 1 = selected items or one media type, 2 = full access.
    int access(boolean imagesOnly) {
        if (Build.VERSION.SDK_INT < 33)
            return granted(Manifest.permission.READ_EXTERNAL_STORAGE) ? 2 : 0;
        boolean images = granted(Manifest.permission.READ_MEDIA_IMAGES);
        boolean videos = !imagesOnly && granted(Manifest.permission.READ_MEDIA_VIDEO);
        if (images && (imagesOnly || videos)) return 2;
        return images || videos || (Build.VERSION.SDK_INT >= 34 &&
                granted(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)) ? 1 : 0;
    }

    void request(boolean imagesOnly) {
        if (requesting) return;
        requesting = true;
        activity.runOnUiThread(() -> {
            ArrayList<String> permissions = new ArrayList<>();
            if (Build.VERSION.SDK_INT >= 33) {
                permissions.add(Manifest.permission.READ_MEDIA_IMAGES);
                if (!imagesOnly) permissions.add(Manifest.permission.READ_MEDIA_VIDEO);
                if (Build.VERSION.SDK_INT >= 34)
                    permissions.add(Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED);
            } else {
                permissions.add(Manifest.permission.READ_EXTERNAL_STORAGE);
            }
            try {
                activity.requestPermissions(permissions.toArray(new String[0]), REQUEST_MEDIA);
            } catch (RuntimeException e) {
                requesting = false;
            }
        });
    }

    private static String mediaFilter(boolean imagesOnly) {
        int image = MediaStore.Files.FileColumns.MEDIA_TYPE_IMAGE;
        int video = MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO;
        return "_size > 0 AND " + (imagesOnly ? "media_type = " + image
                : "media_type IN (" + image + "," + video + ")");
    }
    private static final String ORDER = "date_modified DESC, _id DESC";

    private static Uri mediaUri(long id, boolean video) {
        return ContentUris.withAppendedId(video ? MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                : MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id);
    }

    // Only read metadata. The first entry in each bucket supplies its cover.
    // Group by ID, since two paths can have the same last directory name.
    String folders(boolean imagesOnly) {
        String[] columns = {"bucket_id", "bucket_display_name", "_id", "media_type"};
        LinkedHashMap<String, JSONObject> groups = new LinkedHashMap<>();
        try (Cursor cursor = activity.getContentResolver().query(
                MediaStore.Files.getContentUri("external"), columns, mediaFilter(imagesOnly), null, ORDER)) {
            if (cursor == null) return "";
            while (cursor.moveToNext()) {
                boolean video = cursor.getInt(3) == MediaStore.Files.FileColumns.MEDIA_TYPE_VIDEO;
                if (groups.isEmpty()) {
                    groups.put("", new JSONObject().put("id", "").put("name", "")
                            .put("cover", mediaUri(cursor.getLong(2), video).toString())
                            .put("count", cursor.getCount()));
                }
                String id = cursor.getString(0);
                if (id == null || id.isEmpty() || cursor.isNull(1)) continue;
                JSONObject folder = groups.get(id);
                if (folder == null) {
                    folder = new JSONObject().put("id", id).put("name", cursor.getString(1))
                            .put("cover", mediaUri(cursor.getLong(2), video).toString());
                    groups.put(id, folder);
                }
                folder.put("count", folder.optInt("count") + 1);
            }
            return new JSONArray(groups.values()).toString();
        } catch (Exception e) {
            return "";
        }
    }

    // Query only the visible page. Android applies scoped storage and selected-photo
    // grants. On Android 9 Downloads is a directory in the shared Files collection.
    String page(boolean files, int offset, int limit, String folder, boolean imagesOnly) {
        boolean modern = Build.VERSION.SDK_INT >= 29;
        Uri collection = MediaStore.Files.getContentUri("external");
        String where = "_size > 0";
        String[] args = null;
        if (!files) {
            where = mediaFilter(imagesOnly);
            if (!folder.isEmpty()) {
                where += " AND bucket_id = ?";
                args = new String[]{folder};
            }
        } else if (modern) {
            where += " AND relative_path LIKE ?";
            args = new String[]{Environment.DIRECTORY_DOWNLOADS + "/%"};
        } else {
            where += " AND _data LIKE ?";
            args = new String[]{Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS).getAbsolutePath() + "/%"};
        }
        Bundle query = new Bundle();
        query.putString(ContentResolver.QUERY_ARG_SQL_SELECTION, where);
        if (args != null) query.putStringArray(ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, args);
        query.putString(ContentResolver.QUERY_ARG_SQL_SORT_ORDER, ORDER);
        // The first gallery cursor also gives us the size of the whole scroll
        // range. Read metadata for just the requested window from it.
        boolean countGallery = !files && offset == 0;
        if (Build.VERSION.SDK_INT >= 30 && !countGallery) {
            query.putInt(ContentResolver.QUERY_ARG_LIMIT, limit);
            query.putInt(ContentResolver.QUERY_ARG_OFFSET, offset);
        }
        String[] columns = {"_id", "_display_name", "_size", "date_modified", "mime_type"};
        JSONArray items = new JSONArray();
        try (Cursor cursor = activity.getContentResolver().query(collection, columns, query, null)) {
            if (cursor == null) return "";
            // Older MediaProviders ignore LIMIT and OFFSET.
            if (Build.VERSION.SDK_INT < 30) cursor.moveToPosition(offset - 1);
            while (items.length() < limit && cursor.moveToNext()) {
                long id = cursor.getLong(0);
                String mime = cursor.getString(4);
                boolean video = mime != null && mime.startsWith("video/");
                boolean image = mime != null && mime.startsWith("image/");
                Uri source = image || video ? mediaUri(id, video)
                        : ContentUris.withAppendedId(collection, id);
                JSONObject item = new JSONObject();
                item.put("uri", source.toString());
                item.put("image", image);
                item.put("name", cursor.isNull(1) ? "file" : cursor.getString(1));
                item.put("bytes", cursor.getLong(2));
                item.put("modified", cursor.getLong(3));
                item.put("video", video);
                items.put(item);
            }
            return new JSONObject().put("items", items)
                    .put("total", countGallery ? cursor.getCount() : -1).toString();
        } catch (Exception e) {
            return "";
        }
    }

    byte[] thumbnail(String source) {
        Uri uri = Uri.parse(source);
        ContentResolver resolver = activity.getContentResolver();
        try {
            Bitmap bitmap;
            if ("file".equals(uri.getScheme())) {
                java.io.File file = new java.io.File(uri.getPath()).getCanonicalFile();
                String root = activity.getFilesDir().getCanonicalPath() + "/tmp/";
                if (!file.getPath().startsWith(root)) return null;
                if (Build.VERSION.SDK_INT >= 29)
                    bitmap = android.media.ThumbnailUtils.createVideoThumbnail(file, new Size(240, 240), null);
                else
                    bitmap = android.media.ThumbnailUtils.createVideoThumbnail(file.getPath(),
                            MediaStore.Video.Thumbnails.MINI_KIND);
            } else if (Build.VERSION.SDK_INT >= 29) {
                try {
                    bitmap = resolver.loadThumbnail(uri, new Size(360, 360), null);
                } catch (IOException missingThumbnail) {
                    // Downloads can have a readable original but no MediaStore
                    // thumbnail. Decode a bounded image only for this case.
                    if (!source.contains("/images/")) return null;
                    bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri),
                            (decoder, info, src) -> {
                                decoder.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
                                int edge = Math.max(info.getSize().getWidth(), info.getSize().getHeight());
                                decoder.setTargetSampleSize(Math.max(1, edge / 360));
                            });
                }
            } else if (source.contains("/video/")) {
                bitmap = MediaStore.Video.Thumbnails.getThumbnail(resolver,
                        ContentUris.parseId(uri), MediaStore.Video.Thumbnails.MINI_KIND, null);
            } else {
                bitmap = MediaStore.Images.Thumbnails.getThumbnail(resolver,
                        ContentUris.parseId(uri), MediaStore.Images.Thumbnails.MINI_KIND, null);
            }
            if (bitmap == null) return null;
            ByteArrayOutputStream stream = new ByteArrayOutputStream();
            bitmap.compress(Bitmap.CompressFormat.JPEG, 88, stream);
            bitmap.recycle();
            return stream.toByteArray();
        } catch (Exception e) {
            return null;
        }
    }
}
