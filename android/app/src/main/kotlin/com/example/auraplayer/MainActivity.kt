package com.example.auraplayer

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.media.MediaRouter2
import android.os.Build
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
  private val channelName = "com.auraplayer/audio_output"
  private var channel: MethodChannel? = null
  private var deviceCallback: AudioDeviceCallback? = null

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
}
