import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';
import '../services/appearance_preferences.dart';
import '../widgets/profile_background_painter.dart';

enum AppearanceCategory { avatarFrames, titles, backgrounds }

class AppearancePanelResult {
  const AppearancePanelResult({required this.message, this.isError = false});

  final String message;
  final bool isError;
}

class _AppearanceItem {
  const _AppearanceItem({
    required this.id,
    required this.name,
    required this.description,
    required this.unlocked,
    this.serverItemId,
  });

  final String id;
  final String name;
  final String description;
  final bool unlocked;
  final int? serverItemId;
}

class AppearancePanel extends StatefulWidget {
  const AppearancePanel({super.key, required this.category});

  final AppearanceCategory category;

  @override
  State<AppearancePanel> createState() => _AppearancePanelState();
}

class _AppearancePanelState extends State<AppearancePanel> {
  static const Color _background = Color(0xFF08271E);
  static const Color _surface = Color(0xFF10382B);
  static const Color _surfaceLight = Color(0xFF164333);
  static const Color _mint = Color(0xFF45D5A0);
  static const Color _mintSoft = Color(0xFF8AE8C2);
  static const Color _text = Color(0xFFF0F7F2);
  static const Color _secondary = Color(0xFFA8C1B5);
  static const Color _muted = Color(0xFF78998B);
  static const Color _border = Color(0xFF285A45);

  int? _userId;
  AppearancePreferences _preferences = const AppearancePreferences();
  bool _isLoading = true;
  bool _isSaving = false;
  bool _serverCosmeticsLoaded = false;
  int? _serverFrameItemId;
  int? _serverBackgroundItemId;
  int? _serverTitleItemId;
  final Map<String, int> _ownedServerItems = {};

  List<_AppearanceItem> get _items {
    switch (widget.category) {
      case AppearanceCategory.avatarFrames:
        return [
          const _AppearanceItem(
            id: 'forest_energy',
            name: 'Лесная энергия',
            description: 'Мятная рамка с мягким свечением',
            unlocked: true,
          ),
          const _AppearanceItem(
            id: 'bronze',
            name: 'Бронза',
            description: 'Тёплый бронзовый оттенок',
            unlocked: true,
          ),
          const _AppearanceItem(id: 'silver', name: '', description: '', unlocked: false),
          const _AppearanceItem(id: 'gold', name: '', description: '', unlocked: false),
          const _AppearanceItem(id: 'royal', name: '', description: '', unlocked: false),
          const _AppearanceItem(id: 'ancient', name: '', description: '', unlocked: false),
          const _AppearanceItem(id: 'legend', name: '', description: '', unlocked: false),
          const _AppearanceItem(id: 'mystic', name: '', description: '', unlocked: false),
          _AppearanceItem(
            id: 'emerald_vine',
            name: 'Изумрудная лоза',
            description: 'Золотая рамка с изумрудными листьями',
            unlocked: _ownedServerItems.containsKey('WHEEL_FRAME_EMERALD_VINE'),
            serverItemId: _ownedServerItems['WHEEL_FRAME_EMERALD_VINE'],
          ),
        ];
      case AppearanceCategory.titles:
        return [
          const _AppearanceItem(
            id: 'tracker',
            name: 'Следопыт неизведанного',
            description: 'Начальный титул',
            unlocked: true,
          ),
          const _AppearanceItem(
            id: 'novice_conqueror',
            name: 'Покоритель новичков',
            description: 'Открывается за первые достижения',
            unlocked: true,
          ),
          const _AppearanceItem(
            id: 'distant_wanderer',
            name: 'Странник дальних земель',
            description: 'Открывается за исследование маршрутов',
            unlocked: true,
          ),
          _AppearanceItem(
            id: 'lucky',
            name: 'Везунчик',
            description: 'Титул за удачу в колесе приключений',
            unlocked: _ownedServerItems.containsKey('TITLE_LUCKY'),
            serverItemId: _ownedServerItems['TITLE_LUCKY'],
          ),
        ];
      case AppearanceCategory.backgrounds:
        return [
          const _AppearanceItem(
            id: 'forest_valley',
            name: 'Лесная долина',
            description: 'Стандартное оформление',
            unlocked: true,
          ),
          const _AppearanceItem(
            id: 'moonlit_night',
            name: 'Лунная ночь',
            description: 'Холодные оттенки ночного леса',
            unlocked: true,
          ),
          const _AppearanceItem(id: 'green_forest', name: 'Зелёный лес', description: '', unlocked: false),
          const _AppearanceItem(id: 'mysterious_dream', name: 'Сумрачный край', description: '', unlocked: false),
          const _AppearanceItem(id: 'mountain_dawn', name: 'Горный рассвет', description: '', unlocked: false),
          const _AppearanceItem(id: 'autumn_evening', name: 'Осенний вечер', description: '', unlocked: false),
          _AppearanceItem(
            id: 'misty_ruins',
            name: 'Затерянные руины',
            description: 'Туманная долина с древними руинами',
            unlocked: _ownedServerItems.containsKey('WHEEL_BACKGROUND_MISTY_RUINS'),
            serverItemId: _ownedServerItems['WHEEL_BACKGROUND_MISTY_RUINS'],
          ),
        ];
    }
  }

