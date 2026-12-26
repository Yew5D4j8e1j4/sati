package org.sati;

import android.app.PendingIntent;
import android.app.RemoteAction;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.ActivityNotFoundException;
import android.content.ComponentName;
import android.content.pm.ResolveInfo;
import android.graphics.Matrix;
import android.graphics.Rect;
import android.os.Build;
import android.os.LocaleList;
import android.text.InputType;
import android.view.ActionMode;
import android.view.KeyEvent;
import android.view.Menu;
import android.view.MenuItem;
import android.view.View;
import android.view.textclassifier.TextClassification;
import android.view.textclassifier.TextClassificationManager;
import android.view.textclassifier.TextClassifier;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.CursorAnchorInfo;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;
import android.view.inputmethod.SurroundingText;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

public class SatiTextBridge extends View {
    static final int CMD_COMMIT_TEXT = 0;
    static final int CMD_SET_COMPOSITION = 1;
    static final int CMD_FINISH_COMPOSITION = 2;
    static final int CMD_REPLACE_RANGE_UTF16 = 3;
    static final int CMD_DELETE_SURROUNDING_UTF16 = 4;
    static final int CMD_SET_SELECTION_UTF16 = 5;
    static final int CMD_SET_COMPOSING_REGION_UTF16 = 6;
    static final int CMD_CUT = 8;
    static final int CMD_COPY = 9;
    static final int CMD_PASTE = 10;
    static final int CMD_SELECT_ALL = 11;
    static final int CMD_UNDO = 12;
    static final int CMD_REDO = 13;
    static final int CMD_SUBMIT = 14;
    static final int CMD_DISMISS_EDIT_MENU = 15;
    static final int CMD_KEY_LEFT = 16;
    static final int CMD_KEY_RIGHT = 17;
    static final int CMD_KEY_UP = 18;
    static final int CMD_KEY_DOWN = 19;
    static final int CMD_KEY_HOME = 20;
    static final int CMD_KEY_END = 21;
    static final int CMD_BACKSPACE = 22;
    static final int CMD_DELETE_FORWARD = 23;
    static final int CMD_PASTE_PLAIN = 24;
    private static final String RICH_CLIPBOARD_MIME = "application/x-sati-rich-text+json";

    static final int FLAG_IN_CODEPOINTS = 1 << 0;
    static final int FLAG_HAS_CURSOR_POS = 1 << 1;

    static final class TextSnapshot {
        long revision;
        long ackSeq;
        long owner;
        boolean active;
        boolean editable;
        boolean password;
        boolean multiline;
        boolean autocorrect;
        boolean canCut;
        boolean canCopy;
        boolean canPaste;
        boolean canSelectAll;
        boolean showHandles;
        boolean showEditMenu;
        boolean longPressDragging;
        int inputKind;
        int capitalization;
        int returnKey;
        int selStartU16;
        int selEndU16;
        int compStartU16;
        int compEndU16;
        float[] fieldBoundsPx = new float[4];
        float[] caretRectPx = new float[4];
        float[] selStartHandlePx = new float[4];
        float[] selEndHandlePx = new float[4];
        float[] selUnionRectPx = new float[4];
        String text = "";

