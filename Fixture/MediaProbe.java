package dev.pn.mediaprobe;

import android.app.Activity;
import android.media.*;
import android.net.Uri;
import android.os.Bundle;
import android.view.*;
import android.webkit.*;
import android.widget.*;

public final class MediaProbe extends Activity {
    private FrameLayout stage;
    private TextView status;
    private VideoView video;
    private WebView web;
    private AudioTrack audio;
    private void note(String value) {
        android.util.Log.i("PNMedia",value);
        status.setText(value);
    }
    private void stop() {
        if (audio != null) { audio.release(); audio=null; }
        if (video != null) {
            VideoView previous=video;
            video=null;
            // MediaPlayer.stop() throws in the error state. suspend() releases
            // the player without trying to stop playback first.
            previous.suspend();
        }
        stage.removeAllViews();
        if (web != null) { web.destroy(); web=null; }
    }
    @Override public void onDestroy() { stop(); super.onDestroy(); }
    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(24,60,24,24);
        status = new TextView(this);
        status.setTextSize(17);
        root.addView(status);
        for (String mode : new String[]{"Audio","Video","WebView","Stop","Alarms","Index"}) {
            Button button = new Button(this);
            button.setText(mode);
            button.setOnClickListener(v -> run(mode));
            root.addView(button);
        }
        stage = new FrameLayout(this);
        root.addView(stage,new LinearLayout.LayoutParams(-1,0,1));
        setContentView(root);
        note("PN Media Probe · offline");
        String mode = getIntent().getStringExtra("probe");
        if (mode != null) stage.postDelayed(() -> run(mode),600);
    }
    private void run(String mode) {
        try {
            android.util.Log.i("PNMedia","press="+mode);
            stop();
            note(mode);
            if ("Index".equals(mode)) {
                java.io.File f = new java.io.File(android.os.Environment.getExternalStoragePublicDirectory(
                        android.os.Environment.DIRECTORY_ALARMS), "PN-test.wav");
                note("Index requested");
                MediaScannerConnection.scanFile(this,new String[]{f.getPath()},new String[]{"audio/wav"},
                    (path,uri) -> runOnUiThread(() -> note("Index result="+(uri!=null))));
            } else if ("Alarms".equals(mode)) {
                java.io.File f = new java.io.File(android.os.Environment.getExternalStoragePublicDirectory(
                        android.os.Environment.DIRECTORY_ALARMS), "PN-test.wav");
                String state="File="+f.canRead();
                try (android.database.Cursor cursor=getContentResolver().query(
                        android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                        new String[]{"_id"}, "_display_name=?", new String[]{"PN-test.wav"}, null)) {
                    state+=" MediaStore="+(cursor==null ? "null":cursor.getCount());
                } catch (Throwable e) { state+=" MediaStore="+e.getClass().getSimpleName(); }
                try {
                    RingtoneManager r=new RingtoneManager(this);
                    r.setType(RingtoneManager.TYPE_ALARM);
                    try(android.database.Cursor rows=r.getCursor()) {
                        state+=" Alarms="+(rows==null ? "null":rows.getCount());
                    }
                } catch (Throwable e) { state+=" Alarms="+e.getClass().getSimpleName(); }
                note(state);
            } else if ("Audio".equals(mode)) {
                short[] pcm = new short[48000*4];
                for(int n=0;n<pcm.length;n++) pcm[n]=(short)(1600*Math.sin(2*Math.PI*440*n/48000)*Math.sin(Math.PI*n/pcm.length));
                AudioTrack track = new AudioTrack(AudioManager.STREAM_MUSIC,48000,AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,pcm.length*2,AudioTrack.MODE_STATIC);
                audio=track;
                note("AudioTrack written="+track.write(pcm,0,pcm.length));
                track.play();
                stage.postDelayed(() -> { if(audio==track) note("AudioTrack played="+track.getPlaybackHeadPosition()); },4500);
            } else if ("Video".equals(mode)) {
                VideoView v = new VideoView(this);
                video=v;
                stage.addView(v);
                v.setOnErrorListener((mp,what,extra) -> {
                    if (video==v) {
                        note("Video error="+what+" extra="+extra);
                        stage.post(() -> { if (video==v) stop(); });
                    }
                    return true;
                });
                v.setOnPreparedListener(mp -> { if (video==v) note("Video prepared="+mp.getDuration()); });
                v.setOnInfoListener((mp,what,extra) -> { if (video==v) note("Video info="+what); return false; });
                v.setOnCompletionListener(mp -> { if (video==v) note("Video complete"); });
                v.setVideoURI(Uri.parse("android.resource://"+getPackageName()+"/raw/pntest"));
                v.start();
                stage.postDelayed(() -> { if(video==v && v.isPlaying()) note("Video position="+v.getCurrentPosition()); },3000);
            } else if ("WebView".equals(mode)) {
                web = new WebView(this);
                web.getSettings().setAllowFileAccess(false);
                web.getSettings().setAllowContentAccess(false);
                web.getSettings().setBlockNetworkLoads(true);
                web.setWebViewClient(new WebViewClient() {
                    @Override public void onPageFinished(WebView view,String url) { if(web==view) note("WebView finished="+view.getTitle()); }
                });
                stage.addView(web);
                web.loadDataWithBaseURL(null,"<html><title>PN local</title><body style='background:#16334d;color:white'><h1>PN WebView</h1><p>Local HTML test</p></body></html>","text/html","UTF-8",null);
            }
        } catch (RuntimeException | LinkageError error) { note(mode+" failed "+error.getClass().getName()); }
    }
}