  String get _title {
    switch (widget.category) {
      case AppearanceCategory.avatarFrames:
        return 'Рамки аватара';
      case AppearanceCategory.titles:
        return 'Титулы';
      case AppearanceCategory.backgrounds:
        return 'Фоны профиля';
    }
  }

  String get _description {
    switch (widget.category) {
      case AppearanceCategory.avatarFrames:
        return 'Выберите рамку профиля';
      case AppearanceCategory.titles:
        return 'Выберите титул, отображаемый в профиле';
      case AppearanceCategory.backgrounds:
        return 'Выберите фон профиля';
    }
  }

  String get _selectedId {
    switch (widget.category) {
      case AppearanceCategory.avatarFrames:
        return _preferences.frameId;
      case AppearanceCategory.titles:
        return _preferences.titleId;
      case AppearanceCategory.backgrounds:
        return _preferences.backgroundId;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final userId = ApiClient.instance.currentUser?.id;
    if (userId == null) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      return;
    }

    try {
      var preferences = await AppearancePreferencesStore.instance.load(userId);
      bool serverLoaded = false;
      int? frameId;
      int? backgroundId;
      int? titleId;
      final owned = <String, int>{};

      try {
        final response = await ApiClient.instance.getProfileCosmetics(userId);
        serverLoaded = true;
        frameId = response['selectedFrameItemId'] as int?;
        backgroundId = response['selectedBackgroundItemId'] as int?;
        titleId = response['selectedTitleItemId'] as int?;
        final rows = response['ownedItems'];
        if (rows is List) {
          for (final raw in rows) {
            if (raw is Map<String, dynamic> &&
                raw['code'] is String && raw['itemId'] is int) {
              owned[raw['code'] as String] = raw['itemId'] as int;
            }
          }
        }

        final frameCode = response['selectedFrameCode'];
        final backgroundCode = response['selectedBackgroundCode'];
        final titleCode = response['selectedTitleCode'];
        if (frameCode == 'WHEEL_FRAME_EMERALD_VINE') {
          preferences = preferences.copyWith(frameId: 'emerald_vine');
        } else if (preferences.frameId == 'emerald_vine') {
          preferences = preferences.copyWith(frameId: 'forest_energy');
        }
        if (backgroundCode == 'WHEEL_BACKGROUND_MISTY_RUINS') {
          preferences = preferences.copyWith(backgroundId: 'misty_ruins');
        } else if (preferences.backgroundId == 'misty_ruins') {
          preferences = preferences.copyWith(backgroundId: 'forest_valley');
        }
        if (titleCode == 'TITLE_LUCKY') {
          preferences = preferences.copyWith(titleId: 'lucky');
        } else if (preferences.titleId == 'lucky') {
          preferences = preferences.copyWith(titleId: 'tracker');
        }
        await AppearancePreferencesStore.instance.save(userId, preferences);
      } catch (error) {
        // Existing local appearance remains usable when the backend is offline.
        debugPrint('Server cosmetic inventory unavailable: ${error.runtimeType}');
      }

      if (!mounted) return;
      setState(() {
        _userId = userId;
        _preferences = preferences;
        _serverCosmeticsLoaded = serverLoaded;
        _serverFrameItemId = frameId;
        _serverBackgroundItemId = backgroundId;
        _serverTitleItemId = titleId;
        _ownedServerItems
          ..clear()
          ..addAll(owned);
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Appearance preferences load error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _selectItem(_AppearanceItem item) async {
    if (_isSaving || _isLoading) return;

    if (!item.unlocked) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('Это оформление пока заблокировано.'),
          backgroundColor: _surfaceLight,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ));
      return;
    }

    if (item.id == _selectedId) return;

    final userId = _userId;
    if (userId == null) {
      Navigator.of(context).pop(const AppearancePanelResult(
        message: 'Не удалось определить аккаунт. Войдите в приложение заново.',
        isError: true,
      ));
      return;
    }

    final updated = switch (widget.category) {
      AppearanceCategory.avatarFrames => _preferences.copyWith(frameId: item.id),
      AppearanceCategory.titles => _preferences.copyWith(titleId: item.id),
      AppearanceCategory.backgrounds => _preferences.copyWith(backgroundId: item.id),
    };

    setState(() => _isSaving = true);

    try {
      if (item.serverItemId != null && !_serverCosmeticsLoaded) {
        throw const ApiException('Не удалось проверить предмет на сервере. Подключитесь к интернету и повторите попытку.');
      }

      if (_serverCosmeticsLoaded) {
        final frameId = widget.category == AppearanceCategory.avatarFrames
            ? item.serverItemId
            : _serverFrameItemId;
        final backgroundId = widget.category == AppearanceCategory.backgrounds
            ? item.serverItemId
            : _serverBackgroundItemId;
        final titleId = widget.category == AppearanceCategory.titles
            ? item.serverItemId
            : _serverTitleItemId;

        final response = await ApiClient.instance.updateProfileCosmetics(
          userId: userId,
          frameItemId: frameId,
          backgroundItemId: backgroundId,
          titleItemId: titleId,
        );
        _serverFrameItemId = response['selectedFrameItemId'] as int?;
        _serverBackgroundItemId = response['selectedBackgroundItemId'] as int?;
        _serverTitleItemId = response['selectedTitleItemId'] as int?;
      }

      await AppearancePreferencesStore.instance.save(userId, updated);
      if (!mounted) return;
      final label = switch (widget.category) {
        AppearanceCategory.avatarFrames => 'Рамка «${item.name}» выбрана.',
        AppearanceCategory.titles => 'Титул «${item.name}» выбран.',
        AppearanceCategory.backgrounds => 'Фон «${item.name}» выбран.',
      };
      Navigator.of(context).pop(AppearancePanelResult(message: label));
    } catch (error, stackTrace) {
      debugPrint('Appearance preference save error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      Navigator.of(context).pop(AppearancePanelResult(
        message: error is ApiException
            ? error.message
            : 'Не удалось сохранить оформление. Попробуйте ещё раз.',
        isError: true,
      ));
    }
  }

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0B3024), Color(0xFF08271E), Color(0xFF071F18)],
          ),
          border: Border.all(color: _border.withValues(alpha: 0.95)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.38),
              blurRadius: 28,
              offset: const Offset(-8, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(23),
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: _mint),
                      )
                    : _userId == null
                        ? _buildError()
                        : _buildContent(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(13, 12, 12, 10),
      child: Row(
        children: [
          Material(
            color: const Color(0xFF1B4938),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _close,
              child: const SizedBox(
                width: 34,
                height: 34,
                child: Icon(Icons.arrow_back_rounded, color: _secondary, size: 19),
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              _title,
              style: const TextStyle(
                color: _text,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    final unlockedCount = _items.where((item) => item.unlocked).length;
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(15, 2, 15, 18),
      children: [
        const Divider(height: 1, color: Color(0xFF285A45)),
        const SizedBox(height: 15),
        Text(
          _description,
          style: const TextStyle(color: _secondary, fontSize: 11),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 5),
        Text(
          '$unlockedCount из ${_items.length} доступно',
          style: const TextStyle(color: _muted, fontSize: 9),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 15),
        if (widget.category == AppearanceCategory.titles)
          _buildTitleList()
        else
          _buildGrid(),
        const SizedBox(height: 13),
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: const Color(0xFF12392B),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border.withValues(alpha: 0.55)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline_rounded, color: _mintSoft, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.category == AppearanceCategory.titles
                      ? 'Выбранный титул будет отображаться в профиле игрока.'
                      : 'Нажмите на доступное оформление, чтобы сразу применить его.',
                  style: const TextStyle(
                    color: _secondary,
                    fontSize: 9,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGrid() {
    final isFrame = widget.category == AppearanceCategory.avatarFrames;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _items.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: isFrame ? 3 : 2,
        crossAxisSpacing: 9,
        mainAxisSpacing: 9,
        childAspectRatio: isFrame ? 0.92 : 1.12,
      ),
      itemBuilder: (context, index) {
        final item = _items[index];
        return _buildGridItem(item, isFrame: isFrame);
      },
    );
  }

  Widget _buildGridItem(_AppearanceItem item, {required bool isFrame}) {
    final isSelected = item.id == _selectedId;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => _selectItem(item),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF123F2F) : _surface.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: isSelected ? _mint : _border.withValues(alpha: 0.55),
              width: isSelected ? 1.8 : 1,
            ),
          ),
          child: Stack(
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Center(
                      child: isFrame
                          ? _buildFramePreview(item)
                          : _buildBackgroundPreview(item),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    (item.unlocked || !isFrame) ? item.name : ' ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: item.unlocked ? _secondary : _muted,
                      fontSize: 9,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
              if (isSelected)
                const Positioned(
                  top: 0,
                  right: 0,
                  child: Icon(Icons.check_circle, color: _mint, size: 17),
                ),
              if (!item.unlocked)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0x99051A13),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Center(
                      child: Icon(Icons.lock_rounded, color: _muted, size: 21),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFramePreview(_AppearanceItem item) {
    if (!item.unlocked) return const SizedBox(width: 52, height: 52);
    if (item.id == 'emerald_vine') {
      return SizedBox(
        width: 66,
        height: 66,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 37,
              height: 37,
              decoration: const BoxDecoration(
                color: Color(0xFF174A36),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.person_outline_rounded, color: _mintSoft, size: 25),
            ),
            Positioned.fill(
              child: Image.asset(
                'assets/profile_frames/emerald_vine.png',
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
          ],
        ),
      );
    }
    final color = item.id == 'bronze' ? const Color(0xFFD9A96E) : _mint;
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 3),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.16), blurRadius: 12),
        ],
      ),
      child: Icon(Icons.person_outline_rounded, color: color, size: 29),
    );
  }

  Widget _buildBackgroundPreview(_AppearanceItem item) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        width: double.infinity,
        height: double.infinity,
        child: item.id == 'misty_ruins'
            ? Image.asset(
                'assets/profile_backgrounds/misty_ruins.png',
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
              )
            : CustomPaint(painter: ProfileBackgroundPainter(styleId: item.id)),
      ),
    );
  }

  Widget _buildTitleList() {
    return Column(
      children: [
        for (final item in _items) ...[
          _buildTitleItem(item),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildTitleItem(_AppearanceItem item) {
    final selected = item.id == _selectedId;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _selectItem(item),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF123F2F) : _surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? _mint : _border.withValues(alpha: 0.6),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: TextStyle(
                        color: item.unlocked ? _text : _muted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (item.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.description,
                        style: const TextStyle(color: _muted, fontSize: 9),
                      ),
                    ],
                  ],
                ),
              ),
              if (selected)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1B7656),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'НАДЕТО',
                    style: TextStyle(
                      color: _mintSoft,
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                )
              else if (!item.unlocked)
                const Icon(Icons.lock_rounded, color: _muted, size: 18)
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.person_off_outlined, color: _muted, size: 34),
            const SizedBox(height: 10),
            const Text(
              'Не удалось определить аккаунт.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _secondary, fontSize: 12),
            ),
            const SizedBox(height: 14),
            TextButton(onPressed: _close, child: const Text('Закрыть')),
          ],
        ),
      ),
    );
  }
}

