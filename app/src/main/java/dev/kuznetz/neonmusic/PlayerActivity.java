package dev.kuznetz.neonmusic;

import android.animation.ValueAnimator;
import android.app.Activity;
import android.app.Dialog;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ComponentName;
import android.content.ContentUris;
import android.content.DialogInterface;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.SharedPreferences;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.database.Cursor;
import android.graphics.Canvas;
import android.graphics.Insets;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.MediaStore;
import android.text.Editable;
import android.text.TextUtils;
import android.text.TextWatcher;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.animation.DecelerateInterpolator;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ListAdapter;
import android.widget.ListView;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.Iterator;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class PlayerActivity extends Activity {
    private static final int AUDIO_PERMISSION = 20;
    private static final int BACKGROUND = -16183783;
    private static final int CYAN = -7211275;
    private static final int MUTED = -6509889;
    private static final int PANEL = -15260616;
    private static final int PICK_AUDIO = 10;
    private static final int TEXT = -1378049;
    private boolean animationAllowed;
    private Artwork artwork;
    private boolean bound;
    private boolean dragging;
    private TextView elapsed;
    private PlaybackService model;
    private Control next;
    private Uri pendingAudio;
    private Intent pendingPicker;
    private Control play;
    private Control previous;
    private DockItem queue;
    private DockItem repeat;
    private SeekBar seek;
    private DockItem sleep;
    private TextView status;
    private TextView timerSheetStatus;
    private TextView title;
    private TextView total;
    private String trackTitle;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final ExecutorService catalogWorker = Executors.newSingleThreadExecutor();
    private final Runnable observer = () -> PlayerActivity.this.render();
    private long shownTimerSeconds = -1;
    private final Runnable ticker = new Runnable() {
        @Override
        public void run() {
            PlayerActivity.this.updateProgress();
            PlayerActivity.this.updateTimer();
            PlayerActivity.this.handler.postDelayed(this, 250L);
        }
    };
    private final ServiceConnection connection = new ServiceConnection() {
        @Override
        public void onServiceConnected(ComponentName componentName, IBinder iBinder) {
            PlayerActivity.this.model = ((PlaybackService.LocalBinder) iBinder).service();
            PlayerActivity.this.model.observer = PlayerActivity.this.observer;
            PlayerActivity.this.openIncoming();
            PlayerActivity.this.drainPicker();
            PlayerActivity.this.render();
        }

        @Override
        public void onServiceDisconnected(ComponentName componentName) {
            PlayerActivity.this.model = null;
            PlayerActivity.this.render();
        }
    };

    void drainPicker() {
        Intent intent = this.pendingPicker;
        if (intent != null) {
            this.pendingPicker = null;
            acceptPicked(intent);
        }
    }

    @Override
    protected void onActivityResult(int i, int i2, Intent intent) {
        super.onActivityResult(i, i2, intent);
        if (i == PICK_AUDIO && i2 == -1 && intent != null) {
            acceptPicked(intent);
        }
    }

    @Override
    public void onCreate(Bundle bundle) {
        super.onCreate(bundle);
        getWindow().setStatusBarColor(BACKGROUND);
        getWindow().setNavigationBarColor(BACKGROUND);
        setVolumeControlStream(3);
        this.animationAllowed = Build.VERSION.SDK_INT < 26 || ValueAnimator.areAnimatorsEnabled();
        makeLayout();
        if (bundle == null) {
            acceptIntent(getIntent());
        } else {
            this.pendingPicker = (Intent) bundle.getParcelable("pendingPicker");
            this.pendingAudio = (Uri) bundle.getParcelable("pendingAudio");
        }
        render();
        this.bound = bindService(new Intent(this, (Class<?>) PlaybackService.class), this.connection, 1);
    }

    @Override
    protected void onSaveInstanceState(Bundle bundle) {
        super.onSaveInstanceState(bundle);
        bundle.putParcelable("pendingAudio", this.pendingAudio);
        bundle.putParcelable("pendingPicker", this.pendingPicker);
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        acceptIntent(intent);
    }

    private void acceptIntent(Intent intent) {
        if ("android.intent.action.VIEW".equals(intent.getAction())) {
            this.pendingAudio = intent.getData();
            openIncoming();
        }
    }

    public void openIncoming() {
        Uri uri;
        if (this.model == null || (uri = this.pendingAudio) == null) {
            return;
        }
        this.pendingAudio = null;
        try {
            getContentResolver().takePersistableUriPermission(uri, 1);
        } catch (SecurityException unused) {
        }
        PlaybackService playbackService = this.model;
        playbackService.open(playbackService.add(uri, null), true, 0);
    }

    private void pick() {
        Intent intent = new Intent("android.intent.action.OPEN_DOCUMENT");
        intent.setType("audio/*");
        intent.addCategory("android.intent.category.OPENABLE");
        intent.putExtra("android.intent.extra.ALLOW_MULTIPLE", true);
        try {
            startActivityForResult(intent, PICK_AUDIO);
        } catch (ActivityNotFoundException unused) {
            message("Приложение «Файлы» недоступно");
        }
    }

    private void acceptPicked(Intent intent) {
        PlaybackService playbackService = this.model;
        if (playbackService == null) {
            this.pendingPicker = intent;
            return;
        }
        int size = playbackService.tracks.size();
        ClipData clipData = intent.getClipData();
        if (clipData == null) {
            addPicked(intent.getData());
        } else {
            for (int i = 0; i < clipData.getItemCount(); i++) {
                addPicked(clipData.getItemAt(i).getUri());
            }
        }
        if (this.model.tracks.size() == size) {
            message("Новых треков нет");
        } else if (size == 0) {
            this.model.open(0, false, 0);
        } else {
            this.model.queueChanged();
        }
    }

    private void addPicked(Uri uri) {
        if (uri == null || this.model.tracks.contains(uri)) {
            return;
        }
        try {
            getContentResolver().takePersistableUriPermission(uri, 1);
            this.model.add(uri, null);
        } catch (SecurityException unused) {
            message("Не удалось сохранить доступ к файлу");
        }
    }

    public void toggle() {
        PlaybackService playbackService = this.model;
        if (playbackService == null) {
            return;
        }
        if (playbackService.tracks.isEmpty()) {
            library();
        } else {
            this.model.toggle();
        }
    }

    public void showQueue() {
        if (this.model == null) {
            return;
        }
        final Sheet sheet = new Sheet("Очередь", true);
        if (this.model.tracks.isEmpty()) {
            addRow(sheet.body, emptyState("Очередь пока пуста"), 100, 8);
        } else {
            ArrayList arrayList = new ArrayList(this.model.names);
            ListView trackList = trackList(sheet.body);
            trackList.setAdapter((ListAdapter) new ArrayAdapter<String>(this, 0, arrayList) {
                @Override
                public View getView(int i, View view, ViewGroup viewGroup) {
                    TrackRow trackRow = view instanceof TrackRow ? (TrackRow) view : PlayerActivity.this.new TrackRow();
                    boolean z = PlayerActivity.this.model != null && i == PlayerActivity.this.model.index;
                    trackRow.bind(String.format(Locale.ROOT, "%02d", Integer.valueOf(i + 1)), getItem(i), z ? "Текущий трек" : "", z);
                    return trackRow;
                }
            });
            trackList.setSelection(this.model.index);
            trackList.setOnItemClickListener((adapterView, view, i, j) -> PlayerActivity.this.selectQueueTrack(sheet, adapterView, view, i, j));
        }
        addRow(sheet.body, action("Открыть медиатеку", CYAN, PANEL, () -> PlayerActivity.this.openLibraryFromQueue(sheet)), 48, 12);
        sheet.open();
    }

    void selectQueueTrack(Sheet sheet, AdapterView adapterView, View view, int i, long j) {
        sheet.dismiss();
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.open(i, true, 0);
        }
    }

    void openLibraryFromQueue(Sheet sheet) {
        sheet.dismiss();
        library();
    }

    public void showRepeat() {
        if (this.model == null) {
            return;
        }
        boolean z = false;
        final Sheet sheet = new Sheet("Повтор", false);
        PlaybackService.Repeat[] valuesCustom = PlaybackService.Repeat.values();
        String[] strArr = {"–", "↻", "∞", "×1"};
        String[] strArr2 = {"Остановиться в конце очереди", "Начать очередь заново", "Повторять текущий трек", "Повторить один раз и продолжить очередь"};
        ScrollView scrollView = new ScrollView(this);
        scrollView.setVerticalScrollBarEnabled(false);
        LinearLayout linearLayout = new LinearLayout(this);
        boolean z2 = true;
        linearLayout.setOrientation(1);
        scrollView.addView(linearLayout);
        int length = valuesCustom.length;
        int i = 0;
        while (i < length) {
            final PlaybackService.Repeat repeat = valuesCustom[i];
            TrackRow trackRow = new TrackRow();
            int ordinal = repeat.ordinal();
            boolean z3 = repeat == this.model.repeat ? z2 : z;
            trackRow.bind(strArr[ordinal], repeat.label, strArr2[ordinal], z3);
            StringBuilder sb = new StringBuilder(String.valueOf(repeat.label));
            sb.append(". ");
            sb.append(strArr2[ordinal]);
            sb.append(z3 ? ". Выбрано" : "");
            trackRow.setContentDescription(sb.toString());
            trackRow.setOnClickListener((view) -> PlayerActivity.this.selectRepeatMode(repeat, sheet, view));
            addRow(linearLayout, trackRow, -2, 6);
            i++;
            z = false;
            z2 = true;
        }
        addRow(sheet.body, scrollView, Math.max(100, Math.min(308, getResources().getConfiguration().screenHeightDp - 160)), 2);
        sheet.open();
    }

    void selectRepeatMode(PlaybackService.Repeat repeat, Sheet sheet, View view) {
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.setRepeat(repeat);
        }
        sheet.dismiss();
    }

    public void showSleepTimer() {
        if (this.model == null) {
            return;
        }
        final Sheet sheet = new Sheet("Таймер сна", false);
        ScrollView scrollView = new ScrollView(this);
        scrollView.setVerticalScrollBarEnabled(false);
        LinearLayout linearLayout = new LinearLayout(this);
        linearLayout.setOrientation(1);
        scrollView.addView(linearLayout);
        final TextView label = label("", 15, MUTED, false);
        this.timerSheetStatus = label;
        int i = -2;
        addRow(linearLayout, label, -2, 4);
        int[] iArr = {5, PICK_AUDIO, 15, 30, 45, 60};
        int i2 = 0;
        while (i2 < 2) {
            LinearLayout linearLayout2 = new LinearLayout(this);
            int i3 = 0;
            while (i3 < 3) {
                final int i4 = iArr[(i2 * 3) + i3];
                TextView action = action(String.valueOf(i4) + " мин", TEXT, PANEL, () -> PlayerActivity.this.applySleepTimer(i4, sheet));
                LinearLayout.LayoutParams layoutParams = new LinearLayout.LayoutParams(0, -1, 1.0f);
                if (i3 > 0) {
                    layoutParams.setMarginStart(dp(8.0f));
                }
                linearLayout2.addView(action, layoutParams);
                i3++;
                i = -2;
            }
            addRow(linearLayout, linearLayout2, 48, i2 == 0 ? 16 : 8);
            i2++;
        }
        TextView action2 = action("Выключить таймер", CYAN, PANEL, () -> PlayerActivity.this.cancelSleepTimer(sheet));
        this.timerSheetStatus.setTag(action2);
        addRow(linearLayout, action2, 48, 12);
        int i5 = getResources().getConfiguration().screenHeightDp;
        LinearLayout linearLayout3 = sheet.body;
        if (i5 < 300) {
            i = Math.max(100, i5 - 108);
        }
        addRow(linearLayout3, scrollView, i, 0);
        sheet.setOnDismissListener((dialogInterface) -> PlayerActivity.this.clearTimerSheet(label, dialogInterface));
        this.shownTimerSeconds = -1L;
        updateTimer();
        sheet.open();
    }

    void applySleepTimer(int i, Sheet sheet) {
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.setTimerMinutes(i);
        }
        sheet.dismiss();
    }

    void cancelSleepTimer(Sheet sheet) {
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.setTimerMinutes(0);
        }
        sheet.dismiss();
    }

    void clearTimerSheet(TextView textView, DialogInterface dialogInterface) {
        if (this.timerSheetStatus == textView) {
            this.timerSheetStatus = null;
        }
    }

    public void updateTimer() {
        String str;
        String str2;
        PlaybackService playbackService = this.model;
        long timerRemainingMs = playbackService == null ? 0L : (playbackService.timerRemainingMs() + 999) / 1000;
        if (timerRemainingMs == this.shownTimerSeconds) {
            return;
        }
        this.shownTimerSeconds = timerRemainingMs;
        String format = timerRemainingMs == 0 ? "" : String.format(Locale.ROOT, "%d:%02d", Long.valueOf(timerRemainingMs / 60), Long.valueOf(timerRemainingMs % 60));
        DockItem dockItem = this.sleep;
        String str3 = timerRemainingMs == 0 ? "Таймер" : format;
        boolean z = timerRemainingMs > 0;
        if (timerRemainingMs == 0) {
            str = "Таймер сна";
        } else {
            str = "Таймер сна. Осталось " + format;
        }
        dockItem.setState(str3, z, str);
        TextView textView = this.timerSheetStatus;
        if (textView != null) {
            if (timerRemainingMs == 0) {
                str2 = "Музыка остановится через выбранное время.";
            } else {
                str2 = "До остановки музыки  " + format;
            }
            textView.setText(str2);
            ((View) this.timerSheetStatus.getTag()).setVisibility(timerRemainingMs <= 0 ? 8 : 0);
        }
    }

    private String audioPermission() {
        return Build.VERSION.SDK_INT >= 33 ? "android.permission.READ_MEDIA_AUDIO" : "android.permission.READ_EXTERNAL_STORAGE";
    }

    public void library() {
        if (this.model == null) {
            return;
        }
        if (checkSelfPermission(audioPermission()) == 0) {
            loadCatalog();
        } else {
            showLibraryAccess();
        }
    }

    private void showLibraryAccess() {
        final Sheet sheet = new Sheet("Медиатека", false);
        addRow(sheet.body, label("Разреши доступ к аудио, чтобы искать треки на телефоне.", 15, MUTED, false), -2, 6);
        addRow(sheet.body, action("Разрешить доступ", BACKGROUND, CYAN, () -> PlayerActivity.this.requestAudioPermission(sheet)), 48, 18);
        addRow(sheet.body, action("Выбрать файлы", CYAN, PANEL, () -> PlayerActivity.this.openFilePicker(sheet)), 48, 8);
        sheet.open();
    }

    void requestAudioPermission(Sheet sheet) {
        sheet.dismiss();
        requestPermissions(new String[]{audioPermission()}, AUDIO_PERMISSION);
    }

    void openFilePicker(Sheet sheet) {
        sheet.dismiss();
        pick();
    }

    @Override
    public void onRequestPermissionsResult(int i, String[] strArr, int[] iArr) {
        super.onRequestPermissionsResult(i, strArr, iArr);
        if (i != AUDIO_PERMISSION) {
            return;
        }
        if (iArr.length <= 0 || iArr[0] != 0) {
            showLibraryAccess();
        } else {
            loadCatalog();
        }
    }

    static final class AudioFile {
        final String search;
        final String subtitle;
        final String title;
        final Uri uri;

        AudioFile(Uri uri, String str, String str2, String str3) {
            this.uri = uri;
            this.title = str;
            this.subtitle = str2;
            this.search = (String.valueOf(str) + " " + str2 + " " + str3).toLowerCase(Locale.ROOT);
        }
    }

    private void loadCatalog() {
        Sheet sheet = new Sheet("Медиатека", true);
        addRow(sheet.body, emptyState("Ищем аудио на телефоне…"), 100, 8);
        sheet.open();
        catalogWorker.execute(() -> {
            ArrayList<AudioFile> files = new ArrayList<>();
            Uri collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI;
            String[] columns = {"_id", "title", "artist", "album", "_display_name"};
            boolean failed;
            try (Cursor cursor = getContentResolver().query(collection, columns, null, null, null)) {
                failed = cursor == null;
                if (cursor != null) while (cursor.moveToNext()) {
                    String filename = cursor.getString(4);
                    String name = cursor.getString(1);
                    String artist = cursor.getString(2);
                    String album = cursor.getString(3);
                    if (TextUtils.isEmpty(name)) name = TextUtils.isEmpty(filename) ? "Аудиофайл" : filename;
                    boolean hasArtist = !TextUtils.isEmpty(artist) && !"<unknown>".equals(artist);
                    boolean hasAlbum = !TextUtils.isEmpty(album) && !"<unknown>".equals(album);
                    String subtitle = hasArtist ? artist : "";
                    if (hasAlbum) subtitle += (hasArtist ? "  ·  " : "") + album;
                    files.add(new AudioFile(ContentUris.withAppendedId(collection, cursor.getLong(0)),
                        name, subtitle, filename == null ? "" : filename));
                }
            } catch (RuntimeException error) { failed = true; }
            Collections.sort(files, (left, right) -> left.title.compareToIgnoreCase(right.title));
            boolean error = failed;
            handler.post(() -> {
                if (isDestroyed() || isFinishing() || !sheet.isShowing()) return;
                sheet.body.removeAllViews();
                showCatalog(sheet, files, error);
            });
        });
    }

    private void showCatalog(final Sheet sheet, final ArrayList<AudioFile> arrayList, boolean z) {
        LinearLayout linearLayout = sheet.body;
        final EditText editText = new EditText(this);
        editText.setSingleLine(true);
        editText.setInputType(1);
        editText.setTextColor(TEXT);
        editText.setHintTextColor(MUTED);
        editText.setTextSize(15.0f);
        int i = 0;
        editText.setPadding(dp(16.0f), 0, dp(16.0f), 0);
        editText.setBackground(shape(PANEL, 14));
        editText.setHint("Трек, артист или альбом");
        addRow(linearLayout, editText, 50, 0);
        FrameLayout frameLayout = new FrameLayout(this);
        View emptyState = emptyState(z ? "Медиатека недоступна" : "Аудио не найдено");
        frameLayout.addView(emptyState, new FrameLayout.LayoutParams(-1, -1));
        ListView listView = new ListView(this);
        styleTrackList(listView);
        frameLayout.addView(listView, new FrameLayout.LayoutParams(-1, -1));
        LinearLayout.LayoutParams layoutParams = new LinearLayout.LayoutParams(-1, 0, 1.0f);
        layoutParams.topMargin = dp(8.0f);
        linearLayout.addView(frameLayout, layoutParams);
        listView.setEmptyView(emptyState);
        final ArrayList<AudioFile> arrayList2 = new ArrayList<>();
        final ArrayAdapter<AudioFile> arrayAdapter = new ArrayAdapter<AudioFile>(this, i, arrayList2) {
            @Override
            public View getView(int i2, View view, ViewGroup viewGroup) {
                AudioFile item = getItem(i2);
                TrackRow trackRow = view instanceof TrackRow ? (TrackRow) view : PlayerActivity.this.new TrackRow();
                trackRow.bind("♪", item.title, item.subtitle, false);
                return trackRow;
            }
        };
        listView.setAdapter((ListAdapter) arrayAdapter);
        LinearLayout linearLayout2 = new LinearLayout(this);
        linearLayout2.addView(action("Файлы", CYAN, PANEL, () -> PlayerActivity.this.pickFromCatalog(sheet)), new LinearLayout.LayoutParams(-2, -1));
        final TextView action = action("В очередь", BACKGROUND, CYAN, () -> PlayerActivity.this.appendCatalogSelection(arrayList2, sheet));
        LinearLayout.LayoutParams layoutParams2 = new LinearLayout.LayoutParams(0, -1, 1.0f);
        layoutParams2.setMarginStart(dp(8.0f));
        linearLayout2.addView(action, layoutParams2);
        addRow(linearLayout, linearLayout2, 48, 8);
        listView.setOnItemClickListener((adapterView, view, i2, j) -> PlayerActivity.this.playCatalogEntry(arrayAdapter, sheet, adapterView, view, i2, j));
        final Runnable runnable = () -> PlayerActivity.filterCatalog(editText, arrayList2, arrayList, arrayAdapter, action);
        editText.addTextChangedListener(new TextWatcher() {
            @Override
            public void afterTextChanged(Editable editable) {
            }

            @Override
            public void beforeTextChanged(CharSequence charSequence, int i2, int i3, int i4) {
            }

            @Override
            public void onTextChanged(CharSequence charSequence, int i2, int i3, int i4) {
                runnable.run();
            }
        });
        runnable.run();
    }

    void pickFromCatalog(Sheet sheet) {
        sheet.dismiss();
        pick();
    }

    void appendCatalogSelection(ArrayList<AudioFile> arrayList, Sheet sheet) {
        if (this.model == null || arrayList.isEmpty()) {
            return;
        }
        int size = this.model.tracks.size();
        Iterator it = arrayList.iterator();
        while (it.hasNext()) {
            AudioFile audioFile = (AudioFile) it.next();
            this.model.add(audioFile.uri, audioFile.title);
        }
        if (size == 0) {
            this.model.open(0, false, 0);
        } else {
            this.model.queueChanged();
        }
        sheet.dismiss();
    }

    void playCatalogEntry(ArrayAdapter<AudioFile> arrayAdapter, Sheet sheet, AdapterView adapterView, View view, int i, long j) {
        AudioFile audioFile = (AudioFile) arrayAdapter.getItem(i);
        sheet.dismiss();
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.open(playbackService.add(audioFile.uri, audioFile.title), true, 0);
        }
    }

    static void filterCatalog(EditText editText, ArrayList<AudioFile> arrayList, ArrayList<AudioFile> arrayList2, ArrayAdapter<AudioFile> arrayAdapter, TextView textView) {
        String str;
        String[] split = editText.getText().toString().trim().toLowerCase(Locale.ROOT).split("\\s+");
        arrayList.clear();
        Iterator it = arrayList2.iterator();
        while (it.hasNext()) {
            AudioFile audioFile = (AudioFile) it.next();
            int length = split.length;
            int i = 0;
            while (true) {
                if (i >= length) {
                    arrayList.add(audioFile);
                    break;
                } else {
                    if (!audioFile.search.contains(split[i])) {
                        break;
                    } else {
                        i++;
                    }
                }
            }
        }
        arrayAdapter.notifyDataSetChanged();
        textView.setEnabled(!arrayList.isEmpty());
        textView.setAlpha(arrayList.isEmpty() ? 0.42f : 1.0f);
        if (arrayList.isEmpty()) {
            str = "В очередь";
        } else {
            str = "В очередь  ·  " + arrayList.size();
        }
        textView.setText(str);
    }

    public boolean playing() {
        PlaybackService playbackService = this.model;
        return playbackService != null && playbackService.playing();
    }

    @Override
    protected void onStart() {
        super.onStart();
        this.handler.post(this.ticker);
    }

    @Override
    protected void onStop() {
        this.handler.removeCallbacks(this.ticker);
        this.artwork.stopReading();
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.save();
        }
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        PlaybackService playbackService = this.model;
        if (playbackService != null && playbackService.observer == this.observer) {
            this.model.observer = null;
        }
        if (this.bound) {
            unbindService(this.connection);
        }
        this.catalogWorker.shutdownNow();
        this.artwork.reader.close();
        super.onDestroy();
    }

    public int dp(float f) {
        return Math.round(f * getResources().getDisplayMetrics().density);
    }

    private void message(String str) {
        Toast.makeText(this, str, 0).show();
    }

    public GradientDrawable shape(int i, int i2) {
        GradientDrawable gradientDrawable = new GradientDrawable();
        gradientDrawable.setColor(i);
        gradientDrawable.setCornerRadius(dp(i2));
        return gradientDrawable;
    }

    public void pill(View view, int i, int i2) {
        view.setBackground(new RippleDrawable(ColorStateList.valueOf(872415231), shape(i, i2), null));
    }

    public TextView label(String str, int i, int i2, boolean z) {
        TextView textView = new TextView(this);
        textView.setText(str);
        textView.setTextSize(i);
        textView.setTextColor(i2);
        textView.setTypeface(Typeface.create("sans-serif", z ? 1 : 0));
        return textView;
    }

    public void addRow(LinearLayout linearLayout, View view, int i, int i2) {
        if (i >= 0) {
            i = dp(i);
        }
        LinearLayout.LayoutParams layoutParams = new LinearLayout.LayoutParams(-1, i);
        layoutParams.topMargin = dp(i2);
        linearLayout.addView(view, layoutParams);
    }

    public TextView action(String str, int i, int i2, final Runnable runnable) {
        TextView label = label(str, 14, i, true);
        label.setGravity(17);
        label.setMaxLines(2);
        label.setEllipsize(TextUtils.TruncateAt.END);
        label.setPadding(dp(12.0f), 0, dp(12.0f), 0);
        pill(label, i2, 24);
        label.setOnClickListener((view) -> runnable.run());
        return label;
    }

    private TextView emptyState(String str) {
        TextView label = label(str, 15, MUTED, false);
        label.setGravity(17);
        label.setPadding(dp(16.0f), dp(12.0f), dp(16.0f), dp(12.0f));
        return label;
    }

    private void styleTrackList(ListView listView) {
        listView.setDivider(null);
        listView.setSelector(android.R.color.transparent);
        listView.setVerticalScrollBarEnabled(false);
    }

    private ListView trackList(LinearLayout linearLayout) {
        ListView listView = new ListView(this);
        styleTrackList(listView);
        linearLayout.addView(listView, new LinearLayout.LayoutParams(-1, 0, 1.0f));
        return listView;
    }

    private final class TrackRow extends LinearLayout {
        private final TextView badge;
        private final TextView mark;
        private final TextView primary;
        private final TextView secondary;

        TrackRow() {
            super(PlayerActivity.this);
            setGravity(16);
            setMinimumHeight(PlayerActivity.this.dp(65.0f));
            setPadding(PlayerActivity.this.dp(9.0f), PlayerActivity.this.dp(7.0f), PlayerActivity.this.dp(12.0f), PlayerActivity.this.dp(7.0f));
            TextView label = PlayerActivity.this.label("", 15, PlayerActivity.CYAN, true);
            this.badge = label;
            label.setGravity(17);
            label.setBackground(PlayerActivity.this.shape(PlayerActivity.PANEL, 11));
            addView(label, new LinearLayout.LayoutParams(PlayerActivity.this.dp(39.0f), PlayerActivity.this.dp(39.0f)));
            LinearLayout linearLayout = new LinearLayout(PlayerActivity.this);
            linearLayout.setOrientation(1);
            TextView label2 = PlayerActivity.this.label("", 15, PlayerActivity.TEXT, true);
            this.primary = label2;
            TextView label3 = PlayerActivity.this.label("", 12, PlayerActivity.MUTED, false);
            this.secondary = label3;
            label2.setSingleLine(true);
            label2.setEllipsize(TextUtils.TruncateAt.END);
            label3.setMaxLines(2);
            label3.setEllipsize(TextUtils.TruncateAt.END);
            linearLayout.addView(label2);
            linearLayout.addView(label3);
            LinearLayout.LayoutParams layoutParams = new LinearLayout.LayoutParams(0, -2, 1.0f);
            layoutParams.setMarginStart(PlayerActivity.this.dp(12.0f));
            addView(linearLayout, layoutParams);
            TextView label4 = PlayerActivity.this.label("✓", 17, PlayerActivity.CYAN, true);
            this.mark = label4;
            label4.setGravity(8388629);
            addView(label4, new LinearLayout.LayoutParams(PlayerActivity.this.dp(23.0f), -2));
        }

        void bind(String str, String str2, String str3, boolean z) {
            this.badge.setText(str);
            this.primary.setText(str2);
            this.primary.setTextColor(z ? PlayerActivity.CYAN : PlayerActivity.TEXT);
            this.secondary.setText(str3);
            this.secondary.setVisibility(str3.isEmpty() ? 8 : 0);
            this.mark.setVisibility(z ? 0 : 4);
            PlayerActivity.this.pill(this, z ? -15453896 : -15854304, 15);
        }
    }

    final class Sheet extends Dialog {
        final LinearLayout body;
        private final boolean fullHeight;

        Sheet(String str, boolean z) {
            super(PlayerActivity.this);
            this.fullHeight = z;
            requestWindowFeature(1);
            LinearLayout linearLayout = new LinearLayout(PlayerActivity.this);
            linearLayout.setOrientation(1);
            linearLayout.setFocusableInTouchMode(true);
            linearLayout.setBackground(PlayerActivity.this.shape(-15854304, z ? 0 : 26));
            linearLayout.setPadding(PlayerActivity.this.dp(18.0f), PlayerActivity.this.dp(12.0f), PlayerActivity.this.dp(18.0f), PlayerActivity.this.dp(18.0f));
            LinearLayout linearLayout2 = new LinearLayout(PlayerActivity.this);
            linearLayout2.setGravity(16);
            linearLayout2.addView(PlayerActivity.this.label(str, 23, PlayerActivity.TEXT, true), new LinearLayout.LayoutParams(0, -2, 1.0f));
            TextView action = PlayerActivity.this.action("×", PlayerActivity.TEXT, PlayerActivity.PANEL, () -> PlayerActivity.Sheet.this.dismiss());
            action.setTextSize(23.0f);
            action.setPadding(0, 0, 0, 0);
            action.setContentDescription("Закрыть");
            linearLayout2.addView(action, new LinearLayout.LayoutParams(PlayerActivity.this.dp(46.0f), PlayerActivity.this.dp(46.0f)));
            PlayerActivity.this.addRow(linearLayout, linearLayout2, 50, 0);
            LinearLayout linearLayout3 = new LinearLayout(PlayerActivity.this);
            this.body = linearLayout3;
            linearLayout3.setOrientation(1);
            LinearLayout.LayoutParams layoutParams = new LinearLayout.LayoutParams(-1, z ? 0 : -2, z ? 1.0f : 0.0f);
            layoutParams.topMargin = PlayerActivity.this.dp(10.0f);
            linearLayout.addView(linearLayout3, layoutParams);
            setContentView(linearLayout);
            linearLayout.requestFocus();
            setCanceledOnTouchOutside(!z);
        }

        void open() {
            Window window = getWindow();
            window.setBackgroundDrawableResource(android.R.color.transparent);
            window.setGravity(80);
            window.addFlags(2);
            window.setDimAmount(0.64f);
            window.setSoftInputMode(19);
            show();
            int i = PlayerActivity.this.getResources().getConfiguration().screenWidthDp;
            int i2 = this.fullHeight ? 720 : 540;
            window.setLayout(i > i2 ? PlayerActivity.this.dp(i2) : -1, this.fullHeight ? -1 : -2);
        }
    }

    private void makeLayout() {
        ScrollView scrollView = new ScrollView(this);
        scrollView.setVerticalScrollBarEnabled(false);
        scrollView.setFillViewport(true);
        scrollView.setBackgroundColor(BACKGROUND);
        scrollView.setClipToPadding(false);
        if (Build.VERSION.SDK_INT >= 35) {
            scrollView.setOnApplyWindowInsetsListener((view, windowInsets) -> PlayerActivity.respectSystemInsets(view, windowInsets));
        }
        Configuration configuration = getResources().getConfiguration();
        PlayerLayout playerLayout = new PlayerLayout(configuration.screenWidthDp, configuration.screenHeightDp);
        LinearLayout linearLayout = new LinearLayout(this);
        linearLayout.setOrientation(1);
        linearLayout.setPadding(dp(playerLayout.padding), dp(13.0f), dp(playerLayout.padding), dp(18.0f));
        scrollView.addView(linearLayout, new FrameLayout.LayoutParams(configuration.screenWidthDp > 1100 ? dp(1100.0f) : -1, -2, 1));
        LinearLayout linearLayout2 = new LinearLayout(this);
        linearLayout2.setGravity(16);
        TextView label = label("NEON Music", playerLayout.padding == 14 ? AUDIO_PERMISSION : 24, TEXT, true);
        label.setLetterSpacing(-0.025f);
        linearLayout2.addView(label, new LinearLayout.LayoutParams(0, -2, 1.0f));
        linearLayout2.addView(action("Медиатека", CYAN, BACKGROUND, () -> PlayerActivity.this.library()), new LinearLayout.LayoutParams(-2, dp(44.0f)));
        addRow(linearLayout, linearLayout2, 48, 0);
        LinearLayout linearLayout3 = new LinearLayout(this);
        linearLayout3.setOrientation(!playerLayout.split ? 1 : 0);
        linearLayout3.setGravity(16);
        addRow(linearLayout, linearLayout3, -2, playerLayout.compact ? PICK_AUDIO : 12);
        this.artwork = new Artwork();
        LinearLayout linearLayout4 = new LinearLayout(this);
        linearLayout4.setOrientation(1);
        if (playerLayout.split) {
            linearLayout3.addView(this.artwork, new LinearLayout.LayoutParams(0, dp(playerLayout.artHeight), 1.18f));
            LinearLayout.LayoutParams layoutParams = new LinearLayout.LayoutParams(0, -2, 1.0f);
            layoutParams.setMarginStart(dp(18.0f));
            linearLayout3.addView(linearLayout4, layoutParams);
        } else {
            addRow(linearLayout3, this.artwork, playerLayout.artHeight, 0);
            addRow(linearLayout3, linearLayout4, -2, playerLayout.compact ? 12 : 16);
        }
        TextView label2 = label("", playerLayout.padding == 14 ? 23 : 27, TEXT, true);
        this.title = label2;
        label2.setLetterSpacing(-0.035f);
        this.title.setMaxLines(2);
        this.title.setEllipsize(TextUtils.TruncateAt.END);
        addRow(linearLayout4, this.title, -2, 0);
        TextView label3 = label("", 14, MUTED, false);
        this.status = label3;
        addRow(linearLayout4, label3, -2, 3);
        SeekBar seekBar = new SeekBar(this);
        this.seek = seekBar;
        seekBar.setProgressTintList(ColorStateList.valueOf(CYAN));
        this.seek.setThumbTintList(ColorStateList.valueOf(CYAN));
        this.seek.setProgressBackgroundTintList(ColorStateList.valueOf(-14008233));
        this.seek.setContentDescription("Позиция воспроизведения");
        this.seek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override
            public void onStartTrackingTouch(SeekBar seekBar2) {
                PlayerActivity.this.dragging = true;
            }

            @Override
            public void onStopTrackingTouch(SeekBar seekBar2) {
                PlayerActivity.this.dragging = false;
                if (PlayerActivity.this.model == null || !PlayerActivity.this.model.ready()) {
                    return;
                }
                PlayerActivity.this.model.seek(seekBar2.getProgress());
            }

            @Override
            public void onProgressChanged(SeekBar seekBar2, int i, boolean z) {
                if (z && PlayerActivity.this.model != null && PlayerActivity.this.model.ready()) {
                    if (!PlayerActivity.this.dragging) {
                        PlayerActivity.this.model.seek(i);
                    } else {
                        PlayerActivity.this.elapsed.setText(PlayerActivity.this.time(i));
                    }
                }
            }
        });
        addRow(linearLayout4, this.seek, 34, 9);
        LinearLayout linearLayout5 = new LinearLayout(this);
        this.elapsed = label("0:00", 12, MUTED, false);
        this.total = label("0:00", 12, MUTED, false);
        this.elapsed.setTypeface(Typeface.MONOSPACE);
        this.total.setTypeface(Typeface.MONOSPACE);
        linearLayout5.setPadding(dp(10.0f), 0, dp(10.0f), 0);
        linearLayout5.addView(this.elapsed, new LinearLayout.LayoutParams(0, -2, 1.0f));
        linearLayout5.addView(this.total);
        addRow(linearLayout4, linearLayout5, -2, 0);
        LinearLayout linearLayout6 = new LinearLayout(this);
        linearLayout6.setGravity(17);
        this.previous = new Control(-1, "Предыдущий трек", () -> PlayerActivity.this.previousTrack());
        this.play = new Control(0, "Воспроизвести", () -> PlayerActivity.this.toggle());
        this.next = new Control(1, "Следующий трек", () -> PlayerActivity.this.nextTrack());
        linearLayout6.addView(this.previous, new LinearLayout.LayoutParams(dp(54.0f), dp(54.0f)));
        LinearLayout.LayoutParams layoutParams2 = new LinearLayout.LayoutParams(dp(72.0f), dp(72.0f));
        layoutParams2.setMargins(dp(14.0f), 0, dp(14.0f), 0);
        linearLayout6.addView(this.play, layoutParams2);
        linearLayout6.addView(this.next, new LinearLayout.LayoutParams(dp(54.0f), dp(54.0f)));
        addRow(linearLayout4, linearLayout6, playerLayout.compact ? 74 : 76, playerLayout.compact ? 8 : 11);
        LinearLayout linearLayout7 = new LinearLayout(this);
        linearLayout7.setPadding(dp(4.0f), dp(3.0f), dp(4.0f), dp(3.0f));
        Drawable shape = shape(-15985376, 16);
        dp(1.0f);
        linearLayout7.setBackground(shape);
        this.queue = new DockItem(0, () -> PlayerActivity.this.showQueue());
        this.repeat = new DockItem(1, () -> PlayerActivity.this.showRepeat());
        DockItem dockItem = new DockItem(2, () -> PlayerActivity.this.showSleepTimer());
        this.sleep = dockItem;
        View[] viewArr = {this.queue, this.repeat, dockItem};
        for (int i = 0; i < 3; i++) {
            linearLayout7.addView(viewArr[i], new LinearLayout.LayoutParams(0, -1, 1.0f));
        }
        addRow(linearLayout4, linearLayout7, 54, playerLayout.compact ? 9 : 13);
        scrollView.setOnScrollChangeListener((view, i2, i3, i4, i5) -> PlayerActivity.this.refreshArtworkAfterScroll(view, i2, i3, i4, i5));
        setContentView(scrollView);
    }

    static WindowInsets respectSystemInsets(View view, WindowInsets windowInsets) {
        Insets insets = windowInsets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
        view.setPadding(insets.left, insets.top, insets.right, insets.bottom);
        return windowInsets;
    }

    void previousTrack() {
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.move(-1);
        }
    }

    void nextTrack() {
        PlaybackService playbackService = this.model;
        if (playbackService != null) {
            playbackService.move(1);
        }
    }

    void refreshArtworkAfterScroll(View view, int i, int i2, int i3, int i4) {
        this.artwork.invalidate();
    }

    public void render() {
        String sb;
        String str;
        String str2;
        PlaybackService playbackService = this.model;
        boolean z = false;
        boolean z2 = playbackService == null || playbackService.tracks.isEmpty();
        String str3 = z2 ? "Твоя музыка" : this.model.names.get(this.model.index);
        if (!str3.equals(this.trackTitle)) {
            boolean z3 = this.trackTitle != null && !z2 && this.animationAllowed && this.title.isShown();
            this.trackTitle = str3;
            this.title.setText(str3);
            if (z3) {
                this.title.animate().cancel();
                this.title.setTranslationY(dp(4.0f));
                this.title.setAlpha(0.65f);
                this.title.animate().alpha(1.0f).translationY(0.0f).setDuration(155L).setInterpolator(new DecelerateInterpolator(2.0f)).start();
            }
        }
        TextView textView = this.status;
        if (z2) {
            sb = "Найди треки в медиатеке";
        } else if (this.model.hint != null) {
            sb = this.model.hint;
        } else {
            StringBuilder sb2 = new StringBuilder(String.valueOf(this.model.index + 1));
            sb2.append(" / ");
            sb2.append(this.model.tracks.size());
            sb2.append("  ·  ");
            sb2.append(playing() ? "Сейчас играет" : "На паузе");
            sb = sb2.toString();
        }
        textView.setText(sb);
        DockItem dockItem = this.queue;
        if (z2) {
            str = "Очередь";
        } else {
            str = "Очередь · " + this.model.tracks.size();
        }
        if (z2) {
            str2 = "Очередь пуста";
        } else {
            str2 = "Очередь. Треков " + this.model.tracks.size();
        }
        dockItem.setState(str, false, str2);
        String[] strArr = {"Повтор выключен", "Вся очередь", "Трек по кругу", "Трек еще один раз"};
        PlaybackService playbackService2 = this.model;
        int ordinal = playbackService2 == null ? 0 : playbackService2.repeat.ordinal();
        this.repeat.setState(ordinal == 3 ? "Повтор ×1" : "Повтор", ordinal != 0, strArr[ordinal]);
        this.status.setTextColor(playing() ? CYAN : MUTED);
        updateTimer();
        this.previous.setEnabled(!z2 && this.model.canMove(-1));
        Control control = this.next;
        if (!z2 && this.model.canMove(1)) {
            z = true;
        }
        control.setEnabled(z);
        Control control2 = this.previous;
        control2.setAlpha(control2.isEnabled() ? 1.0f : 0.45f);
        Control control3 = this.next;
        control3.setAlpha(control3.isEnabled() ? 1.0f : 0.45f);
        this.play.setContentDescription(z2 ? "Медиатека" : playing() ? "Пауза" : "Воспроизвести");
        this.play.invalidate();
        this.artwork.invalidate();
        updateProgress();
    }

    public void updateProgress() {
        PlaybackService playbackService = this.model;
        boolean z = playbackService != null && playbackService.ready();
        this.seek.setEnabled(z);
        if (this.dragging) {
            return;
        }
        int duration = z ? this.model.duration() : 0;
        int position = z ? this.model.position() : 0;
        this.seek.setMax(Math.max(1, duration));
        this.seek.setProgress(position);
        this.elapsed.setText(time(position));
        this.total.setText(time(duration));
    }

    public String time(int i) {
        int max = Math.max(0, i) / 1000;
        return String.format(Locale.ROOT, "%d:%02d", Integer.valueOf(max / 60), Integer.valueOf(max % 60));
    }

    final class DockItem extends LinearLayout {
        boolean active;
        final TextView caption;
        final View icon;

        DockItem(final int i, final Runnable runnable) {
            super(PlayerActivity.this);
            setOrientation(1);
            setGravity(17);
            setFocusable(true);
            View view = new View(PlayerActivity.this) {
                private final Paint stroke = new Paint(1);
                private final RectF arc = new RectF(-5.0f, -4.0f, 5.0f, 4.0f);

                @Override
                protected void onDraw(Canvas canvas) {
                    canvas.save();
                    canvas.translate(getWidth() / 2.0f, getHeight() / 2.0f);
                    canvas.scale(getWidth() / 18.0f, getHeight() / 18.0f);
                    this.stroke.setColor(DockItem.this.active ? PlayerActivity.CYAN : PlayerActivity.MUTED);
                    this.stroke.setStrokeWidth(1.35f);
                    this.stroke.setStrokeCap(Paint.Cap.ROUND);
                    this.stroke.setStyle(Paint.Style.STROKE);
                    int i2 = i;
                    if (i2 == 0) {
                        for (int i3 = -4; i3 <= 4; i3 += 4) {
                            float f = i3;
                            canvas.drawLine(-5.0f, f, 5.0f, f, this.stroke);
                        }
                    } else if (i2 == 1) {
                        canvas.drawArc(this.arc, 211.0f, 135.0f, false, this.stroke);
                        canvas.drawLine(4.85f, -1.0f, 4.85f, -4.5f, this.stroke);
                        canvas.drawLine(4.85f, -1.0f, 1.65f, -1.0f, this.stroke);
                        canvas.drawArc(this.arc, 31.0f, 135.0f, false, this.stroke);
                        canvas.drawLine(-4.85f, 1.0f, -4.85f, 4.5f, this.stroke);
                        canvas.drawLine(-4.85f, 1.0f, -1.65f, 1.0f, this.stroke);
                    } else {
                        canvas.drawCircle(0.0f, 0.0f, 5.3f, this.stroke);
                        canvas.drawLine(0.0f, 0.0f, 0.0f, -3.0f, this.stroke);
                        canvas.drawLine(0.0f, 0.0f, 2.4f, 1.1f, this.stroke);
                    }
                    canvas.restore();
                }
            };
            this.icon = view;
            view.setImportantForAccessibility(2);
            addView(view, new LinearLayout.LayoutParams(PlayerActivity.this.dp(18.0f), PlayerActivity.this.dp(18.0f)));
            TextView label = PlayerActivity.this.label("", 12, PlayerActivity.TEXT, true);
            this.caption = label;
            label.setGravity(17);
            label.setSingleLine(true);
            label.setEllipsize(TextUtils.TruncateAt.END);
            label.setImportantForAccessibility(2);
            addView(label, new LinearLayout.LayoutParams(-1, -2));
            setOnClickListener((view2) -> runnable.run());
            setState("", false, "");
        }

        void setState(String str, boolean z, String str2) {
            if (this.active != z || getBackground() == null) {
                this.active = z;
                PlayerActivity.this.pill(this, z ? -15320509 : -15985376, 12);
                this.icon.invalidate();
            }
            this.caption.setText(str);
            this.caption.setTextColor(z ? PlayerActivity.CYAN : PlayerActivity.TEXT);
            setContentDescription(str2);
        }

        @Override
        public CharSequence getAccessibilityClassName() {
            return Button.class.getName();
        }
    }

    final class Control extends View {
        private final int direction;
        private final Paint paint;

        Control(int i, String str, final Runnable runnable) {
            super(PlayerActivity.this);
            int[] iArr;
            this.paint = new Paint(1);
            this.direction = i;
            setContentDescription(str);
            setFocusable(true);
            GradientDrawable.Orientation orientation = GradientDrawable.Orientation.TL_BR;
            if (i == 0) {
                iArr = new int[]{-2752513, -9381396, -7296525};
            } else {
                iArr = new int[]{-14075308, -15590356};
            }
            GradientDrawable gradientDrawable = new GradientDrawable(orientation, iArr);
            gradientDrawable.setCornerRadius(PlayerActivity.this.dp(40.0f));
            gradientDrawable.setStroke(PlayerActivity.this.dp(1.0f), i == 0 ? -2555905 : -12956828);
            setBackground(new RippleDrawable(ColorStateList.valueOf(872415231), gradientDrawable, null));
            setOnClickListener((view) -> runnable.run());
        }

        @Override
        protected void drawableStateChanged() {
            super.drawableStateChanged();
            if (PlayerActivity.this.animationAllowed && isLaidOut()) {
                float f = isPressed() ? 0.94f : 1.0f;
                animate().scaleX(f).scaleY(f).setDuration(120L).setInterpolator(new DecelerateInterpolator(2.0f)).start();
            }
        }

        @Override
        public CharSequence getAccessibilityClassName() {
            return Button.class.getName();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            canvas.save();
            canvas.translate(getWidth() / 2.0f, getHeight() / 2.0f);
            canvas.scale(PlayerActivity.this.dp(10.0f), PlayerActivity.this.dp(10.0f));
            this.paint.setColor(this.direction == 0 ? PlayerActivity.BACKGROUND : PlayerActivity.TEXT);
            if (this.direction == 0 && PlayerActivity.this.playing()) {
                canvas.drawRoundRect(-0.65f, -0.8f, -0.22f, 0.8f, 0.1f, 0.1f, this.paint);
                canvas.drawRoundRect(0.22f, -0.8f, 0.65f, 0.8f, 0.1f, 0.1f, this.paint);
            } else {
                float f = this.direction < 0 ? -1 : 1;
                Path path = new Path();
                float f2 = (-0.55f) * f;
                path.moveTo(f2, -0.8f);
                path.lineTo(f * 0.8f, 0.0f);
                path.lineTo(f2, 0.8f);
                path.close();
                canvas.drawPath(path, this.paint);
                if (this.direction != 0) {
                    float f3 = 0.64f * f;
                    float f4 = f * 0.88f;
                    canvas.drawRect(Math.min(f3, f4), -0.8f, Math.max(f3, f4), 0.8f, this.paint);
                }
            }
            canvas.restore();
        }
    }

    final class Artwork extends View {
        private boolean hasFrame;
        private long lastFrame;
        private int lastPosition;
        private final SharedPreferences prefs;
        private final SpectrumReader reader;
        private int revision;
        private final GlassScene scene;
        private final SpectrumReader.Frame spectrum;
        private int style;
        private final Rect visible;

        int currentIntensity() {
            int i = this.prefs.getInt("visualIntensity", 1);
            if (i < 0 || i > 2) {
                return 1;
            }
            return i;
        }

        int currentStyle() {
            return this.style;
        }

        void showSceneOptions(View view) {
            SceneOptions.show(this);
        }

        Artwork() {
            super(PlayerActivity.this);
            this.scene = new GlassScene();
            this.reader = new SpectrumReader(PlayerActivity.this);
            this.spectrum = new SpectrumReader.Frame();
            SharedPreferences preferences = PlayerActivity.this.getPreferences(0);
            this.prefs = preferences;
            this.visible = new Rect();
            this.style = Math.max(0, Math.min(GlassScene.STYLES.length - 1, preferences.getInt("visual", 0)));
            this.revision = -1;
            setFocusable(true);
            setOnClickListener((view) -> PlayerActivity.Artwork.this.showSceneOptions(view));
            this.scene.setIntensity(currentIntensity());
            updateDescription();
        }

        void applyScene(int i, int i2) {
            this.style = i;
            this.scene.setIntensity(i2);
            this.prefs.edit().putInt("visual", this.style).putInt("visualIntensity", i2).apply();
            updateDescription();
            if (PlayerActivity.this.animationAllowed) {
                animate().cancel();
                setAlpha(0.78f);
                animate().alpha(1.0f).setDuration(150L).setInterpolator(new DecelerateInterpolator(2.0f)).start();
            }
            invalidate();
        }

        @Override
        public CharSequence getAccessibilityClassName() {
            return Button.class.getName();
        }

        private void updateDescription() {
            setContentDescription("Визуализация. " + GlassScene.STYLES[this.style] + ". Сменить стиль");
        }

        void stopReading() {
            this.reader.stop();
            this.revision = -1;
            this.lastFrame = 0L;
        }

        @Override
        protected void onSizeChanged(int i, int i2, int i3, int i4) {
            this.scene.resize(i, i2, getResources().getDisplayMetrics().density);
        }

        @Override protected void onDraw(Canvas canvas) {
            boolean animate = playing() && hasWindowFocus() && getLocalVisibleRect(visible)
                && visible.height() > dp(28);
            if (animate) {
                int position = model.position();
                if (revision != model.playbackRevision || position - lastPosition > 1200 || lastPosition - position > 150) {
                    scene.reset();
                    hasFrame = false;
                    revision = model.playbackRevision;
                    reader.start(model.tracks.get(model.index), position);
                }
                lastPosition = position;
                hasFrame = reader.frame(position, spectrum);
                long now = SystemClock.uptimeMillis();
                float seconds = lastFrame == 0 ? .032f : Math.max(.001f, Math.min(.09f, (now - lastFrame) / 1000f));
                lastFrame = now;
                scene.advance(hasFrame ? spectrum : null, seconds, animationAllowed);
                postInvalidateDelayed(animationAllowed ? 16 : 80);
            } else {
                lastFrame = 0;
                if (revision != -1 && (!hasWindowFocus() || !playing())) stopReading();
                if (revision == -1 && model != null && !playing() && lastPosition > 0 && !model.ready()) {
                    scene.reset();
                    lastPosition = 0;
                    hasFrame = false;
                }
            }
            scene.draw(canvas, style, hasFrame, reader.failed());
        }

        @Override
        public void onWindowFocusChanged(boolean z) {
            super.onWindowFocusChanged(z);
            if (!z) {
                stopReading();
            }
            invalidate();
        }
    }
}
