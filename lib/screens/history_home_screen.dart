import 'package:flutter/material.dart';
import 'history_screen.dart';
import 'imports_history_screen.dart';

class HistoryHomeScreen extends StatelessWidget {
  final void Function(int index)? onNavigate;
  const HistoryHomeScreen({super.key, this.onNavigate});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'Envoyés'),
              Tab(text: 'Non envoyés / Échecs'),
              Tab(text: 'Imports'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                HistoryScreen(onlySuccess: true, onNavigate: onNavigate),
                HistoryScreen(onlySuccess: false, onNavigate: onNavigate),
                const ImportsHistoryScreen(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
