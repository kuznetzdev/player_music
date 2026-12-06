package dev.kuznetz.neonmusic;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.media.MediaMetadata;
import android.media.MediaPlayer;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.Binder;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.SystemClock;
import android.provider.Settings;
import android.widget.Toast;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.Iterator;
import org.json.JSONArray;
import org.json.JSONException;

public final class PlaybackService extends Service {
    private static final String CHANNEL = "playback";
    private static final long MAX_TIMER_MS = 3600000;
    private static final int NOTIFICATION = 7;
    private static final String TIMER_BOOT_KEY = "playbackTimerBoot";
    private static final String TIMER_ELAPSED_KEY = "playbackTimerElapsedDeadline";
    private static final String TIMER_WALL_KEY = "playbackTimerEndsAt";
    private AudioManager audio;
    private PendingIntent contentIntent;
    private boolean continueQueue;
    private AudioFocusRequest focusRequest;
    private boolean foreground;
    String hint;
    int index;
    Runnable observer;
    private boolean playWhenReady;
    int playbackRevision;
    private MediaPlayer player;
    private boolean ready;
    private int resumePosition;
    private MediaSession session;
    private long timerDeadline;
    final ArrayList<Uri> tracks = new ArrayList<>();
    final ArrayList<String> names = new ArrayList<>();
    private final HashMap<Uri, Integer> trackPositions = new HashMap<>();
    final IBinder binder = new LocalBinder();
    Repeat repeat = Repeat.OFF;
    private final AudioManager.OnAudioFocusChangeListener focusListener = (i) -> PlaybackService.this.handleAudioFocus(i);
    private final BroadcastReceiver unplugReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (PlaybackService.this.playing() || PlaybackService.this.playWhenReady) {
                PlaybackService.this.pause();
            }
        }
    };
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable timer = () -> PlaybackService.this.expireTimerIfDue();
    private final Runnable idle = () -> PlaybackService.this.closeIdleSession();

    enum Repeat {
        OFF("Выключен"),
        QUEUE("Вся очередь"),
        TRACK("Текущий трек"),
        ONCE("Трек еще один раз");

        final String label;

        Repeat(String str) {
            this.label = str;
        }
    }

    void handleAudioFocus(int i) {
        if (i < 0) {
            if (playing() || this.playWhenReady) {
                pause();
            }
        }
    }

    void closeIdleSession() {
        if (playing() || this.playWhenReady) {
            return;
        }
        endForeground();
    }

    final class LocalBinder extends Binder {
        LocalBinder() {
        }

        PlaybackService service() {
            return PlaybackService.this;
        }
    }

    @Override
    public void onCreate() {
        super.onCreate();
        this.audio = (AudioManager) getSystemService(AudioManager.class);
        if (Build.VERSION.SDK_INT >= 26) {
            this.focusRequest = new AudioFocusRequest.Builder(1).setAudioAttributes(attributes()).setOnAudioFocusChangeListener(this.focusListener, this.handler).setWillPauseWhenDucked(true).build();
            ((NotificationManager) getSystemService(NotificationManager.class)).createNotificationChannel(new NotificationChannel(CHANNEL, "Воспроизведение", 2));
        }
        IntentFilter intentFilter = new IntentFilter("android.media.AUDIO_BECOMING_NOISY");
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(this.unplugReceiver, intentFilter, 4);
        } else {
            registerReceiver(this.unplugReceiver, intentFilter);
        }
        this.contentIntent = PendingIntent.getActivity(this, 0, new Intent(this, (Class<?>) PlayerActivity.class).setFlags(536870912), 67108864);
        MediaSession mediaSession = new MediaSession(this, "NEON Music");
        this.session = mediaSession;
        mediaSession.setSessionActivity(this.contentIntent);
        this.session.setFlags(3);
        this.session.setCallback(new MediaSession.Callback() {
            @Override
            public void onPlay() {
                PlaybackService.this.play();
            }

            @Override
            public void onPause() {
                PlaybackService.this.pause();
            }

            @Override
            public void onSeekTo(long j) {
                PlaybackService.this.seek((int) Math.max(0L, Math.min(PlaybackService.this.duration(), j)));
            }

            @Override
            public void onSkipToPrevious() {
                PlaybackService.this.move(-1);
            }

            @Override
            public void onSkipToNext() {
                PlaybackService.this.move(1);
            }

            @Override
            public void onStop() {
                PlaybackService.this.stopPlayback();
            }
        }, this.handler);
        restore();
        restoreTimer();
        if (this.tracks.isEmpty()) {
            return;
        }
        open(this.index, false, this.resumePosition);
    }

    @Override
    public IBinder onBind(Intent intent) {
        return this.binder;
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && intent.getAction() != null) {
            switch (intent.getAction()) {
                case "toggle": toggle(); break;
                case "previous": move(-1); break;
                case "next": move(1); break;
                case "stop": stopPlayback(); break;
                default: break;
            }
        }
        return START_NOT_STICKY;
    }

    private AudioAttributes attributes() {
        return new AudioAttributes.Builder().setUsage(1).setContentType(2).build();
    }

    private void restore() {
        SharedPreferences sharedPreferences = getSharedPreferences("PlayerActivity", 0);
        try {
            JSONArray jSONArray = new JSONArray(sharedPreferences.getString("tracks", "[]"));
            JSONArray jSONArray2 = new JSONArray(sharedPreferences.getString("titles", "[]"));
            for (int i = 0; i < jSONArray.length(); i++) {
                add(Uri.parse(jSONArray.getString(i)), jSONArray2.optString(i, null));
            }
        } catch (JSONException unused) {
        }
        this.index = Math.max(0, Math.min(this.tracks.size() - 1, sharedPreferences.getInt("index", 0)));
        this.resumePosition = sharedPreferences.getInt("position", 0);
        int i2 = sharedPreferences.getInt("repeat", 0);
        if (i2 < 0 || i2 >= Repeat.values().length) {
            return;
        }
        this.repeat = Repeat.values()[i2];
    }

    void save() {
        JSONArray jSONArray = new JSONArray();
        Iterator<Uri> it = this.tracks.iterator();
        while (it.hasNext()) {
            jSONArray.put(it.next().toString());
        }
        getSharedPreferences("PlayerActivity", 0).edit().putString("tracks", jSONArray.toString()).putString("titles", new JSONArray((Collection) this.names).toString()).putInt("index", this.index).putInt("position", position()).putInt("repeat", this.repeat.ordinal()).apply();
    }

    private String nameOf(Uri uri) {
        try (Cursor cursor = getContentResolver().query(uri,
                new String[]{android.provider.OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst() && cursor.getString(0) != null) {
                String filename = cursor.getString(0);
                int extension = filename.lastIndexOf('.');
                return extension > 0 ? filename.substring(0, extension) : filename;
            }
        } catch (RuntimeException ignored) { }
        return "Аудиофайл";
    }

    int add(Uri uri, String str) {
        Integer num = this.trackPositions.get(uri);
        if (num != null) {
            return num.intValue();
        }
        this.trackPositions.put(uri, Integer.valueOf(this.tracks.size()));
        this.tracks.add(uri);
        ArrayList<String> arrayList = this.names;
        if (str == null) {
            str = nameOf(uri);
        }
        arrayList.add(str);
        return this.tracks.size() - 1;
    }

    void queueChanged() {
        save();
        publish();
    }

    void setRepeat(Repeat repeat) {
        this.repeat = repeat;
        save();
        publish();
    }

    long timerRemainingMs() {
        return Math.max(0L, this.timerDeadline - SystemClock.elapsedRealtime());
    }

    void setTimerMinutes(int i) {
        long max = Math.max(0L, Math.min(MAX_TIMER_MS, i * 60000));
        armTimer(max);
        if (max == 0) {
            forgetTimer();
        } else {
            getSharedPreferences("PlayerActivity", 0).edit().putLong(TIMER_WALL_KEY, System.currentTimeMillis() + max).putLong(TIMER_ELAPSED_KEY, this.timerDeadline).putInt(TIMER_BOOT_KEY, bootCount()).apply();
        }
        publish();
    }

    private int bootCount() {
        return Settings.Global.getInt(getContentResolver(), "boot_count", -1);
    }

    private void restoreTimer() {
        SharedPreferences sharedPreferences = getSharedPreferences("PlayerActivity", 0);
        long j = sharedPreferences.getLong(TIMER_WALL_KEY, 0L);
        if (j == 0) {
            return;
        }
        int bootCount = bootCount();
        int i = sharedPreferences.getInt(TIMER_BOOT_KEY, -1);
        long currentTimeMillis = j - System.currentTimeMillis();
        if (bootCount >= 0 && i >= 0) {
            currentTimeMillis = bootCount == i ? sharedPreferences.getLong(TIMER_ELAPSED_KEY, 0L) - SystemClock.elapsedRealtime() : 0L;
        }
        if (currentTimeMillis > 0) {
            armTimer(Math.min(currentTimeMillis, MAX_TIMER_MS));
        } else {
            forgetTimer();
        }
    }

    private void forgetTimer() {
        getSharedPreferences("PlayerActivity", 0).edit().remove(TIMER_WALL_KEY).remove(TIMER_ELAPSED_KEY).remove(TIMER_BOOT_KEY).apply();
    }

    private void armTimer(long j) {
        this.handler.removeCallbacks(this.timer);
        this.timerDeadline = j > 0 ? SystemClock.elapsedRealtime() + j : 0L;
        if (j > 0) {
            this.handler.postDelayed(this.timer, j);
        }
    }

    public boolean expireTimerIfDue() {
        if (this.timerDeadline == 0 || timerRemainingMs() > 0) {
            return false;
        }
        armTimer(0L);
        forgetTimer();
        if (playing() || this.playWhenReady || this.continueQueue) {
            this.hint = "Музыка остановлена таймером";
            pause();
            endForeground();
            return true;
        }
        publish();
        return true;
    }

    boolean playing() {
        return this.ready && this.player.isPlaying();
    }

    boolean ready() {
        return this.ready;
    }

    int duration() {
        if (this.ready) {
            return Math.max(0, this.player.getDuration());
        }
        return 0;
    }

    int position() {
        return this.ready ? this.player.getCurrentPosition() : this.resumePosition;
    }

    void seek(int i) {
        if (this.ready) {
            this.player.seekTo(i);
            updateSession(i);
        }
    }

    void open(int i, boolean z, int i2) {
        open(i, z, i2, false);
    }

    private void open(int i, boolean z, final int i2, boolean z2) {
        if (i < 0 || i >= this.tracks.size()) {
            return;
        }
        if (expireTimerIfDue() && z2) {
            return;
        }
        release();
        this.playbackRevision++;
        this.index = i;
        this.resumePosition = i2;
        this.playWhenReady = z && beginForeground();
        this.hint = "Открываем трек…";
        MediaPlayer mediaPlayer = new MediaPlayer();
        this.player = mediaPlayer;
        publish();
        try {
            mediaPlayer.setAudioAttributes(attributes());
            mediaPlayer.setWakeMode(this, 1);
            mediaPlayer.setDataSource(this, this.tracks.get(this.index));
            mediaPlayer.setOnErrorListener((mediaPlayer2, i3, i4) -> PlaybackService.this.handlePlayerError(mediaPlayer2, i3, i4));
            mediaPlayer.setOnPreparedListener((mediaPlayer2) -> PlaybackService.this.handlePrepared(i2, mediaPlayer2));
            mediaPlayer.setOnSeekCompleteListener((mediaPlayer2) -> PlaybackService.this.handleSeekComplete(mediaPlayer2));
            mediaPlayer.setOnCompletionListener((mediaPlayer2) -> PlaybackService.this.handleCompletion(mediaPlayer2));
            mediaPlayer.prepareAsync();
        } catch (Exception unused) {
            playbackError();
        }
        save();
    }

    boolean handlePlayerError(MediaPlayer mediaPlayer, int i, int i2) {
        if (mediaPlayer != this.player) {
            return true;
        }
        playbackError();
        return true;
    }

    void handlePrepared(int i, MediaPlayer mediaPlayer) {
        if (mediaPlayer != this.player) {
            return;
        }
        this.ready = true;
        this.hint = null;
        if (i > 0) {
            mediaPlayer.seekTo(Math.min(i, Math.max(0, mediaPlayer.getDuration() - 1)));
        }
        if (this.playWhenReady) {
            startAudio();
        } else {
            publish();
        }
    }

    void handleSeekComplete(MediaPlayer mediaPlayer) {
        if (mediaPlayer == this.player) {
            this.playbackRevision++;
            updateSession(position());
        }
    }

    void handleCompletion(MediaPlayer mediaPlayer) {
        if (mediaPlayer == this.player) {
            completeTrack();
        }
    }

    private void completeTrack() {
        if (expireTimerIfDue() || !this.continueQueue) {
            return;
        }
        this.continueQueue = false;
        if (this.repeat == Repeat.TRACK || this.repeat == Repeat.ONCE) {
            if (this.repeat == Repeat.ONCE) {
                this.repeat = Repeat.OFF;
            }
            open(this.index, true, 0, true);
        } else if (this.index + 1 < this.tracks.size()) {
            open(this.index + 1, true, 0, true);
        } else if (this.repeat == Repeat.QUEUE) {
            open(0, true, 0, true);
        } else {
            this.player.seekTo(0);
            abandonFocus();
            publish();
            endForeground();
        }
        save();
    }

    private void playbackError() {
        release();
        abandonFocus();
        this.hint = "Файл недоступен или формат не поддерживается";
        publish();
        endForeground();
    }

    void play() {
        expireTimerIfDue();
        if (this.tracks.isEmpty() || playing()) {
            return;
        }
        if (!this.ready && this.player == null) {
            open(this.index, true, this.resumePosition);
            return;
        }
        if (beginForeground()) {
            if (this.ready) {
                startAudio();
            } else {
                this.playWhenReady = true;
                publish();
            }
        }
    }

    void toggle() {
        if (playing() || this.playWhenReady || this.continueQueue) {
            pause();
        } else {
            play();
        }
    }

    void move(int i) {
        int i2 = this.index + i;
        if (i2 >= 0 && i2 < this.tracks.size()) {
            open(i2, true, 0);
        } else {
            if (this.tracks.isEmpty() || this.repeat != Repeat.QUEUE) {
                return;
            }
            open((i2 + this.tracks.size()) % this.tracks.size(), true, 0);
        }
    }

    boolean canMove(int i) {
        int i2 = this.index + i;
        return (i2 >= 0 && i2 < this.tracks.size()) || (this.tracks.size() > 1 && this.repeat == Repeat.QUEUE);
    }

    private void startAudio() {
        int requestAudioFocus;
        if (expireTimerIfDue()) {
            return;
        }
        this.playWhenReady = false;
        this.hint = null;
        if (Build.VERSION.SDK_INT >= 26) {
            requestAudioFocus = this.audio.requestAudioFocus(this.focusRequest);
        } else {
            requestAudioFocus = this.audio.requestAudioFocus(this.focusListener, 3, 1);
        }
        if (requestAudioFocus == 1) {
            try {
                this.player.start();
                this.continueQueue = true;
            } catch (IllegalStateException unused) {
                playbackError();
                return;
            }
        } else {
            Toast.makeText(this, "Звук сейчас занят другим приложением", 0).show();
        }
        publish();
    }

    public void pause() {
        this.playWhenReady = false;
        this.continueQueue = false;
        if (playing()) {
            this.player.pause();
        }
        abandonFocus();
        publish();
        save();
    }

    public void stopPlayback() {
        pause();
        endForeground();
    }

    private void abandonFocus() {
        if (Build.VERSION.SDK_INT >= 26) {
            this.audio.abandonAudioFocusRequest(this.focusRequest);
        } else {
            this.audio.abandonAudioFocus(this.focusListener);
        }
    }

    private boolean beginForeground() {
        if (this.foreground) {
            return true;
        }
        try {
            startService(new Intent(this, (Class<?>) PlaybackService.class));
            startForeground(NOTIFICATION, notification());
            this.foreground = true;
            this.session.setActive(true);
            return true;
        } catch (IllegalStateException | SecurityException unused) {
            stopSelf();
            Toast.makeText(this, "Не удалось запустить фоновый плеер", 0).show();
            return false;
        }
    }

    private void endForeground() {
        this.handler.removeCallbacks(this.idle);
        if (this.foreground) {
            this.foreground = false;
            this.session.setActive(false);
            if (Build.VERSION.SDK_INT >= 24) {
                stopForeground(1);
            } else {
                stopForeground(true);
            }
            stopSelf();
        }
    }

    private void publish() {
        if (!this.tracks.isEmpty()) {
            this.session.setMetadata(new MediaMetadata.Builder().putString("android.media.metadata.TITLE", this.names.get(this.index)).putLong("android.media.metadata.DURATION", duration()).build());
        }
        updateSession(position());
        if (this.foreground) {
            ((NotificationManager) getSystemService(NotificationManager.class)).notify(NOTIFICATION, notification());
            this.handler.removeCallbacks(this.idle);
            if (!playing() && !this.playWhenReady) {
                this.handler.postDelayed(this.idle, 300000L);
            }
        }
        Runnable runnable = this.observer;
        if (runnable != null) {
            runnable.run();
        }
    }

    private void updateSession(int i) {
        long j = canMove(-1) ? 791L : 775L;
        if (canMove(1)) {
            j |= 32;
        }
        this.session.setPlaybackState(new PlaybackState.Builder().setActions(j).setState(playing() ? 3 : this.playWhenReady ? 6 : 2, i, playing() ? 1.0f : 0.0f).build());
    }

    private PendingIntent command(String str, int i) {
        return PendingIntent.getService(this, i, new Intent(this, (Class<?>) PlaybackService.class).setAction(str), 67108864);
    }

    private Notification notification() {
        boolean z = playing() || this.playWhenReady;
        Notification.Builder builder = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, CHANNEL) : new Notification.Builder(this);
        builder.setSmallIcon(R.drawable.media_notification).setContentTitle(this.tracks.isEmpty() ? "NEON Music" : this.names.get(this.index)).setContentIntent(this.contentIntent).setDeleteIntent(command("stop", 4)).setOnlyAlertOnce(true).setVisibility(1).setOngoing(z).addAction(new Notification.Action.Builder(android.R.drawable.ic_media_previous, "Назад", command("previous", 1)).build()).addAction(new Notification.Action.Builder(z ? android.R.drawable.ic_media_pause : android.R.drawable.ic_media_play, z ? "Пауза" : "Играть", command("toggle", 2)).build()).addAction(new Notification.Action.Builder(android.R.drawable.ic_media_next, "Вперед", command("next", 3)).build()).setStyle(new Notification.MediaStyle().setMediaSession(this.session.getSessionToken()).setShowActionsInCompactView(0, 1, 2));
        return builder.build();
    }

    private void release() {
        this.continueQueue = false;
        this.ready = false;
        this.playWhenReady = false;
        MediaPlayer mediaPlayer = this.player;
        if (mediaPlayer != null) {
            mediaPlayer.release();
            this.player = null;
        }
    }

    @Override
    public void onDestroy() {
        this.handler.removeCallbacks(this.timer);
        save();
        release();
        abandonFocus();
        endForeground();
        this.session.release();
        unregisterReceiver(this.unplugReceiver);
        super.onDestroy();
    }
}
