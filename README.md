# MacStats Monitor for KDE Plasma 6

A minimal, neutral **macOS Graphite-style** system monitor widget (plasmoid) for **KDE Plasma 6**, inspired by *iStat Menus* and *exelban/stats*.

Built in **100% pure QML** directly on top of KDE's native `KSystemStats` and `KSysGuard` APIs — zero Python daemons, zero shell polling scripts, and zero compilation required.

---

## Purpose / Finalidade

- **EN:** Bring a clean, distraction-free macOS menu bar telemetry experience to KDE Plasma 6. Instead of bright neon charts or nested settings dialogs, **MacStats Monitor** displays subtle monochrome Graphite metrics on your top bar and lets you **click directly on checkboxes inside the popup** to show or hide any metric in real time.
- **PT-BR:** Trazer para o KDE Plasma 6 um monitor de sistema discreto na barra superior no estilo **iStat Menus / Stats** do macOS, com cores neutras Grafite. Basta clicar no widget na barra para ver detalhes completos (CPU, RAM, GPU, VRAM, Rede, Discos e Top Processos) e **marcar ou desmarcar com um clique** exatamente o que aparece na barra superior.

---

## Features

- **Neutral macOS Graphite Aesthetic:** Crisp tabular numerals (`tnum`), soft Graphite labels, and subtle warm highlights *only* when temperature (`>= 80 °C`) or usage (`>= 88%`) gets high.
- **Instant Click-to-Pin Checkboxes (`✓`):** Toggle any metric on or off on the top bar right from the popup — no right-click settings dialogs needed. If you uncheck everything, a minimal monitor icon stays visible so you can always reopen it.
- **On-Demand Sensors (Zero Waste):** Uses `Sensors.Sensor.enabled` so hidden metrics stop polling completely while the popup is closed. Process tracking only runs while the popup is open.
- **Pin Mode (`Pin` / `Pinned`):** Keep the popup floating open while gaming, compiling, or running local AI models.
- **Graphite Sparklines:** Live 45-second rolling history graphs for **CPU**, **GPU**, and **Network (↓ / ↑)** right inside the popup.
- **Top 4 Processes (CPU / RAM):** Native `KSysGuard.ProcessDataModel` grouped by app name with a quick `CPU` / `RAM` toggle.
- **Full Hardware Auto-Detection:** Works out of the box on any Linux PC or laptop:
  - **CPU:** Usage %, average temperature, average frequency.
  - **Memory:** RAM % + used/total/free/cache + Swap.
  - **GPU (NVIDIA / AMD / Intel):** Usage %, temperature, VRAM used/total, power draw (W), core clock, and **GPU Fan Speed (%)** (NVIDIA via on-demand `nvidia-smi`; AMD via `KSystemStats`) — auto-hidden on headless/VM systems without GPU sensors.
  - **Fans (RPM):** Auto-discovers motherboard / CPU / case / AIO fans via `lm-sensors` + `KSystemStats` (hides disconnected `0 RPM` headers automatically), each with its own bar checkbox.
  - **Network:** Live download/upload speed, session totals, and auto-detected local IPv4 address.
  - **Storage:** Live disk I/O (Read/Write), combined usage, and auto-discovered individual drives (each with its own bar checkbox).
  - **Battery:** Automatically shown on laptops only.
  - **System:** Live uptime.

---

## Requirements

- **KDE Plasma 6.0+** (tested on Fedora 45 / Plasma 6.8 Wayland)
- `ksystemstats` (included by default in KDE Plasma 6)
- Optional: `lm-sensors` for CPU temperatures; GPU driver (`nvidia-smi` / `amdgpu` / `i915`) for GPU telemetry.

---

## Installation / Instalação

```bash
git clone https://github.com/klitra/macstats-plasma.git
cd macstats-plasma
chmod +x install.sh uninstall.sh
./install.sh
```

Then add it to your panel:
1. Right-click your top bar → **Add or Manage Widgets** (*Adicionar ou gerenciar widgets*)
2. Search for **MacStats Monitor** and click to add it
3. Click the widget on your top bar to explore all metrics and toggle checkboxes (`✓`)

### Upgrading

```bash
cd macstats-plasma
git pull
./install.sh
```

### Uninstalling

```bash
./uninstall.sh
```

---

## Architecture

```text
package/
├── metadata.json               # Plasma 6 Applet metadata (com.klitra.macstats)
└── contents/
    ├── config/main.xml         # Persistent user checkbox configuration
    └── ui/main.qml             # Pure QML UI + KSystemStats + ProcessDataModel + Canvas sparklines
```

---

## License

MIT — feel free to use, fork, customize, and share!
