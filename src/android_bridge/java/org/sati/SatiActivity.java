package org.sati;

import android.animation.ValueAnimator;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.text.Html;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.style.StrikethroughSpan;
import android.text.style.StyleSpan;
import android.text.style.UnderlineSpan;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import android.view.Choreographer;
import android.view.HapticFeedbackConstants;
import android.view.InputDevice;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.PointerIcon;
import android.view.Surface;
import android.view.SurfaceControl;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsAnimation;
import android.widget.FrameLayout;
import android.widget.PopupMenu;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;
import java.io.File;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.List;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONObject;

public class SatiActivity extends Activity {
    private static final String RICH_TEXT_PAYLOAD_EXTRA = "org.satiphoenix.extra.RICH_TEXT_PAYLOAD";

    private static final int TOUCH_DOWN = 0;
    private static final int TOUCH_MOVE = 1;
    private static final int TOUCH_UP = 2;
    private static final int TOUCH_CANCEL = 3;

    private static final int MOUSE_ENTER = 0;
    private static final int MOUSE_MOVE = 1;
    private static final int MOUSE_LEAVE = 2;
    private static final int MOUSE_PRESS = 3;
    private static final int MOUSE_RELEASE = 4;
    private static final int MOUSE_SCROLL = 5;

    private static final int LIFECYCLE_RESUMED = 0;
    private static final int LIFECYCLE_PAUSED = 1;
    private static final int LIFECYCLE_STOPPED = 2;
    private static final int LIFECYCLE_DESTROYED = 3;

    protected FrameLayout mLayout;
    protected SatiSurfaceView mSurface;
    private ClipboardManager clipboardManager;
    private SatiTextBridge textBridge;
    private SatiSelectionOverlay selectionOverlay;
    private SatiAccessibilityView accessibilityView;
    private Object backCallback;
    private boolean backIntercepted;
    private int pendingDeadAccent;
    private long pendingFileDialogHandle;
    private int lastPointerIconKind = -1;
    private static final int REQUEST_FILE_DIALOG = 0x5342;
    private boolean nativeInitialized;
    private boolean frameScheduled;
    private final Choreographer.FrameCallback frameCallback = new Choreographer.FrameCallback() {
        @Override
        public void doFrame(long frameTimeNanos) {
            frameScheduled = false;
            if (!nativeInitialized) return;
            if (nativeStepFrame(frameTimeNanos)) {
                scheduleFrame();
            }
        }
    };
    private final HashMap<String, Typeface> typefaceCache = new HashMap<>();
    private final HashMap<String, Paint> paintCache = new HashMap<>();

    public void scheduleFrame() {
        if (!nativeInitialized || frameScheduled) return;
        frameScheduled = true;
        Choreographer.getInstance().postFrameCallback(frameCallback);
    }

    public void requestChoreographerFrame() {
        if (android.os.Looper.myLooper() == android.os.Looper.getMainLooper()) {
            scheduleFrame();
        } else {
            runOnUiThread(this::scheduleFrame);
        }
    }

    // Native platform backend entrypoints (src/platform/android_linux.odin)
    public static native void nativeAttachActivity(SatiActivity activity, float density, boolean darkMode, boolean isTablet);
    public static native void nativeOnSurfaceCreated(Surface surface, int width, int height, float density);
    public static native void nativeOnSurfaceChanged(int width, int height, float density);
    public static native void nativeOnSurfaceDestroyed();
    public static native void nativeOnTouchEvent(int pointerId, int action, float xPx, float yPx, long timestampNs);
    public static native void nativeOnMouseEvent(
            int action, float xPx, float yPx, int button, int buttonState,
            int metaState, float hscroll, float vscroll, long timestampNs, int pointerKind);
    public static native void nativeOnKeyEvent(
            int keycode, int scancode, int metaState, int unicodeChar,
            boolean pressed, boolean repeat, long timestampNs);
    public static native void nativeOnBackPressed();
    public static native void nativeOnFocusChanged(boolean focused);
    public static native void nativeOnLifecycleChanged(int state);
    public static native void nativeOnThemeChanged(boolean darkMode, boolean isTablet, float density);

    // Native Sati service entrypoints (src/platform.odin)
    public static native void nativeOnInsetsChanged(int left, int top, int right, int bottom, int imeBottomPx);
    public static native void nativeOnAlertResult(long handle, int buttonIndex);
    public static native void nativeOnFileDialogResult(long handle, String[] uris);
    public static native void nativeOnPopupMenuResult(long handle, int index);
    public static native void nativeWakeFrame();
    public static native void nativeOnTextPreferencesChanged();
    public static native boolean nativeOnAccessibilityAction(long targetId, int action, int a, int b, byte[] text);

    // Application entrypoints exported by the Odin app shared library (run synchronously on UI thread).
    public static native boolean nativeInit();
    public static native boolean nativeStepFrame(long frameTimeNanos);
    public static native void nativeShutdown();

    protected String getNativeLibraryName() {
        try {
            ActivityInfo ai = getPackageManager().getActivityInfo(getComponentName(), PackageManager.GET_META_DATA);
            if (ai.metaData != null) {
                String libName = ai.metaData.getString("android.app.lib_name");
                if (libName != null && !libName.isEmpty()) return libName;
            }
        } catch (Exception ignored) {
        }
        return "sati_app";
    }

