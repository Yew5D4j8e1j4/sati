package org.sati;

import android.content.Context;
import android.content.res.TypedArray;
import android.graphics.Canvas;
import android.graphics.Rect;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.Magnifier;

public class SatiSelectionOverlay extends View {
    private static final int HANDLE_NONE = -1;
    private static final int HANDLE_CARET = 0;
    private static final int HANDLE_START = 1;
    private static final int HANDLE_END = 2;

    public static native void nativeTextHandleDrag(long owner, int which, float xPx, float yPx, boolean done);

    private final SatiTextBridge bridge;
    private final View surfaceView;
    private final Drawable leftHandle;
    private final Drawable rightHandle;
    private final Drawable centerHandle;
    private final Rect startHit = new Rect();
    private final Rect endHit = new Rect();
    private final Rect caretHit = new Rect();
    private SatiTextBridge.TextSnapshot snapshot = new SatiTextBridge.TextSnapshot();
    private int activeHandle = HANDLE_NONE;
    private float dragOffsetY;
    private float downRawX;
    private float downRawY;
    private boolean movedPastSlop;
    private float lastRawX;
    private float lastRawY;
    private Magnifier magnifier;
    private int lastSelStart = -1;
    private int lastSelEnd = -1;

    public SatiSelectionOverlay(Context context, SatiTextBridge bridge, View surfaceView) {
        super(context);
        this.bridge = bridge;
        this.surfaceView = surfaceView;
        TypedArray a = context.obtainStyledAttributes(new int[]{
            android.R.attr.textSelectHandleLeft,
            android.R.attr.textSelectHandleRight,
            android.R.attr.textSelectHandle,
        });
        leftHandle = a.getDrawable(0);
        rightHandle = a.getDrawable(1);
        centerHandle = a.getDrawable(2);
        a.recycle();
    }

    void updateSnapshot(SatiTextBridge.TextSnapshot snap) {
        this.snapshot = snap != null ? snap : new SatiTextBridge.TextSnapshot();
        if (activeHandle != HANDLE_NONE &&
                (this.snapshot.selStartU16 != lastSelStart || this.snapshot.selEndU16 != lastSelEnd)) {
            int flag = Build.VERSION.SDK_INT >= 27
                ? HapticFeedbackConstants.TEXT_HANDLE_MOVE
                : HapticFeedbackConstants.CLOCK_TICK;
            performHapticFeedback(flag);
        }
        lastSelStart = this.snapshot.selStartU16;
        lastSelEnd = this.snapshot.selEndU16;
        invalidate();
        if (activeHandle != HANDLE_NONE && this.snapshot.active && this.snapshot.showHandles) {
            showMagnifier(clampDragX(lastRawX), magnifierY(clampDragY(lastRawY)));
        } else if (this.snapshot.active && this.snapshot.longPressDragging) {
            float cx = clampDragX(this.snapshot.caretRectPx[0]);
            float cy = this.snapshot.caretRectPx[1] + this.snapshot.caretRectPx[3] * 0.5f;
            lastRawX = cx;
            showMagnifier(cx, cy);
        } else if (activeHandle == HANDLE_NONE) {
            dismissMagnifier();
        }
    }

    private void layoutHandleRect(Drawable d, float[] anchorPx, Rect out, int align) {
        if (d == null) {
            out.setEmpty();
            return;
        }
        int w = Math.max(d.getIntrinsicWidth(), 48);
        int h = Math.max(d.getIntrinsicHeight(), 48);
        int top = Math.round(anchorPx[1] + anchorPx[3]);
        int cx = Math.round(anchorPx[0]);
        int left;
        if (align < 0) left = cx - (w * 3) / 4;
        else if (align > 0) left = cx - w / 4;
        else left = cx - w / 2;
        out.set(left, top, left + w, top + h);
    }

    private boolean anchorVisibleInField(float[] anchorPx) {
        float fw = snapshot.fieldBoundsPx[2];
        float fh = snapshot.fieldBoundsPx[3];
        if (fw <= 0f || fh <= 0f) return true;
        float fx0 = snapshot.fieldBoundsPx[0];
        float fy0 = snapshot.fieldBoundsPx[1];
        float fx1 = fx0 + fw;
        float fy1 = fy0 + fh;
        float ax = anchorPx[0];
        float ay = anchorPx[1] + anchorPx[3] * 0.5f;
        return ax >= fx0 - 2f && ax <= fx1 + 2f && ay >= fy0 - 2f && ay <= fy1 + 2f;
    }

