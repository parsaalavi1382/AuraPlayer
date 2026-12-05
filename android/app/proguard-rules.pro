# Keep audio_service, media, media3, and media_kit classes from R8 stripping/obfuscation
-keep class com.ryanheise.audioservice.** { *; }
-keep class androidx.media.** { *; }
-keep class androidx.media3.** { *; }
-keep class android.support.v4.media.** { *; }
-keep class com.alexmercerind.media_kit.** { *; }
-keep class io.github.alexmercerind.** { *; }
-keep class io.github.parsaalavi1382.auraplayer.** { *; }
-keepattributes *Annotation*
