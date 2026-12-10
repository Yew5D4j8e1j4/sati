package org.sati;

import android.animation.ValueAnimator;
import android.app.AlertDialog;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Insets;
import android.graphics.Paint;
import android.os.Build;
import android.os.Bundle;
import android.view.HapticFeedbackConstants;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowInsetsAnimation;
import android.widget.PopupMenu;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.res.Configuration;
import android.text.Html;
import android.text.Spanned;
import android.text.SpannableStringBuilder;
import android.text.style.StrikethroughSpan;
import android.text.style.StyleSpan;
import android.text.style.UnderlineSpan;
import android.graphics.Typeface;
import android.util.DisplayMetrics;
import android.util.TypedValue;
import org.json.JSONArray;
import org.json.JSONObject;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;
import java.nio.charset.StandardCharsets;
import java.util.List;
import org.libsdl.app.SDLActivity;

public class SatiActivity extends SDLActivity {
    private static final String RICH_TEXT_PAYLOAD_EXTRA = "org.satiphoenix.extra.RICH_TEXT_PAYLOAD";
    private SatiTextBridge textBridge;
    private SatiSelectionOverlay selectionOverlay;
    private SatiAccessibilityView accessibilityView;
    private Object backCallback;
    private boolean backIntercepted;

    public static native void nativeOnInsetsChanged(int left, int top, int right, int bottom, int imeBottomPx);
    public static native void nativeOnAlertResult(long handle, int buttonIndex);
    public static native void nativeOnPopupMenuResult(long handle, int index);
    public static native void nativeWakeFrame();
    public static native void nativeOnTextPreferencesChanged();
    public static native boolean nativeOnAccessibilityAction(long targetId, int action, int a, int b, byte[] text);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (mLayout != null) {
            textBridge = new SatiTextBridge(this);
            selectionOverlay = new SatiSelectionOverlay(this, textBridge, mSurface);
            textBridge.setSelectionOverlay(selectionOverlay);
            accessibilityView = new SatiAccessibilityView(this);
            if (mSurface != null) mSurface.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            textBridge.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            selectionOverlay.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            mLayout.addView(textBridge, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            mLayout.addView(selectionOverlay, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            mLayout.addView(accessibilityView, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            mLayout.setOnHierarchyChangeListener(new ViewGroup.OnHierarchyChangeListener() {
                @Override
                public void onChildViewAdded(View parent, View child) {
                    if (child != null && child == mTextEdit) {
                        child.setFocusable(false);
                        child.setFocusableInTouchMode(false);
                        child.setVisibility(View.GONE);
                        if (textBridge != null && textBridge.onCheckIsTextEditor()) {
                            textBridge.post(() -> textBridge.ensureImeFocus());
                        }
                    }
                }
                @Override
                public void onChildViewRemoved(View parent, View child) {}
            });
            mLayout.getViewTreeObserver().addOnGlobalFocusChangeListener((oldFocus, newFocus) -> {
                if (textBridge != null && textBridge.onCheckIsTextEditor() && newFocus != textBridge) {
                    if (mTextEdit != null) {
                        mTextEdit.setFocusable(false);
                        mTextEdit.setFocusableInTouchMode(false);
                        mTextEdit.setVisibility(View.GONE);
                    }
                    textBridge.post(() -> textBridge.ensureImeFocus());
                }
            });
            installInsetsListener(mLayout);
        }
    }

    @Override
    public void onConfigurationChanged(Configuration configuration) {
        super.onConfigurationChanged(configuration);
        if (mLayout != null) nativeOnTextPreferencesChanged();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (mLayout != null) nativeOnTextPreferencesChanged();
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
            if (mTextEdit != null) {
                mTextEdit.setVisibility(View.GONE);
            }
            if (textBridge != null) {
                textBridge.onSnapshotUpdated(revision, active, imeShowSeq);
            }
        });
    }

    public boolean setRichClipboardPayload(final byte[] payloadUtf8) {
        final String payload = new String(payloadUtf8 == null ? new byte[0] : payloadUtf8, StandardCharsets.UTF_8);
        FutureTask<Boolean> task = new FutureTask<>(() -> {
            ClipboardManager clipboard = (ClipboardManager)getSystemService(CLIPBOARD_SERVICE);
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
            ClipboardManager clipboard = (ClipboardManager)getSystemService(CLIPBOARD_SERVICE);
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
                byte[] payload = serializeRichClipboardPayload(text, (Spanned)plain);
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
                int style = ((StyleSpan)span).getStyle();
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
    protected void onActivityResult(int requestCode, int resultCode, android.content.Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (textBridge != null) textBridge.onProcessTextResult(requestCode, resultCode, data);
    }

    public void setBackIntercept(final boolean intercept) {
        runOnUiThread(() -> {
            if (Build.VERSION.SDK_INT >= 33) {
                if (intercept == backIntercepted) return;
                backIntercepted = intercept;
                OnBackInvokedDispatcher dispatcher = getOnBackInvokedDispatcher();
                if (intercept) {
                    if (backCallback == null) {
                        backCallback = (OnBackInvokedCallback) () -> {
                            SDLActivity.onNativeKeyDown(KeyEvent.KEYCODE_BACK);
                            SDLActivity.onNativeKeyUp(KeyEvent.KEYCODE_BACK);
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
        final View target = mSurface != null ? mSurface : (mLayout != null ? mLayout : null);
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
            builder.setPositiveButton(labels[0], (d, w) -> nativeOnAlertResult(handle, 0));
            if (labels.length > 1) {
                builder.setNegativeButton(labels[1], (d, w) -> nativeOnAlertResult(handle, 1));
            }
            if (labels.length > 2) {
                builder.setNeutralButton(labels[2], (d, w) -> nativeOnAlertResult(handle, 2));
            }
            builder.setOnCancelListener(d -> nativeOnAlertResult(handle, cancelBtn >= 0 ? cancelBtn : -1));
            builder.show();
        });
    }

    public void showPopupMenuAsync(
            final long handle, final int xPx, final int yPx, final String[] labels, final boolean[] enabled) {
        runOnUiThread(() -> {
            if (mLayout == null || labels == null || labels.length == 0) {
                nativeOnPopupMenuResult(handle, -1);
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
                return true;
            });
            popup.setOnDismissListener(p -> {
                mLayout.removeView(anchor);
                nativeWakeFrame();
            });
            popup.show();
        });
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
            rgba[o]     = (byte)((argb >>> 16) & 0xFF);
            rgba[o + 1] = (byte)((argb >>> 8) & 0xFF);
            rgba[o + 2] = (byte)(argb & 0xFF);
            rgba[o + 3] = (byte)((argb >>> 24) & 0xFF);
        }
        return rgba;
    }
}