        static TextSnapshot decode(byte[] raw) {
            TextSnapshot s = new TextSnapshot();
            if (raw == null || raw.length < 132) return s;
            ByteBuffer bb = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN);
            s.revision = bb.getLong(0);
            s.owner = bb.getLong(8);
            int f1 = bb.get(16) & 0xFF;
            int f2 = bb.get(17) & 0xFF;
            s.active = (f1 & (1 << 0)) != 0;
            s.editable = (f1 & (1 << 1)) != 0;
            s.password = (f1 & (1 << 2)) != 0;
            s.multiline = (f1 & (1 << 3)) != 0;
            s.autocorrect = (f1 & (1 << 4)) != 0;
            s.canCut = (f1 & (1 << 5)) != 0;
            s.canCopy = (f1 & (1 << 6)) != 0;
            s.canPaste = (f1 & (1 << 7)) != 0;
            s.canSelectAll = (f2 & (1 << 0)) != 0;
            s.showHandles = (f2 & (1 << 1)) != 0;
            s.showEditMenu = (f2 & (1 << 2)) != 0;
            s.longPressDragging = (f2 & (1 << 3)) != 0;
            s.inputKind = bb.get(18) & 0xFF;
            s.capitalization = bb.get(19) & 0xFF;
            s.returnKey = bb.get(20) & 0xFF;
            s.selStartU16 = bb.getInt(24);
            s.selEndU16 = bb.getInt(28);
            s.compStartU16 = bb.getInt(32);
            s.compEndU16 = bb.getInt(36);
            bb.position(40);
            for (int i = 0; i < 4; i++) s.fieldBoundsPx[i] = bb.getFloat();
            for (int i = 0; i < 4; i++) s.caretRectPx[i] = bb.getFloat();
            for (int i = 0; i < 4; i++) s.selStartHandlePx[i] = bb.getFloat();
            for (int i = 0; i < 4; i++) s.selEndHandlePx[i] = bb.getFloat();
            for (int i = 0; i < 4; i++) s.selUnionRectPx[i] = bb.getFloat();
            s.ackSeq = bb.getLong(120);
            int textLen = bb.getInt(128);
            if (textLen > 0 && 132 + textLen <= raw.length) {
                s.text = new String(raw, 132, textLen, StandardCharsets.UTF_8);
            }
            return s;
        }
    }

    public static native byte[] nativeGetTextSnapshot();
    public static native void nativePushTextCommand(
        int kind, long owner, long expectedRev, long seq, byte[] textUtf8, int startU16, int endU16, int flags);

    private SatiSelectionOverlay selectionOverlay;
    private TextSnapshot cachedSnapshot = new TextSnapshot();
    private long lastOwner;
    private int lastImeShowSeq;
    private boolean wasEditable;
    private ActionMode floatingActionMode;
    private boolean cursorMonitoring;
    private static final int REQUEST_PROCESS_TEXT = 0x5341;
    private long processOwner;
    private long processRevision;
    private int processStart;
    private int processEnd;
    private final Map<Integer, ComponentName> processTargets = new HashMap<>();
    private final Map<Integer, RemoteAction> smartActions = new HashMap<>();
    private String lastClassifiedText = "";
    private TextClassification lastClassification;
    private long lastSmartSelRevision = -1;
    private final java.util.concurrent.ExecutorService classifierExecutor =
            java.util.concurrent.Executors.newSingleThreadExecutor();

    // Optimistic UI-thread editable mirror (prevents Samsung Keyboard races against SDLThread).
    private final StringBuilder localText = new StringBuilder();
    private int localSelStart;
    private int localSelEnd;
    private int localCompStart = -1;
    private int localCompEnd = -1;
    private long nextSeq = 1;
    private long lastSentSeq = 0;
    private int batchDepth = 0;
    private int lastImmSelStart = -1;
    private int lastImmSelEnd = -1;
    private int lastImmCompStart = -1;
    private int lastImmCompEnd = -1;

    public SatiTextBridge(Context context) {
        super(context);
        setFocusable(true);
        setFocusableInTouchMode(true);
    }

    public void setSelectionOverlay(SatiSelectionOverlay overlay) {
        this.selectionOverlay = overlay;
    }

    void ensureImeFocus() {
        if (cachedSnapshot.active && cachedSnapshot.editable && !hasFocus()) {
            requestFocus();
            InputMethodManager imm = (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
            if (imm != null) {
                imm.restartInput(this);
            }
        }
    }

    TextSnapshot readLatestSnapshot() {
        byte[] raw = nativeGetTextSnapshot();
        if (raw != null) {
            cachedSnapshot = TextSnapshot.decode(raw);
        }
        return cachedSnapshot;
    }

    private void resetLocalMirror() {
        localText.setLength(0);
        localSelStart = 0;
        localSelEnd = 0;
        localCompStart = -1;
        localCompEnd = -1;
        batchDepth = 0;
        lastImmSelStart = -1;
        lastImmSelEnd = -1;
        lastImmCompStart = -1;
        lastImmCompEnd = -1;
    }

    private void syncLocalFromSnapshot(TextSnapshot snap, boolean force) {
        if (!force && snap.owner == lastOwner && snap.ackSeq < lastSentSeq) {
            return;
        }
        localText.setLength(0);
        if (!snap.password && snap.text != null) {
            localText.append(snap.text);
        }
        int len = localText.length();
        localSelStart = clamp(snap.selStartU16, 0, len);
        localSelEnd = clamp(snap.selEndU16, 0, len);
        if (snap.compStartU16 >= 0 && snap.compEndU16 >= snap.compStartU16 && snap.compEndU16 <= len) {
            localCompStart = snap.compStartU16;
            localCompEnd = snap.compEndU16;
        } else {
            localCompStart = -1;
            localCompEnd = -1;
        }
    }

    private static int clamp(int v, int lo, int hi) {
        return Math.max(lo, Math.min(hi, v));
    }

    private long pushCmd(int kind, long owner, String text, int startU16, int endU16, int flags) {
        return pushCmdAtRevision(kind, owner, 0, text, startU16, endU16, flags);
    }

    private long pushCmdAtRevision(int kind, long owner, long revision, String text, int startU16, int endU16, int flags) {
        long seq = nextSeq++;
        lastSentSeq = seq;
        byte[] utf8 = (text != null && !text.isEmpty()) ? text.getBytes(StandardCharsets.UTF_8) : null;
        nativePushTextCommand(kind, owner, revision, seq, utf8, startU16, endU16, flags);
        if (getContext() instanceof SatiActivity) {
            ((SatiActivity) getContext()).requestChoreographerFrame();
        }
        return seq;
    }

    private void requestTextClassificationIfNeeded() {
        if (Build.VERSION.SDK_INT < 28) return;
        TextSnapshot s = cachedSnapshot;
        if (!s.active || s.password || !s.canCopy || s.text == null || s.text.isEmpty()) {
            lastClassifiedText = "";
            lastClassification = null;
            return;
        }
        int start = clamp(Math.min(s.selStartU16, s.selEndU16), 0, s.text.length());
        int end = clamp(Math.max(s.selStartU16, s.selEndU16), start, s.text.length());
        if (start == end || (end - start) > 500) {
            lastClassifiedText = "";
            lastClassification = null;
            return;
        }
        String selected = s.text.substring(start, end);
        if (selected.equals(lastClassifiedText)) return;
        lastClassifiedText = selected;
        lastClassification = null;
        final String fullText = s.text;
        final int fStart = start;
        final int fEnd = end;
        classifierExecutor.execute(() -> {
            try {
                TextClassificationManager tcm = getContext().getSystemService(TextClassificationManager.class);
                if (tcm == null) return;
                TextClassifier tc = tcm.getTextClassifier();
                TextClassification.Request req = new TextClassification.Request.Builder(fullText, fStart, fEnd)
                        .setDefaultLocales(LocaleList.getAdjustedDefault())
                        .build();
                TextClassification result = tc.classifyText(req);
                post(() -> {
                    if (selected.equals(lastClassifiedText)) {
                        lastClassification = result;
                        if (floatingActionMode != null) {
                            floatingActionMode.invalidate();
                        }
                    }
                });
            } catch (Exception ignored) {
            }
        });
    }

    private void addSmartActionItems(Menu menu) {
        smartActions.clear();
        if (Build.VERSION.SDK_INT < 28 || lastClassification == null) return;
        int itemId = 0x5500;
        for (RemoteAction action : lastClassification.getActions()) {
            if (action == null) continue;
            int id = itemId++;
            MenuItem mi = menu.add(0, id, 0, action.getTitle());
            if (action.shouldShowIcon() && action.getIcon() != null) {
                mi.setIcon(action.getIcon().loadDrawable(getContext()));
            }
            mi.setShowAsAction(MenuItem.SHOW_AS_ACTION_IF_ROOM);
            smartActions.put(id, action);
        }
    }

    private void addProcessTextItems(Menu menu) {
        TextSnapshot s = cachedSnapshot;
        processTargets.clear();
        if (!s.active || s.password || !s.canCopy || s.text == null || s.text.isEmpty()) return;
        int start = clamp(Math.min(s.selStartU16, s.selEndU16), 0, s.text.length());
        int end = clamp(Math.max(s.selStartU16, s.selEndU16), start, s.text.length());
        if (start == end) return;
        Intent query = new Intent(Intent.ACTION_PROCESS_TEXT).setType("text/plain");
        int itemId = 0x5400;
        for (ResolveInfo info : getContext().getPackageManager().queryIntentActivities(query, 0)) {
            if (info.activityInfo == null || !info.activityInfo.exported ||
                info.activityInfo.packageName.equals(getContext().getPackageName())) continue;
            String permission = info.activityInfo.permission;
            if (permission != null && !permission.isEmpty() &&
                getContext().checkSelfPermission(permission) != android.content.pm.PackageManager.PERMISSION_GRANTED) continue;
            CharSequence label = info.loadLabel(getContext().getPackageManager());
            int id = itemId++;
            menu.add(1, id, id, label == null ? "Process text" : label);
            processTargets.put(id, new ComponentName(info.activityInfo.packageName, info.activityInfo.name));
        }
    }

    private boolean launchProcessText(MenuItem item) {
        ComponentName target = processTargets.get(item.getItemId());
        if (target == null) return false;
        TextSnapshot s = readLatestSnapshot();
        if (!s.active || s.password || !s.canCopy || s.text == null) return true;
        int start = clamp(Math.min(s.selStartU16, s.selEndU16), 0, s.text.length());
        int end = clamp(Math.max(s.selStartU16, s.selEndU16), start, s.text.length());
        if (start == end) return true;
        Intent query = new Intent(Intent.ACTION_PROCESS_TEXT).setType("text/plain");
        try {
            ResolveInfo resolved = null;
            for (ResolveInfo candidate : getContext().getPackageManager().queryIntentActivities(query, 0)) {
                if (candidate.activityInfo != null && target.getPackageName().equals(candidate.activityInfo.packageName) &&
                    target.getClassName().equals(candidate.activityInfo.name) && candidate.activityInfo.exported) {
                    resolved = candidate;
                    break;
                }
            }
            if (resolved == null) return true;
            String permission = resolved.activityInfo.permission;
            if (permission != null && !permission.isEmpty() &&
                getContext().checkSelfPermission(permission) != android.content.pm.PackageManager.PERMISSION_GRANTED) return true;
        } catch (SecurityException e) {
            return true;
        }
        processOwner = s.owner;
        processRevision = s.revision;
        processStart = start;
        processEnd = end;
        Intent intent = new Intent(Intent.ACTION_PROCESS_TEXT).setType("text/plain")
            .putExtra(Intent.EXTRA_PROCESS_TEXT, s.text.substring(start, end))
            .putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, !s.editable)
            .setComponent(target);
        try {
            ((android.app.Activity)getContext()).startActivityForResult(intent, REQUEST_PROCESS_TEXT);
            return true;
        } catch (ActivityNotFoundException | SecurityException | ClassCastException e) {
            clearProcessRequest();
            return true;
        }
    }

    private void clearProcessRequest() {
        processOwner = 0;
        processRevision = 0;
        processStart = processEnd = 0;
    }

    void onProcessTextResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQUEST_PROCESS_TEXT) return;
        try {
            if (resultCode != android.app.Activity.RESULT_OK || data == null || processOwner == 0 ||
                !data.hasExtra(Intent.EXTRA_PROCESS_TEXT)) return;
            TextSnapshot current = readLatestSnapshot();
            int currentStart = Math.min(current.selStartU16, current.selEndU16);
            int currentEnd = Math.max(current.selStartU16, current.selEndU16);
            if (!current.active || current.password || !current.editable || current.owner != processOwner ||
                current.revision != processRevision || currentStart != processStart || currentEnd != processEnd) return;
            CharSequence replacement = data.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT);
            if (replacement != null) {
                pushCmdAtRevision(CMD_REPLACE_RANGE_UTF16, processOwner, processRevision,
                    replacement.toString(), processStart, processEnd, 0);
            }
        } finally {
            clearProcessRequest();
        }
    }

    private boolean hasClipboardPlainText() {
        ClipboardManager cm = (ClipboardManager) getContext().getSystemService(Context.CLIPBOARD_SERVICE);
        if (cm == null || !cm.hasPrimaryClip()) return false;
        android.content.ClipDescription desc = cm.getPrimaryClipDescription();
        return desc != null && desc.hasMimeType("text/*");
    }

    private boolean hasClipboardRichText() {
        ClipboardManager cm = (ClipboardManager)getContext().getSystemService(Context.CLIPBOARD_SERVICE);
        if (cm == null || !cm.hasPrimaryClip()) return false;
        android.content.ClipDescription description = cm.getPrimaryClipDescription();
        return description != null &&
            (description.hasMimeType("text/html") || description.hasMimeType(RICH_CLIPBOARD_MIME));
    }

    private String readClipboardPlainText() {
        ClipboardManager cm = (ClipboardManager) getContext().getSystemService(Context.CLIPBOARD_SERVICE);
        if (cm == null || !cm.hasPrimaryClip()) return null;
        ClipData clip = cm.getPrimaryClip();
        if (clip == null || clip.getItemCount() == 0) return null;
        CharSequence cs = clip.getItemAt(0).coerceToText(getContext());
        return cs != null ? cs.toString() : null;
    }

    private void triggerPaste(long owner) { triggerPaste(owner, false); }

    private void triggerPaste(long owner, boolean plainOnly) {
        String pasted = readClipboardPlainText();
        if (pasted != null && !pasted.isEmpty()) {
            applyLocalCommitText(pasted, 1);
            pushCmd(plainOnly ? CMD_PASTE_PLAIN : CMD_PASTE, owner, pasted, 0, 0, 0);
        } else {
            pushCmd(plainOnly ? CMD_PASTE_PLAIN : CMD_PASTE, owner, null, 0, 0, 0);
        }
    }

    private void applyLocalSetComposingText(String text, int newCursorPosition) {
        int len = localText.length();
        int rStart;
        int rEnd;
        if (localCompStart >= 0 && localCompEnd >= localCompStart && localCompEnd <= len) {
            rStart = localCompStart;
            rEnd = localCompEnd;
        } else {
            rStart = clamp(Math.min(localSelStart, localSelEnd), 0, len);
            rEnd = clamp(Math.max(localSelStart, localSelEnd), rStart, len);
        }
        localText.replace(rStart, rEnd, text);
        int newLen = localText.length();
        if (text.isEmpty()) {
            localCompStart = -1;
            localCompEnd = -1;
        } else {
            localCompStart = rStart;
            localCompEnd = rStart + text.length();
        }
        int cursor = newCursorPosition > 0
            ? (rStart + text.length() + newCursorPosition - 1)
            : (rStart + newCursorPosition);
        cursor = clamp(cursor, 0, newLen);
        localSelStart = cursor;
        localSelEnd = cursor;
    }

    private void applyLocalCommitText(String text, int newCursorPosition) {
        int len = localText.length();
        int rStart;
        int rEnd;
        if (localCompStart >= 0 && localCompEnd >= localCompStart && localCompEnd <= len) {
            rStart = localCompStart;
            rEnd = localCompEnd;
        } else {
            rStart = clamp(Math.min(localSelStart, localSelEnd), 0, len);
            rEnd = clamp(Math.max(localSelStart, localSelEnd), rStart, len);
        }
        localText.replace(rStart, rEnd, text);
        localCompStart = -1;
        localCompEnd = -1;
        int newLen = localText.length();
        int cursor = newCursorPosition > 0
            ? (rStart + text.length() + newCursorPosition - 1)
            : (rStart + newCursorPosition);
        cursor = clamp(cursor, 0, newLen);
        localSelStart = cursor;
        localSelEnd = cursor;
    }

    private void applyLocalFinishComposing() {
        localCompStart = -1;
        localCompEnd = -1;
    }

    private void applyLocalDeleteSurrounding(int before, int after, boolean inCodepoints) {
        int len = localText.length();
        int selMin = clamp(Math.min(localSelStart, localSelEnd), 0, len);
        int selMax = clamp(Math.max(localSelStart, localSelEnd), selMin, len);
        if (localCompStart >= 0) {
            localCompStart = -1;
            localCompEnd = -1;
        }
        if (after > 0 && selMax < len) {
            int delEnd = selMax;
            if (inCodepoints) {
                for (int i = 0; i < after && delEnd < len; i++) {
                    delEnd = Character.offsetByCodePoints(localText, delEnd, 1);
                }
            } else {
                delEnd = Math.min(len, selMax + after);
            }
            localText.delete(selMax, delEnd);
        }
        if (before > 0 && selMin > 0) {
            int delStart = selMin;
            if (inCodepoints) {
                for (int i = 0; i < before && delStart > 0; i++) {
                    delStart = Character.offsetByCodePoints(localText, delStart, -1);
                }
            } else {
                delStart = Math.max(0, selMin - before);
            }
            int removed = selMin - delStart;
            localText.delete(delStart, selMin);
            localSelStart = Math.max(0, localSelStart - removed);
            localSelEnd = Math.max(0, localSelEnd - removed);
        }
    }

    @Override
    public boolean onCheckIsTextEditor() {
        return cachedSnapshot.active && cachedSnapshot.editable;
    }

    @Override
    public InputConnection onCreateInputConnection(EditorInfo outAttrs) {
        TextSnapshot snap = readLatestSnapshot();
        if (!snap.active || !snap.editable) return null;
        syncLocalFromSnapshot(snap, true);

        int inputType = InputType.TYPE_CLASS_TEXT;
        switch (snap.inputKind) {
            case 2: inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS; break;
            case 4: inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD; break;
            case 5: inputType = InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL | InputType.TYPE_NUMBER_FLAG_SIGNED; break;
            case 7: inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI; break;
            default: inputType = InputType.TYPE_CLASS_TEXT; break;
        }
        if (snap.multiline) {
            inputType |= InputType.TYPE_TEXT_FLAG_MULTI_LINE;
        }
        if (snap.autocorrect && snap.inputKind != 4 && snap.inputKind != 5) {
            inputType |= InputType.TYPE_TEXT_FLAG_AUTO_CORRECT;
        }
        switch (snap.capitalization) {
            case 2: inputType |= InputType.TYPE_TEXT_FLAG_CAP_SENTENCES; break;
            case 3: inputType |= InputType.TYPE_TEXT_FLAG_CAP_WORDS; break;
            case 4: inputType |= InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS; break;
            default: break;
        }
        outAttrs.inputType = inputType;

        int imeAction = EditorInfo.IME_ACTION_DONE;
        switch (snap.returnKey) {
            case 2: imeAction = EditorInfo.IME_ACTION_SEARCH; break;
            case 3: imeAction = EditorInfo.IME_ACTION_NEXT; break;
            case 4: imeAction = EditorInfo.IME_ACTION_SEND; break;
            case 5: imeAction = EditorInfo.IME_ACTION_GO; break;
            default: imeAction = snap.multiline ? EditorInfo.IME_ACTION_NONE : EditorInfo.IME_ACTION_DONE; break;
        }
        outAttrs.imeOptions = imeAction | EditorInfo.IME_FLAG_NO_EXTRACT_UI;
        outAttrs.initialSelStart = snap.selStartU16;
        outAttrs.initialSelEnd = snap.selEndU16;
        if (Build.VERSION.SDK_INT >= 30 && !snap.password) {
            outAttrs.setInitialSurroundingText(snap.text);
        }
        lastImmSelStart = snap.selStartU16;
        lastImmSelEnd = snap.selEndU16;
        lastImmCompStart = snap.compStartU16;
        lastImmCompEnd = snap.compEndU16;
        return new SatiInputConnection(this, snap.owner);
    }

    void onSnapshotUpdated(long revision, boolean active, int imeShowSeq) {
        TextSnapshot snap = readLatestSnapshot();
        InputMethodManager imm = (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);

        if (!snap.active) {
            dismissActionMode();
            resetLocalMirror();
            if (wasEditable && imm != null) {
                imm.hideSoftInputFromWindow(getWindowToken(), 0);
            }
            wasEditable = false;
            lastOwner = 0;
            lastImeShowSeq = imeShowSeq;
            if (selectionOverlay != null) selectionOverlay.updateSnapshot(snap);
            return;
        }

        if (snap.editable && (!wasEditable || snap.owner != lastOwner || imeShowSeq != lastImeShowSeq)) {
            lastImeShowSeq = imeShowSeq;
            syncLocalFromSnapshot(snap, true);
            requestFocus();
            if (imm != null) {
                imm.restartInput(this);
                imm.showSoftInput(this, InputMethodManager.SHOW_IMPLICIT);
            }
        } else if (snap.editable && snap.ackSeq >= lastSentSeq && batchDepth == 0) {
            syncLocalFromSnapshot(snap, false);
            if (imm != null && (localSelStart != lastImmSelStart || localSelEnd != lastImmSelEnd ||
                    localCompStart != lastImmCompStart || localCompEnd != lastImmCompEnd)) {
                lastImmSelStart = localSelStart;
                lastImmSelEnd = localSelEnd;
                lastImmCompStart = localCompStart;
                lastImmCompEnd = localCompEnd;
                imm.updateSelection(this, localSelStart, localSelEnd, localCompStart, localCompEnd);
            }
            if (imm != null && cursorMonitoring) {
                sendCursorAnchorInfo(imm, snap);
            }
        }
        wasEditable = snap.editable;
        lastOwner = snap.owner;

        if (snap.showEditMenu) {
            showFloatingActionMode();
        } else {
            dismissActionMode();
        }
        if (selectionOverlay != null) {
            selectionOverlay.updateSnapshot(snap);
        }
    }

    private void sendCursorAnchorInfo(InputMethodManager imm, TextSnapshot snap) {
        CursorAnchorInfo.Builder b = new CursorAnchorInfo.Builder();
        b.setSelectionRange(localSelStart, localSelEnd);
        if (localCompStart >= 0 && localCompEnd >= localCompStart && localCompEnd <= localText.length()) {
            b.setComposingText(localCompStart, localText.substring(localCompStart, localCompEnd));
        }
        Matrix m = new Matrix();
        int[] loc = new int[2];
        getLocationOnScreen(loc);
        m.setTranslate(loc[0], loc[1]);
        b.setMatrix(m);
        b.setInsertionMarkerLocation(
            snap.caretRectPx[0], snap.caretRectPx[1],
            snap.caretRectPx[1] + snap.caretRectPx[3],
            snap.caretRectPx[1] + snap.caretRectPx[3],
            CursorAnchorInfo.FLAG_HAS_VISIBLE_REGION);
        imm.updateCursorAnchorInfo(this, b.build());
    }

    void hideActionModeTemporarily(boolean hide) {
        if (floatingActionMode != null) {
            if (hide) {
                floatingActionMode.hide(Long.MAX_VALUE);
            } else {
                floatingActionMode.hide(0);
                floatingActionMode.invalidateContentRect();
            }
        }
    }

    void toggleCursorActionMode() {
        if (!cachedSnapshot.active || !cachedSnapshot.editable) return;
        if (floatingActionMode != null) {
            dismissActionMode();
        } else {
            showFloatingActionMode();
        }
    }

    private void suggestSmartSelectionIfNeeded() {
        if (Build.VERSION.SDK_INT < 28) return;
        TextSnapshot s = cachedSnapshot;
        if (!s.active || s.password || !s.showEditMenu || s.text == null || s.text.isEmpty()) return;
        if (s.revision == lastSmartSelRevision) return;
        int start = clamp(Math.min(s.selStartU16, s.selEndU16), 0, s.text.length());
        int end = clamp(Math.max(s.selStartU16, s.selEndU16), start, s.text.length());
        if (start == end || (end - start) > 200) return;
        lastSmartSelRevision = s.revision;
        final long owner = s.owner;
        final long rev = s.revision;
        final String fullText = s.text;
        final int fStart = start;
        final int fEnd = end;
        classifierExecutor.execute(() -> {
            try {
                TextClassificationManager tcm = getContext().getSystemService(TextClassificationManager.class);
                if (tcm == null) return;
                TextClassifier tc = tcm.getTextClassifier();
                android.view.textclassifier.TextSelection.Request req =
                        new android.view.textclassifier.TextSelection.Request.Builder(fullText, fStart, fEnd)
                                .setDefaultLocales(LocaleList.getAdjustedDefault())
                                .build();
                android.view.textclassifier.TextSelection sel = tc.suggestSelection(req);
                int ns = sel.getSelectionStartIndex();
                int ne = sel.getSelectionEndIndex();
                if ((ns != fStart || ne != fEnd) && ns >= 0 && ne <= fullText.length() && ns < ne) {
                    post(() -> {
                        if (cachedSnapshot.owner == owner && cachedSnapshot.revision == rev) {
                            pushCmdAtRevision(CMD_SET_SELECTION_UTF16, owner, rev, null, ns, ne, 0);
                        }
                    });
                }
            } catch (Exception ignored) {
            }
        });
    }

    private void showFloatingActionMode() {
        suggestSmartSelectionIfNeeded();
        requestTextClassificationIfNeeded();
        if (floatingActionMode != null) {
            floatingActionMode.invalidate();
            floatingActionMode.invalidateContentRect();
            return;
        }
        floatingActionMode = startActionMode(new ActionMode.Callback2() {
            @Override
            public boolean onCreateActionMode(ActionMode mode, Menu menu) {
                TextSnapshot s = cachedSnapshot;
                addSmartActionItems(menu);
                if (s.canCut) menu.add(0, android.R.id.cut, 1, android.R.string.cut);
                if (s.canCopy) menu.add(0, android.R.id.copy, 2, android.R.string.copy);
                if (s.canPaste || (s.editable && hasClipboardPlainText())) {
                    menu.add(0, android.R.id.paste, 3, android.R.string.paste);
                    if (s.editable && hasClipboardRichText()) {
                        menu.add(0, android.R.id.pasteAsPlainText, 4, "Paste as plain text");
                    }
                }
                if (s.canSelectAll) menu.add(0, android.R.id.selectAll, 5, android.R.string.selectAll);
                addProcessTextItems(menu);
                return menu.size() > 0;
            }

            @Override
            public boolean onPrepareActionMode(ActionMode mode, Menu menu) {
                menu.clear();
                processTargets.clear();
                TextSnapshot s = cachedSnapshot;
                addSmartActionItems(menu);
                if (s.canCut) menu.add(0, android.R.id.cut, 1, android.R.string.cut);
                if (s.canCopy) menu.add(0, android.R.id.copy, 2, android.R.string.copy);
                if (s.canPaste || (s.editable && hasClipboardPlainText())) {
                    menu.add(0, android.R.id.paste, 3, android.R.string.paste);
                    if (s.editable && hasClipboardRichText()) {
                        menu.add(0, android.R.id.pasteAsPlainText, 4, "Paste as plain text");
                    }
                }
                if (s.canSelectAll) menu.add(0, android.R.id.selectAll, 5, android.R.string.selectAll);
                addProcessTextItems(menu);
                return menu.size() > 0;
            }

            @Override
            public boolean onActionItemClicked(ActionMode mode, MenuItem item) {
                if (Build.VERSION.SDK_INT >= 28 && smartActions.containsKey(item.getItemId())) {
                    RemoteAction action = smartActions.get(item.getItemId());
                    if (action != null && action.getActionIntent() != null) {
                        try {
                            action.getActionIntent().send();
                        } catch (PendingIntent.CanceledException ignored) {
                        }
                    }
                    mode.finish();
                    return true;
                }
                if (processTargets.containsKey(item.getItemId())) { launchProcessText(item); mode.finish(); return true; }
                int id = item.getItemId();
                long owner = cachedSnapshot.owner;
                if (id == android.R.id.cut) {
                    pushCmd(CMD_CUT, owner, null, 0, 0, 0);
                    mode.finish();
                    return true;
                } else if (id == android.R.id.copy) {
                    pushCmd(CMD_COPY, owner, null, 0, 0, 0);
                    mode.finish();
                    return true;
                } else if (id == android.R.id.paste) {
                    triggerPaste(owner);
                    mode.finish();
                    return true;
                } else if (id == android.R.id.pasteAsPlainText) {
                    triggerPaste(owner, true);
                    mode.finish();
                    return true;
                } else if (id == android.R.id.selectAll) {
                    localSelStart = 0;
                    localSelEnd = localText.length();
                    pushCmd(CMD_SELECT_ALL, owner, null, 0, 0, 0);
                    return true;
                }
                return false;
            }

            @Override
            public void onDestroyActionMode(ActionMode mode) {
                if (floatingActionMode == mode) {
                    floatingActionMode = null;
                    pushCmd(CMD_DISMISS_EDIT_MENU, cachedSnapshot.owner, null, 0, 0, 0);
                }
            }

            @Override
            public void onGetContentRect(ActionMode mode, View view, Rect outRect) {
                float[] r = cachedSnapshot.selUnionRectPx;
                outRect.set((int) r[0], (int) r[1], (int) (r[0] + r[2]), (int) (r[1] + r[3]));
            }
        }, ActionMode.TYPE_FLOATING);
    }

    private void dismissActionMode() {
        if (floatingActionMode != null) {
            floatingActionMode.finish();
            floatingActionMode = null;
        }
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (cachedSnapshot.active && cachedSnapshot.editable && handleBridgeKeyEvent(event)) {
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    @Override
    public boolean onKeyMultiple(int keyCode, int repeatCount, KeyEvent event) {
        if (cachedSnapshot.active && cachedSnapshot.editable && handleBridgeKeyEvent(event)) {
            return true;
        }
        return super.onKeyMultiple(keyCode, repeatCount, event);
    }

    boolean handleBridgeKeyEvent(KeyEvent event) {
        if (event == null || !cachedSnapshot.active || !cachedSnapshot.editable) return false;
        int action = event.getAction();
        if (action == KeyEvent.ACTION_UP) {
            int code = event.getKeyCode();
            return code != KeyEvent.KEYCODE_BACK;
        }
        long owner = cachedSnapshot.owner;
        if (action == KeyEvent.ACTION_MULTIPLE && event.getKeyCode() == KeyEvent.KEYCODE_UNKNOWN) {
            String chars = event.getCharacters();
            if (chars != null && !chars.isEmpty()) {
                applyLocalCommitText(chars, 1);
                pushCmd(CMD_COMMIT_TEXT, owner, chars, 0, 1, FLAG_HAS_CURSOR_POS);
                return true;
            }
            return false;
        }
        if (action != KeyEvent.ACTION_DOWN) return false;

        int code = event.getKeyCode();
        if (code == KeyEvent.KEYCODE_BACK) return false;

        boolean shift = event.isShiftPressed();
        boolean ctrl = event.isCtrlPressed() || event.isMetaPressed();
        boolean alt = event.isAltPressed();
        int modFlags = (shift ? 1 : 0) | (ctrl ? 2 : 0);

        switch (code) {
            case KeyEvent.KEYCODE_DEL: {
                applyLocalFinishComposing();
                if (localSelStart != localSelEnd) {
                    int a = Math.min(localSelStart, localSelEnd);
                    int b = Math.max(localSelStart, localSelEnd);
                    localText.delete(a, b);
                    localSelStart = a;
                    localSelEnd = a;
                } else if (localSelStart > 0) {
                    int prev = Character.offsetByCodePoints(localText, localSelStart, -1);
                    localText.delete(prev, localSelStart);
                    localSelStart = prev;
                    localSelEnd = prev;
                }
                pushCmd(CMD_BACKSPACE, owner, null, modFlags, 0, 0);
                return true;
            }
            case KeyEvent.KEYCODE_FORWARD_DEL: {
                applyLocalFinishComposing();
                if (localSelStart != localSelEnd) {
                    int a = Math.min(localSelStart, localSelEnd);
                    int b = Math.max(localSelStart, localSelEnd);
                    localText.delete(a, b);
                    localSelStart = a;
                    localSelEnd = a;
                } else if (localSelEnd < localText.length()) {
                    int next = Character.offsetByCodePoints(localText, localSelEnd, 1);
                    localText.delete(localSelEnd, next);
                }
                pushCmd(CMD_DELETE_FORWARD, owner, null, modFlags, 0, 0);
                return true;
            }
            case KeyEvent.KEYCODE_ENTER:
            case KeyEvent.KEYCODE_NUMPAD_ENTER: {
                if (!cachedSnapshot.multiline || ctrl) {
                    pushCmd(CMD_SUBMIT, owner, null, 0, 0, 0);
                } else {
                    applyLocalCommitText("\n", 1);
                    pushCmd(CMD_COMMIT_TEXT, owner, "\n", 0, 1, FLAG_HAS_CURSOR_POS);
                }
                return true;
            }
            case KeyEvent.KEYCODE_DPAD_LEFT:
                applyLocalFinishComposing();
                pushCmd(CMD_KEY_LEFT, owner, null, modFlags, 0, 0);
                return true;
            case KeyEvent.KEYCODE_DPAD_RIGHT:
                applyLocalFinishComposing();
                pushCmd(CMD_KEY_RIGHT, owner, null, modFlags, 0, 0);
                return true;
            case KeyEvent.KEYCODE_DPAD_UP:
                applyLocalFinishComposing();
                pushCmd(CMD_KEY_UP, owner, null, modFlags, 0, 0);
                return true;
            case KeyEvent.KEYCODE_DPAD_DOWN:
                applyLocalFinishComposing();
                pushCmd(CMD_KEY_DOWN, owner, null, modFlags, 0, 0);
                return true;
            case KeyEvent.KEYCODE_MOVE_HOME:
                applyLocalFinishComposing();
                pushCmd(CMD_KEY_HOME, owner, null, modFlags, 0, 0);
                return true;
            case KeyEvent.KEYCODE_MOVE_END:
                applyLocalFinishComposing();
                pushCmd(CMD_KEY_END, owner, null, modFlags, 0, 0);
                return true;
            case KeyEvent.KEYCODE_COPY:
                pushCmd(CMD_COPY, owner, null, 0, 0, 0);
                return true;
            case KeyEvent.KEYCODE_CUT:
                pushCmd(CMD_CUT, owner, null, 0, 0, 0);
                return true;
            case KeyEvent.KEYCODE_PASTE:
                triggerPaste(owner);
                return true;
            case KeyEvent.KEYCODE_A:
                if (ctrl) {
                    localSelStart = 0;
                    localSelEnd = localText.length();
                    pushCmd(CMD_SELECT_ALL, owner, null, 0, 0, 0);
                    return true;
                }
                break;
            case KeyEvent.KEYCODE_C:
                if (ctrl) {
                    pushCmd(CMD_COPY, owner, null, 0, 0, 0);
                    return true;
                }
                break;
            case KeyEvent.KEYCODE_X:
                if (ctrl) {
                    pushCmd(CMD_CUT, owner, null, 0, 0, 0);
                    return true;
                }
                break;
            case KeyEvent.KEYCODE_V:
                if (ctrl) {
                    triggerPaste(owner);
                    return true;
                }
                break;
            case KeyEvent.KEYCODE_Z:
                if (ctrl) {
                    pushCmd(shift ? CMD_REDO : CMD_UNDO, owner, null, 0, 0, 0);
                    return true;
                }
                break;
            case KeyEvent.KEYCODE_Y:
                if (ctrl) {
                    pushCmd(CMD_REDO, owner, null, 0, 0, 0);
                    return true;
                }
                break;
        }

        if (!ctrl && !alt && !event.isCanceled()) {
            int uni = event.getUnicodeChar();
            if (uni != 0 && (uni & android.view.KeyCharacterMap.COMBINING_ACCENT) == 0 && !Character.isISOControl(uni)) {
                String ch = new String(Character.toChars(uni));
                applyLocalCommitText(ch, 1);
                pushCmd(CMD_COMMIT_TEXT, owner, ch, 0, 1, FLAG_HAS_CURSOR_POS);
                return true;
            }
        }
        return false;
    }

    private final class SatiInputConnection extends BaseInputConnection {
        private final long connectionOwner;

        SatiInputConnection(View targetView, long owner) {
            super(targetView, true);
            connectionOwner = owner;
        }

        private boolean isCurrent() {
            return cachedSnapshot.active && cachedSnapshot.editable && cachedSnapshot.owner == connectionOwner;
        }

        @Override
        public boolean beginBatchEdit() {
            batchDepth++;
            return true;
        }

        @Override
        public boolean endBatchEdit() {
            if (batchDepth > 0) batchDepth--;
            if (isCurrent() && batchDepth == 0 && cachedSnapshot.ackSeq >= lastSentSeq) {
                InputMethodManager imm = (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
                if (imm != null) {
                    imm.updateSelection(SatiTextBridge.this, localSelStart, localSelEnd, localCompStart, localCompEnd);
                    lastImmSelStart = localSelStart;
                    lastImmSelEnd = localSelEnd;
                    lastImmCompStart = localCompStart;
                    lastImmCompEnd = localCompEnd;
                }
            }
            return true;
        }

        @Override
        public CharSequence getTextBeforeCursor(int n, int flags) {
            if (!isCurrent()) return "";
            if (cachedSnapshot.password || n <= 0) return "";
            int cursor = clamp(Math.min(localSelStart, localSelEnd), 0, localText.length());
            int start = Math.max(0, cursor - n);
            return localText.substring(start, cursor);
        }

        @Override
        public CharSequence getTextAfterCursor(int n, int flags) {
            if (!isCurrent()) return "";
            if (cachedSnapshot.password || n <= 0) return "";
            int cursor = clamp(Math.max(localSelStart, localSelEnd), 0, localText.length());
            int end = Math.min(localText.length(), cursor + n);
            return localText.substring(cursor, end);
        }

        @Override
        public CharSequence getSelectedText(int flags) {
            if (!isCurrent()) return "";
            if (cachedSnapshot.password) return "";
            int a = clamp(Math.min(localSelStart, localSelEnd), 0, localText.length());
            int b = clamp(Math.max(localSelStart, localSelEnd), a, localText.length());
            return a < b ? localText.substring(a, b) : "";
        }

        @Override
        public SurroundingText getSurroundingText(int beforeLength, int afterLength, int flags) {
            if (!isCurrent()) return new SurroundingText("", 0, 0, 0);
            if (Build.VERSION.SDK_INT < 31) return null;
            if (cachedSnapshot.password) return new SurroundingText("", 0, 0, 0);
            int len = localText.length();
            int selMin = clamp(Math.min(localSelStart, localSelEnd), 0, len);
            int selMax = clamp(Math.max(localSelStart, localSelEnd), selMin, len);
            int start = Math.max(0, selMin - Math.max(0, beforeLength));
            int end = Math.min(len, selMax + Math.max(0, afterLength));
            return new SurroundingText(localText.substring(start, end), selMin - start, selMax - start, start);
        }

        @Override
        public ExtractedText getExtractedText(ExtractedTextRequest request, int flags) {
            ExtractedText et = new ExtractedText();
            et.text = !isCurrent() || cachedSnapshot.password ? "" : localText.toString();
            et.startOffset = 0;
            et.selectionStart = localSelStart;
            et.selectionEnd = localSelEnd;
            return et;
        }

        @Override
        public boolean setSelection(int start, int end) {
            if (!isCurrent()) return false;
            int len = localText.length();
            localSelStart = clamp(start, 0, len);
            localSelEnd = clamp(end, 0, len);
            localCompStart = -1;
            localCompEnd = -1;
            pushCmd(CMD_SET_SELECTION_UTF16, cachedSnapshot.owner, null, start, end, 0);
            return true;
        }

        @Override
        public boolean setComposingRegion(int start, int end) {
            if (!isCurrent()) return false;
            int len = localText.length();
            int a = clamp(Math.min(start, end), 0, len);
            int b = clamp(Math.max(start, end), a, len);
            if (a == b) {
                localCompStart = -1;
                localCompEnd = -1;
            } else {
                localCompStart = a;
                localCompEnd = b;
            }
            pushCmd(CMD_SET_COMPOSING_REGION_UTF16, cachedSnapshot.owner, null, start, end, 0);
            return true;
        }

        @Override
        public boolean setComposingText(CharSequence text, int newCursorPosition) {
            if (!isCurrent()) return false;
            // IME CharSequence spans are not Sati formatting; composition and commits stay plain text.
            String str = text != null ? text.toString() : "";
            applyLocalSetComposingText(str, newCursorPosition);
            pushCmd(CMD_SET_COMPOSITION, cachedSnapshot.owner, str, 0, newCursorPosition, FLAG_HAS_CURSOR_POS);
            return true;
        }

        @Override
        public boolean finishComposingText() {
            if (!isCurrent()) return false;
            applyLocalFinishComposing();
            pushCmd(CMD_FINISH_COMPOSITION, cachedSnapshot.owner, null, 0, 0, 0);
            return true;
        }

        @Override
        public boolean commitText(CharSequence text, int newCursorPosition) {
            if (!isCurrent()) return false;
            String str = text != null ? text.toString() : "";
            applyLocalCommitText(str, newCursorPosition);
            pushCmd(CMD_COMMIT_TEXT, cachedSnapshot.owner, str, 0, newCursorPosition, FLAG_HAS_CURSOR_POS);
            return true;
        }

        @Override
        public boolean deleteSurroundingText(int beforeLength, int afterLength) {
            if (!isCurrent()) return false;
            applyLocalDeleteSurrounding(beforeLength, afterLength, false);
            pushCmd(CMD_DELETE_SURROUNDING_UTF16, cachedSnapshot.owner, null, beforeLength, afterLength, 0);
            return true;
        }

        @Override
        public boolean deleteSurroundingTextInCodePoints(int beforeLength, int afterLength) {
            if (!isCurrent()) return false;
            applyLocalDeleteSurrounding(beforeLength, afterLength, true);
            pushCmd(CMD_DELETE_SURROUNDING_UTF16, cachedSnapshot.owner, null, beforeLength, afterLength, FLAG_IN_CODEPOINTS);
            return true;
        }

        @Override
        public boolean performEditorAction(int editorAction) {
            if (!isCurrent()) return false;
            pushCmd(CMD_SUBMIT, connectionOwner, null, 0, 0, 0);
            return true;
        }

        @Override
        public boolean performContextMenuAction(int id) {
            if (!isCurrent()) return false;
            long owner = connectionOwner;
            if (id == android.R.id.cut) {
                pushCmd(CMD_CUT, owner, null, 0, 0, 0);
                return true;
            } else if (id == android.R.id.copy) {
                pushCmd(CMD_COPY, owner, null, 0, 0, 0);
                return true;
            } else if (id == android.R.id.paste) {
                triggerPaste(owner);
                return true;
            } else if (id == android.R.id.pasteAsPlainText) {
                triggerPaste(owner, true);
                return true;
            } else if (id == android.R.id.selectAll) {
                localSelStart = 0;
                localSelEnd = localText.length();
                pushCmd(CMD_SELECT_ALL, owner, null, 0, 0, 0);
                return true;
            } else if (id == android.R.id.undo) {
                pushCmd(CMD_UNDO, owner, null, 0, 0, 0);
                return true;
            } else if (id == android.R.id.redo) {
                pushCmd(CMD_REDO, owner, null, 0, 0, 0);
                return true;
            }
            return false;
        }

        @Override
        public boolean requestCursorUpdates(int cursorUpdateMode) {
            if (!isCurrent()) return false;
            cursorMonitoring = (cursorUpdateMode & InputConnection.CURSOR_UPDATE_MONITOR) != 0;
            if ((cursorUpdateMode & InputConnection.CURSOR_UPDATE_IMMEDIATE) != 0) {
                InputMethodManager imm = (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
                if (imm != null) sendCursorAnchorInfo(imm, cachedSnapshot);
            }
            return true;
        }

        @Override
        public boolean sendKeyEvent(KeyEvent event) {
            if (!isCurrent()) return false;
            if (handleBridgeKeyEvent(event)) {
                return true;
            }
            return super.sendKeyEvent(event);
        }
    }
}
