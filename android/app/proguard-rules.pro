-keep class com.setelkol.app.** { *; }
-keep class io.flutter.** { *; }
-dontwarn java.lang.invoke.StringConcatFactory

# Flutter deferred components optional Play Core references
-dontwarn com.google.android.play.core.**