    private boolean isDarkMode(Configuration cfg) {
        return (cfg.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
    }

    private boolean isTabletConfig(Configuration cfg) {
        return cfg.smallestScreenWidthDp >= 600;
    }

    private float currentDensity() {
        DisplayMetrics dm = getResources().getDisplayMetrics();
        return dm.density > 0f ? dm.density : 1f;
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            getWindow().setDecorFitsSystemWindows(false);
        }
        getWindow().setStatusBarColor(Color.TRANSPARENT);
        getWindow().setNavigationBarColor(Color.TRANSPARENT);

        System.loadLibrary(getNativeLibraryName());

        clipboardManager = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
        Configuration cfg = getResources().getConfiguration();
        nativeAttachActivity(this, currentDensity(), isDarkMode(cfg), isTabletConfig(cfg));

        mLayout = new FrameLayout(this);
        mSurface = new SatiSurfaceView(this);
        textBridge = new SatiTextBridge(this);
        selectionOverlay = new SatiSelectionOverlay(this, textBridge, mSurface);
        textBridge.setSelectionOverlay(selectionOverlay);
        accessibilityView = new SatiAccessibilityView(this);

        mSurface.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        textBridge.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        selectionOverlay.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);

        ViewGroup.LayoutParams match = new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
        mLayout.addView(mSurface, match);
        mLayout.addView(textBridge, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        mLayout.addView(selectionOverlay, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        mLayout.addView(accessibilityView, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        mLayout.getViewTreeObserver().addOnGlobalFocusChangeListener((oldFocus, newFocus) -> {
            if (textBridge != null && textBridge.onCheckIsTextEditor() && newFocus != textBridge) {
                textBridge.post(() -> textBridge.ensureImeFocus());
            }
        });
        setContentView(mLayout);
        installInsetsListener(mLayout);
    }

    @Override
    public void onConfigurationChanged(Configuration configuration) {
        super.onConfigurationChanged(configuration);
        nativeOnThemeChanged(isDarkMode(configuration), isTabletConfig(configuration), currentDensity());
        if (mLayout != null) nativeOnTextPreferencesChanged();
        scheduleFrame();
    }

    @Override
    protected void onResume() {
        super.onResume();
        nativeOnLifecycleChanged(LIFECYCLE_RESUMED);
        if (mLayout != null) nativeOnTextPreferencesChanged();
        scheduleFrame();
    }

    @Override
    protected void onPause() {
        super.onPause();
        if (frameScheduled) {
            Choreographer.getInstance().removeFrameCallback(frameCallback);
            frameScheduled = false;
        }
        nativeOnLifecycleChanged(LIFECYCLE_PAUSED);
    }

    @Override
    protected void onStop() {
        super.onStop();
        nativeOnLifecycleChanged(LIFECYCLE_STOPPED);
    }

    @Override
    protected void onDestroy() {
        if (frameScheduled) {
            Choreographer.getInstance().removeFrameCallback(frameCallback);
            frameScheduled = false;
        }
        nativeOnLifecycleChanged(LIFECYCLE_DESTROYED);
        if (nativeInitialized) {
            nativeInitialized = false;
            nativeShutdown();
        }
        super.onDestroy();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        nativeOnFocusChanged(hasFocus);
        scheduleFrame();
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event != null) {
            int keycode = event.getKeyCode();
            if (keycode == KeyEvent.KEYCODE_VOLUME_UP
                    || keycode == KeyEvent.KEYCODE_VOLUME_DOWN
                    || keycode == KeyEvent.KEYCODE_VOLUME_MUTE
                    || keycode == KeyEvent.KEYCODE_POWER) {
                return super.dispatchKeyEvent(event);
            }
            if (keycode == KeyEvent.KEYCODE_BACK) {
                if (backIntercepted) {
                    if (event.getAction() == KeyEvent.ACTION_DOWN) {
                        nativeOnBackPressed();
                        scheduleFrame();
                    }
                    return true;
                }
                return super.dispatchKeyEvent(event);
            }
            // When SatiTextBridge is active, let it handle editor keys via its own InputConnection/dispatchKeyEvent
            // so hardware and soft keyboard keys never double-fire.
            if (textBridge != null && textBridge.onCheckIsTextEditor()) {
                return super.dispatchKeyEvent(event);
            }
            int action = event.getAction();
            if (action == KeyEvent.ACTION_DOWN || action == KeyEvent.ACTION_UP) {
                boolean pressed = (action == KeyEvent.ACTION_DOWN);
                int unicode = pressed ? event.getUnicodeChar(event.getMetaState()) : 0;
                if (pressed) {
                    if ((unicode & KeyCharacterMap.COMBINING_ACCENT) != 0) {
                        pendingDeadAccent = unicode & KeyCharacterMap.COMBINING_ACCENT_MASK;
                        unicode = 0;
                    } else if (pendingDeadAccent != 0 && unicode != 0) {
                        int combined = KeyCharacterMap.getDeadChar(pendingDeadAccent, unicode);
                        pendingDeadAccent = 0;
                        if (combined != 0) unicode = combined;
                    }
                }
                nativeOnKeyEvent(
                        keycode,
                        event.getScanCode(),
                        event.getMetaState(),
                        unicode,
                        pressed,
                        event.getRepeatCount() > 0,
                        event.getEventTime() * 1_000_000L);
                scheduleFrame();
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }

    @SuppressWarnings("deprecation")
    @Override
    public void onBackPressed() {
        if (backIntercepted) {
            nativeOnBackPressed();
            scheduleFrame();
            return;
        }
        super.onBackPressed();
    }

    public float[] getTextPreferences() {
        DisplayMetrics display = getResources().getDisplayMetrics();
        float[] preferences = new float[102];
        preferences[0] = getResources().getConfiguration().fontScale;
        preferences[1] = ValueAnimator.areAnimatorsEnabled() ? 0 : 1;
        for (int sp = 1; sp <= 100; sp++) {
            preferences[sp + 1] = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, display)
                / display.density;
        }
        return preferences;
    }

    public void publishAccessibility(byte[] semantics) {
        runOnUiThread(() -> {
            if (accessibilityView != null) accessibilityView.updateSemantics(semantics);
        });
    }

    private void installInsetsListener(View root) {
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            dispatchInsets(insets);
            return v.onApplyWindowInsets(insets);
        });
        if (Build.VERSION.SDK_INT >= 30) {
            root.setWindowInsetsAnimationCallback(new WindowInsetsAnimation.Callback(
                    WindowInsetsAnimation.Callback.DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                @Override
                public WindowInsets onProgress(WindowInsets insets, List<WindowInsetsAnimation> runningAnimations) {
                    dispatchInsets(insets);
                    return insets;
                }
            });
        }
        root.requestApplyInsets();
    }

