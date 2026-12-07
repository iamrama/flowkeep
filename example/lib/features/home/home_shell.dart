import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../drafts/drafts_screen.dart';
import '../history/history_screen.dart';
import 'home_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    void home() => setState(() => _tab = 0);
    return Scaffold(
      // Rebuilt on every switch so lists always show current storage.
      body: switch (_tab) {
        1 => DraftsScreen(onBack: home),
        2 => HistoryScreen(onBack: home),
        _ => const HomeScreen(),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: AppColors.accent),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart),
            selectedIcon: Icon(Icons.bar_chart, color: AppColors.accent),
            label: 'Drafts',
          ),
          NavigationDestination(
            icon: Icon(Icons.history),
            selectedIcon: Icon(Icons.history, color: AppColors.accent),
            label: 'History',
          ),
        ],
      ),
    );
  }
}
