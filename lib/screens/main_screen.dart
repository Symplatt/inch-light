import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../constants/app_colors.dart';
import '../models/app_module.dart';
import '../providers/app_provider.dart';
import 'cycle_page.dart';
import 'journal_page.dart';
import 'settings_page.dart';
import 'todo_page.dart';
import 'tools_page.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = AppModule.todo.index;
  PageController? _pageController;
  bool _loaded = false;
  int _openLastToolRequest = 0;
  bool _openLastToolOnEntry = false;
  double _headerDrag = double.nan;
  Offset _headerStart = Offset.zero;

  @override
  void initState() {
    super.initState();
    _restoreModule();
  }

  Future<void> _restoreModule() async {
    final provider = context.read<AppProvider>();
    await provider.ready;
    if (!mounted) return;
    setState(() {
      _currentIndex =
          (AppModule.fromId(provider.lastModule) ?? AppModule.todo).index;
      _pageController = PageController(initialPage: _currentIndex);
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _pageController?.dispose();
    super.dispose();
  }

  void _onTabTapped(int index, {bool openLastTool = false}) {
    setState(() {
      _currentIndex = index;
      _openLastToolOnEntry = openLastTool;
      if (openLastTool) _openLastToolRequest++;
    });
    _pageController?.jumpToPage(index);
    final provider = context.read<AppProvider>();
    provider.setLastModule(AppModule.values[index].id);
    if (index == AppModule.calendar.index) provider.markCalendarAlertsSeen();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Scaffold(body: SizedBox.expand());
    final alerts = context.select((AppProvider p) => p.calendarAlertStatus);
    return Scaffold(
      body: Listener(
        onPointerDown: (event) {
          final top = MediaQuery.paddingOf(context).top;
          _headerDrag =
              event.localPosition.dy >= top &&
                  event.localPosition.dy <= top + kToolbarHeight
              ? event.pointer.toDouble()
              : double.nan;
          _headerStart = event.localPosition;
        },
        onPointerCancel: (_) => _headerDrag = double.nan,
        onPointerUp: (event) {
          if (_headerDrag != event.pointer.toDouble()) return;
          final delta = event.localPosition - _headerStart;
          if (delta.dx.abs() < 48 || delta.dy.abs() > 24) return;
          final next = _currentIndex + (delta.dx < 0 ? 1 : -1);
          if (next >= 0 && next < AppModule.values.length) _onTabTapped(next);
        },
        child: PageView(
          controller: _pageController,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final module in AppModule.values)
              switch (module) {
                AppModule.todo => const TodoPage(),
                AppModule.journal => const JournalPage(),
                AppModule.calendar => const CyclePage(),
                AppModule.tools => ToolsPage(
                  active: _currentIndex == AppModule.tools.index,
                  openLastRequest: _openLastToolRequest,
                  openLastOnEntry: _openLastToolOnEntry,
                ),
                AppModule.settings => const SettingsPage(),
              },
          ],
        ),
      ),
      bottomNavigationBar: RawGestureDetector(
        gestures: {
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  duration: const Duration(seconds: 1),
                ),
                (recognizer) => recognizer.onLongPressStart = (details) {
                  final itemWidth =
                      MediaQuery.sizeOf(context).width /
                      AppModule.values.length;
                  if ((details.localPosition.dx / itemWidth).floor() !=
                      AppModule.tools.index) {
                    return;
                  }
                  _onTabTapped(AppModule.tools.index, openLastTool: true);
                },
              ),
        },
        child: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: _currentIndex,
          onTap: _onTabTapped,
          backgroundColor: AppColors.surface,
          selectedItemColor: AppColors.primary,
          unselectedItemColor: AppColors.textGrey,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w400),
          elevation: 2,
          items: [
            for (final module in AppModule.values)
              switch (module) {
                AppModule.todo => BottomNavigationBarItem(
                  icon: Icon(Icons.check_circle_outline),
                  activeIcon: Icon(Icons.check_circle),
                  label: '待办',
                ),
                AppModule.journal => BottomNavigationBarItem(
                  icon: Icon(Icons.edit_note_outlined),
                  label: '记录',
                ),
                AppModule.calendar => BottomNavigationBarItem(
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.calendar_month_outlined),
                      if (alerts.hasAlerts)
                        Positioned(
                          right: alerts.hasNew ? -10 : -3,
                          top: -4,
                          child: alerts.hasNew
                              ? Container(
                                  key: const ValueKey('calendar-new'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.danger,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text(
                                    'new',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      height: 1,
                                    ),
                                  ),
                                )
                              : Container(
                                  key: const ValueKey('calendar-dot'),
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: AppColors.danger,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                        ),
                    ],
                  ),
                  label: '时历',
                ),
                AppModule.tools => BottomNavigationBarItem(
                  icon: Icon(Icons.grid_view_outlined),
                  activeIcon: Icon(Icons.grid_view_rounded),
                  label: '工具',
                  // The default tooltip claims long presses after 500 ms.
                  tooltip: '',
                ),
                AppModule.settings => BottomNavigationBarItem(
                  icon: Icon(Icons.settings_outlined),
                  activeIcon: Icon(Icons.settings),
                  label: '设置',
                ),
              },
          ],
        ),
      ),
    );
  }
}
