package com.example.zhiwei_kitchen

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private val records by lazy { KitchenDatabase(this) }
    private var photoResult: MethodChannel.Result? = null
    private var cameraFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zhiwei/kitchen")
            .setMethodCallHandler { call, result ->
                try {
                    handle(call, result)
                } catch (_: Exception) {
                    result.error("DEVICE_IO", "操作失败，请检查设备存储或权限后重试。", null)
                }
            }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> result.success(records.read())
            "write" -> {
                records.write(JSONObject(call.argument<String>("json")!!))
                result.success(true)
            }
            "photo" -> openPhoto(call.argument<Boolean>("camera") == true, result)
            "deletePhoto" -> {
                val original = File(call.argument<String>("path")!!).canonicalFile
                val folder = File(filesDir, "meal_photos").canonicalFile
                result.success(original.parentFile == folder && (!original.exists() || original.delete()))
            }
            "kitchenAccess" -> {
                val file = File(filesDir, "kitchen-cloud-access")
                result.success(if (file.isFile && file.length() in 32L..129L) file.readText().trim() else null)
            }
            "recipeSource" -> {
                val uri = Uri.parse(call.argument<String>("url") ?: error("Missing recipe source"))
                require(uri.scheme == "https" && uri.host in setOf("thewoksoflife.com", "github.com", "en.wikibooks.org", "commons.wikimedia.org", "creativecommons.org") && uri.userInfo == null)
                startActivity(Intent(Intent.ACTION_VIEW, uri))
                result.success(null)
            }
            "sharePost" -> {
                val text = call.argument<String>("text") ?: error("Missing share text")
                val photo = call.argument<String>("path")?.let { File(it).canonicalFile }
                val folder = File(filesDir, "meal_photos").canonicalFile
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, text)
                    if (photo != null && photo.parentFile == folder && photo.isFile) {
                        val uri = FileProvider.getUriForFile(this@MainActivity, "$packageName.mealphotos", photo)
                        type = contentResolver.getType(uri) ?: "image/*"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        clipData = android.content.ClipData.newUri(contentResolver, "餐桌照片", uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                }
                startActivity(Intent.createChooser(send, "分享做饭动态"))
                result.success(null)
            }
            "notificationPermission" -> {
                if (Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 23)
                }
                result.success(null)
            }
            "exactAlarmSettings" -> {
                if (Build.VERSION.SDK_INT >= 31) {
                    startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName")))
                }
                result.success(null)
            }
            "setAlarm" -> {
                val key = call.argument<String>("key")!!
                val title = call.argument<String>("title")!!
                val whenMs = call.argument<Number>("when")!!.toLong()
                val alarms = getSystemService(AlarmManager::class.java)
                val action = reminder(this, key, title)
                val exact = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
                if (exact) {
                    alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMs, action)
                } else {
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMs, action)
                }
                result.success(exact)
            }
            "cancelAlarm" -> {
                val key = call.argument<String>("key")!!
                getSystemService(AlarmManager::class.java).cancel(reminder(this, key, ""))
                getSystemService(NotificationManager::class.java).cancel(key, 1)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun photoFile() = File(File(filesDir, "meal_photos").apply { mkdirs() }, "${UUID.randomUUID()}.jpg")

    private fun openPhoto(camera: Boolean, result: MethodChannel.Result) {
        if (photoResult != null) {
            result.error("BUSY", "请先完成当前照片选择。", null)
            return
        }
        val intent = if (camera) {
            val file = photoFile()
            file.createNewFile()
            cameraFile = file
            val uri = FileProvider.getUriForFile(this, "$packageName.mealphotos", file)
            Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        } else {
            Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("image/*")
        }
        photoResult = result
        try {
            startActivityForResult(intent, if (camera) 25 else 26)
        } catch (_: Exception) {
            photoResult = null
            cameraFile?.delete()
            cameraFile = null
            result.error("PICKER", "找不到可用的相机或照片选择器。", null)
        }
    }

    @Deprecated("The Flutter activity forwards activity results to this compatibility method")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 25 && requestCode != 26) return
        val callback = photoResult ?: return
        photoResult = null
        val photo = cameraFile
        cameraFile = null
        if (resultCode != Activity.RESULT_OK) {
            photo?.delete()
            callback.success(null)
            return
        }
        try {
            val output = if (requestCode == 25 && photo != null) {
                if (photo.length() == 0L) {
                    val thumb = data?.extras?.get("data") as? Bitmap
                    if (thumb != null) photo.outputStream().use { thumb.compress(Bitmap.CompressFormat.JPEG, 90, it) }
                }
                photo
            } else {
                val uri = data?.data ?: error("Missing photo")
                val mediaType = contentResolver.getType(uri)
                val ext = when (mediaType) {
                    "image/png" -> "png"
                    "image/webp" -> "webp"
                    "image/heic", "image/heif" -> "heic"
                    "image/gif" -> "gif"
                    else -> "jpg"
                }
                val copy = photoFile().let { File(it.parentFile, "${it.nameWithoutExtension}.$ext") }
                try {
                    contentResolver.openInputStream(uri)?.use { input ->
                        copy.outputStream().use { output ->
                            val buffer = ByteArray(8192)
                            var total = 0
                            while (true) {
                                val size = input.read(buffer)
                                if (size < 0) break
                                total += size
                                if (total > 25 * 1024 * 1024) error("Photo is too large")
                                output.write(buffer, 0, size)
                            }
                        }
                    } ?: error("Missing photo input")
                } catch (error: Exception) {
                    copy.delete()
                    throw error
                }
                copy
            }
            if (output.length() <= 0L) error("Empty photo")
            callback.success(output.absolutePath)
        } catch (_: Exception) {
            photo?.delete()
            callback.error("PHOTO_READ", "照片未能保存，请重试或选择小于 25 MB 的图片。", null)
        }
    }
}

private class KitchenDatabase(context: Context) : SQLiteOpenHelper(context, "kitchen.db", null, 1) {
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE workspace_sections (section TEXT PRIMARY KEY, document TEXT NOT NULL)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    fun read(): String {
        val workspace = JSONObject()
        readableDatabase.rawQuery("SELECT section, document FROM workspace_sections", null).use { cursor ->
            while (cursor.moveToNext()) workspace.put(cursor.getString(0), JSONObject(cursor.getString(1)).get("value"))
        }
        return workspace.toString()
    }

    fun write(workspace: JSONObject) {
        val db = writableDatabase
        db.beginTransaction()
        try {
            db.delete("workspace_sections", null, null)
            workspace.keys().forEach { key ->
                val value = ContentValues().apply {
                    put("section", key)
                    put("document", JSONObject().put("value", workspace.get(key)).toString())
                }
                db.insertOrThrow("workspace_sections", null, value)
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }
}

private fun reminder(context: Context, key: String, title: String): PendingIntent {
    val intent = Intent(context, KitchenReminder::class.java)
        .setData(Uri.parse("zhiwei-reminder://timer/${Uri.encode(key)}"))
        .putExtra("key", key)
        .putExtra("title", title)
    return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
}

class KitchenReminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val notifications = context.getSystemService(NotificationManager::class.java)
        val channel = "meal_timers"
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(NotificationChannel(channel, "做菜计时", NotificationManager.IMPORTANCE_HIGH))
        }
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel) else Notification.Builder(context)
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = builder.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(intent.getStringExtra("title") ?: "做菜计时")
            .setContentText("计时到了，请检查实际状态。")
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        notifications.notify(intent.getStringExtra("key"), 1, notification)
    }
}
