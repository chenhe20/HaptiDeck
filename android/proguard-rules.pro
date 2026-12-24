# Shizuku starts both services by class name in a separate process.
-keep,allowoptimization class studio.undertone.LiveMixService {
    public <init>(android.content.Context);
}
-keep,allowoptimization class studio.undertone.PadOutputService {
    public <init>(android.content.Context);
}

# The embedded panel calls the bridge by name.
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

-maximumremovedandroidloglevel 5
