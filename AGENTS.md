# AGENTS.md — macstats-plasma

Guia rápido para agentes de IA que trabalham neste repositório.

## Visão geral

Plasmoid minimalista estilo macOS Graphite para monitoramento de sistema no KDE Plasma 6 (CPU, memória, rede, sensores sob demanda e top processos).

## Estrutura principal

- `package/contents/ui/main.qml` — Interface QML principal do widget.
- `package/contents/config/main.xml` — Esquema de configurações persistidas.
- `package/metadata.json` — Metadados do plasmoid (`com.klitra.macstats`, Plasma 6.0+).
- `install.sh` — Script de instalação do plasmoid.
- `uninstall.sh` — Script de remoção do plasmoid.

## Padrões técnicos

- QML puro baseado em `KSystemStats` / `KSysGuard`.
- Leituras de sensores devem permanecer sob demanda (`Sensors.Sensor.enabled`) para baixo consumo em repouso.
- Preservar estética minimalista estilo macOS Graphite.

## Validação obrigatória

```bash
bash -n install.sh uninstall.sh
python3 -m json.tool package/metadata.json > /dev/null
```

## Regras

- Manter mudanças focadas, sem dependências externas desnecessárias.
- Usar Conventional Commits (`feat:`, `fix:`, `docs:`, `refactor:`, `chore:`).
- Nunca incluir dados pessoais (PII), tokens ou informações privadas de máquina.
- Nunca criar ou enviar tags git sem pedido explícito do mantenedor.
