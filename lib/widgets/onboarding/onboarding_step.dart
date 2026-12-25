import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

enum OnboardingPlatformMode {
  desktop,
  mobile,
}

enum OnboardingTargetId {
  none,
  desktopDock,
  desktopAddNode,
  desktopCameraBlock,
  desktopSearch,
  desktopSettings,
  minimap,
  visibleNode,
  visibleFrame,
  mobileBottomDock,
  mobileAddNode,
  mobileSearch,
  mobileSettings,
}

enum OnboardingSpotlightShape {
  roundedRect,
  circle,
  pill,
}

enum OnboardingTooltipPlacement {
  auto,
  center,
  right,
  left,
  top,
  bottom,
}

enum OnboardingCloseReason {
  completed,
  skipped,
}

@immutable
class OnboardingShortcut {
  const OnboardingShortcut({
    required this.keys,
    required this.description,
  });

  final String keys;
  final String description;
}

@immutable
class OnboardingStep {
  const OnboardingStep({
    required this.id,
    required this.badge,
    required this.icon,
    required this.title,
    this.lead,
    this.bullets = const [],
    this.shortcuts = const [],
    this.footnote,
    this.target = OnboardingTargetId.none,
    this.spotlightShape = OnboardingSpotlightShape.roundedRect,
    this.preferredPlacement = OnboardingTooltipPlacement.auto,
    this.spotlightPadding = 8.0,
    this.isWelcome = false,
    this.isFinal = false,
  });

  final String id;
  final String badge;
  final IconData icon;
  final String title;
  final String? lead;
  final List<String> bullets;
  final List<OnboardingShortcut> shortcuts;
  final String? footnote;
  final OnboardingTargetId target;
  final OnboardingSpotlightShape spotlightShape;
  final OnboardingTooltipPlacement preferredPlacement;
  final double spotlightPadding;
  final bool isWelcome;
  final bool isFinal;
}

/// Возвращает актуальный список шагов гайда для выбранного режима интерфейса.
List<OnboardingStep> buildOnboardingSteps(OnboardingPlatformMode mode) {
  return switch (mode) {
    OnboardingPlatformMode.desktop => _desktopSteps,
    OnboardingPlatformMode.mobile => _mobileSteps,
  };
}

