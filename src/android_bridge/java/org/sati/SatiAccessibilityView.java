package org.sati;

import android.content.Context;
import android.graphics.Rect;
import android.os.Build;
import android.util.SparseArray;
import android.view.View;
import android.view.ViewStructure;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import android.view.autofill.AutofillValue;
import android.widget.EditText;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

final class SatiAccessibilityView extends View {
    static final int ACTION_FOCUS = 1;
    static final int ACTION_SET_TEXT = 2;
    static final int ACTION_SET_SELECTION = 3;
    static final int ACTION_CLICK = 4;
    private static final int NODE_STATIC_TEXT = 1;
    private static final int NODE_EDITABLE = 2;
    private static final int NODE_READ_ONLY = 4;
    private static final int NODE_PASSWORD = 8;
    private static final int NODE_MULTILINE = 16;
    private static final int NODE_FOCUSED = 32;
    private static final int NODE_DISABLED = 64;
    private static final int MAX_NODES = 20000;
    private final ArrayList<Node> nodes = new ArrayList<>();
    private final Map<Integer, Node> byVirtualId = new HashMap<>();
    private final Map<Long, Node> byTargetId = new HashMap<>();
    private final Provider provider = new Provider();
    private int accessibilityFocus = View.NO_ID;
    private byte[] lastSemantics;

    private static final class Node {
        int virtualId;
        long targetId;
        int flags;
        int selectionStart;
        int selectionEnd;
        Rect bounds;
        String text;
        String label;
        String hint;
        String value;

        boolean editable() { return (flags & NODE_EDITABLE) != 0 && (flags & NODE_READ_ONLY) == 0; }
        boolean password() { return (flags & NODE_PASSWORD) != 0; }
        boolean autofillEligible() { return editable() && (password() || (flags & (128 | 256)) != 0); }
        boolean focused() { return (flags & NODE_FOCUSED) != 0; }
        boolean multiline() { return (flags & NODE_MULTILINE) != 0; }
    }

    SatiAccessibilityView(Context context) {
        super(context);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
        if (Build.VERSION.SDK_INT >= 26) setImportantForAutofill(IMPORTANT_FOR_AUTOFILL_YES);
        setFocusable(false);
        setWillNotDraw(true);
    }

    void updateSemantics(byte[] payload) {
        if (Arrays.equals(lastSemantics, payload)) return;
        HashMap<Long, Node> previous = new HashMap<>(byTargetId);
        lastSemantics = payload == null ? null : payload.clone();
        ArrayList<Node> next = decode(payload);
        if (accessibilityFocus != View.NO_ID && !containsVirtualId(next, accessibilityFocus)) {
            accessibilityFocus = View.NO_ID;
        }
        nodes.clear();
        byVirtualId.clear();
        byTargetId.clear();
        nodes.addAll(next);
        for (Node node : nodes) {
            byVirtualId.put(node.virtualId, node);
            if (node.targetId != 0) byTargetId.put(node.targetId, node);
        }
        for (Node node : nodes) {
            if (node.targetId == 0) continue;
            Node before = previous.get(node.targetId);
            if (before == null || !Objects.equals(before.value, node.value)) {
                provider.sendTextChanged(node, before);
            }
            if (before != null && (before.selectionStart != node.selectionStart || before.selectionEnd != node.selectionEnd)) {
                provider.sendSelectionChanged(node);
            }
        }
        android.view.accessibility.AccessibilityManager accessibilityManager =
            (android.view.accessibility.AccessibilityManager)getContext()
                .getSystemService(Context.ACCESSIBILITY_SERVICE);
        if (accessibilityManager != null && accessibilityManager.isEnabled()) {
            sendAccessibilityEvent(AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED);
        }
        if (Build.VERSION.SDK_INT >= 28) {
            android.view.autofill.AutofillManager manager =
                (android.view.autofill.AutofillManager)getContext().getSystemService("autofill");
            if (manager != null) {
                manager.notifyViewVisibilityChanged(this, isShown());
                for (Node node : nodes) {
                    if (!node.autofillEligible()) continue;
                    Node before = previous.get(node.targetId);
                    if (node.focused() && (before == null || !before.focused())) {
                        manager.notifyViewEntered(this, node.virtualId, node.bounds);
                    } else if (!node.focused() && before != null && before.focused()) {
                        manager.notifyViewExited(this, node.virtualId);
                    }
                }
            }
        }
        invalidate();
    }

