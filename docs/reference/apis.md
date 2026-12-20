# Системные API macOS, которые использует программа

Справочник по заголовкам SDK из `docs/reference/sdk-headers/` (macOS SDK 26.5). Самих заголовков в репозитории нет: они принадлежат Apple. На Маке они лежат внутри SDK — `xcrun --show-sdk-path`, далее `System/Library/Frameworks/…` и `usr/include/…`; номера строк ниже относятся к SDK 26.5 и в другой версии могут не совпасть. Все подписи, константы и цитаты взяты только из этих файлов; рядом — файл и строка. Ссылки вида `CGEvent.h:296` означают файл по пути из таблицы ниже.

| Короткое имя | Путь относительно `docs/reference/sdk-headers/` |
|---|---|
| `CGEvent.h`, `CGEventTypes.h`, `CGEventSource.h`, `CGRemoteOperation.h` | `CoreGraphics.framework/Headers/` |
| `IOLLEvent.h` | `IOKit.framework/Headers/hidsystem/` |
| `AXUIElement.h`, `AXAttributeConstants.h`, `AXError.h` | `ApplicationServices.framework/Frameworks/HIServices.framework/Headers/` |
| `TextInputSources.h`, `CarbonEventsCore.h`, `Events.h` | `Carbon.framework/Frameworks/HIToolbox.framework/Headers/` |
| `UnicodeUtilities.h` | `CoreServices.framework/Frameworks/CarbonCore.framework/Headers/` |
| `NSPasteboard.h`, `NSStatusItem.h` | `AppKit.framework/Headers/` |
| `IOHIDUsageTables.h` | `IOKit.framework/Headers/hid/` |
| `SMAppService.h` | `ServiceManagement.framework/Headers/` |

---

## 1. Перехват событий

Назначение: создать перехватчик потока событий Quartz, включать и выключать его, получать события клавиатуры и мыши.

```c
CG_EXTERN CFMachPortRef __nullable CGEventTapCreate(CGEventTapLocation tap,
    CGEventTapPlacement place, CGEventTapOptions options,
    CGEventMask eventsOfInterest, CGEventTapCallBack callback,
    void * __nullable userInfo)
    API_AVAILABLE(macos(10.4));                                  /* CGEvent.h:296 */
CG_EXTERN void CGEventTapEnable(CFMachPortRef  tap, bool enable)
    API_AVAILABLE(macos(10.4));                                  /* CGEvent.h:327 */
CG_EXTERN bool CGEventTapIsEnabled(CFMachPortRef  tap)
    API_AVAILABLE(macos(10.4));                                  /* CGEvent.h:332 */
typedef CGEventRef __nullable (*CGEventTapCallBack)(CGEventTapProxy  proxy,
  CGEventType type, CGEventRef  event, void * __nullable userInfo); /* CGEventTypes.h:451 */
```

Перечисления (`CGEventTypes.h:402`, `410`, `417`):

```c
typedef CF_ENUM(uint32_t, CGEventTapLocation) {
  kCGHIDEventTap = 0, kCGSessionEventTap, kCGAnnotatedSessionEventTap   /* 0, 1, 2 */
};
typedef CF_ENUM(uint32_t, CGEventTapPlacement) {
  kCGHeadInsertEventTap = 0, kCGTailAppendEventTap                      /* 0, 1 */
};
typedef CF_ENUM(uint32_t, CGEventTapOptions) {
  kCGEventTapOptionDefault = 0x00000000, kCGEventTapOptionListenOnly = 0x00000001
};
```

Типы событий (`typedef CF_ENUM(uint32_t, CGEventType)` — `CGEventTypes.h:102`):

| Имя | Значение | Файл:строка |
|---|---|---|
| `kCGEventLeftMouseDown` | 1 (`NX_LMOUSEDOWN`) | `CGEventTypes.h:107`, `IOLLEvent.h:85` |
| `kCGEventRightMouseDown` | 3 (`NX_RMOUSEDOWN`) | `CGEventTypes.h:109`, `IOLLEvent.h:87` |
| `kCGEventKeyDown` | 10 (`NX_KEYDOWN`) | `CGEventTypes.h:116`, `IOLLEvent.h:106` |
| `kCGEventKeyUp` | 11 (`NX_KEYUP`) | `CGEventTypes.h:117`, `IOLLEvent.h:107` |
| `kCGEventFlagsChanged` | 12 (`NX_FLAGSCHANGED`) | `CGEventTypes.h:118`, `IOLLEvent.h:108` |
| `kCGEventOtherMouseDown` | 25 (`NX_OMOUSEDOWN`) | `CGEventTypes.h:124`, `IOLLEvent.h:100` |
| `kCGEventTapDisabledByTimeout` | `0xFFFFFFFE` (4294967294) | `CGEventTypes.h:130` |
| `kCGEventTapDisabledByUserInput` | `0xFFFFFFFF` (4294967295) | `CGEventTypes.h:131` |

Маска и её бит: `typedef uint64_t CGEventMask;` (`CGEventTypes.h:424`); `#define CGEventMaskBit(eventType) ((CGEventMask)1 << (eventType))` (`CGEventTypes.h:427`); `#define kCGEventMaskForAllEvents (~(CGEventMask)0)` (`CGEventTypes.h:430`).

**Права доступа из комментариев.** Перехватчик ставится в точке входа HID-событий в сервер, входа HID и удалённого управления в сессию, аннотирования для приложения и доставки приложению; вставляется в голову или хвост списка фильтров (`CGEvent.h:254`–`261`). Он бывает пассивным слушателем или активным фильтром; активный может пропустить, изменить или отбросить событие (`CGEvent.h:263`–`267`). В `kCGHIDEventTap` перехват разрешён только root, иначе NULL (`CGEvent.h:269`). В `kCGHIDEventTap`, `kCGSessionEventTap`, `kCGAnnotatedSessionEventTap` или на процесс события клавиатуры приходят, только если включён доступ для средств помощи (`Preferences → Accessibility`, `AXMakeProcessTrusted`); без прав биты маски очищаются, при пустой маске возвращается NULL (`CGEvent.h:272`–`279`). Перехватчик — `CFMachPortRef`; его добавляют в run loop через `CFRunLoopAddSource`, освобождение порта освобождает перехватчик, callback выполняется из этого CFRunLoop (`CGEvent.h:281`–`292`). Комментарий к `CGEventTapEnable`: перехватчики обычно включены при создании; при зависании или требовании пользователя в callback приходит `kCGEventTapDisabled...`; этот вызов включает снова (`CGEvent.h:320`–`325`).