    @SuppressWarnings("deprecation")
    private void dispatchInsets(WindowInsets insets) {
        if (Build.VERSION.SDK_INT >= 30) {
            Insets sys = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            Insets ime = insets.getInsets(WindowInsets.Type.ime());
            int imeBottom = Math.max(0, ime.bottom - sys.bottom);
            nativeOnInsetsChanged(sys.left, sys.top, sys.right, sys.bottom, imeBottom);
            scheduleFrame();
        } else {
            nativeOnInsetsChanged(
                insets.getSystemWindowInsetLeft(),
                insets.getSystemWindowInsetTop(),
                insets.getSystemWindowInsetRight(),
                insets.getSystemWindowInsetBottom(),
                0);
        }
    }

    public void syncTextBridge(final long revision, final boolean active, final int imeShowSeq) {
        runOnUiThread(() -> {
            if (textBridge != null) {
                textBridge.onSnapshotUpdated(revision, active, imeShowSeq);
            }
        });
    }

    public String getClipboardText() {
        try {
            if (clipboardManager != null && clipboardManager.hasPrimaryClip()) {
                ClipData clip = clipboardManager.getPrimaryClip();
                if (clip != null && clip.getItemCount() > 0) {
                    CharSequence seq = clip.getItemAt(0).coerceToText(this);
                    if (seq != null) return seq.toString();
                }
            }
        } catch (Exception ignored) {
        }
        return "";
    }