    private static boolean containsVirtualId(List<Node> values, int virtualId) {
        for (Node node : values) if (node.virtualId == virtualId) return true;
        return false;
    }

    @Override public AccessibilityNodeProvider getAccessibilityNodeProvider() { return provider; }

    @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info) {
        super.onInitializeAccessibilityNodeInfo(info);
        info.setClassName(View.class.getName());
        info.setFocusable(false);
        for (Node node : nodes) info.addChild(this, node.virtualId);
    }

    @Override public void onProvideAutofillVirtualStructure(ViewStructure structure, int flags) {
        if (Build.VERSION.SDK_INT < 26) return;
        int count = 0;
        for (Node node : nodes) if (node.targetId != 0 && node.autofillEligible()) count++;
        structure.setClassName(getClass().getName());
        structure.setChildCount(count);
        int childIndex = 0;
        for (Node node : nodes) {
            if (node.targetId == 0 || !node.autofillEligible()) continue;
            ViewStructure child = structure.newChild(childIndex++);
            child.setAutofillId(getAutofillId(), node.virtualId);
            child.setClassName(EditText.class.getName());
            child.setDimens(node.bounds.left, node.bounds.top, 0, 0,
                    node.bounds.width(), node.bounds.height());
            child.setVisibility(isShown() ? View.VISIBLE : View.INVISIBLE);
            child.setHint(node.hint.isEmpty() ? node.label : node.hint);
            child.setAutofillType(View.AUTOFILL_TYPE_TEXT);
            String[] hints = autofillHints(node);
            if (hints.length > 0) child.setAutofillHints(hints);
            child.setText(node.value);
            child.setAutofillValue(AutofillValue.forText(node.value));
            if (Build.VERSION.SDK_INT >= 34) child.setDataIsSensitive(true);
        }
    }

    @Override public void autofill(SparseArray<AutofillValue> values) {
        if (values == null) return;
        for (int i = 0; i < values.size(); i++) {
            Node node = byVirtualId.get(values.keyAt(i));
            AutofillValue value = values.valueAt(i);
            if (node == null || !node.autofillEligible() || value == null || !value.isText()) continue;
            CharSequence text = value.getTextValue();
            if (text != null) SatiActivity.nativeOnAccessibilityAction(
                node.targetId, ACTION_SET_TEXT, 0, 0,
                text.toString().getBytes(StandardCharsets.UTF_8));
        }
    }

    private static String[] autofillHints(Node node) {
        if ((node.flags & 128) != 0) return new String[]{"username"};
        if ((node.flags & 256) != 0) return new String[]{"emailAddress"};
        String hint = (node.hint + " " + node.label).toLowerCase(java.util.Locale.ROOT);
        if (node.password()) return new String[]{"password"};
        if (hint.contains("email")) return new String[]{"emailAddress"};
        if (hint.contains("user") || hint.contains("account")) return new String[]{"username"};
        if (hint.contains("phone")) return new String[]{"phone"};
        return new String[0];
    }

    private Node nodeAt(float x, float y) {
        for (int i = nodes.size() - 1; i >= 0; i--) {
            Node node = nodes.get(i);
            if (node.bounds.contains((int)x, (int)y)) return node;
        }
        return null;
    }

    private final class Provider extends AccessibilityNodeProvider {
        @Override public AccessibilityNodeInfo createAccessibilityNodeInfo(int virtualId) {
            if (virtualId == View.NO_ID) {
                AccessibilityNodeInfo root = AccessibilityNodeInfo.obtain();
                root.setSource(SatiAccessibilityView.this, View.NO_ID);
                root.setPackageName(getContext().getPackageName());
                root.setClassName(View.class.getName());
                root.setFocusable(false);
                root.setVisibleToUser(isShown());
                root.setBoundsInParent(new Rect(0, 0, getWidth(), getHeight()));
                Rect screen = new Rect(0, 0, getWidth(), getHeight());
                int[] location = new int[2];
                getLocationOnScreen(location);
                screen.offset(location[0], location[1]);
                root.setBoundsInScreen(screen);
                for (Node child : nodes) root.addChild(SatiAccessibilityView.this, child.virtualId);
                return root;
            }
            Node node = byVirtualId.get(virtualId);
            if (node == null) return null;
            AccessibilityNodeInfo info = AccessibilityNodeInfo.obtain();
            info.setSource(SatiAccessibilityView.this, virtualId);
            info.setParent(SatiAccessibilityView.this);
            info.setPackageName(getContext().getPackageName());
            info.setClassName(node.editable() ? EditText.class.getName() : android.widget.TextView.class.getName());
            info.setBoundsInParent(node.bounds);
            Rect screen = new Rect(node.bounds);
            int[] location = new int[2];
            getLocationOnScreen(location);
            screen.offset(location[0], location[1]);
            info.setBoundsInScreen(screen);
            info.setVisibleToUser(isShown() && node.bounds.width() > 0 && node.bounds.height() > 0);
            info.setEnabled((node.flags & NODE_DISABLED) == 0);
            info.setFocusable(node.editable());
            info.setClickable(node.editable());
            info.setFocused((node.flags & NODE_FOCUSED) != 0);
            info.setAccessibilityFocused(accessibilityFocus == virtualId);
            info.setText(node.password() ? masked(node.value) : node.targetId != 0 ? node.value : node.text);
            String accessibleLabel = node.label.isEmpty() ? node.hint : node.label;
            if (!accessibleLabel.isEmpty()) info.setContentDescription(accessibleLabel);
            if (!node.hint.isEmpty() && Build.VERSION.SDK_INT >= 26) info.setHintText(node.hint);
            info.setEditable(node.editable());
            info.setPassword(node.password());
            info.setMultiLine(node.multiline());
            if (!node.password() && node.selectionStart >= 0 && node.selectionEnd >= 0) {
                info.setTextSelection(node.selectionStart, node.selectionEnd);
            }
            info.setLongClickable(false);
            if (node.editable()) {
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_FOCUS);
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_CLICK);
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_TEXT);
                if (!node.password()) info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_SELECTION);
            }
            info.addAction(accessibilityFocus == virtualId
                    ? AccessibilityNodeInfo.AccessibilityAction.ACTION_CLEAR_ACCESSIBILITY_FOCUS
                    : AccessibilityNodeInfo.AccessibilityAction.ACTION_ACCESSIBILITY_FOCUS);
            return info;
        }

        @Override public List<AccessibilityNodeInfo> findAccessibilityNodeInfosByText(String text, int virtualId) {
            ArrayList<AccessibilityNodeInfo> found = new ArrayList<>();
            if (text == null) return found;
            String query = text.toLowerCase(java.util.Locale.ROOT);
            for (Node node : nodes) {
                String candidate = node.password() ? node.label : node.targetId != 0 ? node.value : node.text;
                if (candidate.toLowerCase(java.util.Locale.ROOT).contains(query)) {
                    AccessibilityNodeInfo info = createAccessibilityNodeInfo(node.virtualId);
                    if (info != null) found.add(info);
                }
            }
            return found;
        }

        @Override public boolean performAction(int virtualId, int action, android.os.Bundle args) {
            Node node = byVirtualId.get(virtualId);
            if (node == null) return false;
            if (action == AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS) {
                accessibilityFocus = virtualId;
                sendAccessibilityEventForVirtualView(virtualId, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED);
                return true;
            }
            if (action == AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS) {
                if (accessibilityFocus == virtualId) accessibilityFocus = View.NO_ID;
                sendAccessibilityEventForVirtualView(virtualId, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUS_CLEARED);
                return true;
            }
            if (!node.editable()) return false;
            if (action == AccessibilityNodeInfo.ACTION_FOCUS || action == AccessibilityNodeInfo.ACTION_CLICK) {
                return SatiActivity.nativeOnAccessibilityAction(node.targetId, ACTION_FOCUS, 0, 0, null);
            }
            if (action == AccessibilityNodeInfo.ACTION_SET_TEXT) {
                CharSequence text = args == null ? null : args.getCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE);
                if (text == null) return false;
                return SatiActivity.nativeOnAccessibilityAction(node.targetId, ACTION_SET_TEXT, 0, 0,
                        text.toString().getBytes(StandardCharsets.UTF_8));
            }
            if (action == AccessibilityNodeInfo.ACTION_SET_SELECTION && !node.password()) {
                int start = args == null ? -1 : args.getInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_START_INT, -1);
                int end = args == null ? -1 : args.getInt(AccessibilityNodeInfo.ACTION_ARGUMENT_SELECTION_END_INT, -1);
                if (start < 0 || end < 0) return false;
                return SatiActivity.nativeOnAccessibilityAction(node.targetId, ACTION_SET_SELECTION, start, end, null);
            }
            return false;
        }

        private void sendAccessibilityEventForVirtualView(int id, int type) {
            if (!accessibilityEnabled()) return;
            AccessibilityEvent event = AccessibilityEvent.obtain(type);
            event.setPackageName(getContext().getPackageName());
            event.setSource(SatiAccessibilityView.this, id);
            Node node = byVirtualId.get(id);
            if (node != null && !node.password()) event.getText().add(node.targetId != 0 ? node.value : node.text);
            if (getParent() != null) getParent().requestSendAccessibilityEvent(SatiAccessibilityView.this, event);
        }

        private void sendTextChanged(Node node, Node before) {
            if (!accessibilityEnabled()) return;
            AccessibilityEvent event = AccessibilityEvent.obtain(AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED);
            event.setPackageName(getContext().getPackageName());
            event.setClassName(EditText.class.getName());
            event.setSource(SatiAccessibilityView.this, node.virtualId);
            boolean sensitive = node.password() || (before != null && before.password());
            String oldText = before == null ? "" : sensitive ? masked(before.value) : before.value;
            String newText = sensitive ? masked(node.value) : node.value;
            event.setBeforeText(oldText);
            event.getText().add(newText);
            event.setFromIndex(0);
            event.setRemovedCount(oldText.length());
            event.setAddedCount(newText.length());
            if (getParent() != null) getParent().requestSendAccessibilityEvent(SatiAccessibilityView.this, event);
        }

        private void sendSelectionChanged(Node node) {
            if (!accessibilityEnabled()) return;
            if (node.password() || (node.flags & NODE_FOCUSED) == 0 || node.selectionStart < 0 || node.selectionEnd < 0) return;
            AccessibilityEvent event = AccessibilityEvent.obtain(AccessibilityEvent.TYPE_VIEW_TEXT_SELECTION_CHANGED);
            event.setPackageName(getContext().getPackageName());
            event.setClassName(EditText.class.getName());
            event.setSource(SatiAccessibilityView.this, node.virtualId);
            event.setFromIndex(node.selectionStart);
            event.setToIndex(node.selectionEnd);
            event.setItemCount(node.value.length());
            event.getText().add(node.value);
            if (getParent() != null) getParent().requestSendAccessibilityEvent(SatiAccessibilityView.this, event);
        }

        private boolean accessibilityEnabled() {
            android.view.accessibility.AccessibilityManager manager =
                (android.view.accessibility.AccessibilityManager)getContext()
                    .getSystemService(Context.ACCESSIBILITY_SERVICE);
            return manager != null && manager.isEnabled();
        }
    }

    private static String masked(String value) {
        if (value == null || value.isEmpty()) return "";
        int count = value.codePointCount(0, value.length());
        StringBuilder out = new StringBuilder(Math.min(count, 4096));
        for (int i = 0; i < count && i < 4096; i++) out.append('•');
        return out.toString();
    }

    private static ArrayList<Node> decode(byte[] payload) {
        ArrayList<Node> result = new ArrayList<>();
        if (payload == null || payload.length < 4) return result;
        try {
            ByteBuffer input = ByteBuffer.wrap(payload).order(ByteOrder.LITTLE_ENDIAN);
            int count = input.getInt();
            if (count < 0 || count > MAX_NODES) return result;
            for (int i = 0; i < count; i++) {
                Node node = new Node();
                node.virtualId = input.getInt();
                node.targetId = input.getLong();
                node.flags = input.getInt();
                node.selectionStart = input.getInt();
                node.selectionEnd = input.getInt();
                int left = Math.round(input.getFloat());
                int top = Math.round(input.getFloat());
                int right = Math.round(input.getFloat());
                int bottom = Math.round(input.getFloat());
                node.bounds = new Rect(left, top, right, bottom);
                node.text = readString(input);
                node.label = readString(input);
                node.hint = readString(input);
                node.value = readString(input);
                result.add(node);
            }
        } catch (RuntimeException malformed) {
            result.clear();
        }
        return result;
    }

    private static String readString(ByteBuffer input) {
        int length = input.getInt();
        if (length < 0 || length > input.remaining()) throw new IllegalArgumentException("bad string length");
        byte[] bytes = new byte[length];
        input.get(bytes);
        return new String(bytes, StandardCharsets.UTF_8);
    }
}
