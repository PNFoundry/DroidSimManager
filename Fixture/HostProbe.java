package dev.pn.hostprobe;

import android.app.*;
import android.content.*;
import android.media.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.TimeZone;

public final class HostProbe extends Activity {
    private void note(String s) { android.util.Log.i("PNProbe", s); }
    private void fail(String stage, Exception e) { note(stage + " " + e.getClass().getName()); }
    @Override public void onCreate(Bundle b) {
        super.onCreate(b);
        note("runtime os.name=" + System.getProperty("os.name")
             + " os.arch=" + System.getProperty("os.arch")
             + " java.vm.name=" + System.getProperty("java.vm.name")
             + " mapped=" + System.mapLibraryName("jnidispatch")
             + " abi=" + android.os.Build.SUPPORTED_ABIS[0]);
        EditText editor = new EditText(this);
        editor.setHint("PN · input probe");
        editor.setGravity(Gravity.CENTER);
        setContentView(editor);
        editor.requestFocus();
        note("theme=" + (getResources().getConfiguration().uiMode & 48)
             + " locale=" + getResources().getConfiguration().getLocales().get(0)
             + " zone=" + TimeZone.getDefault().getID());
        for (String name : new String[]{"camera","audio","clipboard","bluetooth","input","location","usb",
                "biometric","fingerprint","print","notification","connectivity"}) {
            try { note("service " + name + "=" + (getSystemService(name)!=null)); }
            catch (Exception e) { fail(name,e); }
        }
        try {
            for (String action : new String[]{Intent.ACTION_OPEN_DOCUMENT, Intent.ACTION_CREATE_DOCUMENT, Intent.ACTION_SEND, Intent.ACTION_VIEW}) {
                Intent i = new Intent(action);
                if (action.equals(Intent.ACTION_VIEW)) i.setData(android.net.Uri.parse("https://example.invalid/"));
                else i.setType("text/plain");
                note("resolves " + action + "=" + (i.resolveActivity(getPackageManager())!=null));
            }
        } catch(Exception e) { fail("resolve",e); }
        try {
            File dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS);
            File file = new File(dir,"pn-synthetic.txt");
            try (FileOutputStream stream = new FileOutputStream(file)) { stream.write("PN-export".getBytes("UTF-8")); }
            note("wrote " + file);
            File imported = new File(dir,"pn-import.txt");
            if (!imported.exists()) note("import skipped (optional pn-import.txt absent)");
            else try (FileInputStream stream = new FileInputStream(imported)) {
                byte[] buf = new byte[16];
                int n = stream.read(buf);
                note("import=" + (n==9 && "PN-import".equals(new String(buf,0,n,"UTF-8"))));
            }
        } catch(Exception e) { fail("transfer",e); }
        try {
            NotificationManager m = getSystemService(NotificationManager.class);
            m.createNotificationChannel(new NotificationChannel("pn","PN probe",NotificationManager.IMPORTANCE_LOW));
            m.notify(41,new Notification.Builder(this,"pn").setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentTitle("PN probe").setContentText("Local test").build());
            note("notification count=" + m.getActiveNotifications().length);
        } catch(Exception e) { fail("notification",e); }
        if (b == null) new Thread(() -> {
            try {
                short[] pcm = new short[9600];
                for(int n=0;n<pcm.length;n++) pcm[n]=(short)(350*Math.sin(2*Math.PI*440*n/48000)*Math.sin(Math.PI*n/pcm.length));
                AudioTrack track = new AudioTrack(AudioManager.STREAM_MUSIC,48000,AudioFormat.CHANNEL_OUT_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,pcm.length*2,AudioTrack.MODE_STATIC);
                int written = track.write(pcm,0,pcm.length);
                track.play();
                Thread.sleep(450);
                note("audio state="+track.getState()+" written="+written+" played="+track.getPlaybackHeadPosition());
                track.release();
            } catch(Exception e) { fail("audio",e); }
        }).start();
        editor.postDelayed(() -> note("text matches="+editor.getText().toString().contains("PN-Тест")),7500);
    }
    @Override public boolean dispatchKeyEvent(KeyEvent e) {
        if(e.getKeyCode()==KeyEvent.KEYCODE_A) note("key A action="+e.getAction());
        return super.dispatchKeyEvent(e);
    }
    @Override public boolean dispatchGenericMotionEvent(MotionEvent e) {
        note("generic action=" + e.getActionMasked() + " source=" + e.getSource()
             + " scroll=" + e.getAxisValue(MotionEvent.AXIS_VSCROLL));
        return super.dispatchGenericMotionEvent(e);
    }
    @Override public boolean dispatchTouchEvent(MotionEvent e) {
        if (e.getActionMasked() != MotionEvent.ACTION_MOVE)
            note("touch action="+e.getActionMasked()+" pointers="+e.getPointerCount());
        return super.dispatchTouchEvent(e);
    }
}