    public boolean setClipboardText(final String text) {
        if (clipboardManager == null) return false;
        try {
            clipboardManager.setPrimaryClip(ClipData.newPlainText("Text", text != null ? text : ""));
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    public boolean hasClipboardText() {
        try {
            return clipboardManager != null && clipboardManager.hasPrimaryClip();
        } catch (Exception e) {
            return false;
        }
    }

    public boolean openUrl(final String url) {
        if (url == null || url.isEmpty()) return false;
        runOnUiThread(() -> {
            try {
                startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
            } catch (Exception ignored) {
            }
        });
        return true;
    }

    public boolean setRichClipboardPayload(final byte[] payloadUtf8) {
        final String payload = new String(payloadUtf8 == null ? new byte[0] : payloadUtf8, StandardCharsets.UTF_8);
        FutureTask<Boolean> task = new FutureTask<>(() -> {
            ClipboardManager clipboard = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (clipboard == null) return false;
            JSONObject object = new JSONObject(payload);
            String text = object.getString("text");
            SpannableStringBuilder styled = new SpannableStringBuilder(text);
            JSONArray spans = object.getJSONArray("spans");
            for (int i = 0; i < spans.length(); i++) {
                JSONObject span = spans.getJSONObject(i);
                int start = utf8OffsetToUtf16(text, span.getInt("start"));
                int end = utf8OffsetToUtf16(text, span.getInt("end"));
                int mark = span.getInt("mark");
                if (start < 0 || end <= start || end > styled.length()) continue;
                Object style = mark == 0 ? new StyleSpan(Typeface.BOLD) :
                    mark == 1 ? new StyleSpan(Typeface.ITALIC) :
                    mark == 2 ? new UnderlineSpan() :
                    mark == 3 ? new StrikethroughSpan() : null;
                if (style != null) styled.setSpan(style, start, end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            }
            Intent privatePayload = new Intent().putExtra(RICH_TEXT_PAYLOAD_EXTRA, payload);
            ClipData clip = new ClipData("Text",
                new String[]{"text/plain", "application/x-sati-rich-text+json"},
                new ClipData.Item(styled, null, privatePayload, null));
            clipboard.setPrimaryClip(clip);
            return true;
        });
        runOnUiThread(task);
        try {
            return task.get(2, TimeUnit.SECONDS);
        } catch (Exception e) {
            return false;
        }
    }

    public byte[] getStyledClipboardPayload() {
        try {
            ClipboardManager clipboard = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            if (clipboard == null || !clipboard.hasPrimaryClip()) return null;
            ClipData clip = clipboard.getPrimaryClip();
            if (clip == null || clip.getItemCount() == 0) return null;
            ClipData.Item item = clip.getItemAt(0);
            CharSequence plain = item.getText();
            String text = plain == null ? null : plain.toString();
            Intent privatePayload = item.getIntent();
            if (privatePayload != null && privatePayload.hasExtra(RICH_TEXT_PAYLOAD_EXTRA)) {
                String json = privatePayload.getStringExtra(RICH_TEXT_PAYLOAD_EXTRA);
                if (json != null && json.length() <= 1024 * 1024) {
                    JSONObject payload = new JSONObject(json);
                    String payloadText = payload.getString("text");
                    if (text == null || text.equals(payloadText)) return json.getBytes(StandardCharsets.UTF_8);
                }
            }
            if (plain instanceof Spanned) {
                byte[] payload = serializeRichClipboardPayload(text, (Spanned) plain);
                JSONObject object = new JSONObject(new String(payload, StandardCharsets.UTF_8));
                if (object.getJSONArray("spans").length() > 0) return payload;
            }
            String html = item.getHtmlText();
            if (html == null || text == null) return null;
            if (text.length() > 1024 * 1024 || html.length() > 2 * 1024 * 1024) return null;
            Spanned styled = Html.fromHtml(html, Html.FROM_HTML_MODE_LEGACY);
            if (!text.contentEquals(styled)) return null;
            return serializeRichClipboardPayload(text, styled);
        } catch (Exception e) {
            return null;
        }
    }

    private static byte[] serializeRichClipboardPayload(String text, Spanned styled) throws Exception {
        JSONArray spans = new JSONArray();
        for (Object span : styled.getSpans(0, styled.length(), Object.class)) {
            int start = styled.getSpanStart(span);
            int end = styled.getSpanEnd(span);
            if (span instanceof StyleSpan) {
                int style = ((StyleSpan) span).getStyle();
                if ((style & Typeface.BOLD) != 0) addUtf8Span(spans, text, start, end, 0);
                if ((style & Typeface.ITALIC) != 0) addUtf8Span(spans, text, start, end, 1);
            } else if (span instanceof UnderlineSpan) {
                addUtf8Span(spans, text, start, end, 2);
            } else if (span instanceof StrikethroughSpan) {
                addUtf8Span(spans, text, start, end, 3);
            }
        }
        JSONObject payload = new JSONObject();
        payload.put("text", text);
        payload.put("spans", spans);
        return payload.toString().getBytes(StandardCharsets.UTF_8);
    }

    private static int utf8OffsetToUtf16(String text, int targetBytes) {
        if (targetBytes < 0) return -1;
        int bytes = 0;
        int chars = 0;
        while (bytes < targetBytes && chars < text.length()) {
            int cp = Character.codePointAt(text, chars);
            bytes += new String(Character.toChars(cp)).getBytes(StandardCharsets.UTF_8).length;
            chars += Character.charCount(cp);
        }
        return bytes == targetBytes ? chars : -1;
    }

    private static void addUtf8Span(JSONArray spans, String text, int start, int end, int mark) throws Exception {
        if (start < 0 || end <= start || end > text.length()) return;
        if (!isUtf8Boundary(text, start) || !isUtf8Boundary(text, end)) return;
        JSONObject entry = new JSONObject();
        entry.put("start", text.substring(0, start).getBytes(StandardCharsets.UTF_8).length);
        entry.put("end", text.substring(0, end).getBytes(StandardCharsets.UTF_8).length);
        entry.put("mark", mark);
        spans.put(entry);
    }

    private static boolean isUtf8Boundary(String text, int offset) {
        return offset <= 0 || offset >= text.length() ||
            !(Character.isLowSurrogate(text.charAt(offset)) && Character.isHighSurrogate(text.charAt(offset - 1)));
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQUEST_FILE_DIALOG && pendingFileDialogHandle != 0) {
            long handle = pendingFileDialogHandle;
            pendingFileDialogHandle = 0;
            String[] uris = null;
            if (resultCode == RESULT_OK && data != null) {
                if (data.getClipData() != null && data.getClipData().getItemCount() > 0) {
                    int n = data.getClipData().getItemCount();
                    uris = new String[n];
                    for (int i = 0; i < n; i++) {
                        Uri u = data.getClipData().getItemAt(i).getUri();
                        uris[i] = u != null ? u.toString() : "";
                    }
                } else if (data.getData() != null) {
                    uris = new String[]{data.getData().toString()};
                }
            }
            nativeOnFileDialogResult(handle, uris);
            scheduleFrame();
            return;
        }
        if (textBridge != null) textBridge.onProcessTextResult(requestCode, resultCode, data);
    }

    public boolean showFileDialogAsync(long handle, int kind, boolean allowMultiple, String suggestedName) {
        if (handle == 0) return false;
        runOnUiThread(() -> {
            pendingFileDialogHandle = handle;
            Intent intent;
            if (kind == 2) { // Open_Folder
                intent = new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);
            } else if (kind == 1) { // Save_File
                intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType("*/*");
                if (suggestedName != null && !suggestedName.isEmpty()) {
                    intent.putExtra(Intent.EXTRA_TITLE, suggestedName);
                }
            } else { // Open_File
                intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType("*/*");
                if (allowMultiple) {
                    intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                }
            }
            try {
                startActivityForResult(intent, REQUEST_FILE_DIALOG);
            } catch (Exception e) {
                pendingFileDialogHandle = 0;
                nativeOnFileDialogResult(handle, null);
                scheduleFrame();
            }
        });
        return true;
    }

    public void setPointerIconKind(int kind) {
        if (Build.VERSION.SDK_INT < 24 || mSurface == null || kind == lastPointerIconKind) return;
        lastPointerIconKind = kind;
        int sysType = PointerIcon.TYPE_ARROW;
        switch (kind) {
            case 1: sysType = PointerIcon.TYPE_HAND; break;
            case 2: sysType = PointerIcon.TYPE_TEXT; break;
            case 3: sysType = PointerIcon.TYPE_HORIZONTAL_DOUBLE_ARROW; break;
            case 4: sysType = PointerIcon.TYPE_VERTICAL_DOUBLE_ARROW; break;
            case 5: sysType = PointerIcon.TYPE_GRAB; break;
            case 6: sysType = PointerIcon.TYPE_GRABBING; break;
            case 7: sysType = PointerIcon.TYPE_NO_DROP; break;
            case 8: sysType = PointerIcon.TYPE_WAIT; break;
            case 9: sysType = PointerIcon.TYPE_CROSSHAIR; break;
            case 10: sysType = PointerIcon.TYPE_WAIT; break;
            case 11: sysType = PointerIcon.TYPE_TOP_LEFT_DIAGONAL_DOUBLE_ARROW; break;
            case 12: sysType = PointerIcon.TYPE_TOP_RIGHT_DIAGONAL_DOUBLE_ARROW; break;
            case 13: sysType = PointerIcon.TYPE_ALL_SCROLL; break;
            case 23: sysType = PointerIcon.TYPE_CONTEXT_MENU; break;
            case 24: sysType = PointerIcon.TYPE_HELP; break;
            case 25: sysType = PointerIcon.TYPE_CELL; break;
            case 26: sysType = PointerIcon.TYPE_VERTICAL_TEXT; break;
            case 27: sysType = PointerIcon.TYPE_ALIAS; break;
            case 28: sysType = PointerIcon.TYPE_COPY; break;
            case 29: sysType = PointerIcon.TYPE_NO_DROP; break;
            case 32: sysType = PointerIcon.TYPE_ALL_SCROLL; break;
            case 33: sysType = PointerIcon.TYPE_ZOOM_IN; break;
            case 34: sysType = PointerIcon.TYPE_ZOOM_OUT; break;
            case 35: sysType = PointerIcon.TYPE_NULL; break;
            default: sysType = PointerIcon.TYPE_ARROW; break;
        }
        final int finalType = sysType;
        runOnUiThread(() -> {
            if (mSurface != null) {
                mSurface.setPointerIcon(PointerIcon.getSystemIcon(this, finalType));
            }
        });
    }

    public void setPreferredRefreshRate(final float hz) {
        runOnUiThread(() -> {
            if (Build.VERSION.SDK_INT >= 30 && mSurface != null) {
                Surface s = mSurface.getHolder().getSurface();
                if (s != null && s.isValid()) {
                    float target = hz > 0f ? hz : 0f;
                    int compat = hz > 0f
                            ? Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE
                            : Surface.FRAME_RATE_COMPATIBILITY_DEFAULT;
                    s.setFrameRate(target, compat);
                }
            }
            if (Build.VERSION.SDK_INT >= 23 && getWindow() != null) {
                android.view.WindowManager.LayoutParams lp = getWindow().getAttributes();
                int chosenId = 0;
                if (hz > 0f) {
                    android.view.Display disp = Build.VERSION.SDK_INT >= 30
                            ? getDisplay()
                            : getWindowManager().getDefaultDisplay();
                    if (disp != null) {
                        android.view.Display.Mode cur = disp.getMode();
                        float bestDiff = Float.MAX_VALUE;
                        for (android.view.Display.Mode mode : disp.getSupportedModes()) {
                            if (cur != null && (mode.getPhysicalWidth() != cur.getPhysicalWidth()
                                    || mode.getPhysicalHeight() != cur.getPhysicalHeight())) {
                                continue;
                            }
                            float diff = Math.abs(mode.getRefreshRate() - hz);
                            if (diff < bestDiff) {
                                bestDiff = diff;
                                chosenId = mode.getModeId();
                            }
                        }
                    }
                }
                if (lp.preferredDisplayModeId != chosenId) {
                    lp.preferredDisplayModeId = chosenId;
                    getWindow().setAttributes(lp);
                }
            }
        });
    }

    public void setBackIntercept(final boolean intercept) {
        runOnUiThread(() -> {
            if (intercept == backIntercepted) return;
            backIntercepted = intercept;
            if (Build.VERSION.SDK_INT >= 33) {
                OnBackInvokedDispatcher dispatcher = getOnBackInvokedDispatcher();
                if (intercept) {
                    if (backCallback == null) {
                        backCallback = (OnBackInvokedCallback) () -> {
                            nativeOnBackPressed();
                            scheduleFrame();
                        };
                    }
                    dispatcher.registerOnBackInvokedCallback(
                        OnBackInvokedDispatcher.PRIORITY_DEFAULT, (OnBackInvokedCallback) backCallback);
                } else if (backCallback != null) {
                    dispatcher.unregisterOnBackInvokedCallback((OnBackInvokedCallback) backCallback);
                }
            }
        });
    }

    public boolean performHaptic(final int kind) {
        final View target = mSurface != null ? mSurface : mLayout;
        if (target == null) return false;
        int flag = HapticFeedbackConstants.KEYBOARD_TAP;
        switch (kind) {
            case 0: flag = HapticFeedbackConstants.KEYBOARD_TAP; break;
            case 1: flag = HapticFeedbackConstants.LONG_PRESS; break;
            case 2:
                flag = Build.VERSION.SDK_INT >= 27
                    ? HapticFeedbackConstants.TEXT_HANDLE_MOVE
                    : HapticFeedbackConstants.CLOCK_TICK;
                break;
            case 3: flag = HapticFeedbackConstants.CLOCK_TICK; break;
            case 4:
                flag = Build.VERSION.SDK_INT >= 30
                    ? HapticFeedbackConstants.CONFIRM
                    : HapticFeedbackConstants.KEYBOARD_TAP;
                break;
            case 5:
                flag = Build.VERSION.SDK_INT >= 30
                    ? HapticFeedbackConstants.REJECT
                    : HapticFeedbackConstants.LONG_PRESS;
                break;
        }
        final int hapticFlag = flag;
        runOnUiThread(() -> target.performHapticFeedback(hapticFlag));
        return true;
    }

    public void showAlertAsync(
            final long handle, final String title, final String message,
            final int severity, final String[] buttons, final int defaultBtn, final int cancelBtn) {
        runOnUiThread(() -> {
            AlertDialog.Builder builder = new AlertDialog.Builder(SatiActivity.this);
            if (title != null && !title.isEmpty()) builder.setTitle(title);
            if (message != null && !message.isEmpty()) builder.setMessage(message);
            String[] labels = (buttons != null && buttons.length > 0) ? buttons : new String[]{"OK"};
            builder.setPositiveButton(labels[0], (d, w) -> { nativeOnAlertResult(handle, 0); scheduleFrame(); });
            if (labels.length > 1) {
                builder.setNegativeButton(labels[1], (d, w) -> { nativeOnAlertResult(handle, 1); scheduleFrame(); });
            }
            if (labels.length > 2) {
                builder.setNeutralButton(labels[2], (d, w) -> { nativeOnAlertResult(handle, 2); scheduleFrame(); });
            }
            builder.setOnCancelListener(d -> { nativeOnAlertResult(handle, cancelBtn >= 0 ? cancelBtn : -1); scheduleFrame(); });
            builder.show();
        });
    }

    public void showPopupMenuAsync(
            final long handle, final int xPx, final int yPx, final String[] labels, final boolean[] enabled) {
        runOnUiThread(() -> {
            if (mLayout == null || labels == null || labels.length == 0) {
                nativeOnPopupMenuResult(handle, -1);
                scheduleFrame();
                return;
            }
            View anchor = new View(SatiActivity.this);
            anchor.setX(xPx);
            anchor.setY(yPx);
            mLayout.addView(anchor, new ViewGroup.LayoutParams(1, 1));
            PopupMenu popup = new PopupMenu(SatiActivity.this, anchor);
            for (int i = 0; i < labels.length; i++) {
                android.view.MenuItem item = popup.getMenu().add(0, i, i, labels[i]);
                if (enabled != null && i < enabled.length) {
                    item.setEnabled(enabled[i]);
                }
            }
            popup.setOnMenuItemClickListener(item -> {
                nativeOnPopupMenuResult(handle, item.getItemId());
                scheduleFrame();
                return true;
            });
            popup.setOnDismissListener(p -> {
                mLayout.removeView(anchor);
                nativeWakeFrame();
                scheduleFrame();
            });
            popup.show();
        });
    }

    private synchronized Typeface resolveTypeface(String fontPath) {
        if (fontPath == null || fontPath.isEmpty()) return Typeface.DEFAULT;
        Typeface cached = typefaceCache.get(fontPath);
        if (cached != null) return cached;
        Typeface loaded = Typeface.DEFAULT;
        try {
            File f = new File(fontPath);
            if (f.isFile()) loaded = Typeface.createFromFile(f);
        } catch (Exception ignored) {
            loaded = Typeface.DEFAULT;
        }
        typefaceCache.put(fontPath, loaded);
        return loaded;
    }

    private synchronized Paint buildTextPaint(String fontPath, float pixelSize, int styleFlags) {
        String key = (fontPath == null ? "" : fontPath) + "|" + Math.round(pixelSize * 4f) + "|" + styleFlags;
        Paint cached = paintCache.get(key);
        if (cached != null) return cached;
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
        paint.setTypeface(resolveTypeface(fontPath));
        paint.setTextSize(pixelSize);
        if ((styleFlags & 1) != 0) paint.setFakeBoldText(true);
        if ((styleFlags & 2) != 0) paint.setTextSkewX(-0.25f);
        paint.setColor(Color.WHITE);
        paintCache.put(key, paint);
        return paint;
    }

    public byte[] measureAndShapeText(String fontPath, float pixelSize, byte[] utf8Text, boolean rightToLeft) {
        Paint paint = buildTextPaint(fontPath, pixelSize, 0);
        Paint.FontMetrics fm = paint.getFontMetrics();
        float ascentPx = -fm.ascent;
        float heightPx = Math.max(1f, fm.descent - fm.ascent);

        if (utf8Text == null || utf8Text.length == 0) {
            ByteBuffer empty = ByteBuffer.allocate(12).order(ByteOrder.LITTLE_ENDIAN);
            empty.putFloat(ascentPx);
            empty.putFloat(heightPx);
            empty.putInt(0);
            return empty.array();
        }

        String text = new String(utf8Text, StandardCharsets.UTF_8);
        int len = text.length();
        char[] chars = text.toCharArray();
        float[] advances = new float[len];
        paint.getTextRunAdvances(chars, 0, len, 0, len, rightToLeft, advances, 0);

        int cpCount = text.codePointCount(0, len);
        ByteBuffer out = ByteBuffer.allocate(12 + cpCount * 36).order(ByteOrder.LITTLE_ENDIAN);
        out.putFloat(ascentPx);
        out.putFloat(heightPx);
        out.putInt(cpCount);

        Rect bounds = new Rect();
        int byteOffset = 0;
        int charIndex = 0;
        while (charIndex < len) {
            int cp = Character.codePointAt(chars, charIndex);
            int charLen = Character.charCount(cp);
            int byteLen = cp <= 0x7F ? 1 : (cp <= 0x7FF ? 2 : (cp <= 0xFFFF ? 3 : 4));
            float adv = advances[charIndex];
            if (charLen == 2 && charIndex + 1 < len) adv += advances[charIndex + 1];

            paint.getTextBounds(chars, charIndex, charLen, bounds);
            int gw = bounds.width();
            int gh = bounds.height();
            float left = bounds.left;
            float top = bounds.top;
            if (gw > 0 && gh > 0) {
                left -= 1f;
                top -= 1f;
                gw += 2;
                gh += 2;
            }
            out.putInt(cp);
            out.putInt(byteOffset);
            out.putInt(byteOffset + byteLen);
            out.putFloat(adv);
            out.putFloat(left);
            out.putFloat(top);
            out.putFloat((float) gw);
            out.putFloat((float) gh);
            out.putFloat(0f);

            byteOffset += byteLen;
            charIndex += charLen;
        }
        return out.array();
    }

    public byte[] rasterizeGlyph(String fontPath, float pixelSize, int codepoint, int styleFlags) {
        if (pixelSize <= 0f || codepoint <= 0) return null;
        char[] chars = Character.toChars(codepoint);
        Paint paint = buildTextPaint(fontPath, pixelSize, styleFlags);
        Rect bounds = new Rect();
        paint.getTextBounds(chars, 0, chars.length, bounds);
        int bw = bounds.width();
        int bh = bounds.height();
        if (bw <= 0 || bh <= 0) return null;

        int w = Math.min(bw + 2, 512);
        int h = Math.min(bh + 2, 512);
        Bitmap bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ALPHA_8);
        bmp.eraseColor(Color.TRANSPARENT);
        Canvas canvas = new Canvas(bmp);
        canvas.drawText(chars, 0, chars.length, 1f - bounds.left, 1f - bounds.top, paint);

        ByteBuffer alphaBuf = ByteBuffer.allocate(w * h);
        bmp.copyPixelsToBuffer(alphaBuf);
        bmp.recycle();

        ByteBuffer out = ByteBuffer.allocate(12 + w * h).order(ByteOrder.LITTLE_ENDIAN);
        out.putInt(w);
        out.putInt(h);
        out.putInt(0);
        out.put(alphaBuf.array());
        return out.array();
    }