const List<OnboardingStep> _desktopSteps = [
  OnboardingStep(
    id: 'desktop_welcome',
    badge: 'Добро пожаловать',
    icon: Symbols.hub_rounded,
    title: 'MemoNode — ваши заметки на бесконечном холсте',
    lead:
        'Локальное (local-first) пространство для карточек-нод, связей и схем. '
        'Все доски хранятся на вашем устройстве и работают офлайн — без аккаунтов и обязательного облака.',
    bullets: [
      'Короткий интерактивный тур покажет главные инструменты и горячие клавиши.',
      'Гайд работает в режиме просмотра и ничего не меняет на текущей доске.',
    ],
    footnote: 'Гайд всегда можно открыть снова в Настройках.',
    target: OnboardingTargetId.none,
    preferredPlacement: OnboardingTooltipPlacement.center,
    isWelcome: true,
  ),
  OnboardingStep(
    id: 'desktop_navigation',
    badge: 'Навигация',
    icon: Symbols.open_with_rounded,
    title: 'Свободное перемещение по холсту',
    lead: 'На десктопе камера управляется мышью и клавиатурой без лишних переключений:',
    shortcuts: [
      OnboardingShortcut(keys: 'Scroll', description: 'Прокрутка по вертикали'),
      OnboardingShortcut(
        keys: 'Shift + Scroll',
        description: 'Прокрутка по горизонтали',
      ),
      OnboardingShortcut(
        keys: 'Ctrl + Scroll',
        description: 'Плавный зум к курсору',
      ),
      OnboardingShortcut(
        keys: 'СКМ / Space + ЛКМ',
        description: 'Свободное перетаскивание холста',
      ),
    ],
    footnote: 'Перетаскивание ЛКМ по пустому фону выделяет рамкой сразу несколько нод.',
    target: OnboardingTargetId.none,
    preferredPlacement: OnboardingTooltipPlacement.center,
  ),
  OnboardingStep(
    id: 'desktop_dock',
    badge: 'Инструменты',
    icon: Symbols.view_sidebar_rounded,
    title: 'Левый вертикальный док',
    lead:
        'Единая панель инструментов вынесена к левому краю, чтобы оставлять максимум высоты для схемы.',
    bullets: [
      'Сверху — меню досок и экспорт .mnode, ниже — ноды, фреймы, Undo/Redo, масштаб, авто-раскладка и миникарта.',
      'При невысоком окне док прокручивается колесом сам по себе (не двигая холст), а у кнопок есть подсказки справа.',
    ],
    target: OnboardingTargetId.desktopDock,
    spotlightShape: OnboardingSpotlightShape.pill,
    preferredPlacement: OnboardingTooltipPlacement.right,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'desktop_nodes',
    badge: 'Карточки',
    icon: Symbols.sticky_note_2_rounded,
    title: 'Создание и редактирование нод',
    lead:
        'Нажмите «+» в доке, выберите «Создать ноду здесь» через ПКМ по холсту или нажмите Tab при выделенной ноде.',
    bullets: [
      'Внутри карточек доступны статусы (Мысль, Аргумент, Вопрос, Итог), чек-листы, #теги, ссылки, файлы и превью картинок.',
      'Карточку можно свернуть в компактный заголовок.',
    ],
    shortcuts: [
      OnboardingShortcut(
        keys: 'Ctrl + Enter',
        description: 'Сохранить inline-правки',
      ),
      OnboardingShortcut(
        keys: 'Esc / клик мимо',
        description: 'Выйти из редактирования',
      ),
    ],
    target: OnboardingTargetId.desktopAddNode,
    spotlightShape: OnboardingSpotlightShape.circle,
    preferredPlacement: OnboardingTooltipPlacement.right,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'desktop_links_focus',
    badge: 'Связи',
    icon: Symbols.center_focus_strong_rounded,
    title: 'Связи и фокус ветки',
    lead:
        'Потяните от любого из четырёх портов карточки к другой ноде — или на пустое место, чтобы сразу создать связанную ноду.',
    bullets: [
      'Клик по связи открывает редактор подписи и типа; концы готовых связей можно перетаскивать.',
      'Фокус ветки подсвечивает всю связанную цепочку, а остальное мягко приглушает.',
    ],
    shortcuts: [
      OnboardingShortcut(
        keys: 'Alt + Click',
        description: 'Включить или снять фокус ветки',
      ),
      OnboardingShortcut(
        keys: 'Esc',
        description: 'Сбросить выделение и фильтры',
      ),
    ],
    target: OnboardingTargetId.visibleNode,
    spotlightShape: OnboardingSpotlightShape.roundedRect,
    preferredPlacement: OnboardingTooltipPlacement.auto,
    spotlightPadding: 8.0,
  ),
  OnboardingStep(
    id: 'desktop_frames',
    badge: 'Группировка',
    icon: Symbols.workspaces_rounded,
    title: 'Фреймы и супер-ноды',
    lead:
        'Объединяйте связанные карточки во фреймы, чтобы навести порядок на больших досках.',
    bullets: [
      'Выделите ноды и нажмите кнопку фрейма в доке (или Ctrl + Shift + G), чтобы обернуть их в группу.',
      'Фрейм можно свернуть в компактную супер-ноду — внешние связи автоматически перебросятся на её границы.',
      'Двойной клик по шапке фрейма открывает переименование, выбор акцента и расформирование без удаления нод.',
    ],
    shortcuts: [
      OnboardingShortcut(
        keys: 'Ctrl + Shift + G',
        description: 'Создать фрейм',
      ),
    ],
    target: OnboardingTargetId.visibleFrame,
    spotlightShape: OnboardingSpotlightShape.roundedRect,
    preferredPlacement: OnboardingTooltipPlacement.auto,
    spotlightPadding: 8.0,
  ),
  OnboardingStep(
    id: 'desktop_context_menu',
    badge: 'Быстрые действия',
    icon: Symbols.ads_click_rounded,
    title: 'Контекстное меню по ПКМ',
    lead: 'Правый клик открывает нужные действия в зависимости от того, куда вы нажали:',
    bullets: [
      'По ноде: редактировать, сменить статус, обернуть во фрейм, фокус ветки, свернуть, копировать текст, удалить.',
      'По фрейму или связи: свернуть/развернуть, настроить, расформировать или удалить.',
      'По пустому холсту: создать ноду или фрейм в точке клика, вместить граф в экран, сбросить масштаб (100%).',
    ],
    shortcuts: [
      OnboardingShortcut(keys: 'ПКМ', description: 'Открыть контекстное меню'),
    ],
    target: OnboardingTargetId.none,
    preferredPlacement: OnboardingTooltipPlacement.center,
  ),
  OnboardingStep(
    id: 'desktop_search',
    badge: 'Поиск',
    icon: Symbols.search_rounded,
    title: 'Сворачиваемый поиск и мягкие фильтры',
    lead:
        'Поиск спрятан в компактную кнопку лупы и плавно раскрывается по клику или горячей клавише.',
    bullets: [
      'Фильтрация по тексту, #тегам и статусам работает мягко: неподходящие карточки приглушаются до 20%, сохраняя структуру схемы.',
      'Если свернуть панель с активным фильтром, на кнопке останется цветная точка-индикатор.',
    ],
    shortcuts: [
      OnboardingShortcut(keys: 'Ctrl + F', description: 'Раскрыть поиск'),
      OnboardingShortcut(keys: 'Esc', description: 'Свернуть панель поиска'),
    ],
    target: OnboardingTargetId.desktopSearch,
    spotlightShape: OnboardingSpotlightShape.circle,
    preferredPlacement: OnboardingTooltipPlacement.bottom,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'desktop_camera_history',
    badge: 'Камера и история',
    icon: Symbols.fit_screen_rounded,
    title: 'История действий и масштаб',
    lead:
        'В центре дока собраны кнопки отмены/повтора, плавный зум, сброс на 100% (клик по проценту) и «Вписать граф в экран».',
    shortcuts: [
      OnboardingShortcut(keys: 'Ctrl + Z', description: 'Отменить действие'),
      OnboardingShortcut(
        keys: 'Ctrl + Shift + Z / Ctrl + Y',
        description: 'Повторить действие',
      ),
    ],
    footnote: 'Ниже в доке также доступны авто-раскладка графа и загрузка демо-графа.',
    target: OnboardingTargetId.desktopCameraBlock,
    spotlightShape: OnboardingSpotlightShape.roundedRect,
    preferredPlacement: OnboardingTooltipPlacement.right,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'desktop_minimap',
    badge: 'Ориентирование',
    icon: Symbols.map_rounded,
    title: 'Миникарта доски',
    lead:
        'Показывает всю карту целиком: карточки, фреймы и текущую область видимости.',
    bullets: [
      'Клик или перетаскивание по миникарте мгновенно переносит камеру в нужную точку графа.',
      'Скрыть или вернуть миникарту можно кнопкой карты в нижней части левого дока.',
    ],
    target: OnboardingTargetId.minimap,
    spotlightShape: OnboardingSpotlightShape.roundedRect,
    preferredPlacement: OnboardingTooltipPlacement.left,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'desktop_settings',
    badge: 'Настройки',
    icon: Symbols.tune_rounded,
    title: 'Темы, синхронизация и сервисы',
    lead: 'Правая кнопка открывает панель настроек и локальных сервисов:',
    bullets: [
      'Внешний вид: Авто, Светлая, Тёмная и Amoled (#000000), стили Material 3 и Nothing, шрифт Roboto Mono, сворачивание в трей Windows.',
      'Синхронизация по Wi-Fi с телефоном (QR или 6-значный код), бэкапы и локальный MCP-мост (127.0.0.1).',
      'Портативные доски .mnode — в левом меню досок. В разделе «Справка» можно снова запустить этот гайд.',
    ],
    target: OnboardingTargetId.desktopSettings,
    spotlightShape: OnboardingSpotlightShape.circle,
    preferredPlacement: OnboardingTooltipPlacement.left,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'desktop_finish',
    badge: 'Готово',
    icon: Symbols.rocket_launch_rounded,
    title: 'С чего начать работу',
    bullets: [
      'Создайте первую ноду через «+» или ПКМ и вытяните от порта первую связь.',
      'Добавьте в текст карточки #тег и попробуйте мягкий фильтр в поиске (Ctrl + F).',
      'Загляните в Настройки, чтобы примерить режим Amoled / Nothing или привязать телефон по Wi-Fi.',
    ],
    footnote: 'Повторить обзор в любой момент: Настройки → Справка → Пройти гайд заново.',
    target: OnboardingTargetId.none,
    preferredPlacement: OnboardingTooltipPlacement.center,
    isFinal: true,
  ),
];

