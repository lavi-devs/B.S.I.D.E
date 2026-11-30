import 'package:flutter/material.dart';

class SettingsView extends StatelessWidget {
  final VoidCallback onClose;

  const SettingsView({
    super.key,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 850;

    return Container(
      color: const Color(0xFF121212),
      padding: EdgeInsets.all(isMobile ? 16 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Volver',
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: onClose,
              ),
              const SizedBox(width: 8),
              const Icon(Icons.settings, color: Color(0xFF1DB954), size: 26),
              const SizedBox(width: 10),
              const Text(
                'Ajustes',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(color: Color(0xFF282828)),
          const Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.tune, size: 48, color: Color(0xFF3E3E3E)),
                  SizedBox(height: 12),
                  Text(
                    'Aún no hay ajustes configurados',
                    style: TextStyle(color: Colors.grey, fontSize: 15),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}