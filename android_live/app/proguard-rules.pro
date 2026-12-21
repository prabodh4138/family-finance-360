-keep class com.familyfinance360.app.MainActivity { *; }
-keep class com.familyfinance360.app.MainActivity$AndroidBridge { *; }
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class androidx.core.content.FileProvider { *; }
-keep class com.google.mlkit.vision.text.** { *; }
-dontwarn javax.annotation.**
-dontwarn org.codehaus.mojo.animal_sniffer.IgnoreJRERequirement