**Что возвращает callback.** Он получает прокси, тип, входящее событие и `userInfo`; должен вернуть переданное (возможно изменённое) событие, новое событие или NULL, чтобы удалить событие (`CGEventTypes.h:436`–`442`). Переданное событие удерживается вызывающей стороной и освобождается после возврата; если вернули другое событие, оно освобождается вместе с исходным после передачи в систему (`CGEventTypes.h:444`–`449`). `kCGEventTapDisabledByTimeout`/`...ByUserInput` — «внеполосные» события, уведомляющие callback об условиях, отключивших перехватчик (`CGEventTypes.h:128`–`131`).

**Чего в заголовке нет:** функции «создать и сразу добавить в run loop», примера фильтра и срока срабатывания таймаута.

---

## 2. Поля и флаги события

Назначение: читать и записывать поля события (код клавиши, автоповтор, тип клавиатуры, пользовательские данные) и модификаторы.

```c
CG_EXTERN int64_t CGEventGetIntegerValueField(CGEventRef __nullable event,
    CGEventField field)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:211 */
CG_EXTERN void CGEventSetIntegerValueField(CGEventRef __nullable event,
    CGEventField field, int64_t value)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:226 */
CG_EXTERN CGEventFlags CGEventGetFlags(CGEventRef __nullable event)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:177 */
CG_EXTERN void CGEventSetFlags(CGEventRef __nullable event, CGEventFlags flags)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:182 */
```

`CGEventSetIntegerValueField`: перед вызовом тип события задаётся типизированной функцией создания или `CGEventSetType`; для планшетного мышиного события сначала задаётся `kCGMouseEventSubtype` значением `kCGEventMouseSubtypeTabletPoint`/`...Proximity` (`CGEvent.h:215`–`224`).

Поля `CGEventField` (`CGEventTypes.h:138`):

| Имя | Значение | Файл:строка | Комментарий Apple |
|---|---|---|---|
| `kCGKeyboardEventAutorepeat` | 8 | `CGEventTypes.h:178` | Ненулевое, если это автоповтор нажатия (`:176`). |
| `kCGKeyboardEventKeycode` | 9 | `CGEventTypes.h:182` | Виртуальный код key-down/key-up (`:180`). |
| `kCGKeyboardEventKeyboardType` | 10 | `CGEventTypes.h:186` | Идентификатор типа клавиатуры (`:184`). |
| `kCGEventSourceUserData` | 42 | `CGEventTypes.h:356` | Пользовательские данные источника, до 64 бит (`:354`). |

Флаги `CGEventFlags` (`CGEventTypes.h:82`–`95`; общий комментарий `:78`–`81`: состояние модификаторов на момент создания события и другие состояния, неописанные биты зарезервированы):

| Маска | `NX_…` | Десятичное | Файл:строка |
|---|---|---|---|
| `kCGEventFlagMaskAlphaShift` | `0x00010000` | 65536 | `CGEventTypes.h:84`, `IOLLEvent.h:241` |
| `kCGEventFlagMaskShift` | `0x00020000` | 131072 | `CGEventTypes.h:85`, `IOLLEvent.h:242` |
| `kCGEventFlagMaskControl` | `0x00040000` | 262144 | `CGEventTypes.h:86`, `IOLLEvent.h:243` |
| `kCGEventFlagMaskAlternate` | `0x00080000` | 524288 | `CGEventTypes.h:87`, `IOLLEvent.h:244` |
| `kCGEventFlagMaskCommand` | `0x00100000` | 1048576 | `CGEventTypes.h:88`, `IOLLEvent.h:245` |
| `kCGEventFlagMaskNumericPad` | `0x00200000` | 2097152 | `CGEventTypes.h:95`, `IOLLEvent.h:246` |
| `kCGEventFlagMaskSecondaryFn` | `0x00800000` | 8388608 | `CGEventTypes.h:92`, `IOLLEvent.h:248` |

Цифровой блок описан отдельно: маска определяет клавиши области numeric keypad расширенных клавиатур (`CGEventTypes.h:94`).

**Чего в заголовке нет:** отдельного флага Caps Lock — только `kCGEventFlagMaskAlphaShift`; пояснения связи `CGEventFlags` с `CGEventSourceFlagsState`.

---

## 3. Создание и отправка событий

Назначение: собрать событие клавиатуры, задать строку Unicode, источник и отправить в поток.

```c
CG_EXTERN CGEventRef __nullable CGEventCreateKeyboardEvent(
    CGEventSourceRef __nullable source,
    CGKeyCode virtualKey, bool keyDown)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:79 */
CG_EXTERN void CGEventPost(CGEventTapLocation tap, CGEventRef __nullable event)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:353 */
CG_EXTERN void CGEventKeyboardGetUnicodeString(CGEventRef __nullable event,
    UniCharCount maxStringLength, UniCharCount *__nullable actualStringLength,
    UniChar * __nullable unicodeString)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:191 */
CG_EXTERN void CGEventKeyboardSetUnicodeString(CGEventRef __nullable event,
    UniCharCount stringLength, const UniChar * __nullable unicodeString)
    API_AVAILABLE(macos(10.4));                                   /* CGEvent.h:205 */
CG_EXTERN CGEventSourceRef __nullable CGEventSourceCreate(
    CGEventSourceStateID stateID)
    API_AVAILABLE(macos(10.4));                                   /* CGEventSource.h:57 */
CG_EXTERN void CGEventSourceSetUserData(CGEventSourceRef __nullable source,
    int64_t userData)
    API_AVAILABLE(macos(10.4));                                   /* CGEventSource.h:170 */
CG_EXTERN void CGEventSourceSetLocalEventsSuppressionInterval(
    CGEventSourceRef __nullable source, CFTimeInterval seconds)
    API_AVAILABLE(macos(10.4));                                   /* CGEventSource.h:236 */
```

Комментарии: `CGEventCreateKeyboardEvent` — источник может быть NULL или взят из другого события; по виртуальному коду создаются key down, key up или flags changed; для символа надо передать все нажатия (SHIFT, CONTROL, OPTION, COMMAND) и отпускания (`CGEvent.h:63`–`77`). `CGEventPost` отправляет событие непосредственно перед перехватчиками этой точки, и событие проходит через них (`CGEvent.h:347`–`351`). `CGEventKeyboardGetUnicodeString` при NULL-строке или нулевой длине всё равно возвращает фактическое число символов (`CGEvent.h:185`–`189`). `CGEventKeyboardSetUnicodeString` по умолчанию переводит виртуальный код в строку по ID клавиатуры из источника; функция переопределяет строку; фреймворки могут игнорировать её и переводить сами (`CGEvent.h:196`–`203`). `CGEventSourceSetUserData` задаёт 64 бита пользовательских данных для всех событий источника; их можно задать и отдельному событию через `CGEventGetIntegerValueField` (`CGEventSource.h:163`–`168`). `CGEventSourceSetLocalEventsSuppressionInterval` задаёт интервал в секундах, в течение которого локальные аппаратные события могут подавляться после отправки события; по умолчанию 0.25 с (`CGEventSource.h:228`–`234`).

