package app.studyking.projection;

import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.ResultReceiver;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;

public final class ProjectionPlugin implements FlutterPlugin {
    private MethodChannel channel;

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        Context context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "app.studyking/projection");
        channel.setMethodCallHandler((call, result) -> {
            Intent service = new Intent(context, ProjectionService.class);
            if ("stop".equals(call.method)) {
                context.stopService(service);
                result.success(null);
            } else if ("start".equals(call.method)) {
                service.putExtra("ready", new ResultReceiver(new Handler(Looper.getMainLooper())) {
                    @Override protected void onReceiveResult(int code, Bundle data) {
                        if (code == 0) result.success(null);
                        else result.error("projection", "Screen capture unavailable", null);
                    }
                });
                if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(service);
                else context.startService(service);
            } else {
                result.notImplemented();
            }
        });
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        Context context = binding.getApplicationContext();
        context.stopService(new Intent(context, ProjectionService.class));
    }
}
