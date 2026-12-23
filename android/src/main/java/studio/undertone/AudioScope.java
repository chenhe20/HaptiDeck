package studio.undertone;

import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.media.AudioPlaybackCaptureConfiguration;
import android.os.Process;
import android.text.*;
import android.widget.*;
import java.io.IOException;
import java.text.Collator;
import java.util.*;

final class AudioScope {
  private static final String KEY = "allowedPlayers";
  static Set<String> read(Context c) {
    return new HashSet<>(c.getSharedPreferences("audio", 0)
        .getStringSet(KEY, Collections.emptySet()));
  }
  // Never widen an unavailable selection to the whole output.
  static void configure(Context c, Set<String> selected,
                        AudioPlaybackCaptureConfiguration.Builder config) throws IOException {
    if (selected.isEmpty()) {
      config.excludeUid(Process.myUid());
      return;
    }
    Set<Integer> ids = new HashSet<>();
    for (String name : selected) {
      try {
        int uid = c.getPackageManager().getPackageUid(name, 0);
        if (uid != Process.myUid() && uid >= Process.FIRST_APPLICATION_UID && ids.add(uid))
          config.addMatchingUid(uid);
      } catch (PackageManager.NameNotFoundException ignored) {}
    }
    if (ids.isEmpty()) throw new IOException("No selected apps installed");
  }

  static void choose(Activity host, Runnable changed) {
    boolean en = AudioService.english();
    PackageManager pm = host.getPackageManager();
    Set<String> before = read(host), selection = new HashSet<>(before);
    // Query only when the user opens the chooser. Keep names out of the WebView.
    new Thread(() -> {
      Map<String,String> names = new HashMap<>();
      Intent launch = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
      for (ResolveInfo app : pm.queryIntentActivities(launch, 0)) {
        ApplicationInfo info = app.activityInfo.applicationInfo;
        if (info.uid != Process.myUid() && info.uid >= Process.FIRST_APPLICATION_UID)
          names.put(info.packageName, app.loadLabel(pm).toString());
      }
      List<String> all = new ArrayList<>(names.keySet());
      Collator order = Collator.getInstance();
      all.sort((a,b) -> {
        int rank = Boolean.compare(before.contains(b), before.contains(a));
        return rank != 0 ? rank : order.compare(names.get(a), names.get(b));
      });
      host.runOnUiThread(() -> {
        if (host.isFinishing() || host.isDestroyed()) return;
        AlertDialog.Builder builder = new AlertDialog.Builder(host, R.style.AudioScopeTheme);
        Context themed = builder.getContext();
        LinearLayout box = new LinearLayout(themed);
        box.setOrientation(LinearLayout.VERTICAL);
        int dp = Math.round(host.getResources().getDisplayMetrics().density);
        EditText search = new EditText(themed);
        search.setHint(en ? "Search apps" : "搜索应用");
        search.setSingleLine();
        box.addView(search);
        ListView list = new ListView(themed);
        list.setChoiceMode(ListView.CHOICE_MODE_MULTIPLE);
        box.setPadding(16*dp, 0, 16*dp, 0);
        box.addView(list,-1, Math.min(330*dp, host.getResources().getDisplayMetrics().heightPixels/2));
        List<String> shown = new ArrayList<>();
        ArrayAdapter<String> adapter = new ArrayAdapter<>(themed, android.R.layout.simple_list_item_multiple_choice);
        list.setAdapter(adapter);
        Runnable refresh = () -> {
          String term = search.getText().toString().trim().toLowerCase(Locale.ROOT);
          list.clearChoices();
          shown.clear();
          adapter.setNotifyOnChange(false);
          adapter.clear();
          for (String pkg : all) {
            String name = names.get(pkg);
            if (name.toLowerCase(Locale.ROOT).contains(term)) {
              shown.add(pkg);
              adapter.add(name);
              if (selection.contains(pkg)) list.setItemChecked(shown.size()-1,true);
            }
          }
          adapter.notifyDataSetChanged();
        };
        search.addTextChangedListener(new TextWatcher() {
          public void beforeTextChanged(CharSequence v, int s, int c, int a) {}
          public void onTextChanged(CharSequence v, int s, int b, int c) {}
          public void afterTextChanged(Editable e) { refresh.run(); }
        });
        refresh.run();
        Runnable save = () -> {
          if (before.equals(selection)) return;
          host.getSharedPreferences("audio",0).edit().putStringSet(KEY, new HashSet<>(selection)).apply();
          changed.run();
        };
        AlertDialog dialog = builder.setTitle(en ? "Audio from" : "音频范围").setView(box)
            .setPositiveButton(en ? "Done" : "完成",(d,i) -> save.run())
            .setNegativeButton(android.R.string.cancel,null)
            .setNeutralButton(en ? "All apps" : "全部应用",(d,i) -> {selection.clear();save.run();})
            .show();
        Button done = dialog.getButton(AlertDialog.BUTTON_POSITIVE);
        selection.retainAll(all);
        done.setEnabled(!selection.isEmpty());
        list.setOnItemClickListener((p,v,n,id) -> {
          String pkg = shown.get(n);
          if (list.isItemChecked(n)) selection.add(pkg);
          else selection.remove(pkg);
          done.setEnabled(!selection.isEmpty());
        });
      });
    }, "HaptiDeck app list").start();
  }
}