`CGEventSourceStateID` (`CGEventTypes.h:480`–`483`): `kCGEventSourceStatePrivate = -1`, `kCGEventSourceStateCombinedSessionState = 0`, `kCGEventSourceStateHIDSystemState = 1`. Комментарий: Combined — суммарное состояние источников текущей сессии входа, HID — суммарное состояние аппаратных источников HID, Private — независимая таблица состояния и уникальный ID для специализированных программ (`CGEventSource.h:29`–`48`).

**Ограничения строки Unicode:** в комментарии к `CGEventKeyboardSetUnicodeString` ограничение не названо; есть только `UniCharCount stringLength`. У Get есть `maxStringLength` и выходной `actualStringLength`.

**Чего в заголовке нет:** предела длины в Set, требований к завершающему нулю и поведения при `stringLength == 0`.

---

## 4. Права доступа

Назначение: проверить и запросить доступ к прослушиванию и синтезу событий, а также доверие Accessibility.

```c
CG_EXTERN bool CGPreflightListenEventAccess(void) API_AVAILABLE(macos(10.15)); /* CGEvent.h:399 */
CG_EXTERN bool CGRequestListenEventAccess(void) API_AVAILABLE(macos(10.15));   /* CGEvent.h:402 */
CG_EXTERN bool CGPreflightPostEventAccess(void) API_AVAILABLE(macos(10.15));   /* CGEvent.h:405 */
CG_EXTERN bool CGRequestPostEventAccess(void) API_AVAILABLE(macos(10.15));     /* CGEvent.h:408 */
extern Boolean AXIsProcessTrustedWithOptions (CFDictionaryRef __nullable options) CF_AVAILABLE_MAC(10_9); /* AXUIElement.h:64 */
extern CFStringRef kAXTrustedCheckOptionPrompt CF_AVAILABLE_MAC(10_9);         /* AXUIElement.h:66 */
extern Boolean AXIsProcessTrusted (void) CF_AVAILABLE_MAC(10_4);               /* AXUIElement.h:74 */
```

Комментарии: Preflight проверяет наличие доступа (прослушивание — `CGEvent.h:398`, синтез — `CGEvent.h:404`); Request запрашивает его при отсутствии, потенциально показывая запрос (`CGEvent.h:401`, `CGEvent.h:407`). `AXIsProcessTrustedWithOptions` возвращает, является ли процесс доверенным клиентом Accessibility; ключ `kAXTrustedCheckOptionPrompt` со значением `CFBooleanRef` указывает, будет ли пользователь уведомлён, если процесс не доверен; запрос показывается асинхронно и не влияет на результат (`AXUIElement.h:54`–`64`). `AXIsProcessTrusted` делает то же без опций (`AXUIElement.h:68`–`74`). `AXAPIEnabled` объявлена устаревшей в пользу `AXIsProcessTrustedWithOptions` (`AXUIElement.h:49`).

**Чего в заголовке нет:** в `CGRemoteOperation.h` нет ни одной из четырёх CG-функций — все только в `CGEvent.h`; нет значения строки `kAXTrustedCheckOptionPrompt`.

---

## 5. Источники ввода (Text Input Sources)

Назначение: получить раскладки и методы ввода, прочитать свойства, выбрать источник, узнать об изменениях.

```c
extern void * 
TISGetInputSourceProperty(
  TISInputSourceRef   inputSource,
  CFStringRef         propertyKey)                            AVAILABLE_MAC_OS_X_VERSION_10_5_AND_LATER; /* TextInputSources.h:718 */
extern CFArrayRef 
TISCreateInputSourceList(
  CFDictionaryRef   properties,
  Boolean           includeAllInstalled)                      AVAILABLE_MAC_OS_X_VERSION_10_5_AND_LATER; /* TextInputSources.h:775 */
extern TISInputSourceRef 
TISCopyCurrentKeyboardInputSource(void)                       AVAILABLE_MAC_OS_X_VERSION_10_5_AND_LATER; /* TextInputSources.h:798 */
extern TISInputSourceRef 
TISCopyCurrentKeyboardLayoutInputSource(void)                 AVAILABLE_MAC_OS_X_VERSION_10_5_AND_LATER; /* TextInputSources.h:818 */
extern TISInputSourceRef 
TISCopyCurrentASCIICapableKeyboardLayoutInputSource(void)     AVAILABLE_MAC_OS_X_VERSION_10_5_AND_LATER; /* TextInputSources.h:867 */
extern OSStatus 
TISSelectInputSource(TISInputSourceRef inputSource)           AVAILABLE_MAC_OS_X_VERSION_10_5_AND_LATER; /* TextInputSources.h:984 */
```

- `TISGetInputSourceProperty` возвращает указатель типа, соответствующего ключу (обычно `CFTypeRef`, в одном случае `IconRef`); NULL, если свойство отсутствует/недопустимо; объект по правилу Get не освобождается без предварительного retain (`TextInputSources.h:703`–`711`).
- `TISCreateInputSourceList` — снимок подходящих источников; `includeAllInstalled = true` включает установленные, но выключенные; при `properties == NULL` и большом числе источников возможен расход памяти до 120K на кэш; рекомендуется сначала вызвать с `false`, затем при необходимости с `true` (`TextInputSources.h:730`–`752`).
- `TISCopyCurrentKeyboardInputSource` — копия текущего выбранного источника (`TextInputSources.h:789`–`791`).
- `TISCopyCurrentKeyboardLayoutInputSource` — если выбран источник-раскладка, возвращает её; если метод ввода или режим — используемую им раскладку (`TextInputSources.h:805`–`811`).
- `TISCopyCurrentASCIICapableKeyboardLayoutInputSource` — самая недавно использованная ASCII-совместимая раскладка; если такой не было — выбранная Setup Assistant; используется методами ввода без явного override; отличается от `...KeyboardInputSource`, которая может вернуть не раскладку (`TextInputSources.h:846`–`860`).
- `TISSelectInputSource` — для выбираемой раскладки делает её текущей и снимает выбор с предыдущей; для palette обычно показывает палитру, для ink включает и выбирает; для уже выбранного ничего не делает; нужны `IsSelectCapable` и `IsEnabled` (для режима — включённый родитель); возвращает `paramErr`, если источник не выбирается, иначе `noErr` (`TextInputSources.h:957`–`977`).

Свойства:

