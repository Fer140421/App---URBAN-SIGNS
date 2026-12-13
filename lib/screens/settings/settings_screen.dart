import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../controllers/app_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();

    return Scaffold(
      backgroundColor: const Color(0xFF101313),
      appBar: AppBar(title: const Text('Mi perfil')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Tarjeta de Usuario Operativo
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF181C1D),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF2B3133)),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 26,
                  backgroundColor: Color(0xFFFFC400),
                  child: Icon(Icons.person, color: Colors.black, size: 30),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        app.currentUser,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        app.currentRoles.isNotEmpty
                            ? app.currentRoles
                                  .map((r) => r.replaceFirst('ROLE_', ''))
                                  .map(
                                    (r) => r.isEmpty
                                        ? r
                                        : r[0] + r.substring(1).toLowerCase(),
                                  )
                                  .join(', ')
                            : 'Personal de Taller / Campo',
                        style: const TextStyle(
                          color: Color(0xFFFFC400),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 3. Preferencias de Visualización
          const Text(
            'PREFERENCIAS',
            style: TextStyle(
              color: Color(0xFFA0A7A7),
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF181C1D),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF2B3133)),
            ),
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text(
                    'Tema Oscuro de Alto Contraste',
                    style: TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                  subtitle: const Text(
                    'Optimizado para uso al aire libre e instalación',
                    style: TextStyle(color: Color(0xFFA0A7A7), fontSize: 11.5),
                  ),
                  value: app.darkMode,
                  activeThumbColor: const Color(0xFFFFC400),
                  onChanged: (val) => app.setDarkMode(val),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 4. Cerrar Sesión
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () async {
                await app.signOut();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.redAccent,
                side: const BorderSide(color: Colors.redAccent),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.logout, size: 18),
              label: const Text(
                'Cerrar Sesión Operativa',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
