package com.nexdevit.nexpdf.flutter;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;

import com.nexdevit.nexpdf.ui.NexPdfReaderActivity;

import java.io.File;
import java.io.FileOutputStream;
import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;

/** Opens the NexPDF reader (com.nexdevit.nexpdf.ui.NexPdfReaderActivity) from Dart: channels nexpdf/reader(+/events). */
public final class NexPdfReaderPlugin implements FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler, EventChannel.StreamHandler,
        PluginRegistry.ActivityResultListener {
    /** Request code of the reader launched by openForResult. */
    private static final int REQUEST_READER = 0x4E50;

    private MethodChannel methods;
    private EventChannel events;
    private EventChannel.EventSink sink;
    private Context context;
    private Activity activity;
    private ActivityPluginBinding binding;
    /** The openForResult call waiting for the reader to finish (one at a time). */
    private MethodChannel.Result pendingResult;
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        methods = new MethodChannel(binding.getBinaryMessenger(), "nexpdf/reader");
        methods.setMethodCallHandler(this);
        events = new EventChannel(binding.getBinaryMessenger(), "nexpdf/reader/events");
        events.setStreamHandler(this);
        NexPdfReaderActivity.setEventListener((type, data) -> main.post(() -> {
            if (sink == null) return;
            Map<String, Object> m = new HashMap<>();
            m.put("type", type);
            m.put("data", data.toString());
            sink.success(m);
        }));
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        methods.setMethodCallHandler(null);
        events.setStreamHandler(null);
        NexPdfReaderActivity.setEventListener(null);
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "open":
            case "openForResult":
                try {
                    boolean forResult = call.method.equals("openForResult");
                    if (forResult && activity == null) throw new IllegalStateException("no activity to receive the result");
                    if (forResult && pendingResult != null) throw new IllegalStateException("a reader is already open for a result");
                    byte[] doc = call.argument("document");
                    String name = call.argument("fileName");
                    String config = call.argument("config");
                    Uri uri = null;
                    if (doc != null && doc.length > 0) {
                        File dir = new File(context.getCacheDir(), "nexpdf-reader");
                        if (!dir.isDirectory() && !dir.mkdirs()) throw new IllegalStateException("cannot create " + dir);
                        String safe = name == null ? "" : name.replaceAll("[^A-Za-z0-9._ -]", "_").trim();
                        File f = new File(dir, safe.isEmpty() || safe.startsWith(".") ? "document.pdf" : safe);
                        try (FileOutputStream out = new FileOutputStream(f)) { out.write(doc); }
                        uri = Uri.fromFile(f);
                    }
                    Intent intent = NexPdfReaderActivity.intent(activity != null ? activity : context, uri, config);
                    if (forResult) {
                        // The reader hands the saved document back through setResult when it finishes.
                        intent.putExtra(NexPdfReaderActivity.EXTRA_RETURN_DOCUMENT, true);
                        pendingResult = result;
                        activity.startActivityForResult(intent, REQUEST_READER);
                        return; // answered in onActivityResult
                    }
                    if (activity != null) activity.startActivity(intent);
                    else { intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); context.startActivity(intent); }
                    result.success(null);
                } catch (Exception e) {
                    if (pendingResult == result) pendingResult = null;
                    result.error("NEXPDF", e.getMessage(), null);
                }
                break;
            case "close":
                NexPdfReaderActivity.closeCurrent();
                result.success(null);
                break;
            default:
                result.notImplemented();
        }
    }

    @Override public void onListen(Object args, EventChannel.EventSink s) { sink = s; }
    @Override public void onCancel(Object args) { sink = null; }

    /** The reader finished: its result (modified flag and the saved file) answers openForResult. */
    @Override
    public boolean onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_READER) return false;
        MethodChannel.Result r = pendingResult;
        pendingResult = null;
        if (r == null) return true;
        Map<String, Object> m = new HashMap<>();
        boolean modified = resultCode == Activity.RESULT_OK && data != null && data.getBooleanExtra(NexPdfReaderActivity.RESULT_MODIFIED, false);
        String path = modified ? data.getStringExtra(NexPdfReaderActivity.RESULT_PATH) : null;
        m.put("modified", modified && path != null);
        if (path != null) m.put("path", path);
        String name = data == null ? null : data.getStringExtra(NexPdfReaderActivity.RESULT_NAME);
        if (name != null) m.put("fileName", name);
        r.success(m);
        return true;
    }

    private void attach(ActivityPluginBinding b) {
        if (binding != null) binding.removeActivityResultListener(this);
        binding = b;
        activity = b.getActivity();
        b.addActivityResultListener(this);
    }

    private void detach() {
        if (binding != null) binding.removeActivityResultListener(this);
        binding = null;
        activity = null;
    }

    @Override public void onAttachedToActivity(@NonNull ActivityPluginBinding b) { attach(b); }
    @Override public void onDetachedFromActivityForConfigChanges() { detach(); }
    @Override public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding b) { attach(b); }
    @Override public void onDetachedFromActivity() {
        detach();
        MethodChannel.Result r = pendingResult;
        pendingResult = null;
        if (r != null) r.error("NEXPDF", "the app's activity was destroyed before the reader returned", null);
    }
}