    public byte[] rasterizeSystemEmoji(byte[] utf8Bytes, int pixelSize) {
        if (utf8Bytes == null || utf8Bytes.length == 0 || pixelSize <= 0) {
            return null;
        }
        int size = Math.min(pixelSize, 512);
        String text = new String(utf8Bytes, StandardCharsets.UTF_8);
        if (text.isEmpty()) {
            return null;
        }
        Bitmap bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
        bmp.eraseColor(Color.TRANSPARENT);
        Canvas canvas = new Canvas(bmp);
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        paint.setColor(Color.WHITE);
        paint.setTextAlign(Paint.Align.CENTER);
        float textSize = size * 0.85f;
        paint.setTextSize(textSize);
        float measured = paint.measureText(text);
        if (measured > size * 0.96f && measured > 0f) {
            textSize *= (size * 0.96f) / measured;
            paint.setTextSize(textSize);
        }
        Paint.FontMetrics fm = paint.getFontMetrics();
        float baseline = (size - fm.ascent - fm.descent) * 0.5f;
        canvas.drawText(text, size * 0.5f, baseline, paint);

        int count = size * size;
        int[] pixels = new int[count];
        bmp.getPixels(pixels, 0, size, 0, 0, size, size);
        bmp.recycle();

        byte[] rgba = new byte[count * 4];
        for (int i = 0; i < count; i++) {
            int argb = pixels[i];
            int o = i * 4;
            rgba[o]     = (byte) ((argb >>> 16) & 0xFF);
            rgba[o + 1] = (byte) ((argb >>> 8) & 0xFF);
            rgba[o + 2] = (byte) (argb & 0xFF);
            rgba[o + 3] = (byte) ((argb >>> 24) & 0xFF);
        }
        return rgba;
    }