| Имя | Тип | Файл:строка | Комментарий Apple |
|---|---|---|---|
| `kTISPropertyInputSourceCategory` | `CFStringRef` | `TextInputSources.h:176` | Категория; значения — `kTISCategoryKeyboardInputSource`, `...PaletteInputSource`, `...InkInputSource` (`:160`–`169`). |
| `kTISPropertyInputSourceType` | `CFStringRef` | `TextInputSources.h:196` | Тип; значения — `kTISTypeKeyboardLayout`, `...InputMethodWithoutModes`, `...InputMethodModeEnabled`, `...InputMode`, `kTISTypeCharacterPalette`, `kTISTypeKeyboardViewer`, `kTISTypeInk` (`:178`–`189`). |
| `kTISPropertyInputSourceIsASCIICapable` | `CFBooleanRef` | `TextInputSources.h:209` | Считает ли источник себя ASCII-совместимым (`:198`–`202`). |
| `kTISPropertyInputSourceIsSelectCapable` | `CFBooleanRef` | `TextInputSources.h:285` | Может ли быть программно выбран; статическое свойство (`:248`–`257`). |
| `kTISPropertyInputSourceIsEnabled` | `CFBooleanRef` | `TextInputSources.h:298` | Включён ли сейчас (`:287`–`291`). |
| `kTISPropertyInputSourceID` | `CFStringRef` | `TextInputSources.h:339` | Уникальное reverse-DNS имя; для раскладок обычно `com.company.keyboardlayout.name`, напр. `com.apple.keyboardlayout.US` (`:313`–`332`). |
| `kTISPropertyLocalizedName` | `CFStringRef` | `TextInputSources.h:398` | Локализованное имя для UI; лучшее совпадение локализации, возможен откат к нелокализованному (`:381`–`391`). |
| `kTISPropertyInputSourceLanguages` | `CFArrayRef` из `CFStringRef` | `TextInputSources.h:429` | Коды языков BCP 47, первый — язык источника; если языка нет (Unicode Hex Input), первый код — пустая строка; нельзя в фильтре `TISCreateInputSourceList` (`:406`–`422`). |
| `kTISPropertyUnicodeKeyLayoutData` | `CFDataRef` | `TextInputSources.h:451` | Данные `'uchr'` в native-endian; NULL, если это не раскладка или есть только `'KCHR'`; нельзя в фильтре (`:431`–`444`). |

`kTISCategoryKeyboardInputSource` (`TextInputSources.h:530`) включает раскладки, методы ввода и режимы; установлен хотя бы один источник, ровно один выбран, новый выбор снимает предыдущий (`:512`–`523`). `kTISTypeKeyboardLayout` (`TextInputSources.h:584`) принадлежит этой категории (`:570`–`577`).

Уведомления: `kTISNotifySelectedKeyboardInputSourceChanged` (`TextInputSources.h:1091`) — CF distributed notification об изменении выбранного источника (`:1080`–`1084`); `kTISNotifyEnabledKeyboardInputSourcesChanged` (`TextInputSources.h:1104`) — об изменении набора включённых (`:1093`–`1097`).

**Потоки и доставка.** «TextInputSources API is not thread safe»: в UI-приложении API вызывается в главном потоке; в не-UI (командная строка или launchagent без event loop) нельзя вызывать из нескольких потоков одновременно (`TextInputSources.h:103`–`106`). Уведомления — CF distributed; при включении/отключении источника пользователем или программно публикуется `kTISNotifyEnabledKeyboardInputSourcesChanged` (`TextInputSources.h:929`–`932`).

**Чего в заголовке нет:** центра/функции подписки на уведомления и требований к потоку доставки distributed notification; функции «найти раскладку по ID» — только список с фильтром.

---

## 6. Перевод клавиши в символ

Назначение: по виртуальному коду, действию и модификаторам получить строку Unicode из данных `'uchr'`.

```c
extern OSStatus UCKeyTranslate(
  const UCKeyboardLayout *  keyLayoutPtr,
  UInt16                    virtualKeyCode,
  UInt16                    keyAction,
  UInt32                    modifierKeyState,
  UInt32                    keyboardType,
  OptionBits                keyTranslateOptions,
  UInt32 *                  deadKeyState,
  UniCharCount              maxStringLength,
  UniCharCount *            actualStringLength,
  UniChar                   unicodeString[])  __OSX_AVAILABLE_STARTING(__MAC_10_0, __IPHONE_NA); /* UnicodeUtilities.h:556 */
```

Параметры (`UnicodeUtilities.h:533`–`554`): `keyLayoutPtr` — указатель на первый элемент ресурса `'uchr'`, блокировать не нужно (функция не двигает память); `virtualKeyCode` — 16-битный код, для ADB 0–127; `keyAction` — действие (`:255`–`264`); `modifierKeyState` — 32-битная маска, в заголовке предлагается `((EventRecord.modifiers) >> 8) & 0xFF` (`:540`–`541`); `keyboardType` — тип физической клавиатуры, можно взять из `LMGetKbdType` (`:543`); `keyTranslateOptions` — маска опций (`:545`); `deadKeyState` — указатель на 32-битное значение, инициализированное нулём, для состояния мёртвой клавиши (`:547`); `maxStringLength` — размер буфера, до 255, хотя больше 4 символов редко (`:549`); `actualStringLength` — фактическое число символов (`:551`); `unicodeString` — буфер результата (`:553`). Возврат: `paramErr` при NULL `keyLayoutPtr`, неверном `'uchr'`, неверных `virtualKeyCode`/`keyAction` или NULL-выходах; `kUCOutputBufferTooSmall` (-25340) при длине больше `maxStringLength` (`:554`).

Общий комментарий: использование `UCKeyTranslate` не поощряется, вместо неё предлагается `NSEvent charactersByApplyingModifiers:`; функция переводит комбинацию кода и модификаторов в последовательность до 255 символов, может обновлять состояние мёртвой клавиши и поддерживает несколько мёртвых клавиш (`:521`–`522`).

Константы (`UnicodeUtilities.h:259`–`278`): `kUCKeyActionDown = 0` (key down), `kUCKeyActionUp = 1` (key up), `kUCKeyActionAutoKey = 2` (auto-key down), `kUCKeyActionDisplay = 3` (информация для отображения, как в Key Caps); `kUCKeyTranslateNoDeadKeysBit = 0` («Prevents setting any new dead-key states»); `kUCKeyTranslateNoDeadKeysMask = 1L << kUCKeyTranslateNoDeadKeysBit` = 1.

Модификаторы `Events.h` (биты `:106`–`118`, значения `:120`–`131`):

