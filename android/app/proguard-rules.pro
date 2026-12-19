# Ting Android Release R8 / ProGuard Rules

# Preserve Flutter embedding & Ting native bridge / NotificationListenerService
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.ting.app.** { *; }
-dontwarn com.google.android.play.core.**

# Keep pdfbox-android classes & suppress optional desktop/BouncyCastle missing refs
-keep class com.tom_roush.pdfbox.** { *; }
-keep class com.tom_roush.fontbox.** { *; }
-dontwarn com.tom_roush.pdfbox.**
-dontwarn com.tom_roush.fontbox.**
-dontwarn org.bouncycastle.**
-dontwarn java.awt.**
-dontwarn javax.imageio.**
-dontwarn javax.xml.**

# Keep ML Kit Text Recognition, Common DI registrars, and optional script modules
-keep class com.google.mlkit.** { *; }
-keep class com.google.firebase.components.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Keep Flutter Local Notifications & WorkManager workers
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class dev.fluttercommunity.workmanager.** { *; }
-keep class androidx.work.** { *; }
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

# Keep Gson / serialization used by notification & plugin bridges
-keepattributes Signature,InnerClasses,EnclosingMethod
-keepattributes *Annotation*
