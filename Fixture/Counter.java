package dev.pn.counter;

public class Counter extends android.app.Activity {
    public void onCreate(android.os.Bundle state) {
        super.onCreate(state);
        android.content.SharedPreferences prefs = getSharedPreferences("demo", MODE_PRIVATE);
        int n = prefs.getInt("count", 0) + (state == null ? 1 : 0);
        prefs.edit().putInt("count", n).commit();
        android.util.Log.i("PNCounter", "starts=" + n);
        android.widget.TextView label = new android.widget.TextView(this);
        label.setGravity(17);
        label.setTextSize(32);
        label.setTextColor(0xff2048ca);
        label.setText("PN Counter\n" + n);
        setContentView(label);
        String mode = getIntent().getStringExtra("mode");
        if ("crash".equals(mode)) throw new IllegalStateException("PN synthetic failure");
        if ("anr".equals(mode)) android.os.SystemClock.sleep(12000);
    }
}