| Имя | Значение | Десятичное | Файл:строка |
|---|---|---|---|
| `cmdKey` | `1 << 8` = `0x0100` | 256 | `Events.h:123` |
| `shiftKey` | `1 << 9` = `0x0200` | 512 | `Events.h:124` |
| `alphaLock` | `1 << 10` = `0x0400` | 1024 | `Events.h:125` |
| `optionKey` | `1 << 11` = `0x0800` | 2048 | `Events.h:126` |
| `controlKey` | `1 << 12` = `0x1000` | 4096 | `Events.h:127` |

`modifierKeyState` по заголовку: исходная маска `EventModifiers` (`UInt16`) содержит биты `cmdKeyBit`…`controlKeyBit`; для `UCKeyTranslate` комментарий предписывает сдвиг вправо на 8 и маску `0xFF` (`UnicodeUtilities.h:540`–`541`).

Виртуальные коды `kVK_*` (`Events.h:197`–`319`; справочно: имена с «ANSI» даны по позиции на ANSI-клавиатуре US, на других раскладках клавиша с 'A' может дать другой код — `Events.h:185`–`195`):

| Имя | Знач. | Файл:строка | Имя | Знач. | Файл:строка | Имя | Знач. | Файл:строка |
|---|---|---|---|---|---|---|---|---|
| `kVK_ANSI_A` | 0 | `Events.h:197` | `kVK_ANSI_S` | 1 | `Events.h:198` | `kVK_ANSI_D` | 2 | `Events.h:199` |
| `kVK_ANSI_F` | 3 | `Events.h:200` | `kVK_ANSI_H` | 4 | `Events.h:201` | `kVK_ANSI_G` | 5 | `Events.h:202` |
| `kVK_ANSI_Z` | 6 | `Events.h:203` | `kVK_ANSI_X` | 7 | `Events.h:204` | `kVK_ANSI_C` | 8 | `Events.h:205` |
| `kVK_ANSI_V` | 9 | `Events.h:206` | `kVK_ANSI_B` | 11 | `Events.h:207` | `kVK_ANSI_Q` | 12 | `Events.h:208` |
| `kVK_ANSI_W` | 13 | `Events.h:209` | `kVK_ANSI_E` | 14 | `Events.h:210` | `kVK_ANSI_R` | 15 | `Events.h:211` |
| `kVK_ANSI_Y` | 16 | `Events.h:212` | `kVK_ANSI_T` | 17 | `Events.h:213` | `kVK_ANSI_1` | 18 | `Events.h:214` |
| `kVK_ANSI_2` | 19 | `Events.h:215` | `kVK_ANSI_3` | 20 | `Events.h:216` | `kVK_ANSI_4` | 21 | `Events.h:217` |
| `kVK_ANSI_6` | 22 | `Events.h:218` | `kVK_ANSI_5` | 23 | `Events.h:219` | `kVK_ANSI_Equal` | 24 | `Events.h:220` |
| `kVK_ANSI_9` | 25 | `Events.h:221` | `kVK_ANSI_7` | 26 | `Events.h:222` | `kVK_ANSI_Minus` | 27 | `Events.h:223` |
| `kVK_ANSI_8` | 28 | `Events.h:224` | `kVK_ANSI_0` | 29 | `Events.h:225` | `kVK_ANSI_RightBracket` | 30 | `Events.h:226` |
| `kVK_ANSI_O` | 31 | `Events.h:227` | `kVK_ANSI_U` | 32 | `Events.h:228` | `kVK_ANSI_LeftBracket` | 33 | `Events.h:229` |
| `kVK_ANSI_I` | 34 | `Events.h:230` | `kVK_ANSI_P` | 35 | `Events.h:231` | `kVK_ANSI_L` | 37 | `Events.h:232` |
| `kVK_ANSI_J` | 38 | `Events.h:233` | `kVK_ANSI_Quote` | 39 | `Events.h:234` | `kVK_ANSI_K` | 40 | `Events.h:235` |
| `kVK_ANSI_Semicolon` | 41 | `Events.h:236` | `kVK_ANSI_Backslash` | 42 | `Events.h:237` | `kVK_ANSI_Comma` | 43 | `Events.h:238` |
| `kVK_ANSI_Slash` | 44 | `Events.h:239` | `kVK_ANSI_N` | 45 | `Events.h:240` | `kVK_ANSI_M` | 46 | `Events.h:241` |
| `kVK_ANSI_Period` | 47 | `Events.h:242` | `kVK_ANSI_Grave` | 50 | `Events.h:243` | `kVK_ANSI_KeypadDecimal` | 65 | `Events.h:244` |
| `kVK_ANSI_KeypadMultiply` | 67 | `Events.h:245` | `kVK_ANSI_KeypadPlus` | 69 | `Events.h:246` | `kVK_ANSI_KeypadClear` | 71 | `Events.h:247` |
| `kVK_ANSI_KeypadDivide` | 75 | `Events.h:248` | `kVK_ANSI_KeypadEnter` | 76 | `Events.h:249` | `kVK_ANSI_KeypadMinus` | 78 | `Events.h:250` |
| `kVK_ANSI_KeypadEquals` | 81 | `Events.h:251` | `kVK_ANSI_Keypad0` | 82 | `Events.h:252` | `kVK_ANSI_Keypad1` | 83 | `Events.h:253` |
| `kVK_ANSI_Keypad2` | 84 | `Events.h:254` | `kVK_ANSI_Keypad3` | 85 | `Events.h:255` | `kVK_ANSI_Keypad4` | 86 | `Events.h:256` |
| `kVK_ANSI_Keypad5` | 87 | `Events.h:257` | `kVK_ANSI_Keypad6` | 88 | `Events.h:258` | `kVK_ANSI_Keypad7` | 89 | `Events.h:259` |
| `kVK_ANSI_Keypad8` | 91 | `Events.h:260` | `kVK_ANSI_Keypad9` | 92 | `Events.h:261` | `kVK_Return` | 36 | `Events.h:266` |
| `kVK_Tab` | 48 | `Events.h:267` | `kVK_Space` | 49 | `Events.h:268` | `kVK_Delete` | 51 | `Events.h:269` |
| `kVK_Escape` | 53 | `Events.h:270` | `kVK_Command` | 55 | `Events.h:271` | `kVK_Shift` | 56 | `Events.h:272` |
| `kVK_CapsLock` | 57 | `Events.h:273` | `kVK_Option` | 58 | `Events.h:274` | `kVK_Control` | 59 | `Events.h:275` |
| `kVK_RightCommand` | 54 | `Events.h:276` | `kVK_RightShift` | 60 | `Events.h:277` | `kVK_RightOption` | 61 | `Events.h:278` |
| `kVK_RightControl` | 62 | `Events.h:279` | `kVK_Function` | 63 | `Events.h:280` | `kVK_F17` | 64 | `Events.h:281` |
| `kVK_VolumeUp` | 72 | `Events.h:282` | `kVK_VolumeDown` | 73 | `Events.h:283` | `kVK_Mute` | 74 | `Events.h:284` |
| `kVK_F18` | 79 | `Events.h:285` | `kVK_F19` | 80 | `Events.h:286` | `kVK_F20` | 90 | `Events.h:287` |
| `kVK_F5` | 96 | `Events.h:288` | `kVK_F6` | 97 | `Events.h:289` | `kVK_F7` | 98 | `Events.h:290` |
| `kVK_F3` | 99 | `Events.h:291` | `kVK_F8` | 100 | `Events.h:292` | `kVK_F9` | 101 | `Events.h:293` |
| `kVK_F11` | 103 | `Events.h:294` | `kVK_F13` | 105 | `Events.h:295` | `kVK_F16` | 106 | `Events.h:296` |
| `kVK_F14` | 107 | `Events.h:297` | `kVK_F10` | 109 | `Events.h:298` | `kVK_ContextualMenu` | 110 | `Events.h:299` |
| `kVK_F12` | 111 | `Events.h:300` | `kVK_F15` | 113 | `Events.h:301` | `kVK_Help` | 114 | `Events.h:302` |
| `kVK_Home` | 115 | `Events.h:303` | `kVK_PageUp` | 116 | `Events.h:304` | `kVK_ForwardDelete` | 117 | `Events.h:305` |
| `kVK_F4` | 118 | `Events.h:306` | `kVK_End` | 119 | `Events.h:307` | `kVK_F2` | 120 | `Events.h:308` |
| `kVK_PageDown` | 121 | `Events.h:309` | `kVK_F1` | 122 | `Events.h:310` | `kVK_LeftArrow` | 123 | `Events.h:311` |
| `kVK_RightArrow` | 124 | `Events.h:312` | `kVK_DownArrow` | 125 | `Events.h:313` | `kVK_UpArrow` | 126 | `Events.h:314` |
| `kVK_ISO_Section` | 10 | `Events.h:319` | | | | | | |

