# Como Contribuir — macstats-plasma

Obrigado por contribuir com o `macstats-plasma`!

## Fluxo de trabalho

1. Crie uma branch a partir da `main` usando prefixo semântico (`feat/...`, `fix/...`, `docs/...`, `refactor/...`).
2. Faça commits claros seguindo **Conventional Commits** (`feat:`, `fix:`, `docs:`, `chore:`).
3. Abra um Pull Request descrevendo a mudança visual/funcional e como foi validada.

## Validação local antes do PR

```bash
bash -n install.sh uninstall.sh
python3 -m json.tool package/metadata.json > /dev/null
```

Quando testar em um ambiente KDE Plasma 6:
- Reinstale o plasmoid com `./install.sh` e valide que sensores (`Sensors.Sensor.enabled`) permanecem ativos apenas sob demanda.
- Confirme compatibilidade com o visual minimalista macOS Graphite em tema claro/escuro.

## Segurança e privacidade

- Nunca comite credenciais, tokens, identificadores pessoais (PII) ou logs contendo informações privadas do sistema.