    private float[] coerceAnchorToField(float[] anchorPx) {
        float fw = snapshot.fieldBoundsPx[2];
        float fh = snapshot.fieldBoundsPx[3];
        if (fw <= 0f || fh <= 0f) return anchorPx;
        float fx0 = snapshot.fieldBoundsPx[0];
        float fy0 = snapshot.fieldBoundsPx[1];
        return new float[]{
            clampf(anchorPx[0], fx0, fx0 + fw),
            clampf(anchorPx[1], fy0, fy0 + fh),
            anchorPx[2],
            anchorPx[3],
        };
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        if (!snapshot.active || !snapshot.showHandles) {
            startHit.setEmpty();
            endHit.setEmpty();
            caretHit.setEmpty();
            return;
        }
        if (snapshot.selStartU16 == snapshot.selEndU16) {
            startHit.setEmpty();
            endHit.setEmpty();
            if (activeHandle != HANDLE_CARET && !anchorVisibleInField(snapshot.caretRectPx)) {
                caretHit.setEmpty();
                return;
            }
            float[] anchor = activeHandle == HANDLE_CARET ? coerceAnchorToField(snapshot.caretRectPx) : snapshot.caretRectPx;
            layoutHandleRect(centerHandle, anchor, caretHit, 0);
            if (centerHandle != null) {
                centerHandle.setBounds(caretHit);
                centerHandle.draw(canvas);
            }
        } else {
            caretHit.setEmpty();
            boolean reversed = snapshot.selStartU16 > snapshot.selEndU16;
            Drawable startDrawable = reversed ? rightHandle : leftHandle;
            Drawable endDrawable = reversed ? leftHandle : rightHandle;
            if (activeHandle == HANDLE_START || anchorVisibleInField(snapshot.selStartHandlePx)) {
                float[] startAnchor = activeHandle == HANDLE_START ? coerceAnchorToField(snapshot.selStartHandlePx) : snapshot.selStartHandlePx;
                layoutHandleRect(startDrawable, startAnchor, startHit, reversed ? 1 : -1);
                if (startDrawable != null) {
                    startDrawable.setBounds(startHit);
                    startDrawable.draw(canvas);
                }
            } else {
                startHit.setEmpty();
            }
            if (activeHandle == HANDLE_END || anchorVisibleInField(snapshot.selEndHandlePx)) {
                float[] endAnchor = activeHandle == HANDLE_END ? coerceAnchorToField(snapshot.selEndHandlePx) : snapshot.selEndHandlePx;
                layoutHandleRect(endDrawable, endAnchor, endHit, reversed ? -1 : 1);
                if (endDrawable != null) {
                    endDrawable.setBounds(endHit);
                    endDrawable.draw(canvas);
                }
            } else {
                endHit.setEmpty();
            }
        }
    }

    private static float clampf(float v, float lo, float hi) {
        return hi < lo ? lo : Math.max(lo, Math.min(hi, v));
    }

    private float[] activeAnchorRect() {
        switch (activeHandle) {
            case HANDLE_START: return snapshot.selStartHandlePx;
            case HANDLE_END: return snapshot.selEndHandlePx;
            default: return snapshot.caretRectPx;
        }
    }

    private float clampDragX(float rawX) {
        float fx0 = snapshot.fieldBoundsPx[0];
        float fw = snapshot.fieldBoundsPx[2];
        if (fw <= 0f) return rawX;
        return clampf(rawX, fx0, fx0 + fw);
    }

    private float clampDragY(float rawY) {
        float fy0 = snapshot.fieldBoundsPx[1];
        float fh = snapshot.fieldBoundsPx[3];
        float[] anchor = activeAnchorRect();
        float anchorCenterY = anchor[1] + anchor[3] * 0.5f;
        if (fh <= 0f) return anchorCenterY;
        if (!snapshot.multiline) {
            return clampf(anchorCenterY, fy0, fy0 + fh);
        }
        float lineHalf = Math.max(anchor[3] * 0.5f, 4f);
        return clampf(rawY - dragOffsetY, fy0 + lineHalf, Math.max(fy0 + lineHalf, fy0 + fh - lineHalf));
    }