**Чего в заголовке нет:** кода клавиши по букве конкретной раскладки (только физические коды); готовой формулы `modifierKeyState` из `CGEventFlags` — только из Carbon `EventModifiers`.

---

## 7. Защищённый ввод

Назначение: узнать, включён ли режим защищённого ввода, и включать/выключать его.

```c
extern OSStatus 
EnableSecureEventInput(void)                                  AVAILABLE_MAC_OS_X_VERSION_10_3_AND_LATER; /* CarbonEventsCore.h:3003 */
extern OSStatus 
DisableSecureEventInput(void)                                 AVAILABLE_MAC_OS_X_VERSION_10_3_AND_LATER; /* CarbonEventsCore.h:3039 */
extern Boolean 
IsSecureEventInputEnabled(void)                               AVAILABLE_MAC_OS_X_VERSION_10_3_AND_LATER; /* CarbonEventsCore.h:3063 */
```

- При включённом режиме клавиатурный ввод идёт только приложению с фокусом и не передаётся другим приложениям, следившим за вводом через event monitor; EditText/EditUnicodeText входят в режим автоматически при фокусе поля пароля (`CarbonEventsCore.h:2976`–`2984`).
- `EnableSecureEventInput` ведёт счётчик; режим не отключается, пока `DisableSecureEventInput` не вызовут столько же раз (`:2986`–`2989`). Если приложение становится неактивным, режим надо отключать; при падении он отключается автоматически, если его не включило другое приложение (`:2991`–`2993`).
- `IsSecureEventInputEnabled` возвращает состояние в любом процессе, а не только в текущем: режим может быть выключен здесь, но включён в другом — тогда true (`:3049`–`3053`).
- Все три помечены «Not thread safe» (`:2995`, `:3031`, `:3055`).

**Чего в заголовке нет:** кодов ошибок `OSStatus` и предписанного действия при `IsSecureEventInputEnabled() == true`.

---

## 8. Универсальный доступ (Accessibility API)

Назначение: получить системный объект доступности, читать и записывать атрибуты, управлять таймаутом, различать ошибки.

```c
extern AXUIElementRef  AXUIElementCreateSystemWide (void);                                    /* AXUIElement.h:371 */
extern AXError	AXUIElementCopyAttributeValue (AXUIElementRef element, CFStringRef attribute, CFTypeRef __nullable * __nonnull CF_RETURNS_RETAINED value); /* AXUIElement.h:148 */
extern AXError 	AXUIElementIsAttributeSettable (AXUIElementRef element, CFStringRef attribute, Boolean *settable); /* AXUIElement.h:204 */
extern AXError 	AXUIElementSetAttributeValue (AXUIElementRef element, CFStringRef attribute, CFTypeRef value); /* AXUIElement.h:223 */
extern AXError AXUIElementSetMessagingTimeout (AXUIElementRef element, float timeoutInSeconds) CF_AVAILABLE_MAC(10_4); /* AXUIElement.h:402 */
```

- `AXUIElementCreateSystemWide` — объект для системных атрибутов, полезен, чтобы найти элемент с фокусом независимо от активного приложения (`AXUIElement.h:365`–`369`).
- `AXUIElementCopyAttributeValue` при неудаче может вернуть `kAXErrorAttributeUnsupported`, `kAXErrorNoValue`, `kAXErrorIllegalArgument`, `kAXErrorInvalidUIElement`, `kAXErrorCannotComplete`, `kAXErrorNotImplemented` (`:132`–`146`).
- `AXUIElementIsAttributeSettable` сообщает, можно ли изменить атрибут; при `kAXErrorCannotComplete` стоит повторить запрос или изменить таймаут (`:188`–`202`).
- `AXUIElementSetAttributeValue` принимает многие CFTypeRef, включая CFPropertyListRef, `AXUIElementRef`, `AXValueRef`, `AXTextMarkerRef`, `AXTextMarkerRangeRef`, `CFNullRef`, `CFAttributedStringRef`, `CRURLRef` (`:207`–`221`).
- `AXUIElementSetMessagingTimeout`: таймаут на другом объекте действует только на него; 0 для системного объекта сбрасывает глобальный таймаут к значению по умолчанию, для остальных — использовать текущий глобальный; значения должны быть положительными (`:386`–`400`).

Атрибуты:

