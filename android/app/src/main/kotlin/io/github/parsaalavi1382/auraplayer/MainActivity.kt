package io.github.parsaalavi1382.auraplayer

import android.app.Activity
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.media.MediaRouter2
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
  private val channelName = "com.auraplayer/audio_output"
  private var channel: MethodChannel? = null
  private var deviceCallback: AudioDeviceCallback? = null

  private val reqDeleteMedia = 9104
  private var pendingDeleteResult: MethodChannel.Result? = null
  private var pendingDeleteMediaPaths: List<String> = emptyList()
  private var pendingDeleteDirectPaths: List<String> = emptyList()

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
    channel = ch

    ch.setMethodCallHandler { call, result ->
      when (call.method) {
        "getOutputDevices" -> result.success(getOutputDevices())
        "setOutputDevice" -> {
          val deviceId = call.argument<String>("name") ?: "auto"
          result.success(setOutputDevice(deviceId))
        }
        "openSystemOutputSwitcher" -> {
          result.success(openSystemOutputSwitcher())
        }
        else -> result.notImplemented()
      }
    }

    val shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.auraplayer/share")
    shareChannel.setMethodCallHandler { call, result ->
      if (call.method == "shareAudioFiles") {
        val paths = call.argument<List<String>>("paths") ?: emptyList()
        val mimeType = call.argument<String>("mimeType") ?: "audio/*"
        result.success(shareAudioFiles(paths, mimeType))
      } else {
        result.notImplemented()
      }
    }

    val metadataChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.auraplayer/metadata")
    metadataChannel.setMethodCallHandler { call, result ->
      if (call.method == "extractMetadata") {
        val path = call.argument<String>("path")
        if (path != null) {
          result.success(extractNativeMetadata(path))
        } else {
          result.success(null)
        }
      } else {
        result.notImplemented()
      }
    }

    val fileOpsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.auraplayer/file_ops")
    fileOpsChannel.setMethodCallHandler { call, result ->
      when (call.method) {
        "deleteAudioFiles" -> {
          val paths = call.argument<List<String>>("paths") ?: emptyList()
          deleteAudioFiles(paths, result)
        }
        "hasAllFilesAccess" -> {
          val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
          } else {
            true
          }
          result.success(granted)
        }
        "requestAllFilesAccess" -> {
          result.success(openAllFilesAccessSettings())
        }
        else -> result.notImplemented()
      }
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
      val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
      val cb = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
          ch.invokeMethod("onDevicesChanged", null)
        }

        override fun onAudioDevicesRemoved(removedDevices: Array<out AudioDeviceInfo>?) {
          ch.invokeMethod("onDevicesChanged", null)
        }
      }
      deviceCallback = cb
      audioManager.registerAudioDeviceCallback(cb, null)
    }
  }

  override fun onDestroy() {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && deviceCallback != null) {
      val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
      audioManager.unregisterAudioDeviceCallback(deviceCallback)
      deviceCallback = null
    }
    super.onDestroy()
  }

  private fun getOutputDevices(): List<Map<String, String>> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return emptyList()
    val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val devices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
    val seen = HashSet<String>()
    val out = ArrayList<Map<String, String>>()

    for (dev in devices) {
      val label = when (dev.type) {
        AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Phone Speaker"
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> "Wired Headphones"
        AudioDeviceInfo.TYPE_USB_DEVICE,
        AudioDeviceInfo.TYPE_USB_HEADSET,
        AudioDeviceInfo.TYPE_USB_ACCESSORY -> {
          val p = dev.productName?.toString()?.trim()
          if (!p.isNullOrEmpty()) "$p (USB-C)" else "USB-C Audio"
        }
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
        AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
        AudioDeviceInfo.TYPE_BLE_HEADSET,
        AudioDeviceInfo.TYPE_BLE_SPEAKER -> {
          val p = dev.productName?.toString()?.trim()
          if (!p.isNullOrEmpty()) p else "Bluetooth Headphones"
        }
        AudioDeviceInfo.TYPE_HDMI,
        AudioDeviceInfo.TYPE_HDMI_ARC -> "HDMI Audio"
        else -> continue
      }

      val id = "android_${dev.id}"
      if (seen.add("$label|${dev.type}")) {
        out.add(mapOf("name" to id, "description" to label))
      }
    }
    return out
  }

  private fun setOutputDevice(name: String): Boolean {
    val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    if (name == "auto") {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        audioManager.clearCommunicationDevice()
      }
      @Suppress("DEPRECATION")
      audioManager.isSpeakerphoneOn = false
      return true
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && name.startsWith("android_")) {
      val targetId = name.removePrefix("android_").toIntOrNull()
      if (targetId != null) {
        val match = audioManager.availableCommunicationDevices.firstOrNull { it.id == targetId }
          ?: audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).firstOrNull { it.id == targetId }
        if (match != null) {
          return audioManager.setCommunicationDevice(match)
        }
      }
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && name.startsWith("android_")) {
      val targetId = name.removePrefix("android_").toIntOrNull()
      val match = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        .firstOrNull { it.id == targetId }
      if (match != null) {
        @Suppress("DEPRECATION")
        when (match.type) {
          AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> {
            audioManager.isSpeakerphoneOn = true
          }
          AudioDeviceInfo.TYPE_BLUETOOTH_SCO,
          AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> {
            audioManager.isSpeakerphoneOn = false
            audioManager.startBluetoothSco()
            audioManager.isBluetoothScoOn = true
          }
          else -> {
            audioManager.isSpeakerphoneOn = false
          }
        }
        return true
      }
    }
    return false
  }

  private fun openSystemOutputSwitcher(): Boolean {
    return try {
      if (Build.VERSION.SDK_INT >= 34 &&
        MediaRouter2.getInstance(this).showSystemOutputSwitcher()) {
        return true
      }
      val btIntent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      if (btIntent.resolveActivity(packageManager) != null) {
        startActivity(btIntent)
        true
      } else {
        val soundIntent = Intent(Settings.ACTION_SOUND_SETTINGS).apply {
          addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(soundIntent)
        true
      }
    } catch (_: Exception) {
      false
    }
  }

  private fun shareAudioFiles(paths: List<String>, mimeType: String): Boolean {
    if (paths.isEmpty()) return false
    return try {
      val uris = ArrayList<Uri>()
      val cacheRoot = cacheDir.canonicalPath
      val authority = "${packageName}.auraplayer.fileprovider"

      for (rawPath in paths) {
        val file = File(rawPath)
        if (!file.exists()) continue
        val isCached = file.canonicalPath.startsWith(cacheRoot)
        val uri = if (!isCached) {
          resolveMediaStoreAudioUri(file.absolutePath)
            ?: FileProvider.getUriForFile(this, authority, file)
        } else {
          FileProvider.getUriForFile(this, authority, file)
        }
        uris.add(uri)
      }

      if (uris.isEmpty()) return false

      val intent = if (uris.size == 1) {
        Intent(Intent.ACTION_SEND).apply {
          type = mimeType
          putExtra(Intent.EXTRA_STREAM, uris[0])
          clipData = ClipData.newRawUri("Audio", uris[0])
          addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
      } else {
        Intent(Intent.ACTION_SEND_MULTIPLE).apply {
          type = "audio/*"
          putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
          val clip = ClipData.newRawUri("Audio", uris[0])
          for (i in 1 until uris.size) {
            clip.addItem(ClipData.Item(uris[i]))
          }
          clipData = clip
          addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
      }

      startActivity(Intent.createChooser(intent, "Share Audio"))
      true
    } catch (_: Exception) {
      false
    }
  }

  private fun openAllFilesAccessSettings(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return true
    return try {
      val intent = Intent(
        Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
        Uri.parse("package:$packageName")
      )
      startActivity(intent)
      true
    } catch (_: Exception) {
      try {
        startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
        true
      } catch (_: Exception) {
        false
      }
    }
  }

  private fun deleteAudioFiles(paths: List<String>, result: MethodChannel.Result) {
    if (paths.isEmpty()) {
      result.success(mapOf("deleted" to emptyList<String>(), "failed" to emptyList<String>(), "cancelled" to false))
      return
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && !Environment.isExternalStorageManager()) {
      val mediaUris = ArrayList<Uri>()
      val mediaPaths = ArrayList<String>()
      val directPaths = ArrayList<String>()

      for (path in paths) {
        val uri = resolveMediaStoreAudioUri(path) ?: resolveMediaStoreFileUri(path)
        if (uri != null) {
          mediaUris.add(uri)
          mediaPaths.add(path)
        } else {
          directPaths.add(path)
        }
      }

      if (mediaUris.isNotEmpty()) {
        if (pendingDeleteResult != null) {
          result.success(
            mapOf(
              "deleted" to emptyList<String>(),
              "failed" to paths,
              "cancelled" to false,
              "error" to "Another deletion request is already in progress."
            )
          )
          return
        }
        try {
          val pendingIntent = MediaStore.createDeleteRequest(contentResolver, mediaUris)
          pendingDeleteResult = result
          pendingDeleteMediaPaths = mediaPaths
          pendingDeleteDirectPaths = directPaths
          @Suppress("DEPRECATION")
          startIntentSenderForResult(
            pendingIntent.intentSender,
            reqDeleteMedia,
            null,
            0,
            0,
            0
          )
        } catch (e: IntentSender.SendIntentException) {
          pendingDeleteResult = null
          pendingDeleteMediaPaths = emptyList()
          pendingDeleteDirectPaths = emptyList()
          result.success(
            mapOf(
              "deleted" to emptyList<String>(),
              "failed" to paths,
              "cancelled" to false,
              "error" to (e.message ?: "Failed to launch system delete dialog.")
            )
          )
        }
        return
      }

      // No MediaStore entries found: attempt direct file deletion (e.g. app-private files)
      val deleted = ArrayList<String>()
      val failed = ArrayList<String>()
      for (path in directPaths) {
        if (deleteFileDirectlyAndCleanup(path)) {
          deleted.add(path)
        } else {
          failed.add(path)
        }
      }
      result.success(mapOf("deleted" to deleted, "failed" to failed, "cancelled" to false))
      return
    }

    // Android 10 (API 29) and below: ContentResolver.delete + File.delete
    val deleted = ArrayList<String>()
    val failed = ArrayList<String>()
    for (path in paths) {
      val uri = resolveMediaStoreAudioUri(path) ?: resolveMediaStoreFileUri(path)
      if (uri != null) {
        try {
          contentResolver.delete(uri, null, null)
        } catch (_: Exception) {}
      }
      if (deleteFileDirectlyAndCleanup(path)) {
        deleted.add(path)
      } else {
        failed.add(path)
      }
    }
    result.success(mapOf("deleted" to deleted, "failed" to failed, "cancelled" to false))
  }

  @Suppress("DEPRECATION")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    super.onActivityResult(requestCode, resultCode, data)
    if (requestCode != reqDeleteMedia) return

    val callback = pendingDeleteResult ?: return
    val mediaPaths = pendingDeleteMediaPaths
    val directPaths = pendingDeleteDirectPaths
    pendingDeleteResult = null
    pendingDeleteMediaPaths = emptyList()
    pendingDeleteDirectPaths = emptyList()

    if (resultCode != Activity.RESULT_OK) {
      callback.success(
        mapOf(
          "deleted" to emptyList<String>(),
          "failed" to emptyList<String>(),
          "cancelled" to true
        )
      )
      return
    }

    val deleted = ArrayList<String>()
    val failed = ArrayList<String>()
    for (path in mediaPaths) {
      val f = File(path)
      if (!f.exists()) {
        deleted.add(path)
      } else if (deleteFileDirectlyAndCleanup(path)) {
        deleted.add(path)
      } else {
        failed.add(path)
      }
    }
    for (path in directPaths) {
      if (deleteFileDirectlyAndCleanup(path)) {
        deleted.add(path)
      } else {
        failed.add(path)
      }
    }
    callback.success(mapOf("deleted" to deleted, "failed" to failed, "cancelled" to false))
  }

  private fun deleteFileDirectlyAndCleanup(path: String): Boolean {
    return try {
      val file = File(path)
      val removed = if (file.exists()) file.delete() else true
      if (removed || !file.exists()) {
        try {
          MediaScannerConnection.scanFile(this, arrayOf(path), null, null)
        } catch (_: Exception) {}
        true
      } else {
        false
      }
    } catch (_: Exception) {
      !File(path).exists()
    }
  }

  private fun resolveMediaStoreFileUri(filePath: String): Uri? {
    return try {
      val filesUri = MediaStore.Files.getContentUri("external")
      val projection = arrayOf(MediaStore.Files.FileColumns._ID)
      val selection = "${MediaStore.MediaColumns.DATA}=?"
      contentResolver.query(
        filesUri,
        projection,
        selection,
        arrayOf(filePath),
        null
      )?.use { cursor ->
        if (cursor.moveToFirst()) {
          val id = cursor.getLong(0)
          Uri.withAppendedPath(filesUri, id.toString())
        } else {
          null
        }
      }
    } catch (_: Exception) {
      null
    }
  }

  private fun resolveMediaStoreAudioUri(filePath: String): Uri? {
    return try {
      val projection = arrayOf(MediaStore.Audio.Media._ID)
      val selection = "${MediaStore.Audio.Media.DATA}=?"
      contentResolver.query(
        MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
        projection,
        selection,
        arrayOf(filePath),
        null
      )?.use { cursor ->
        if (cursor.moveToFirst()) {
          val id = cursor.getLong(0)
          Uri.withAppendedPath(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id.toString())
        } else {
          null
        }
      }
    } catch (_: Exception) {
      null
    }
  }

  private fun extractNativeMetadata(filePath: String): Map<String, Any?>? {
    val retriever = MediaMetadataRetriever()
    return try {
      retriever.setDataSource(filePath)
      val durMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
      mapOf(
        "title" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE),
        "artist" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ARTIST),
        "album" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUM),
        "albumArtist" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_ALBUMARTIST),
        "genre" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_GENRE),
        "year" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_YEAR),
        "trackNumber" to retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_CD_TRACK_NUMBER),
        "durationMs" to durMs,
        "artwork" to retriever.embeddedPicture
      )
    } catch (_: Exception) {
      null
    } finally {
      try {
        retriever.release()
      } catch (_: Exception) {}
    }
  }
}