    private final class SatiSurfaceView extends SurfaceView implements SurfaceHolder.Callback2 {
        private SurfaceControl renderControl;
        private Surface renderSurface;

        SatiSurfaceView(SatiActivity activity) {
            super(activity);
            setFocusable(true);
            setFocusableInTouchMode(true);
            SurfaceHolder holder = getHolder();
            holder.setFormat(PixelFormat.RGBA_8888);
            holder.addCallback(this);
        }

        @Override
        public void surfaceCreated(SurfaceHolder holder) {
            Rect frame = holder.getSurfaceFrame();
            int w = frame != null && frame.width() > 0 ? frame.width() : Math.max(1, getWidth());
            int h = frame != null && frame.height() > 0 ? frame.height() : Math.max(1, getHeight());
            // Render directly to SurfaceView's own Surface so Android's native Magnifier
            // (PixelCopy on SurfaceView) captures the live Vulkan framebuffer.
            nativeOnSurfaceCreated(holder.getSurface(), w, h, currentDensity());
            if (!nativeInitialized) {
                nativeInitialized = nativeInit();
            }
            scheduleFrame();
        }

        @Override
        public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {
            if (renderControl != null && width > 0 && height > 0) {
                try (SurfaceControl.Transaction tx = new SurfaceControl.Transaction()) {
                    tx.setBufferSize(renderControl, width, height).apply();
                }
            }
            if (width > 0 && height > 0) {
                nativeOnSurfaceChanged(width, height, currentDensity());
                scheduleFrame();
            }
        }

