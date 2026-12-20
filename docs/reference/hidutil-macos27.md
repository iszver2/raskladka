# `hidutil property --get UserKeyMapping` на macOS 27

Снято 14.12.2026 на MacBook Pro M4 (Mac16,5), macOS 27.2.1 (26B131). На macOS 26.5.1 (Mac mini) формат прежний — одно значение на всю систему.

## Что изменилось

На macOS 26 команда без `--matching` печатала одно значение:

```
(null)
```

или

```
(
        {
        HIDKeyboardModifierMappingDst = 30064771181;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
```

На macOS 27 та же команда печатает таблицу: заголовок и по одному значению на каждую службу HID (на ноутбуке их около 150, число меняется от запуска к запуску):

```
RegistryID  Key                   Value
100000ab6   UserKeyMapping   (null)
100000bee   UserKeyMapping   (null)
1000009cd   UserKeyMapping   (null)
```

## После `--set` без `--matching`

Команда `hidutil property --set '{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771129,"HIDKeyboardModifierMappingDst":30064771181}]}'` печатает, как раньше:

```
UserKeyMapping:(
        {
        HIDKeyboardModifierMappingDst = 30064771181;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
```

После неё `--get` (139 служб приняли запись, 8 остались `(null)`):

```
RegistryID  Key                   Value
100000ab6   UserKeyMapping   (
        {
        HIDKeyboardModifierMappingDst = 30064771181;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
100000bee   UserKeyMapping   (
        {
        HIDKeyboardModifierMappingDst = 30064771181;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
100000a72   UserKeyMapping   (null)
```

После сброса `--set '{"UserKeyMapping":[]}'`: 139 служб — пустой список, 8 — по-прежнему `(null)`:

```
RegistryID  Key                   Value
100000ab6   UserKeyMapping   (
)
100000bee   UserKeyMapping   (
)
100000a72   UserKeyMapping   (null)
```

`--matching keyboard --get UserKeyMapping` на этом ноутбуке показывает две службы в том же табличном виде.

## Выводы для программы

- `(null)` у службы значит «значение не задано» или «служба его не принимает»; такие службы при сведении пропускаются.
- Запись ставится и снимается, как раньше, без `--matching` — сразу для всех служб.
- Не проверено: получает ли запись клавиатура, подключённая после `--set`. Поэтому программа умеет распознать «запись есть не у всех служб» и доустановить её.
- Вызов занимает около 20 мс.