    private float magnifierY(float clampedDragY) {
        float fy0 = snapshot.fieldBoundsPx[1];
        float fh = snapshot.fieldBoundsPx[3];
        float[] anchor = activeAnchorRect();
        float anchorCenterY = anchor[1] + anchor[3] * 0.5f;
        if (fh <= 0f) return anchorCenterY;
        if (!snapshot.multiline) {
            return clampf(anchorCenterY, fy0, fy0 + fh);
        }
        return clampf(anchorCenterY > 0 ? anchorCenterY : clampedDragY, fy0, fy0 + fh);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        if (!snapshot.active || !snapshot.showHandles) return false;
        int x = Math.round(event.getX());
        int y = Math.round(event.getY());
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN: {
                if (caretHit.contains(x, y)) activeHandle = HANDLE_CARET;
                else if (startHit.contains(x, y)) activeHandle = HANDLE_START;
                else if (endHit.contains(x, y)) activeHandle = HANDLE_END;
                else return false;
                float[] anchor = activeAnchorRect();
                float anchorCenterY = anchor[1] + anchor[3] * 0.5f;
                dragOffsetY = event.getY() - anchorCenterY;
                downRawX = event.getX();
                downRawY = event.getY();
                movedPastSlop = false;
                lastRawX = downRawX;
                lastRawY = downRawY;
                bridge.hideActionModeTemporarily(true);
                showMagnifier(clampDragX(lastRawX), magnifierY(clampDragY(lastRawY)));
                return true;
            }
            case MotionEvent.ACTION_MOVE: {
                if (activeHandle == HANDLE_NONE) return false;
                lastRawX = event.getX();
                lastRawY = event.getY();
                if (!movedPastSlop) {
                    float slop = ViewConfiguration.get(getContext()).getScaledTouchSlop();
                    if (Math.hypot(lastRawX - downRawX, lastRawY - downRawY) > slop) {
                        movedPastSlop = true;
                    }
                }
                float dragY = snapshot.multiline ? (lastRawY - dragOffsetY) : clampDragY(lastRawY);
                nativeTextHandleDrag(snapshot.owner, activeHandle, lastRawX, dragY, false);
                if (getContext() instanceof SatiActivity) {
                    ((SatiActivity) getContext()).requestChoreographerFrame();
                }
                showMagnifier(clampDragX(lastRawX), magnifierY(clampDragY(lastRawY)));
                return true;
            }
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL: {
                if (activeHandle == HANDLE_NONE) return false;
                int finishedHandle = activeHandle;
                lastRawX = event.getX();
                lastRawY = event.getY();
                float dragY = snapshot.multiline ? (lastRawY - dragOffsetY) : clampDragY(lastRawY);
                nativeTextHandleDrag(snapshot.owner, activeHandle, lastRawX, dragY, true);
                activeHandle = HANDLE_NONE;
                dismissMagnifier();
                bridge.hideActionModeTemporarily(false);
                if (event.getActionMasked() == MotionEvent.ACTION_UP && finishedHandle == HANDLE_CARET && !movedPastSlop) {
                    bridge.toggleCursorActionMode();
                }
                return true;
            }
        }
        return false;
    }

    private void showMagnifier(float overlayX, float overlayY) {
        if (Build.VERSION.SDK_INT < 28) return;
        if (snapshot.text == null || snapshot.text.isEmpty()) {
            dismissMagnifier();
            return;
        }
        View target = surfaceView != null ? surfaceView : this;
        if (magnifier == null) {
            if (Build.VERSION.SDK_INT >= 29) {
                float density = getResources().getDisplayMetrics().density;
                magnifier = new Magnifier.Builder(target)
                    .setDefaultSourceToMagnifierOffset(0, -Math.round(56f * density))
                    .setClippingEnabled(true)
                    .build();
            } else {
                magnifier = new Magnifier(target);
            }
        }
        if (Build.VERSION.SDK_INT >= 29) {
            int magW = magnifier.getWidth();
            if (magW > 0 && Math.abs(lastRawX - overlayX) > magW * 0.5f) {
                dismissMagnifier();
                return;
            }
        }
        int[] selfLoc = new int[2];
        int[] targetLoc = new int[2];
        getLocationInWindow(selfLoc);
        target.getLocationInWindow(targetLoc);
        float tx = overlayX + (selfLoc[0] - targetLoc[0]);
        float ty = overlayY + (selfLoc[1] - targetLoc[1]);
        magnifier.show(clampf(tx, 0f, Math.max(0f, target.getWidth() - 1f)),
                       clampf(ty, 0f, Math.max(0f, target.getHeight() - 1f)));
    }

    private void dismissMagnifier() {
        if (Build.VERSION.SDK_INT >= 28 && magnifier != null) {
            magnifier.dismiss();
            magnifier = null;
        }
    }
}