        @Override
        public void surfaceRedrawNeeded(SurfaceHolder holder) {}

        @Override
        public void surfaceRedrawNeededAsync(SurfaceHolder holder, Runnable drawingFinished) {
            drawingFinished.run();
        }

        @Override
        public void surfaceDestroyed(SurfaceHolder holder) {
            Surface surf = renderSurface;
            SurfaceControl ctrl = renderControl;
            renderSurface = null;
            renderControl = null;
            try {
                if (ctrl != null) {
                    try (SurfaceControl.Transaction tx = new SurfaceControl.Transaction()) {
                        tx.reparent(ctrl, null).apply();
                    }
                }
            } finally {
                nativeOnSurfaceDestroyed();
                if (surf != null) surf.release();
                if (ctrl != null) ctrl.release();
            }
        }

        @Override
        public boolean onTouchEvent(MotionEvent event) {
            if (event == null) return false;
            long tsNs = event.getEventTime() * 1_000_000L;
            int toolType = event.getToolType(0);
            boolean isStylus = (toolType == MotionEvent.TOOL_TYPE_STYLUS || toolType == MotionEvent.TOOL_TYPE_ERASER);
            if (toolType == MotionEvent.TOOL_TYPE_MOUSE || isStylus) {
                int pkind = isStylus ? 2 : 0;
                int masked = event.getActionMasked();
                int btn = event.getActionButton() != 0 ? event.getActionButton() : MotionEvent.BUTTON_PRIMARY;
                if (masked == MotionEvent.ACTION_DOWN) {
                    nativeOnMouseEvent(MOUSE_PRESS, event.getX(), event.getY(), btn, event.getButtonState(), event.getMetaState(), 0f, 0f, tsNs, pkind);
                } else if (masked == MotionEvent.ACTION_UP) {
                    nativeOnMouseEvent(MOUSE_RELEASE, event.getX(), event.getY(), btn, event.getButtonState(), event.getMetaState(), 0f, 0f, tsNs, pkind);
                } else if (masked == MotionEvent.ACTION_MOVE) {
                    nativeOnMouseEvent(MOUSE_MOVE, event.getX(), event.getY(), 0, event.getButtonState(), event.getMetaState(), 0f, 0f, tsNs, pkind);
                }
                scheduleFrame();
                return true;
            }
            int masked = event.getActionMasked();
            switch (masked) {
                case MotionEvent.ACTION_DOWN:
                case MotionEvent.ACTION_POINTER_DOWN: {
                    if (masked == MotionEvent.ACTION_DOWN) {
                        requestUnbufferedDispatch(event);
                    }
                    int idx = event.getActionIndex();
                    nativeOnTouchEvent(event.getPointerId(idx), TOUCH_DOWN, event.getX(idx), event.getY(idx), tsNs);
                    scheduleFrame();
                    return true;
                }
                case MotionEvent.ACTION_MOVE: {
                    int count = event.getPointerCount();
                    for (int i = 0; i < count; i++) {
                        nativeOnTouchEvent(event.getPointerId(i), TOUCH_MOVE, event.getX(i), event.getY(i), tsNs);
                    }
                    scheduleFrame();
                    return true;
                }
                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_POINTER_UP: {
                    int idx = event.getActionIndex();
                    nativeOnTouchEvent(event.getPointerId(idx), TOUCH_UP, event.getX(idx), event.getY(idx), tsNs);
                    scheduleFrame();
                    return true;
                }
                case MotionEvent.ACTION_CANCEL: {
                    int count = event.getPointerCount();
                    for (int i = 0; i < count; i++) {
                        nativeOnTouchEvent(event.getPointerId(i), TOUCH_CANCEL, event.getX(i), event.getY(i), tsNs);
                    }
                    scheduleFrame();
                    return true;
                }
            }
            return super.onTouchEvent(event);
        }