| Имя | Строка | Файл:строка | Комментарий Apple |
|---|---|---|---|
| `kAXValueAttribute` | `"AXValue"` | `AXAttributeConstants.h:342` | Универсальная изменяемая настройка: содержимое поля, позиция ползунка, состояние флажка; тип зависит от роли; обычно writable, но не обязан (`:313`–`340`). |
| `kAXSelectedTextAttribute` | `"AXSelectedText"` | `AXAttributeConstants.h:694` | Выделенный текст; `CFStringRef`; Writable? No; обязателен для редактируемых текстовых элементов (`:683`–`692`). |
| `kAXSelectedTextRangeAttribute` | `"AXSelectedTextRange"` | `AXAttributeConstants.h:709` | Диапазон символов (не байтов); `AXValueRef` типа `kAXValueCFRange`; Writable? Yes (`:697`–`707`). |
| `kAXFocusedUIElementAttribute` | `"AXFocusedUIElement"` | `AXAttributeConstants.h:1009` | Элемент с фокусом (блок application-specific attributes, `:1002`). |
| `kAXFocusedApplicationAttribute` | `"AXFocusedApplication"` | `AXAttributeConstants.h:1262` | Приложение с фокусом (блок system-wide attributes, `:1261`). |

Коды `AXError` (`typedef CF_ENUM(SInt32, AXError)` — `AXError.h:32`; значения `AXError.h:34`–`79`):

| Имя | Значение | Смысл |
|---|---|---|
| `kAXErrorSuccess` | 0 | Ошибки нет. |
| `kAXErrorFailure` | -25200 | Системная ошибка, например не удалось выделить объект. |
| `kAXErrorIllegalArgument` | -25201 | Недопустимый аргумент. |
| `kAXErrorInvalidUIElement` | -25202 | `AXUIElementRef` недействителен. |
| `kAXErrorInvalidUIElementObserver` | -25203 | `AXObserverRef` недействителен. |
| `kAXErrorCannotComplete` | -25204 | Сообщение не прошло или приложение занято/не отвечает. |
| `kAXErrorAttributeUnsupported` | -25205 | Атрибут не поддерживается. |
| `kAXErrorActionUnsupported` | -25206 | Действие не поддерживается. |
| `kAXErrorNotificationUnsupported` | -25207 | Уведомление не поддерживается. |
| `kAXErrorNotImplemented` | -25208 | Функция не реализована (процесс не поддерживает Accessibility API). |
| `kAXErrorNotificationAlreadyRegistered` | -25209 | Уведомление уже зарегистрировано. |
| `kAXErrorNotificationNotRegistered` | -25210 | Уведомление ещё не зарегистрировано. |
| `kAXErrorAPIDisabled` | -25211 | Accessibility API отключён. |
| `kAXErrorNoValue` | -25212 | Значения или `AXUIElementRef` не существует. |
| `kAXErrorParameterizedAttributeUnsupported` | -25213 | Параметризованный атрибут не поддерживается. |
| `kAXErrorNotEnoughPrecision` | -25214 | Недостаточная точность. |

**Чего в заголовке нет:** doc-комментариев у `kAXFocusedUIElementAttribute` и `kAXFocusedApplicationAttribute` — только объявления в списках.

---

## 9. Буфер обмена (NSPasteboard)

Назначение: читать и записывать строку в общий буфер, следить за сменой по `changeCount`.

```objc
@property (class, readonly, strong) NSPasteboard *generalPasteboard;              /* NSPasteboard.h:159 */
@property (readonly) NSInteger changeCount;                                       /* NSPasteboard.h:165 */
- (NSInteger)clearContents API_AVAILABLE(macos(10.6));                            /* NSPasteboard.h:178 */
- (BOOL)writeObjects:(NSArray<id<NSPasteboardWriting>> *)objects API_AVAILABLE(macos(10.6)); /* NSPasteboard.h:183 */
@property (nullable, readonly, copy) NSArray<NSPasteboardItem *> *pasteboardItems API_AVAILABLE(macos(10.6)); /* NSPasteboard.h:195 */
@property (nullable, readonly, copy) NSArray<NSPasteboardType> *types;             /* NSPasteboard.h:226 */
- (BOOL)setString:(NSString *)string forType:(NSPasteboardType)dataType;          /* NSPasteboard.h:233 */
- (nullable NSData *)dataForType:(NSPasteboardType)dataType;                      /* NSPasteboard.h:237 */
- (nullable NSString *)stringForType:(NSPasteboardType)dataType;                  /* NSPasteboard.h:239 */
APPKIT_EXTERN NSPasteboardType const NSPasteboardTypeString API_AVAILABLE(macos(10.6)); /* NSPasteboard.h:24 */
```

- `clearContents` — очищает буфер, эквивалент `prepareForNewContentsWithOptions:` без опций, возвращает change count (`:176`–`178`).
- `writeObjects:` записывает объекты, реализующие `NSPasteboardWriting` (включая `NSPasteboardItem`), возвращает NO при неудаче (`:181`–`183`).
- `pasteboardItems` — все элементы буфера, nil при ошибке (`:193`–`195`); `types` — типы всего буфера (`:224`–`226`).
- `setString:forType:` задаёт данные типа в первом элементе (`:229`–`233`).
- `dataForType:`/`stringForType:` возвращают лучшее представление всех элементов; для стандартных текстовых типов (string, RTF, RTFD) текст всех элементов объединяется через переводы строк (`:235`–`239`).
- `NSPasteboardTypeString` заменяет `NSStringPboardType` (`:24`).

**О `changeCount`:** в заголовке нет doc-комментария — только `@property (readonly) NSInteger changeCount;`; фраза «Returns the change count of the pasteboard» есть лишь у `prepareForNewContentsWithOptions:` и `clearContents` (`:172`, `:176`). Семантика в этих заголовках не описана.

**Чего в заголовке нет:** комментария о смысле `changeCount`, константы пустой строки, функции сравнения счётчиков.

---

## 10. Клавиши HID

Назначение: значения HID usage для Caps Lock и F13–F20 и код для `hidutil`.

| Имя | Значение | Файл:строка |
|---|---|---|
| `kHIDPage_KeyboardOrKeypad` | `0x07` | `IOHIDUsageTables.h:43` |
| `kHIDUsage_KeyboardCapsLock` | `0x39` | `IOHIDUsageTables.h:449` |
| `kHIDUsage_KeyboardF13` | `0x68` | `IOHIDUsageTables.h:496` |
| `kHIDUsage_KeyboardF14` | `0x69` | `IOHIDUsageTables.h:497` |
| `kHIDUsage_KeyboardF15` | `0x6A` | `IOHIDUsageTables.h:498` |
| `kHIDUsage_KeyboardF16` | `0x6B` | `IOHIDUsageTables.h:499` |
| `kHIDUsage_KeyboardF17` | `0x6C` | `IOHIDUsageTables.h:500` |
| `kHIDUsage_KeyboardF18` | `0x6D` | `IOHIDUsageTables.h:501` |
| `kHIDUsage_KeyboardF19` | `0x6E` | `IOHIDUsageTables.h:502` |
| `kHIDUsage_KeyboardF20` | `0x6F` | `IOHIDUsageTables.h:503` |

