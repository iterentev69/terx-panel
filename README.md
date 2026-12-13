# TerX Panel

Версионный выпуск для приёмки — **0.7.7**. Новый выпуск будет переведён в Latest после приёмки. Команды ниже используют канал Latest. Установщик для Ubuntu 24.04 предлагает установку и обновление.

```bash
curl -fsSLo terx-panel-install.sh https://github.com/iterentev69/terx-panel/releases/latest/download/install-terx.sh && bash terx-panel-install.sh
```

## Обновление работающей Panel

```bash
curl -fsSLo terx-panel-install.sh https://github.com/iterentev69/terx-panel/releases/latest/download/install-terx.sh &&
  bash terx-panel-install.sh update-panel --local &&
  /opt/terx/panel/terx-panel version
```

[Заметки к выпуску](https://github.com/iterentev69/terx-panel/releases/tag/v0.7.7)
