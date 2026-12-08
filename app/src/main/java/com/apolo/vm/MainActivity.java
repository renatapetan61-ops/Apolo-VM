package com.apolo.vm;
import android.app.Activity;
import android.app.AlertDialog;
import android.app.DownloadManager;
import android.content.Context;
import android.net.Uri;
import android.os.Bundle;
import android.os.Environment;
import android.view.Gravity;
import android.widget.*;
import org.json.JSONArray;
import org.json.JSONObject;
import java.util.Locale;

public final class MainActivity extends Activity {
    private static final String VM_KEY = "profiles";
    private LinearLayout root, vmList;
    private static final Iso[] ISOS = {
        new Iso("Ubuntu Server 24.04.5 LTS", "x86_64", "3.8 GB", "https://releases.ubuntu.com/24.04/ubuntu-24.04.5-live-server-amd64.iso"),
        new Iso("Ubuntu Server 24.04.5 LTS", "AArch64", "3.6 GB", "https://cdimage.ubuntu.com/ubuntu/releases/24.04/release/ubuntu-24.04.5-live-server-arm64.iso")
    };
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setStatusBarColor(0xff101827);
        getWindow().setNavigationBarColor(0xff101827);
        render();
    }
    private int dp(float v) { return (int)(v * getResources().getDisplayMetrics().density + 0.5f); }
    private TextView text(String value, int size, int color) {
        TextView t = new TextView(this); t.setText(value); t.setTextSize(size); t.setTextColor(color); return t;
    }
    private Button button(String label) {
        Button b = new Button(this); b.setText(label); b.setAllCaps(false);
        b.setTextColor(0xfff5f7fb);
        b.setBackgroundTintList(android.content.res.ColorStateList.valueOf(0xff2463eb));
        return b;
    }
    private void render() {
        ScrollView scroll = new ScrollView(this);
        root = new LinearLayout(this); root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(20), dp(28), dp(20), dp(32)); root.setBackgroundColor(0xff101827);
        scroll.addView(root); setContentView(scroll);
        TextView brand = text("APOLO VM", 27, 0xfff5f7fb); brand.setTypeface(null, 1); root.addView(brand);
        root.addView(text("Virtualização QEMU para Android", 14, 0xff9eacc2));
        addSection("MÁQUINAS VIRTUAIS");
        Button create = button("+  Criar máquina virtual"); root.addView(create); create.setOnClickListener(v -> createVmDialog());
        vmList = new LinearLayout(this); vmList.setOrientation(LinearLayout.VERTICAL); root.addView(vmList); refreshVms();
        addSection("LOJA DE ISOs");
        root.addView(text("Downloads diretamente dos servidores oficiais das distribuições.", 13, 0xff9eacc2));
        for (Iso iso : ISOS) addIsoCard(iso);
        addSection("MOTOR DE VIRTUALIZAÇÃO");
        TextView status = text("QEMU 10.0.2 + servidor SPICE: integração nativa em desenvolvimento. A execução será habilitada após o binário ARM64 e o cliente SPICE passarem pelos testes no dispositivo.", 13, 0xffffd18a);
        status.setPadding(dp(14), dp(12), dp(14), dp(12)); status.setBackgroundColor(0xff263246); root.addView(status);
        TextView footer = text("Apolo VM • Android ARM64 • versão 0.1.0", 11, 0xff75849b);
        footer.setPadding(0, dp(28), 0, 0); footer.setGravity(Gravity.CENTER); root.addView(footer);
    }
    private void addSection(String title) {
        TextView t = text(title, 12, 0xff75b7ff); t.setTypeface(null, 1); t.setPadding(0, dp(28), 0, dp(10)); root.addView(t);
    }
    private void addIsoCard(Iso iso) {
        LinearLayout card = new LinearLayout(this); card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(14), dp(12), dp(14), dp(10)); card.setBackgroundColor(0xff1b2638);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2); lp.bottomMargin = dp(10); root.addView(card, lp);
        TextView name = text(iso.name, 16, 0xfff5f7fb); name.setTypeface(null, 1); card.addView(name);
        card.addView(text(iso.arch + " • " + iso.size + " • Fonte oficial", 12, 0xff9eacc2));
        Button download = button("Baixar ISO"); card.addView(download); download.setOnClickListener(v -> downloadIso(iso));
    }
    private void downloadIso(Iso iso) {
        try {
            DownloadManager.Request request = new DownloadManager.Request(Uri.parse(iso.url));
            request.setTitle("Apolo VM — " + iso.name); request.setDescription("Imagem original do servidor oficial");
            request.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
            request.setAllowedOverMetered(true); request.setAllowedOverRoaming(false);
            request.setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS, iso.url.substring(iso.url.lastIndexOf('/') + 1));
            ((DownloadManager)getSystemService(Context.DOWNLOAD_SERVICE)).enqueue(request);
            Toast.makeText(this, "Download iniciado. Acompanhe nas notificações.", Toast.LENGTH_LONG).show();
        } catch (Exception e) { Toast.makeText(this, "Falha no download: " + e.getMessage(), Toast.LENGTH_LONG).show(); }
    }
    private void createVmDialog() {
        EditText name = new EditText(this); name.setHint("Nome da máquina");
        Spinner arch = new Spinner(this);
        arch.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, new String[]{"x86_64 (PC/Windows/Linux)", "AArch64 (ARM64)"}));
        LinearLayout form = new LinearLayout(this); form.setPadding(dp(20), dp(8), dp(20), 0); form.setOrientation(LinearLayout.VERTICAL);
        form.addView(name); form.addView(arch);
        new AlertDialog.Builder(this).setTitle("Nova máquina virtual").setView(form).setNegativeButton("Cancelar", null)
            .setPositiveButton("Criar perfil", (d, w) -> {
                String label = name.getText().toString().trim(); if (label.isEmpty()) label = "Minha VM";
                saveVm(label, arch.getSelectedItemPosition() == 0 ? "x86_64" : "aarch64");
            }).show();
    }
    private void saveVm(String name, String arch) {
        try {
            JSONArray data = new JSONArray(getPreferences(0).getString(VM_KEY, "[]"));
            JSONObject vm = new JSONObject(); vm.put("name", name); vm.put("arch", arch);
            vm.put("memoryMb", 2048); vm.put("cpus", 2); vm.put("disk", ""); vm.put("iso", ""); data.put(vm);
            getPreferences(0).edit().putString(VM_KEY, data.toString()).apply(); refreshVms();
        } catch (Exception e) { Toast.makeText(this, "Erro ao salvar perfil.", Toast.LENGTH_SHORT).show(); }
    }
    private void refreshVms() {
        if (vmList == null) return; vmList.removeAllViews();
        try {
            JSONArray data = new JSONArray(getPreferences(0).getString(VM_KEY, "[]"));
            if (data.length() == 0) { vmList.addView(text("Nenhuma VM criada. Crie um perfil para começar.", 13, 0xff9eacc2)); return; }
            for (int i = 0; i < data.length(); i++) {
                JSONObject vm = data.getJSONObject(i); LinearLayout card = new LinearLayout(this);
                card.setOrientation(LinearLayout.VERTICAL); card.setPadding(dp(14), dp(12), dp(14), dp(12)); card.setBackgroundColor(0xff1b2638);
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2); lp.bottomMargin = dp(10); vmList.addView(card, lp);
                TextView title = text(vm.optString("name"), 16, 0xfff5f7fb); title.setTypeface(null, 1); card.addView(title);
                card.addView(text(String.format(Locale.ROOT, "%s • %d vCPU • %d MB RAM", vm.optString("arch"), vm.optInt("cpus", 2), vm.optInt("memoryMb", 2048)), 12, 0xff9eacc2));
                Button start = button("Iniciar VM"); card.addView(start);
                start.setOnClickListener(v -> new AlertDialog.Builder(this).setTitle("QEMU ainda não integrado")
                    .setMessage("O perfil foi salvo. A inicialização será liberada após a integração e validação do QEMU 10.0.2 ARM64 e do cliente SPICE.")
                    .setPositiveButton("OK", null).show());
            }
        } catch (Exception ignored) { }
    }
    private static final class Iso {
        final String name, arch, size, url;
        Iso(String n, String a, String s, String u) { name=n; arch=a; size=s; url=u; }
    }
}