const List<OnboardingStep> _mobileSteps = [
  OnboardingStep(
    id: 'mobile_welcome',
    badge: 'Добро пожаловать',
    icon: Symbols.hub_rounded,
    title: 'MemoNode на вашем экране',
    lead:
        'Локальное пространство для заметок и схем из карточек-нод и связей. '
        'Работает офлайн на устройстве, без обязательного облака и аккаунтов.',
    footnote: 'Гайд всегда можно открыть снова в Настройках.',
    target: OnboardingTargetId.none,
    preferredPlacement: OnboardingTooltipPlacement.center,
    isWelcome: true,
  ),
  OnboardingStep(
    id: 'mobile_navigation',
    badge: 'Жесты',
    icon: Symbols.touch_app_rounded,
    title: 'Навигация на холсте',
    lead: 'Управляйте бесконечным холстом привычными жестами:',
    bullets: [
      'Перетаскивайте фон одним пальцем для перемещения по доске.',
      'Сводите и разводите два пальца для приближения и отдаления.',
      'Двойной тап по пустому месту сразу создаёт новую карточку в этой точке.',
    ],
    target: OnboardingTargetId.none,
    preferredPlacement: OnboardingTooltipPlacement.center,
  ),
  OnboardingStep(
    id: 'mobile_dock',
    badge: 'Панель действий',
    icon: Symbols.dock_to_bottom_rounded,
    title: 'Нижний док инструментов',
    lead:
        'Все частые действия под рукой: создание нод и фреймов, отмена и повтор, «Вписать граф в экран».',
    bullets: [
      'Кнопка «Ещё» открывает режим мультивыделения, авто-раскладку, переключатель миникарты и демо-граф.',
    ],
    target: OnboardingTargetId.mobileBottomDock,
    spotlightShape: OnboardingSpotlightShape.pill,
    preferredPlacement: OnboardingTooltipPlacement.top,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'mobile_nodes',
    badge: 'Карточки',
    icon: Symbols.sticky_note_2_rounded,
    title: 'Ноды, чек-листы и #теги',
    lead:
        'Добавляйте карточки кнопкой внизу или двойным тапом по фону.',
    bullets: [
      'В редакторе доступны статусы (Мысль, Аргумент, Вопрос, Итог), чек-листы, #теги, ссылки, файлы и картинки.',
      'Долгое нажатие по карточке открывает меню действий: фокус ветки, статус, копирование и удаление.',
    ],
    target: OnboardingTargetId.mobileAddNode,
    spotlightShape: OnboardingSpotlightShape.pill,
    preferredPlacement: OnboardingTooltipPlacement.top,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'mobile_links_frames',
    badge: 'Связи и фреймы',
    icon: Symbols.workspaces_rounded,
    title: 'Связи, фокус ветки и фреймы',
    bullets: [
      'Потяните от круглого порта карточки к другой ноде (или на пустое место — создастся связанная карточка).',
      'Фокус ветки в меню долгого нажатия подсвечивает всю связанную цепочку.',
      'Фреймы группируют ноды и сворачиваются в компактную супер-ноду с сохранением внешних связей.',
    ],
    target: OnboardingTargetId.visibleNode,
    spotlightShape: OnboardingSpotlightShape.roundedRect,
    preferredPlacement: OnboardingTooltipPlacement.auto,
    spotlightPadding: 8.0,
  ),
  OnboardingStep(
    id: 'mobile_search',
    badge: 'Поиск и фильтры',
    icon: Symbols.search_rounded,
    title: 'Поиск, #теги и доски',
    lead:
        'Верхняя панель ищет по заголовкам, тексту и статусам, а кнопка воронки открывает мягкие фильтры.',
    bullets: [
      'Неподходящие карточки приглушаются до 20%, чтобы структура схемы оставалась перед глазами.',
      'Кнопка меню слева открывает список досок и экспорт/импорт файлов .mnode.',
    ],
    target: OnboardingTargetId.mobileSearch,
    spotlightShape: OnboardingSpotlightShape.pill,
    preferredPlacement: OnboardingTooltipPlacement.bottom,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'mobile_settings',
    badge: 'Настройки',
    icon: Symbols.tune_rounded,
    title: 'Темы и синхронизация с ПК',
    bullets: [
      'Режимы Авто, Светлая, Тёмная и Amoled (#000000), стили Material 3 и Nothing.',
      'Локальная синхронизация с ПК по Wi-Fi (QR или 6-значный код), бэкапы и разрешение конфликтов.',
      'В разделе «Справка» внутри настроек можно в любой момент пройти этот гайд заново.',
    ],
    target: OnboardingTargetId.mobileSettings,
    spotlightShape: OnboardingSpotlightShape.circle,
    preferredPlacement: OnboardingTooltipPlacement.bottom,
    spotlightPadding: 6.0,
  ),
  OnboardingStep(
    id: 'mobile_finish',
    badge: 'Готово',
    icon: Symbols.rocket_launch_rounded,
    title: 'С чего начать работу',
    bullets: [
      'Создайте первую карточку двойным тапом или кнопкой внизу и свяжите её с соседней.',
      'Добавьте в текст #тег и попробуйте мягкую фильтрацию в верхней панели.',
      'Загляните в Настройки для режима Amoled / Nothing или привязки ПК по QR.',
    ],
    footnote: 'Повторить обзор: Настройки → Справка → Пройти гайд заново.',
    target: OnboardingTargetId.none,
    preferredPlacement: OnboardingTooltipPlacement.center,
    isFinal: true,
  ),
];