**Формула `0x700000000 | usage`.** В заголовке её нет — это формула из задания. Арифметика по найденным значениям: Caps Lock `0x700000000 | 0x39` = `0x700000039`; F13 = `0x700000068`; F18 = `0x70000006D`; F20 = `0x70000006F`. `0x700000000` занимает старшие 32 бита, `usage` — младшие, поэтому OR совпадает со сложением при `usage < 0x100000000`.

**Чего в заголовке нет:** формулы `hidutil`, константы `0x700000000`, правил трактовки кода утилитой.

---

## 11. Автозапуск (SMAppService)

Назначение: зарегистрировать главное приложение как LoginItem, снять регистрацию, узнать статус.

```objc
@property (class, readonly) SMAppService *mainAppService NS_SWIFT_NAME(mainApp) API_AVAILABLE(macos(13.0), macCatalyst(16.0)); /* SMAppService.h:91 */
- (BOOL)registerAndReturnError:(NSError * _Nullable __autoreleasing * _Nullable)error API_AVAILABLE(macos(13.0), macCatalyst(16.0)); /* SMAppService.h:172 */
- (BOOL)unregisterAndReturnError:(NSError * _Nullable __autoreleasing * _Nullable)error API_AVAILABLE(macos(13.0), macCatalyst(16.0)); /* SMAppService.h:201 */
@property (readonly) SMAppServiceStatus status API_AVAILABLE(macos(13.0), macCatalyst(16.0)); /* SMAppService.h:248 */
```

- `mainAppService` — сервис главного приложения как LoginItem; позволяет настроить запуск при входе (`:83`–`91`).
- `registerAndReturnError:` — регистрирует сервис с согласия пользователя; для главного приложения запуск будет при последующих входах; уже зарегистрирован — `kSMErrorAlreadyRegistered`; пользователь не одобрил — `kSMErrorLaunchDeniedByUser`; плохая подпись — `kSMErrorInvalidSignature` (`:133`–`170`).
- `unregisterAndReturnError:` — снимает регистрацию; главное приложение продолжит работать, но не будет запускаться при входе; уже снят — `kSMErrorJobNotFound` (`:174`–`198`).
- `status` — показывает решение пользователя; запрет выполнения даёт `SMAppServiceRequiresApproval`, снятая регистрация — `SMAppServiceNotRegistered` (`:234`–`247`).

`SMAppServiceStatus` (`SMAppService.h:30`–`35`): `SMAppServiceStatusNotRegistered` (0) — не регистрировался или снят; `SMAppServiceStatusEnabled` (1) — зарегистрирован и имеет право запускаться; `SMAppServiceStatusRequiresApproval` (2) — нужен шаг в System Settings либо согласие отозвано; `SMAppServiceStatusNotFound` (3) — ошибка, сервис не найден (`:10`–`28`). Числа не заданы явно и следуют порядку членов enum.

Общий комментарий: приложения должны быть подписаны кодом; при обновлении plist или исполняемого файла LaunchAgent/LaunchDaemon сервис надо регистрировать заново, рекомендуется сначала unregister (`:41`–`63`).

**Чего в заголовке нет:** явных числовых значений статусов; объявлений `kSMErrorAlreadyRegistered`, `kSMErrorLaunchDeniedByUser`, `kSMErrorInvalidSignature`, `kSMErrorJobNotFound` — они только упомянуты в комментариях.

---

## 12. Строка меню (NSStatusItem)

Назначение: элемент строки меню; в заголовке только свойства, создания нет.

```objc
@interface NSStatusItem : NSObject                                              /* NSStatusItem.h:35 */
@property (readonly, weak) NSStatusBar *statusBar;                              /* NSStatusItem.h:39 */
@property CGFloat length;                                                       /* NSStatusItem.h:43 */
@property (nullable, strong) NSMenu *menu;                                      /* NSStatusItem.h:47 */
@property (nullable, readonly, strong) NSStatusBarButton *button API_AVAILABLE(macos(10.10)); /* NSStatusItem.h:51 */
```

- `statusBar` — строка меню, в которой показывается элемент (`:37`–`39`).
- `length` — сколько места выделять; в комментарии сказано: `NSVariableStatusItemLength` подгоняет длину под содержимое, `NSSquareStatusItemLength` держит её равной высоте строки меню (`:41`–`43`).
- `menu` — выпадающее меню при нажатии/клике (`:45`–`47`).
- `button` — кнопка в строке меню, создаётся автоматически при создании StatusItem; через неё настраивают image, target/action, tooltip (`:49`–`51`).

**Как создаётся элемент:** в `NSStatusItem.h` конструктора нет, только `@interface NSStatusItem : NSObject` и свойства. Создание и константы длины здесь не объявлены; `NSVariableStatusItemLength`/`NSSquareStatusItemLength` только упомянуты в комментарии к `length` (`:41`). Файла `NSStatusBar.h` в `docs/reference/sdk-headers/AppKit.framework/Headers/` нет.

**Чего в заголовке нет:** `+statusItemWithLength:`, `NSStatusBar systemStatusBar`, объявлений констант длины, указания потока для создания.

---

## Не найдено в заголовках

- `CGPreflightListenEventAccess`, `CGRequestListenEventAccess`, `CGPreflightPostEventAccess`, `CGRequestPostEventAccess` в `CGRemoteOperation.h` — только в `CGEvent.h`.
- Семантика `NSPasteboard changeCount` — в `NSPasteboard.h` отсутствует.
- Предел длины для `CGEventKeyboardSetUnicodeString` — не указан.
- Значение `kAXTrustedCheckOptionPrompt` — только объявление `CFStringRef`.
- Создание `NSStatusItem`, `NSStatusBar`, константы `NSVariableStatusItemLength`/`NSSquareStatusItemLength` — файла `NSStatusBar.h` нет.
- Явные числа `SMAppServiceStatus` и объявления констант `kSMError…` — нет.
- Формула `0x700000000 | usage` — в `IOHIDUsageTables.h` отсутствует.

## Не из заголовков (проверить)

- Что `changeCount` растёт при каждом изменении буфера и сравнение счётчиков обнаруживает чужую запись — не подтверждено заголовком.
- Что `kUCKeyTranslateNoDeadKeysMask` всегда безопасен для одиночного перевода без побочных эффектов — в заголовке только «Prevents setting any new dead-key states» (`UnicodeUtilities.h:273`).
- Что distributed notification `kTISNotify…Changed` доставляется в главный поток — в заголовке этого нет.