        @Override
        public boolean onGenericMotionEvent(MotionEvent event) {
            if (event == null || (event.getSource() & InputDevice.SOURCE_CLASS_POINTER) == 0) {
                return super.onGenericMotionEvent(event);
            }
            long tsNs = event.getEventTime() * 1_000_000L;
            int toolType = event.getToolType(0);
            int pkind = (toolType == MotionEvent.TOOL_TYPE_STYLUS || toolType == MotionEvent.TOOL_TYPE_ERASER) ? 2 : 0;
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_HOVER_ENTER:
                    nativeOnMouseEvent(MOUSE_ENTER, event.getX(), event.getY(), 0, event.getButtonState(), event.getMetaState(), 0f, 0f, tsNs, pkind);
                    scheduleFrame();
                    return true;
                case MotionEvent.ACTION_HOVER_MOVE:
                    nativeOnMouseEvent(MOUSE_MOVE, event.getX(), event.getY(), 0, event.getButtonState(), event.getMetaState(), 0f, 0f, tsNs, pkind);
                    scheduleFrame();
                    return true;
                case MotionEvent.ACTION_HOVER_EXIT:
                    nativeOnMouseEvent(MOUSE_LEAVE, event.getX(), event.getY(), 0, event.getButtonState(), event.getMetaState(), 0f, 0f, tsNs, pkind);
                    scheduleFrame();
                    return true;
                case MotionEvent.ACTION_SCROLL:
                    nativeOnMouseEvent(MOUSE_SCROLL, event.getX(), event.getY(), 0, event.getButtonState(), event.getMetaState(),
                            event.getAxisValue(MotionEvent.AXIS_HSCROLL), event.getAxisValue(MotionEvent.AXIS_VSCROLL), tsNs, pkind);
                    scheduleFrame();
                    return true;
            }
            return super.onGenericMotionEvent(event);
        }
    }
}
